package com.lenomusic.android.domain

import com.lenomusic.android.model.LyricLine
import com.lenomusic.android.model.LyricWord

/**
 * Parses standard .lrc (including bilingual dual-timestamp lines) and LenoMusic .lrcx
 * word-by-word karaoke lyrics (<mm:ss.xx>word).
 */
object LrcParser {

    private val LINE_TAG_REGEX = Regex("""\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?]""")
    private val WORD_TAG_REGEX = Regex("""<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>([^<]*)""")

    fun parse(lrcContent: String, lrcxContent: String = ""): List<LyricLine> {
        val primary = if (lrcxContent.isNotBlank()) lrcxContent else lrcContent
        if (primary.isBlank()) return emptyList()

        val grouped = linkedMapOf<Long, MutableList<Pair<String, List<LyricWord>>>>()

        primary.lineSequence().forEach { rawLine ->
            val trimmed = rawLine.trim()
            if (trimmed.isEmpty()) return@forEach

            val matches = LINE_TAG_REGEX.findAll(trimmed).toList()
            if (matches.isEmpty()) return@forEach

            val contentStart = matches.last().range.last + 1
            val body = trimmed.substring(contentStart).trim()
            if (body.isEmpty()) return@forEach

            val words = parseWords(body)
            val plainText = if (words.isNotEmpty()) {
                words.joinToString(separator = "") { it.text }
            } else {
                body
            }

            matches.forEach { m ->
                val timeMs = toMillis(
                    min = m.groupValues[1].toLongOrNull() ?: 0L,
                    sec = m.groupValues[2].toLongOrNull() ?: 0L,
                    frac = m.groupValues[3]
                )
                grouped.getOrPut(timeMs) { mutableListOf() }.add(plainText to words)
            }
        }

        return grouped.entries
            .sortedBy { it.key }
            .map { (timeMs, entries) ->
                val first = entries.first()
                val second = entries.getOrNull(1)
                LyricLine(
                    timeMs = timeMs,
                    original = first.first,
                    translation = second?.first,
                    words = first.second
                )
            }
    }

    private fun parseWords(body: String): List<LyricWord> {
        val matches = WORD_TAG_REGEX.findAll(body).toList()
        if (matches.isEmpty()) return emptyList()
        return matches.map { m ->
            val ms = toMillis(
                min = m.groupValues[1].toLongOrNull() ?: 0L,
                sec = m.groupValues[2].toLongOrNull() ?: 0L,
                frac = m.groupValues[3]
            )
            LyricWord(startMs = ms, text = m.groupValues[4])
        }
    }

    private fun toMillis(min: Long, sec: Long, frac: String): Long {
        val millis = when (frac.length) {
            0 -> 0L
            1 -> (frac.toLongOrNull() ?: 0L) * 100L
            2 -> (frac.toLongOrNull() ?: 0L) * 10L
            else -> frac.take(3).toLongOrNull() ?: 0L
        }
        return min * 60_000L + sec * 1_000L + millis
    }

    fun findActiveLineIndex(lines: List<LyricLine>, positionMs: Long): Int {
        if (lines.isEmpty()) return -1
        var active = -1
        for (i in lines.indices) {
            if (lines[i].timeMs <= positionMs) {
                active = i
            } else {
                break
            }
        }
        return active
    }
}
