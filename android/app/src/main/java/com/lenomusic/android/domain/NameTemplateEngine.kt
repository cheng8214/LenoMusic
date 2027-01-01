package com.lenomusic.android.domain

import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.Song

/**
 * Mirrors LenoMusic's lib/core/name_template.leno:
 * Supported path variables: {artist} {album} {platform} {playlist} {quality} (max 6 levels)
 * Supported filename variables: {title} {artist} {artists} {album} {year} {platform} {quality} {playlist} {track:02}
 */
object NameTemplateEngine {

    private val ILLEGAL_CHARS = Regex("""[\\/:*?"<>|\r\n]+""")

    fun renderRelativePath(
        song: Song,
        quality: AudioQuality,
        pathTemplate: String,
        nameTemplate: String
    ): Pair<String, String> {
        val folder = if (pathTemplate.isBlank()) {
            ""
        } else {
            pathTemplate
                .split("/")
                .filter { it.isNotBlank() }
                .take(6)
                .joinToString("/") { segment ->
                    sanitize(applyVariables(segment, song, quality))
                        .ifBlank { "Unknown" }
                }
        }

        val rawName = applyVariables(
            template = nameTemplate.ifBlank { "{title} - {artist}" },
            song = song,
            quality = quality
        )
        val safeName = sanitize(rawName).ifBlank { sanitize(song.title).ifBlank { song.id } }
        val fileName = "$safeName.${quality.extension}"
        return folder to fileName
    }

    fun preview(song: Song, quality: AudioQuality, pathTemplate: String, nameTemplate: String): String {
        val (folder, file) = renderRelativePath(song, quality, pathTemplate, nameTemplate)
        return if (folder.isBlank()) file else "$folder/$file"
    }

    private fun applyVariables(template: String, song: Song, quality: AudioQuality): String {
        val trackPadded = song.trackNumber.coerceAtLeast(1).toString().padStart(2, '0')
        return template
            .replace("{title}", song.title)
            .replace("{artist}", song.artist)
            .replace("{artists}", song.artists.joinToString(", "))
            .replace("{album}", song.album.ifBlank { "Single" })
            .replace("{year}", song.year.ifBlank { "0000" })
            .replace("{platform}", song.platform)
            .replace("{quality}", quality.label)
            .replace("{playlist}", song.playlistName.ifBlank { "Default" })
            .replace("{track:02}", trackPadded)
    }

    private fun sanitize(input: String): String =
        ILLEGAL_CHARS.replace(input, "_").trim().trimEnd('.')
}
