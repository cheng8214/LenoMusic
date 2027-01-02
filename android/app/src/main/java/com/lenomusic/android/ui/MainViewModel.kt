package com.lenomusic.android.ui

import android.app.Activity
import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.lenomusic.android.LenoMusicApplication
import com.lenomusic.android.data.DownloadManager
import com.lenomusic.android.data.PluginSourceRepository
import com.lenomusic.android.data.SearchSourceUpdate
import com.lenomusic.android.data.SettingsRepository
import com.lenomusic.android.domain.MatchScoreEngine
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.ImportTrackItem
import com.lenomusic.android.model.Song
import com.lenomusic.android.player.PlayerController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.UUID

class MainViewModel(
    private val settingsRepository: SettingsRepository,
    private val pluginRepository: PluginSourceRepository,
    private val downloadManager: DownloadManager,
    val playerController: PlayerController
) : ViewModel() {

    val settings: StateFlow<AppSettings> = settingsRepository.settingsFlow.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5_000),
        initialValue = AppSettings()
    )

    val plugins = pluginRepository.plugins
    val downloadTasks = downloadManager.tasks
    val playerState = playerController.state

    private val _searchQuery = MutableStateFlow("")
    val searchQuery: StateFlow<String> = _searchQuery.asStateFlow()

    private val _searchResults = MutableStateFlow<List<Song>>(emptyList())
    val searchResults: StateFlow<List<Song>> = _searchResults.asStateFlow()

    private val _isSearching = MutableStateFlow(false)
    val isSearching: StateFlow<Boolean> = _isSearching.asStateFlow()

    private val _localSongs = MutableStateFlow<List<Song>>(emptyList())
    val localSongs: StateFlow<List<Song>> = _localSongs.asStateFlow()

    private val _importRawText = MutableStateFlow("")
    val importRawText: StateFlow<String> = _importRawText.asStateFlow()

    private val _importItems = MutableStateFlow<List<ImportTrackItem>>(emptyList())
    val importItems: StateFlow<List<ImportTrackItem>> = _importItems.asStateFlow()

    private val _showNowPlaying = MutableStateFlow(false)
    val showNowPlaying: StateFlow<Boolean> = _showNowPlaying.asStateFlow()

    /** Inline, dismissible error text rendered inside the page; never a toast or overlay. */
    private val _noticeMessage = MutableStateFlow<String?>(null)
    val noticeMessage: StateFlow<String?> = _noticeMessage.asStateFlow()

    private var searchJob: Job? = null
    private var searchGeneration = 0L

    init {
        performSearch("")
        refreshLocalLibrary()
    }

    fun onSearchQueryChange(newQuery: String) {
        _searchQuery.value = newQuery
    }

    fun performSearch(query: String = _searchQuery.value) {
        _searchQuery.value = query
        searchJob?.cancel()
        val generation = ++searchGeneration
        var latestRevision = -1L
        fun applyUpdate(update: SearchSourceUpdate) {
            if (generation != searchGeneration || update.revision <= latestRevision) return
            latestRevision = update.revision
            _searchResults.value = update.results
            _isSearching.value = update.pendingSources > 0
        }
        searchJob = viewModelScope.launch {
            _isSearching.value = true
            try {
                val enabledIds = plugins.value.filter { it.enabled }.map { it.id }.toSet()
                val initial = pluginRepository.search(
                    query = query,
                    enabledSourceIds = enabledIds,
                    enableDedupe = settings.value.enableDedupe,
                    preferredQuality = settings.value.preferredQuality,
                    onUpdate = { update ->
                        // Each source publishes independently; dispatch ordered UI snapshots on Main.
                        viewModelScope.launch { applyUpdate(update) }
                    },
                )
                applyUpdate(initial)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                if (generation == searchGeneration) {
                    _isSearching.value = false
                    showNotice("搜索遇到问题：${e.message ?: "请稍后重试"}")
                }
            }
        }
    }

    fun togglePlugin(pluginId: String) {
        pluginRepository.togglePlugin(pluginId)
        performSearch(_searchQuery.value)
    }

    fun importPluginManifest(url: String) {
        val trimmed = url.trim()
        if (trimmed.isBlank()) {
            showNotice("请输入有效的 .lmp 音源插件地址")
            return
        }
        viewModelScope.launch {
            pluginRepository.installPluginFromUrl(trimmed)
                .onSuccess {
                    settingsRepository.update { it.copy(customPluginManifestUrl = trimmed) }
                    clearNotice()
                    performSearch(_searchQuery.value)
                }
                .onFailure { err ->
                    showNotice("插件安装失败：${err.message ?: "请检查网络或插件包格式"}")
                }
        }
    }

    fun installPluginFromUri(uri: Uri) {
        viewModelScope.launch {
            pluginRepository.installPluginFromUri(uri)
                .onSuccess {
                    clearNotice()
                    performSearch(_searchQuery.value)
                }
                .onFailure { err ->
                    showNotice("插件安装失败：${err.message ?: "文件不是有效的 .lmp 插件包"}")
                }
        }
    }

    private fun preferredFor(song: Song, requested: AudioQuality): AudioQuality {
        return if (requested in song.availableQualities) requested else song.selectedQuality
    }

    private suspend fun prepareSong(song: Song, requested: AudioQuality): Song? {
        val wanted = preferredFor(song, requested)
        return pluginRepository.resolveStream(song, wanted).fold(
            onSuccess = { stream -> pluginRepository.materialize(song, stream, wanted) },
            onFailure = { err ->
                showNotice("「${song.title}」暂时无法播放：${err.message ?: "音源未返回可用地址"}")
                null
            }
        )
    }

    fun playSong(song: Song, queue: List<Song> = _searchResults.value) {
        viewModelScope.launch {
            val resolved = prepareSong(song, settings.value.preferredQuality) ?: return@launch
            val playableQueue = if (song.pluginId.isNotBlank()) {
                // Plugin links expire and are resolved on demand; only already-ready items join the
                // auto-advance queue. The selected track is guaranteed to be present.
                val ready = queue.map { if (it.id == song.id) resolved else it }
                    .filter { it.id == song.id || it.localPath != null || it.streamUrl.isNotBlank() }
                if (ready.any { it.id == song.id }) ready else listOf(resolved)
            } else {
                val ready = queue.map { if (it.id == song.id) resolved else it }
                if (ready.isEmpty()) listOf(resolved) else ready
            }
            playerController.playSong(resolved, playableQueue)
            if (resolved.lrcContent.isBlank() || resolved.lrcxContent.isBlank()) {
                val lyrics = pluginRepository.fetchLyrics(resolved)
                playerController.updateCurrentSongLyrics(resolved.id, lyrics.lrc, lyrics.lrcx)
            }
        }
    }

    fun downloadSong(song: Song, quality: AudioQuality = settings.value.preferredQuality) {
        viewModelScope.launch {
            var ready = prepareSong(song, quality) ?: return@launch
            if (ready.lrcContent.isBlank() || ready.lrcxContent.isBlank()) {
                val lyrics = pluginRepository.fetchLyrics(ready)
                ready = ready.copy(
                    lrcContent = ready.lrcContent.ifBlank { lyrics.lrc },
                    lrcxContent = ready.lrcxContent.ifBlank { lyrics.lrcx }
                )
            }
            downloadManager.enqueue(ready, ready.selectedQuality, settings.value)
        }
    }

    fun refreshLocalLibrary() {
        viewModelScope.launch {
            _localSongs.value = pluginRepository.scanLocalAudio(forceRefresh = true)
        }
    }

    fun onImportTextChange(text: String) {
        _importRawText.value = text
    }

    fun fillSamplePlaylist() {
        _importRawText.value = """
            晴天 - 周杰伦
            七里香 - 周杰伦
            富士山下 - 陈奕迅
        """.trimIndent()
    }

    fun parseAndMatchImports() {
        val lines = _importRawText.value
            .lineSequence()
            .map { it.trim() }
            .filter { it.isNotBlank() && !it.startsWith("#") }
            .toList()

        if (lines.isEmpty()) {
            showNotice("请先粘贴歌单链接或「歌名 - 歌手」文本列表")
            return
        }

        val initial = lines.map { line ->
            val parts = line.split(" - ", "—", "–", limit = 2)
            ImportTrackItem(
                id = UUID.randomUUID().toString(),
                rawLine = line,
                parsedTitle = parts.firstOrNull()?.trim().orEmpty(),
                parsedArtist = parts.getOrNull(1)?.trim().orEmpty(),
                isMatching = true
            )
        }
        _importItems.value = initial

        viewModelScope.launch {
            val enabledIds = plugins.value.filter { it.enabled }.map { it.id }.toSet()
            val updated = initial.map { item ->
                val candidates = pluginRepository.search(
                    query = "${item.parsedTitle} ${item.parsedArtist}".trim(),
                    enabledSourceIds = enabledIds,
                    enableDedupe = true,
                    preferredQuality = settings.value.preferredQuality,
                ).results
                val best = candidates.maxByOrNull {
                    MatchScoreEngine.score(item.parsedTitle, item.parsedArtist, it)
                }
                val score = if (best != null) {
                    MatchScoreEngine.score(item.parsedTitle, item.parsedArtist, best)
                } else {
                    0
                }
                item.copy(
                    matchedSong = best,
                    confidence = score,
                    isMatching = false
                )
            }
            _importItems.value = updated
        }
    }

    fun batchDownloadMatchedImports() {
        val matched = _importItems.value.mapNotNull { it.matchedSong }
        if (matched.isEmpty()) {
            showNotice("没有可下载的已匹配曲目")
            return
        }
        viewModelScope.launch {
            for (song in matched) {
                var ready = prepareSong(song, settings.value.preferredQuality) ?: continue
                if (ready.pluginId.isNotBlank() && (ready.lrcContent.isBlank() || ready.lrcxContent.isBlank())) {
                    val lyrics = pluginRepository.fetchLyrics(ready)
                    ready = ready.copy(
                        lrcContent = ready.lrcContent.ifBlank { lyrics.lrc },
                        lrcxContent = ready.lrcxContent.ifBlank { lyrics.lrcx }
                    )
                }
                downloadManager.enqueue(ready, ready.selectedQuality, settings.value)
            }
        }
    }

    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        viewModelScope.launch {
            settingsRepository.update(transform)
        }
    }

    fun openNowPlaying(show: Boolean) {
        _showNowPlaying.value = show
    }

    fun openEqualizer(activity: Activity?) {
        val opened = playerController.openSystemEqualizer(activity)
        if (!opened) {
            showNotice("当前设备没有独立音效面板，可在系统设置的「声音与触感」中调整音效")
        }
    }

    fun showNotice(msg: String) {
        _noticeMessage.value = msg
    }

    fun clearNotice() {
        _noticeMessage.value = null
    }

    class Factory(private val app: LenoMusicApplication) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T {
            return MainViewModel(
                settingsRepository = app.settingsRepository,
                pluginRepository = app.pluginRepository,
                downloadManager = app.downloadManager,
                playerController = app.playerController
            ) as T
        }
    }
}
