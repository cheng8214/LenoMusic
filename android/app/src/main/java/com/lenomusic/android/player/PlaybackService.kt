package com.lenomusic.android.player

import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import okhttp3.OkHttpClient
import okhttp3.ConnectionPool
import java.util.concurrent.TimeUnit

/**
 * Foreground Media3 MediaSessionService for lossless FLAC/Hi-Res playback,
 * HyperOS lock-screen / Island controls, and automatic audio focus management.
 *
 * Source plugins may return signed URLs that require per-request headers. The OkHttp data source
 * injects those from PlaybackRequestHeaders before each request, including redirects by OkHttp.
 */
class PlaybackService : MediaSessionService() {

    private var mediaSession: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()

        val client = OkHttpClient.Builder()
            .connectTimeout(6, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .connectionPool(ConnectionPool(8, 5, TimeUnit.MINUTES))
            .addInterceptor { chain ->
                val original = chain.request()
                val builder = original.newBuilder()
                PlaybackRequestHeaders.forUrl(original.url.toString()).forEach { (key, value) ->
                    if (key.isNotBlank() && key.none { it.isWhitespace() || it == ':' || it == '\r' || it == '\n' } &&
                        value.none { it == '\r' || it == '\n' }
                    ) {
                        runCatching { builder.header(key, value) }
                    }
                }
                chain.proceed(builder.build())
            }
            .build()
        val dataSourceFactory = OkHttpDataSource.Factory(client)

        // Start audio after only ~250 ms is buffered instead of Media3's conservative 2.5 s.
        // Keep a healthy 15-30 s reservoir so the lower startup threshold does not increase rebuffers.
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 30_000, 250, 500)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

        val player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
            .setLoadControl(loadControl)
            .setAudioAttributes(audioAttributes, true)
            .setHandleAudioBecomingNoisy(true)
            .build()

        mediaSession = MediaSession.Builder(this, player).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        mediaSession

    override fun onDestroy() {
        mediaSession?.run {
            player.release()
            release()
            mediaSession = null
        }
        super.onDestroy()
    }
}
