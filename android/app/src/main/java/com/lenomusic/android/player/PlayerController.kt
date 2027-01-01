package com.lenomusic.android.player

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.audiofx.AudioEffect
import android.net.Uri
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.lenomusic.android.model.Song
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class PlayerUiState(
    val currentSong: Song? = null,
    val queue: List<Song> = emptyList(),
    val isPlaying: Boolean = false,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val repeatMode: Int = Player.REPEAT_MODE_OFF,
    val shuffleEnabled: Boolean = false
)

class PlayerController(private val context: Context) {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var mediaController: MediaController? = null

    private val _state = MutableStateFlow(PlayerUiState())
    val state: StateFlow<PlayerUiState> = _state.asStateFlow()

    @Volatile private var playRequestedAtNs = 0L
    @Volatile private var readyLogged = false
    @Volatile private var firstAudioLogged = false

    init {
        connectToService()
        startPositionTicker()
    }

    private fun connectToService() {
        val sessionToken = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val future = MediaController.Builder(context, sessionToken).buildAsync()
        future.addListener(
            {
                runCatching {
                    val controller = future.get()
                    mediaController = controller
                    controller.addListener(object : Player.Listener {
                        override fun onIsPlayingChanged(isPlaying: Boolean) {
                            _state.value = _state.value.copy(isPlaying = isPlaying)
                            if (isPlaying && playRequestedAtNs > 0L && !firstAudioLogged) {
                                firstAudioLogged = true
                                Log.i("LenoPerf", "playback firstAudioMs=${elapsedMsSincePlayRequest()}")
                            }
                        }

                        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                            val idx = controller.currentMediaItemIndex
                            val song = _state.value.queue.getOrNull(idx)
                            _state.value = _state.value.copy(
                                currentSong = song ?: _state.value.currentSong,
                                durationMs = controller.duration.coerceAtLeast(song?.durationMs ?: 0L)
                            )
                        }

                        override fun onPlaybackStateChanged(playbackState: Int) {
                            if (playbackState == Player.STATE_READY) {
                                _state.value = _state.value.copy(
                                    durationMs = controller.duration.coerceAtLeast(
                                        _state.value.currentSong?.durationMs ?: 0L
                                    )
                                )
                                if (playRequestedAtNs > 0L && !readyLogged) {
                                    readyLogged = true
                                    Log.i("LenoPerf", "playback readyMs=${elapsedMsSincePlayRequest()}")
                                }
                            }
                        }
                    })
                }
            },
            ContextCompat.getMainExecutor(context)
        )
    }

    private fun startPositionTicker() {
        scope.launch {
            while (true) {
                val ctrl = mediaController
                if (ctrl != null && ctrl.isPlaying) {
                    _state.value = _state.value.copy(
                        positionMs = ctrl.currentPosition.coerceAtLeast(0L),
                        durationMs = ctrl.duration.coerceAtLeast(_state.value.currentSong?.durationMs ?: 0L)
                    )
                }
                delay(50L)
            }
        }
    }

    fun playSong(song: Song, queue: List<Song> = listOf(song)) {
        playRequestedAtNs = System.nanoTime()
        readyLogged = false
        firstAudioLogged = false
        val effectiveQueue = if (queue.any { it.id == song.id }) queue else listOf(song) + queue
        val startIndex = effectiveQueue.indexOfFirst { it.id == song.id }.coerceAtLeast(0)

        _state.value = _state.value.copy(
            currentSong = song,
            queue = effectiveQueue,
            positionMs = 0L,
            durationMs = song.durationMs,
            isPlaying = true
        )

        val ctrl = mediaController ?: return
        val items = effectiveQueue.map { s ->
            PlaybackRequestHeaders.remember(s.streamUrl, s.streamHeaders)
            MediaItem.Builder()
                .setMediaId(s.id)
                .setUri(s.localPath ?: s.streamUrl)
                .setMediaMetadata(
                    MediaMetadata.Builder()
                        .setTitle(s.title)
                        .setArtist(s.artist)
                        .setAlbumTitle(s.album)
                        .setArtworkUri(if (s.coverUrl.isNotBlank()) Uri.parse(s.coverUrl) else null)
                        .build()
                )
                .build()
        }
        ctrl.setMediaItems(items, startIndex, 0L)
        ctrl.prepare()
        ctrl.play()
    }

    private fun elapsedMsSincePlayRequest(): Long =
        ((System.nanoTime() - playRequestedAtNs) / 1_000_000L).coerceAtLeast(0L)

    fun updateCurrentSongLyrics(songId: String, lrc: String, lrcx: String = "") {
        val cur = _state.value.currentSong ?: return
        if (cur.id == songId) {
            val updated = cur.copy(
                lrcContent = if (lrc.isNotBlank()) lrc else cur.lrcContent,
                lrcxContent = if (lrcx.isNotBlank()) lrcx else cur.lrcxContent
            )
            if (updated != cur) _state.value = _state.value.copy(currentSong = updated)
        }
    }

    fun togglePlayPause() {
        val ctrl = mediaController ?: return
        if (ctrl.isPlaying) {
            ctrl.pause()
        } else {
            ctrl.play()
        }
    }

    fun seekTo(positionMs: Long) {
        mediaController?.seekTo(positionMs)
        _state.value = _state.value.copy(positionMs = positionMs)
    }

    fun skipNext() {
        mediaController?.seekToNextMediaItem()
    }

    fun skipPrevious() {
        mediaController?.seekToPreviousMediaItem()
    }

    fun toggleRepeatMode() {
        val next = when (_state.value.repeatMode) {
            Player.REPEAT_MODE_OFF -> Player.REPEAT_MODE_ALL
            Player.REPEAT_MODE_ALL -> Player.REPEAT_MODE_ONE
            else -> Player.REPEAT_MODE_OFF
        }
        mediaController?.repeatMode = next
        _state.value = _state.value.copy(repeatMode = next)
    }

    fun toggleShuffle() {
        val next = !_state.value.shuffleEnabled
        mediaController?.shuffleModeEnabled = next
        _state.value = _state.value.copy(shuffleEnabled = next)
    }

    /**
     * Opens Xiaomi HyperOS / Sound by Bose system audio equalizer control panel
     * directly from the player screen.
     */
    fun openSystemEqualizer(activity: Activity?): Boolean {
        if (activity == null) return false
        val intent = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL).apply {
            putExtra(AudioEffect.EXTRA_PACKAGE_NAME, activity.packageName)
            putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
        }
        return runCatching {
            activity.startActivity(intent)
            true
        }.getOrDefault(false)
    }
}
