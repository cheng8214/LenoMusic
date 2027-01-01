package com.lenomusic.android.domain

import com.lenomusic.android.model.Song

/**
 * Mirrors LenoMusic's lib/core/match_score.leno and lib/core/dedupe.leno.
 * Computes normalized match scores and deduplicates multi-source search results by keeping
 * the highest quality & match score candidate.
 */
object MatchScoreEngine {

    private val NOISE_REGEX = Regex("""[\s\-_()（）\[\]【】·.,，。!！?？'"]+""")

    fun normalize(text: String): String =
        NOISE_REGEX.replace(text.lowercase(), "")

    fun score(queryTitle: String, queryArtist: String, candidate: Song): Int {
        val qt = normalize(queryTitle)
        val qa = normalize(queryArtist)
        val ct = normalize(candidate.title)
        val ca = normalize(candidate.artist)

        val titleScore = when {
            qt.isEmpty() -> 70
            ct == qt -> 70
            ct.contains(qt) || qt.contains(ct) -> 56
            else -> (tokenOverlap(queryTitle, candidate.title) * 50).toInt()
        }

        val artistScore = when {
            qa.isEmpty() -> 30
            ca == qa -> 30
            ca.contains(qa) || qa.contains(ca) -> 24
            else -> (tokenOverlap(queryArtist, candidate.artist) * 20).toInt()
        }

        return (titleScore + artistScore).coerceIn(0, 100)
    }

    fun dedupe(songs: List<Song>): List<Song> {
        val bestByKey = linkedMapOf<String, Song>()
        songs.forEach { song ->
            val key = "${normalize(song.title)}::${normalize(song.artist)}"
            val existing = bestByKey[key]
            if (existing == null || isBetter(song, existing)) {
                bestByKey[key] = song
            }
        }
        return bestByKey.values.toList()
    }

    private fun isBetter(candidate: Song, current: Song): Boolean {
        val candMaxQ = candidate.availableQualities.maxOfOrNull { it.rank } ?: 0
        val currMaxQ = current.availableQualities.maxOfOrNull { it.rank } ?: 0
        return when {
            candidate.matchScore != current.matchScore -> candidate.matchScore > current.matchScore
            candMaxQ != currMaxQ -> candMaxQ > currMaxQ
            else -> candidate.durationMs > current.durationMs
        }
    }

    private fun tokenOverlap(a: String, b: String): Float {
        val setA = a.lowercase().split(NOISE_REGEX).filter { it.isNotBlank() }.toSet()
        val setB = b.lowercase().split(NOISE_REGEX).filter { it.isNotBlank() }.toSet()
        if (setA.isEmpty() || setB.isEmpty()) return 0f
        val intersect = setA.intersect(setB).size.toFloat()
        return intersect / maxOf(setA.size, setB.size).toFloat()
    }
}
