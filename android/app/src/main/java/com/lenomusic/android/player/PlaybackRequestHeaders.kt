package com.lenomusic.android.player

import java.util.concurrent.ConcurrentHashMap

/**
 * Bridges per-track headers from a resolved source-plugin URL to the Media3 process.
 * MediaItem has no portable per-item HTTP-header field, so PlaybackService's OkHttp data source
 * looks headers up by the exact resolved URL it is about to request.
 */
object PlaybackRequestHeaders {
    private val byUrl = ConcurrentHashMap<String, Map<String, String>>()

    fun remember(url: String, headers: Map<String, String>) {
        if (url.isBlank()) return
        if (headers.isEmpty()) byUrl.remove(url) else byUrl[url] = headers.toMap()
        if (byUrl.size > 128) {
            val iterator = byUrl.keys.iterator()
            while (iterator.hasNext() && byUrl.size > 64) {
                iterator.next()
                iterator.remove()
            }
        }
    }

    fun forUrl(url: String): Map<String, String> = byUrl[url].orEmpty()
}
