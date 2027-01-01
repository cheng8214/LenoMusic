package com.lenomusic.android.model

import kotlinx.serialization.Serializable

@Serializable
enum class AudioQuality(
    val code: String,
    val label: String,
    val badge: String,
    val extension: String,
    val rank: Int
) {
    HIRES("hires", "Hi-Res 母带", "Hi-Res", "flac", 4),
    FLAC("flac", "无损 FLAC", "SQ", "flac", 3),
    MP3_320("320k", "极高 320k", "HQ", "mp3", 2),
    MP3_128("128k", "标准 128k", "128k", "mp3", 1);

    companion object {
        fun fromCode(code: String): AudioQuality =
            entries.firstOrNull { it.code.equals(code, ignoreCase = true) } ?: FLAC
    }
}

enum class LyricsDisplayMode(val label: String) {
    BILINGUAL("双语显示"),
    ORIGINAL_ONLY("仅显示原文"),
    TRANSLATION_ONLY("仅显示译文")
}

enum class FontScaleTier(val label: String, val scale: Float) {
    SMALL("小", 0.90f),
    STANDARD("标准", 1.00f),
    LARGE("大", 1.12f)
}

enum class ThemeMode(val label: String) {
    SYSTEM("跟随系统"),
    DARK("深色模式"),
    LIGHT("浅色模式")
}

@Serializable
data class Song(
    val id: String,
    val title: String,
    val artist: String,
    val artists: List<String> = listOf(artist),
    val album: String = "",
    val year: String = "",
    val platform: String = "OpenDemo",
    val durationMs: Long = 0L,
    val coverUrl: String = "",
    val streamUrl: String = "",
    val availableQualities: List<AudioQuality> = listOf(AudioQuality.FLAC, AudioQuality.MP3_320),
    val selectedQuality: AudioQuality = AudioQuality.FLAC,
    val lrcContent: String = "",
    val lrcxContent: String = "",
    val localPath: String? = null,
    val matchScore: Int = 100,
    val playlistName: String = "",
    val trackNumber: Int = 1,
    val sampleRateLabel: String = "24bit / 96kHz",
    /** Empty for built-in/local songs; plugin id for lazily resolved source-plugin tracks. */
    val pluginId: String = "",
    /** Provider-native track id, never shown in UI. */
    val pluginTrackId: String = "",
    /** Signed playback/download headers returned with the resolved URL. */
    val streamHeaders: Map<String, String> = emptyMap()
)

@Serializable
data class MusicSourcePlugin(
    val id: String,
    val name: String,
    val description: String = "",
    val baseUrl: String = "",
    val searchEndpoint: String = "",
    val enabled: Boolean = true,
    val isBuiltIn: Boolean = false,
    val version: String = "",
    val apiVersion: Int = 0,
    val origin: String = "builtin",
    val isDynamic: Boolean = false,
    val capabilities: List<String> = emptyList(),
    val integrity: String = ""
)

data class LyricWord(
    val startMs: Long,
    val text: String
)

data class LyricLine(
    val timeMs: Long,
    val original: String,
    val translation: String? = null,
    val words: List<LyricWord> = emptyList()
)

enum class DownloadStatus {
    QUEUED,
    DOWNLOADING,
    COMPLETED,
    FAILED
}

data class DownloadTask(
    val id: String,
    val song: Song,
    val quality: AudioQuality,
    val progress: Float = 0f,
    val status: DownloadStatus = DownloadStatus.QUEUED,
    val savedPath: String? = null,
    val errorMessage: String? = null
)

data class ImportTrackItem(
    val id: String,
    val rawLine: String,
    val parsedTitle: String,
    val parsedArtist: String,
    val matchedSong: Song? = null,
    val confidence: Int = 0,
    val isMatching: Boolean = false
)

data class AppSettings(
    val themeMode: ThemeMode = ThemeMode.DARK,
    val dynamicColor: Boolean = true,
    val oledPureBlack: Boolean = true,
    val fontScaleTier: FontScaleTier = FontScaleTier.STANDARD,
    val preferredQuality: AudioQuality = AudioQuality.FLAC,
    val lyricsDisplayMode: LyricsDisplayMode = LyricsDisplayMode.BILINGUAL,
    val enableLrcxKaraoke: Boolean = true,
    val enableDedupe: Boolean = true,
    val pathTemplate: String = "{artist}/{album}",
    val nameTemplate: String = "{title} - {artist}",
    val customPluginManifestUrl: String = ""
)
