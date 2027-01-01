package com.lenomusic.android.ui

import com.lenomusic.android.model.MusicSourcePlugin
import com.lenomusic.android.model.Song

/**
 * Presentation-only vocabulary for music sources.
 *
 * The host keeps stable plugin ids and provider metadata; the UI translates them into
 * names a listener can recognise. Nothing here changes how a source is queried or stored.
 */
internal object SourceCatalog {

    data class PluginCopy(
        val name: String,
        val description: String,
        val meta: String = ""
    )

    fun copyFor(plugin: MusicSourcePlugin): PluginCopy {
        val mapped = when (plugin.id) {
            "itunes_official" -> PluginCopy(
                name = "全球曲库",
                description = "热门歌曲与专辑，支持在线试听。"
            )
            "open_demo" -> PluginCopy(
                name = "精选试听",
                description = "免版税轻音乐与精选曲目，随时随地轻松试听。"
            )
            "local_device" -> PluginCopy(
                name = "本机音乐",
                description = "播放手机里保存的本地音频。"
            )
            else -> null
        }
        if (mapped != null) return mapped

        val name = plugin.name.trim().ifBlank { "未命名音源" }
        val description = plugin.description.trim().ifBlank { "由你添加的音乐源" }
        val metaParts = buildList {
            val version = plugin.version.trim()
            if (version.isNotEmpty()) {
                add(if (version.startsWith("v", ignoreCase = true)) version else "v" + version)
            }
            when {
                plugin.origin.equals("user", ignoreCase = true) -> add("用户安装")
                plugin.origin.equals("bundled", ignoreCase = true) || plugin.isBuiltIn -> add("内置")
            }
            if (plugin.capabilities.any { it.equals("lyrics", ignoreCase = true) }) {
                add("支持歌词")
            }
        }
        return PluginCopy(name = name, description = description, meta = metaParts.joinToString(" · "))
    }

    fun displayNameForPlatform(platform: String): String {
        val value = platform.trim()
        return when {
            value.contains("iTunes", ignoreCase = true) -> "全球曲库"
            value.contains("演示") || value.contains("精选试听") || value.contains("OpenDemo", ignoreCase = true) -> "精选试听"
            value.contains("本机") || value.contains("local", ignoreCase = true) -> "本机音乐"
            value.isEmpty() -> "未知来源"
            else -> value
        }
    }

    // Demo/showcase tracks carry a stage-direction suffix in their data title.
    // Keep the catalogue intact and only tidy the visible title.
    private val showcaseSuffix = Regex("""\s*[（(][^（）()]*(演示|Demo|Showcase)[^（）()]*[）)]\s*$""", RegexOption.IGNORE_CASE)

    fun displayTitle(song: Song): String {
        val isShowcase = song.id.startsWith("demo_") ||
            song.platform.contains("演示") ||
            song.platform.contains("OpenDemo", ignoreCase = true)
        if (!isShowcase) return song.title
        val cleaned = showcaseSuffix.replace(song.title, "").trim()
        return cleaned.ifBlank { song.title }
    }

    fun qualityDetail(sampleRateLabel: String): String =
        sampleRateLabel.split("·").firstOrNull()?.trim().orEmpty()
}
