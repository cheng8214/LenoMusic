package com.lenomusic.android.data

import android.content.ContentUris
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.util.Log
import com.lenomusic.android.domain.MatchScoreEngine
import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.MusicSourcePlugin
import com.lenomusic.android.model.Song
import com.lenomusic.android.plugin.AndroidSourcePluginHost
import com.lenomusic.android.plugin.LoadedSourcePlugin
import com.lenomusic.plugin.api.LyricsPayload
import com.lenomusic.plugin.api.ResolvedStream
import com.lenomusic.plugin.api.SourceTrack
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

@Serializable
private data class ItunesSearchResponseDto(
    val resultCount: Int = 0,
    val results: List<ItunesTrackDto> = emptyList()
)

@Serializable
private data class ItunesTrackDto(
    val trackId: Long = 0L,
    val trackName: String = "",
    val artistName: String = "",
    val collectionName: String = "",
    val releaseDate: String = "",
    val trackTimeMillis: Long = 0L,
    val artworkUrl100: String = "",
    val previewUrl: String = ""
)

@Serializable
private data class LrcLibItemDto(
    val syncedLyrics: String? = null,
    val plainLyrics: String? = null
)

private data class CachedStream(val stream: ResolvedStream, val createdAtMs: Long)

private data class SearchCacheKey(
    val query: String,
    val enabledSources: List<String>,
    val dedupe: Boolean,
)

private data class CachedSearch(val outcome: Pair<List<Song>, String?>, val createdAtMs: Long)

private data class SourceOutcome(val songs: List<Song>, val warning: String? = null)

private data class SourceCacheKey(val query: String, val sourceId: String)

private data class CachedSource(val outcome: SourceOutcome, val createdAtMs: Long)

private data class SourceTask(val done: CompletableDeferred<SourceOutcome>)

private data class SearchComputation(val outcome: Pair<List<Song>, String?>, val pending: Int)

/** One progressively updated search snapshot. revision increases for each late source arrival. */
data class SearchSourceUpdate(
    val revision: Long,
    val results: List<Song>,
    val warning: String?,
    val pendingSources: Int,
)

/**
 * One host for every music source shown to the user.
 *
 * Built-in providers (iTunes preview, royalty-free showcase, local MediaStore) stay compiled in.
 * Full-track sources are authenticated LMAPLG01 bundles loaded through AndroidSourcePluginHost.
 * Plugin search rows carry only a native track id; resolve() is invoked lazily when the user
 * actually plays or downloads a song, so search stays fast and expiring links are never cached
 * in Room/serialized state.
 */
class PluginSourceRepository(private val context: Context) {

    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    private val pluginHost = AndroidSourcePluginHost(context)
    private val resolveCache = ConcurrentHashMap<String, CachedStream>()
    private val resolveInFlight = ConcurrentHashMap<String, CompletableDeferred<Result<ResolvedStream>>>()
    private val maintenanceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val prefetchInFlight = ConcurrentHashMap.newKeySet<String>()
    private val prefetchGate = Semaphore(2)

    // Small access-ordered LRU. All access is guarded by cacheLock.
    private val searchCache = LinkedHashMap<SearchCacheKey, CachedSearch>(32, 0.75f, true)
    private val sourceCache = LinkedHashMap<SourceCacheKey, CachedSource>(128, 0.75f, true)
    private val sourceTasks = ConcurrentHashMap<SourceCacheKey, SourceTask>()
    private val cacheLock = Any()
    @Volatile
    private var localLibraryCache: Pair<Long, List<Song>>? = null

    private val _plugins = MutableStateFlow(builtinCatalog())
    val plugins: StateFlow<List<MusicSourcePlugin>> = _plugins.asStateFlow()

    private val _warnings = MutableStateFlow<List<String>>(emptyList())
    val warnings: StateFlow<List<String>> = _warnings.asStateFlow()

    init {
        val startupWarnings = pluginHost.loadAll()
        startupWarnings.forEach { Log.w("SourcePlugins", it) }
        rebuildCatalog(startupWarnings)
    }

