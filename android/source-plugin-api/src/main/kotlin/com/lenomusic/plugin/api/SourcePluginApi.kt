package com.lenomusic.plugin.api

/**
 * Stable, Android-free contract between the LenoMusic Android host and DEX source plugins.
 *
 * Keep this ABI small. Bump [SOURCE_PLUGIN_API_VERSION] only for binary-incompatible changes;
 * plugins are compiled against this module and loaded parent-first so interface identity is shared.
 */
const val SOURCE_PLUGIN_API_VERSION: Int = 1

data class SourcePluginManifest(
    val id: String,
    val name: String,
    val version: String,
    val description: String = "",
    val apiVersion: Int = SOURCE_PLUGIN_API_VERSION,
    val capabilities: List<String> = listOf(CAPABILITY_SEARCH, CAPABILITY_RESOLVE),
) {
    companion object {
        const val CAPABILITY_SEARCH = "search"
        const val CAPABILITY_RESOLVE = "resolve"
        const val CAPABILITY_LYRICS = "lyrics"
    }
}

/** A search hit. It deliberately contains no final media URL: resolving is lazy and may expire. */
data class SourceTrack(
    val id: String,
    val title: String,
    val artist: String,
    val album: String = "",
    val durationMs: Long = 0L,
    val coverUrl: String = "",
    /** Host quality codes in descending order, e.g. flac, 320k, 128k. */
    val availableQualities: List<String> = listOf("320k"),
    val defaultQualityCode: String = availableQualities.firstOrNull().orEmpty(),
)

/** A short-lived, playable resource returned by a plugin for one concrete track and quality. */
data class ResolvedStream(
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    /** Actual quality obtained; may be lower than requested when the provider falls back. */
    val qualityCode: String = "",
    val format: String = "",
)

data class LyricsPayload(
    val lrc: String = "",
    val lrcx: String = "",
)

open class SourcePluginException(message: String, cause: Throwable? = null) : RuntimeException(message, cause)

/**
 * Host calls may block on network I/O and are always dispatched on Dispatchers.IO.
 * Implementations must be stateless across calls or synchronize their own mutable state.
 */
interface MusicSourcePlugin : AutoCloseable {
    fun manifest(): SourcePluginManifest

    @Throws(SourcePluginException::class)
    fun search(query: String, limit: Int): List<SourceTrack>

    @Throws(SourcePluginException::class)
    fun resolve(trackId: String, qualityCode: String): ResolvedStream

    /** Optional capability; default means no plugin-side lyrics. */
    @Throws(SourcePluginException::class)
    fun lyrics(track: SourceTrack): LyricsPayload = LyricsPayload()

    override fun close() = Unit
}