    private fun builtinCatalog(): List<MusicSourcePlugin> = listOf(
        MusicSourcePlugin(
            id = "itunes_official",
            name = "iTunes 试听",
            description = "Apple 官方曲库 · 高清封面与正版试听片段",
            enabled = true,
            isBuiltIn = true,
            origin = "builtin",
            capabilities = listOf("search")
        ),
        MusicSourcePlugin(
            id = "open_demo",
            name = "精选试听",
            description = "免版税轻音乐 · 随时试听与逐字歌词",
            enabled = true,
            isBuiltIn = true,
            origin = "builtin",
            capabilities = listOf("search")
        ),
        MusicSourcePlugin(
            id = "local_device",
            name = "本机音乐",
            description = "播放设备内的 FLAC、WAV 与 MP3 文件",
            enabled = true,
            isBuiltIn = true,
            origin = "builtin",
            capabilities = listOf("search")
        )
    )

    private fun rebuildCatalog(newWarnings: List<String>? = null) {
        val enabledById = _plugins.value.associate { it.id to it.enabled }
        val core = builtinCatalog().map { it.copy(enabled = enabledById[it.id] ?: it.enabled) }
        val dynamic = pluginHost.snapshot().mapNotNull { loaded ->
            val manifest = runCatching { loaded.plugin.manifest() }.getOrNull() ?: return@mapNotNull null
            MusicSourcePlugin(
                id = manifest.id,
                name = manifest.name,
                description = manifest.description,
                enabled = enabledById[manifest.id] ?: true,
                isBuiltIn = loaded.origin == "bundled",
                version = manifest.version,
                apiVersion = manifest.apiVersion,
                origin = loaded.origin,
                isDynamic = true,
                capabilities = manifest.capabilities,
                integrity = loaded.header.dexSha256
            )
        }.sortedWith(compareByDescending<MusicSourcePlugin> { it.isBuiltIn }.thenBy { it.name })
        // Installed source plugins are first-class citizens: show full-track engines first so
        // they are visible without horizontally scrolling past preview-only built-ins.
        _plugins.value = dynamic + core
        if (newWarnings != null) _warnings.value = newWarnings
    }

    fun togglePlugin(pluginId: String) {
        _plugins.value = _plugins.value.map {
            if (it.id == pluginId) it.copy(enabled = !it.enabled) else it
        }
    }

    /** Downloads, authenticates, hot-loads and persists a .lmp plugin from an HTTPS/HTTP URL. */
    suspend fun installPluginFromUrl(url: String): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            val trimmed = url.trim()
            require(trimmed.startsWith("http://") || trimmed.startsWith("https://")) { "请输入有效的 http(s) 插件包地址" }
            val req = Request.Builder()
                .url(trimmed)
                .header("User-Agent", "LenoMusic-Android/1.1")
                .build()
            val bytes = httpClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) error("下载失败 HTTP ${resp.code}")
                val body = resp.body ?: error("插件包响应为空")
                val contentLength = body.contentLength()
                if (contentLength > MAX_PLUGIN_BYTES) error("插件包超过 8 MB 上限")
                val data = body.source().readByteArray(MAX_PLUGIN_BYTES + 1L)
                if (data.size > MAX_PLUGIN_BYTES) error("插件包超过 8 MB 上限")
                data
            }
            afterInstall(pluginHost.installUserBundle(bytes))
        }
    }

    /** Reads a content:// URI from the system document picker and installs the .lmp bundle. */
    suspend fun installPluginFromUri(uri: Uri): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            val bytes = context.contentResolver.openInputStream(uri)?.use { readAtMost(it, MAX_PLUGIN_BYTES) }
                ?: error("无法读取所选文件")
            afterInstall(pluginHost.installUserBundle(bytes))
        }
    }

    private fun afterInstall(loaded: LoadedSourcePlugin): String {
        val id = loaded.header.id
        resolveCache.keys.removeAll { it.startsWith("$id:") }
        synchronized(cacheLock) {
            searchCache.clear()
            sourceCache.keys.removeAll { it.sourceId == id }
        }
        _warnings.value = emptyList()
        rebuildCatalog()
        return id
    }

    private fun readAtMost(input: InputStream, max: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            total += n
            if (total > max) error("插件包超过 8 MB 上限")
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    suspend fun search(
        query: String,
        enabledSourceIds: Set<String>,
        enableDedupe: Boolean,
        preferredQuality: AudioQuality = AudioQuality.FLAC,
        onUpdate: ((SearchSourceUpdate) -> Unit)? = null,
    ): SearchSourceUpdate = withContext(Dispatchers.IO) {
        val trimmed = query.trim()
        val key = SearchCacheKey(trimmed.lowercase(), enabledSourceIds.sorted(), enableDedupe)
        val now = System.currentTimeMillis()
        val cached = synchronized(cacheLock) {
            searchCache[key]?.takeIf { now - it.createdAtMs in 0 until SEARCH_CACHE_TTL_MS }?.outcome
        }
        if (cached != null) {
            schedulePrefetch(cached.first, preferredQuality)
            Log.i(PERF_TAG, "search cache=HIT elapsedMs=0 rows=${cached.first.size} queryChars=${trimmed.length}")
            return@withContext SearchSourceUpdate(0L, cached.first, cached.second, 0)
        }

        val startedNs = System.nanoTime()
        val revision = AtomicLong(0)
        val computation = performSearch(
            trimmed, enabledSourceIds, enableDedupe, preferredQuality, key, revision, onUpdate,
        )
        val outcome = computation.outcome
        val elapsedMs = (System.nanoTime() - startedNs) / 1_000_000L
        if (computation.pending == 0) cacheSearchOutcome(key, outcome)
        Log.i(PERF_TAG, "search cache=MISS elapsedMs=$elapsedMs rows=${outcome.first.size} queryChars=${trimmed.length} pending=${computation.pending}")
        schedulePrefetch(outcome.first, preferredQuality)
        SearchSourceUpdate(0L, outcome.first, outcome.second, computation.pending)
    }

    /**
     * Every remote source runs in its own repository-owned task. This method returns immediately
     * with local/cached data; each remote completion publishes a fresh merged snapshot.
     */
    private suspend fun performSearch(
        trimmed: String,
        enabledSourceIds: Set<String>,
        enableDedupe: Boolean,
        preferredQuality: AudioQuality,
        aggregateKey: SearchCacheKey,
        revision: AtomicLong,
        onUpdate: ((SearchSourceUpdate) -> Unit)?,
    ): SearchComputation {
        val normalized = trimmed.lowercase()
        val snapshot = _plugins.value
        val remoteOrder = ArrayList<String>()
        val known = ConcurrentHashMap<String, SourceOutcome>()
        val startedTasks = LinkedHashMap<SourceCacheKey, SourceTask>()
        val cacheNow = System.currentTimeMillis()

        if (trimmed.isNotEmpty()) {
            pluginHost.snapshot().forEach { loaded ->
                val info = snapshot.firstOrNull { it.id == loaded.header.id }
                if (info != null && info.enabled && info.id in enabledSourceIds) {
                    remoteOrder.add(info.id)
                    val key = SourceCacheKey(normalized, info.id)
                    val cached = synchronized(cacheLock) {
                        sourceCache[key]?.takeIf { cacheNow - it.createdAtMs in 0 until SEARCH_CACHE_TTL_MS }?.outcome
                    }
                    if (cached != null) {
                        known[info.id] = cached
                    } else {
                        startedTasks[key] = sourceTask(key) {
                            try {
                                SourceOutcome(loaded.plugin.search(trimmed, PLUGIN_SEARCH_LIMIT).map { trackToSong(loaded, it) })
                            } catch (err: Throwable) {
                                SourceOutcome(emptyList(), "${info.name}搜索失败：${err.message ?: err.javaClass.simpleName}")
                            }
                        }
                    }
                }
            }
            if ("itunes_official" in enabledSourceIds) {
                val key = SourceCacheKey(normalized, "itunes_official")
                remoteOrder.add("itunes_official")
                val cached = synchronized(cacheLock) {
                    sourceCache[key]?.takeIf { cacheNow - it.createdAtMs in 0 until SEARCH_CACHE_TTL_MS }?.outcome
                }
                if (cached != null) {
                    known["itunes_official"] = cached
                } else {
                    startedTasks[key] = sourceTask(key) {
                        searchItunes(trimmed).fold(
                            onSuccess = { SourceOutcome(it) },
                            onFailure = { SourceOutcome(emptyList(), "iTunes 曲库连接异常：${it.message ?: "请检查网络"}") },
                        )
                    }
                }
            }
        }

        val localOutcome = if ("local_device" in enabledSourceIds && trimmed.isNotEmpty()) {
            SourceOutcome(scanLocalAudio().filter { song ->
                song.title.contains(trimmed, ignoreCase = true) || song.artist.contains(trimmed, ignoreCase = true)
            })
        } else null
        val demoOutcome = if ("open_demo" in enabledSourceIds) {
            val all = if (trimmed.isEmpty()) builtInShowcaseSongs() else builtInShowcaseSongs().filter { song ->
                song.title.contains(trimmed, ignoreCase = true) ||
                    song.artist.contains(trimmed, ignoreCase = true) ||
                    song.album.contains(trimmed, ignoreCase = true)
            }
            SourceOutcome(all)
        } else null

        val pending = LinkedHashMap<SourceCacheKey, SourceTask>()
        for ((key, task) in startedTasks) {
            if (task.done.isCompleted) known[key.sourceId] = task.done.await() else pending[key] = task
        }

        fun outcomesNow(): List<SourceOutcome> = buildList {
            remoteOrder.forEach { sourceId -> known[sourceId]?.let(::add) }
            demoOutcome?.let(::add)
            localOutcome?.let(::add)
        }
        val initial = combineOutcomes(trimmed, outcomesNow(), enableDedupe)

        if (pending.isNotEmpty() && onUpdate != null) {
            val remaining = AtomicInteger(pending.size)
            val emitLock = Any()
            for ((key, task) in pending) {
                maintenanceScope.launch {
                    val outcome = task.done.await()
                    var finalOutcome: Pair<List<Song>, String?>? = null
                    val snapshot = synchronized(emitLock) {
                        known[key.sourceId] = outcome
                        val merged = combineOutcomes(trimmed, outcomesNow(), enableDedupe)
                        val left = remaining.decrementAndGet()
                        if (left == 0) finalOutcome = merged
                        SearchSourceUpdate(revision.incrementAndGet(), merged.first, merged.second, left)
                    }
                    finalOutcome?.let { cacheSearchOutcome(aggregateKey, it) }
                    val merged = snapshot.results to snapshot.warning
                    schedulePrefetch(merged.first, preferredQuality)
                    Log.i(PERF_TAG, "search arrival source=${key.sourceId} rows=${outcome.songs.size} totalRows=${merged.first.size} pending=${snapshot.pendingSources}")
                    runCatching { onUpdate(snapshot) }
                }
            }
        }
        return SearchComputation(initial, pending.size)
    }

    private fun cacheSearchOutcome(key: SearchCacheKey, outcome: Pair<List<Song>, String?>) {
        if (outcome.first.isEmpty() && !outcome.second.isNullOrBlank()) return
        synchronized(cacheLock) {
            searchCache[key] = CachedSearch(outcome, System.currentTimeMillis())
            while (searchCache.size > SEARCH_CACHE_MAX) {
                val iterator = searchCache.entries.iterator()
                if (iterator.hasNext()) {
                    iterator.next()
                    iterator.remove()
                }
            }
        }
    }

    private fun sourceTask(key: SourceCacheKey, producer: () -> SourceOutcome): SourceTask {
        while (true) {
            sourceTasks[key]?.let { return it }
            val done = CompletableDeferred<SourceOutcome>()
            val task = SourceTask(done)
            if (sourceTasks.putIfAbsent(key, task) != null) continue
            maintenanceScope.launch {
                val started = System.nanoTime()
                val outcome = try {
                    producer()
                } catch (err: Throwable) {
                    SourceOutcome(emptyList(), "${key.sourceId}搜索失败：${err.message ?: err.javaClass.simpleName}")
                }
                Log.i(PERF_TAG, "source=${key.sourceId} elapsedMs=${(System.nanoTime() - started) / 1_000_000L} rows=${outcome.songs.size}")
                if (outcome.warning == null) {
                    synchronized(cacheLock) {
                        sourceCache[key] = CachedSource(outcome, System.currentTimeMillis())
                        while (sourceCache.size > SOURCE_CACHE_MAX) {
                            val iterator = sourceCache.entries.iterator()
                            if (iterator.hasNext()) {
                                iterator.next()
                                iterator.remove()
                            }
                        }
                    }
                }
                done.complete(outcome)
                sourceTasks.remove(key, task)
            }
            return task
        }
    }

    private fun combineOutcomes(
        trimmed: String,
        outcomes: List<SourceOutcome>,
        enableDedupe: Boolean,
    ): Pair<List<Song>, String?> {
        val results = ArrayList<Song>()
        val warnings = ArrayList<String>()
        outcomes.forEach { outcome ->
            results += outcome.songs
            outcome.warning?.let(warnings::add)
        }
        val scored = results.map { song ->
            val score = if (trimmed.isBlank()) 100 else MatchScoreEngine.score(trimmed, "", song)
            song.copy(matchScore = score)
        }.sortedByDescending { it.matchScore }
        val finalResults = if (enableDedupe) MatchScoreEngine.dedupe(scored) else scored
        return finalResults to warnings.takeIf { it.isNotEmpty() }?.joinToString("；")
    }

    /** Warms the expiring media URL cache for the most likely play taps without delaying search UI. */
    private fun schedulePrefetch(results: List<Song>, preferredQuality: AudioQuality) {
        val candidates = results.asSequence()
            .filter { it.pluginId.isNotBlank() && it.streamUrl.isBlank() }
            .take(PREFETCH_RESULT_LIMIT)
            .toList()
        for (song in candidates) {
            val quality = if (preferredQuality in song.availableQualities) preferredQuality else song.selectedQuality
            val key = resolveCacheKey(song, quality)
            val now = System.currentTimeMillis()
            if (resolveCache[key]?.takeIf { now - it.createdAtMs in 0 until RESOLVE_CACHE_TTL_MS } != null) continue
            if (!prefetchInFlight.add(key)) continue
            maintenanceScope.launch {
                try {
                    prefetchGate.withPermit {
                        val started = System.nanoTime()
                        val resolved = resolveStream(song, quality)
                        Log.i(PERF_TAG, "resolve prefetch ok=${resolved.isSuccess} elapsedMs=${(System.nanoTime() - started) / 1_000_000L}")
                    }
                } finally {
                    prefetchInFlight.remove(key)
                }
            }
        }
    }

    private fun trackToSong(loaded: LoadedSourcePlugin, track: SourceTrack): Song {
        val manifest = loaded.plugin.manifest()
        val qualities = track.availableQualities.mapNotNull { code ->
            AudioQuality.entries.firstOrNull { it.code.equals(code, ignoreCase = true) }
        }.distinct().sortedByDescending { it.rank }.ifEmpty { listOf(AudioQuality.MP3_320) }
        val selected = qualities.firstOrNull { it.code.equals(track.defaultQualityCode, ignoreCase = true) } ?: qualities.first()
        return Song(
            id = "plugin:${manifest.id}:${track.id}",
            title = track.title,
            artist = track.artist,
            artists = listOf(track.artist),
            album = track.album,
            platform = manifest.name,
            durationMs = track.durationMs,
            coverUrl = track.coverUrl,
            streamUrl = "",
            availableQualities = qualities,
            selectedQuality = selected,
            sampleRateLabel = qualityLabel(selected),
            pluginId = manifest.id,
            pluginTrackId = track.id
        )
    }

    private fun qualityLabel(q: AudioQuality): String = when (q) {
        AudioQuality.HIRES -> "Hi-Res 无损"
        AudioQuality.FLAC -> "FLAC 无损"
        AudioQuality.MP3_320 -> "320k 高品质"
        AudioQuality.MP3_128 -> "128k 标准"
    }

    /** Resolves a lazily-bound plugin track, or passes a built-in/local URL straight through. */
    suspend fun resolveStream(song: Song, requestedQuality: AudioQuality): Result<ResolvedStream> =
        withContext(Dispatchers.IO) {
            if (song.pluginId.isBlank()) {
                val url = song.localPath ?: song.streamUrl
                return@withContext if (url.isBlank()) {
                    Result.failure(IllegalStateException("该曲目没有可播放地址"))
                } else {
                    Result.success(ResolvedStream(url, song.streamHeaders, requestedQuality.code))
                }
            }
            val key = resolveCacheKey(song, requestedQuality)
            val cached = resolveCache[key]?.takeIf {
                System.currentTimeMillis() - it.createdAtMs in 0 until RESOLVE_CACHE_TTL_MS
            }
            if (cached != null) {
                Log.i(PERF_TAG, "resolve cache=HIT elapsedMs=0 quality=${requestedQuality.code}")
                return@withContext Result.success(cached.stream)
            }

            // A background prefetch and a user tap can ask for the same expiring URL at once.
            // Join the first request instead of paying for a duplicate multi-provider resolve.
            val pending = CompletableDeferred<Result<ResolvedStream>>()
            val existing = resolveInFlight.putIfAbsent(key, pending)
            if (existing != null) {
                Log.d(PERF_TAG, "resolve cache=JOIN quality=${requestedQuality.code}")
                return@withContext existing.await()
            }
            val startedNs = System.nanoTime()
            val result = runCatching {
                val info = _plugins.value.firstOrNull { it.id == song.pluginId }
                if (info?.enabled != true) error("音源插件已停用：${song.pluginId}")
                val loaded = pluginHost.find(song.pluginId) ?: error("音源插件未安装：${song.pluginId}")
                val trackId = song.pluginTrackId.ifBlank { song.id.substringAfterLast(':') }
                val resolved = loaded.plugin.resolve(trackId, requestedQuality.code)
                if (!resolved.url.startsWith("http://") && !resolved.url.startsWith("https://") && !resolved.url.startsWith("content://")) {
                    error("插件返回了不受支持的媒体地址")
                }
                resolveCache[key] = CachedStream(resolved, System.currentTimeMillis())
                resolved
            }
            pending.complete(result)
            resolveInFlight.remove(key, pending)
            Log.i(PERF_TAG, "resolve cache=MISS ok=${result.isSuccess} elapsedMs=${(System.nanoTime() - startedNs) / 1_000_000L}")
            result
        }

    private fun resolveCacheKey(song: Song, requestedQuality: AudioQuality): String {
        val trackId = song.pluginTrackId.ifBlank { song.id.substringAfterLast(':') }
        return "${song.pluginId}:${trackId}:${requestedQuality.code}"
    }

    /** Applies the resolved URL, request headers and actual fallback quality to a UI Song. */
    fun materialize(song: Song, stream: ResolvedStream, requested: AudioQuality): Song {
        val actual = AudioQuality.entries.firstOrNull { it.code.equals(stream.qualityCode, ignoreCase = true) } ?: requested
        return song.copy(
            streamUrl = stream.url,
            streamHeaders = stream.headers,
            selectedQuality = actual,
            sampleRateLabel = qualityLabel(actual)
        )
    }

    /**
     * Plugin lyrics first (future ABI capability), then LRCLIB fallback. LRCLIB is also used for
     * metadata-only providers such as Kuwo in this release.
     */
    suspend fun fetchLyrics(song: Song): LyricsPayload = withContext(Dispatchers.IO) {
        if (song.pluginId.isNotBlank()) {
            val loaded = pluginHost.find(song.pluginId)
            if (loaded != null) {
                val payload = runCatching {
                    loaded.plugin.lyrics(
                        SourceTrack(
                            id = song.pluginTrackId,
                            title = song.title,
                            artist = song.artist,
                            album = song.album,
                            durationMs = song.durationMs,
                            coverUrl = song.coverUrl,
                            availableQualities = song.availableQualities.map { it.code },
                            defaultQualityCode = song.selectedQuality.code
                        )
                    )
                }.getOrNull()
                if (payload != null && (payload.lrc.isNotBlank() || payload.lrcx.isNotBlank())) return@withContext payload
            }
        }
        LyricsPayload(lrc = fetchSyncedLyrics(song.title, song.artist))
    }

    private fun searchItunes(query: String): Result<List<Song>> = runCatching {
        val encoded = URLEncoder.encode(query, "UTF-8")
        val url = "https://itunes.apple.com/search?term=$encoded&media=music&entity=song&limit=25&country=cn&lang=zh_cn"
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", "LenoMusic-Android/1.0")
            .build()

        httpClient.newCall(request).execute().use { resp ->
            if (!resp.isSuccessful) error("HTTP ${resp.code}")
            val body = resp.body?.string().orEmpty()
            val parsed = json.decodeFromString<ItunesSearchResponseDto>(body)
            parsed.results
                .filter { it.trackName.isNotBlank() && it.previewUrl.isNotBlank() }
                .map { dto ->
                    val highResCover = dto.artworkUrl100.replace("100x100bb", "600x600bb")
                    Song(
                        id = "itunes_${dto.trackId}",
                        title = dto.trackName,
                        artist = dto.artistName.ifBlank { "未知歌手" },
                        artists = listOf(dto.artistName.ifBlank { "未知歌手" }),
                        album = dto.collectionName,
                        year = dto.releaseDate.take(4),
                        platform = "iTunes 试听",
                        durationMs = dto.trackTimeMillis.coerceAtLeast(30_000L),
                        coverUrl = highResCover,
                        streamUrl = dto.previewUrl,
                        availableQualities = listOf(AudioQuality.MP3_320, AudioQuality.MP3_128),
                        selectedQuality = AudioQuality.MP3_320,
                        sampleRateLabel = "AAC 256k · 官方试听"
                    )
                }
        }
    }

    suspend fun fetchSyncedLyrics(title: String, artist: String): String = withContext(Dispatchers.IO) {
        runCatching {
            val encTitle = URLEncoder.encode(title, "UTF-8")
            val encArtist = URLEncoder.encode(artist, "UTF-8")
            val url = "https://lrclib.net/api/search?track_name=$encTitle&artist_name=$encArtist"
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "LenoMusic-Android/1.0")
                .build()
            httpClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use ""
                val body = resp.body?.string().orEmpty()
                val items = json.decodeFromString<List<LrcLibItemDto>>(body)
                items.firstOrNull { !it.syncedLyrics.isNullOrBlank() }?.syncedLyrics
                    ?: items.firstOrNull { !it.plainLyrics.isNullOrBlank() }?.plainLyrics
                    ?: ""
            }
        }.getOrDefault("")
    }

    suspend fun scanLocalAudio(forceRefresh: Boolean = false): List<Song> = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        if (!forceRefresh) {
            localLibraryCache?.takeIf { now - it.first in 0 until LOCAL_LIBRARY_TTL_MS }?.let { return@withContext it.second }
        }
        val list = mutableListOf<Song>()
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.DATA
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        runCatching {
            context.contentResolver.query(
                collection,
                projection,
                selection,
                null,
                "${MediaStore.Audio.Media.DATE_ADDED} DESC"
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                val displayNameCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                val durationCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                val mimeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
                val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)

                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idCol)
                    val uri = ContentUris.withAppendedId(collection, id).toString()
                    val mime = cursor.getString(mimeCol).orEmpty()
                    val quality = if (mime.contains("flac", true) || mime.contains("wav", true)) {
                        AudioQuality.FLAC
                    } else {
                        AudioQuality.MP3_320
                    }
                    val rawTitle = cursor.getString(titleCol).orEmpty().trim()
                    val rawArtist = cursor.getString(artistCol).orEmpty().trim()
                    val fileName = cursor.getString(displayNameCol).orEmpty().trim().substringBeforeLast('.')
                    val title = rawTitle.takeUnless { it.isBlank() || it.equals("<unknown>", true) }
                        ?: fileName.ifBlank { "未知曲目" }
                    val artist = rawArtist.takeUnless { it.isBlank() || it.equals("<unknown>", true) }
                        ?: "未知歌手"
                    list += Song(
                        id = "local_$id",
                        title = title,
                        artist = artist,
                        artists = listOf(artist),
                        album = cursor.getString(albumCol).orEmpty().takeUnless { it.equals("<unknown>", true) }.orEmpty(),
                        platform = "本机存储",
                        durationMs = cursor.getLong(durationCol),
                        streamUrl = uri,
                        localPath = cursor.getString(dataCol),
                        availableQualities = listOf(quality),
                        selectedQuality = quality,
                        sampleRateLabel = if (quality == AudioQuality.FLAC) "FLAC 无损" else "本机音频"
                    )
                }
            }
        }
        localLibraryCache = System.currentTimeMillis() to list
        list
    }

    fun builtInShowcaseSongs(): List<Song> = listOf(
        Song(
            id = "demo_1",
            title = "Neon Horizon",
            artist = "SoundHelix Studio",
            artists = listOf("SoundHelix Studio"),
            album = "Afterglow",
            year = "2026",
            platform = "精选试听",
            durationMs = 372_000L,
            coverUrl = "https://images.unsplash.com/photo-1614149162883-504ce4d13909?w=600",
            streamUrl = "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
            availableQualities = listOf(AudioQuality.MP3_320, AudioQuality.MP3_128),
            selectedQuality = AudioQuality.MP3_320,
            sampleRateLabel = "高品质试听",
            lrcContent = """
                [00:00.00]夜色温柔 城市亮起微光
                [00:00.00]City lights are waking under a quiet sky
                [00:06.00]晚风穿过街角 把心事轻轻安放
                [00:06.00]Evening breeze carries every care away
                [00:13.00]沿着霓虹的地平线 我们向前走
                [00:13.00]We keep walking where the neon meets the dawn
                [00:20.00]这一刻的旋律 只为此刻停留
                [00:20.00]Let this melody stay a little while
            """.trimIndent(),
            lrcxContent = """
                [00:00.00]<00:00.00>夜<00:00.40>色<00:00.80>温<00:01.20>柔 <00:01.80>城<00:02.20>市<00:02.60>亮<00:03.00>起<00:03.40>微<00:03.80>光
                [00:06.00]<00:06.00>晚<00:06.40>风<00:06.80>穿<00:07.20>过<00:07.60>街<00:08.00>角 <00:08.80>把<00:09.20>心<00:09.60>事<00:10.00>安<00:10.40>放
                [00:13.00]<00:13.00>沿<00:13.40>着<00:13.80>霓<00:14.20>虹<00:14.60>的<00:15.00>地<00:15.40>平<00:15.80>线 <00:16.80>我<00:17.20>们<00:17.60>向<00:18.00>前<00:18.40>走
                [00:20.00]<00:20.00>这<00:20.40>一<00:20.80>刻<00:21.20>的<00:21.60>旋<00:22.00>律 <00:22.80>为<00:23.20>此<00:23.60>刻<00:24.00>停<00:24.40>留
            """.trimIndent()
        ),
        Song(
            id = "demo_2",
            title = "Midnight Rain in Kyoto",
            artist = "SoundHelix Ensemble",
            artists = listOf("SoundHelix Ensemble"),
            album = "Nocturne in Blue",
            year = "2026",
            platform = "精选试听",
            durationMs = 425_000L,
            coverUrl = "https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=600",
            streamUrl = "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3",
            availableQualities = listOf(AudioQuality.MP3_320, AudioQuality.MP3_128),
            selectedQuality = AudioQuality.MP3_320,
            sampleRateLabel = "高品质试听",
            lrcContent = """
                [00:00.00]京都的雨 落在安静的屋檐
                [00:00.00]Midnight rain is falling on the quiet roofs of Kyoto
                [00:08.00]一盏灯 一杯茶 一段想你的时间
                [00:08.00]One light, one cup of tea, and time to think of you
            """.trimIndent()
        ),
        Song(
            id = "demo_3",
            title = "Electric Drive Symphony",
            artist = "Pulse Lab",
            artists = listOf("Pulse Lab"),
            album = "Harmonic Vector",
            year = "2025",
            platform = "精选试听",
            durationMs = 344_000L,
            coverUrl = "https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=600",
            streamUrl = "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3",
            availableQualities = listOf(AudioQuality.MP3_320, AudioQuality.MP3_128),
            selectedQuality = AudioQuality.MP3_320,
            sampleRateLabel = "高品质试听",
            lrcContent = """
                [00:00.00]电流般的节拍 唤醒沉睡的街道
                [00:00.00]Electric rhythms wake the sleeping streets
                [00:07.00]把今天所有的疲惫 交给音乐收藏
                [00:07.00]Let the music gather all the weight of today
            """.trimIndent()
        )
    )

    companion object {
        private const val PERF_TAG = "LenoPerf"
        private const val MAX_PLUGIN_BYTES = 8 * 1024 * 1024
        private const val SEARCH_CACHE_TTL_MS = 3 * 60 * 1000L
        private const val SEARCH_CACHE_MAX = 32
        private const val SOURCE_CACHE_MAX = 128
        private const val PLUGIN_SEARCH_LIMIT = 20
        private const val PREFETCH_RESULT_LIMIT = 3
        private const val RESOLVE_CACHE_TTL_MS = 10 * 60 * 1000L
        private const val LOCAL_LIBRARY_TTL_MS = 30 * 1000L
    }
}
