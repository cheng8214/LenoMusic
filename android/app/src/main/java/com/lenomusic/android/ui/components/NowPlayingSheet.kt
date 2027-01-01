package com.lenomusic.android.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Lyrics
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.Player
import coil.compose.AsyncImage
import com.lenomusic.android.domain.LrcParser
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.LyricLine
import com.lenomusic.android.model.LyricsDisplayMode
import com.lenomusic.android.model.Song
import com.lenomusic.android.player.PlayerUiState
import com.lenomusic.android.ui.SourceCatalog
import java.util.Locale

/**
 * Full player. Cover art is the default stage; synchronized lyrics replace it in place.
 * The lower control deck stays reachable with one thumb and is identical in both modes.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NowPlayingSheet(
    playerState: PlayerUiState,
    settings: AppSettings,
    onDismiss: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onSeekTo: (Long) -> Unit,
    onSkipNext: () -> Unit,
    onSkipPrevious: () -> Unit,
    onToggleRepeat: () -> Unit,
    onToggleShuffle: () -> Unit,
    onDownload: (Song) -> Unit,
    onOpenEqualizer: () -> Unit
) {
    val song = playerState.currentSong ?: return
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var showLyrics by rememberSaveable { mutableStateOf(false) }
    var scrubPosition by remember(song.id) { mutableStateOf<Float?>(null) }

    val lyricLines = remember(song.id, song.lrcContent, song.lrcxContent, settings.enableLrcxKaraoke) {
        LrcParser.parse(
            lrcContent = song.lrcContent,
            lrcxContent = if (settings.enableLrcxKaraoke) song.lrcxContent else ""
        )
    }
    val title = remember(song.id, song.title, song.platform) { SourceCatalog.displayTitle(song) }
    val artistLine = remember(song.artist, song.album) {
        buildString {
            append(song.artist.ifBlank { "未知歌手" })
            if (song.album.isNotBlank()) {
                append(" · ")
                append(song.album)
            }
        }
    }
    val qualityDetail = remember(song.sampleRateLabel) { SourceCatalog.qualityDetail(song.sampleRateLabel) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        tonalElevation = 0.dp,
        shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .padding(horizontal = 24.dp, vertical = 2.dp),
            contentAlignment = Alignment.TopCenter
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .widthIn(max = 520.dp),
                verticalArrangement = Arrangement.SpaceBetween
            ) {
                // Header: close, mode label, sound tools
                Box(
                    modifier = Modifier.fillMaxWidth(),
                    contentAlignment = Alignment.Center
                ) {
                    IconButton(
                        onClick = onDismiss,
                        modifier = Modifier.align(Alignment.CenterStart)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = "收起播放页",
                            tint = MaterialTheme.colorScheme.onSurface
                        )
                    }
                    Text(
                        text = if (showLyrics) "歌词" else "正在播放",
                        style = MaterialTheme.typography.labelMedium.copy(letterSpacing = 1.6.sp),
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Row(modifier = Modifier.align(Alignment.CenterEnd)) {
                        IconButton(onClick = onOpenEqualizer) {
                            Icon(
                                imageVector = Icons.Rounded.GraphicEq,
                                contentDescription = "音效与均衡器",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        IconButton(onClick = { showLyrics = !showLyrics }) {
                            Icon(
                                imageVector = Icons.Rounded.Lyrics,
                                contentDescription = if (showLyrics) "显示封面" else "显示歌词",
                                tint = if (showLyrics) {
                                    MaterialTheme.colorScheme.primary
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                }
                            )
                        }
                    }
                }

                // Stage: artwork or lyrics
                AnimatedContent(
                    targetState = showLyrics,
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(top = 10.dp, bottom = 6.dp),
                    label = "now_playing_stage"
                ) { lyricsVisible ->
                    if (!lyricsVisible) {
                        BoxWithConstraints(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.Center
                        ) {
                            val coverSize = minOf(maxWidth * 0.84f, maxHeight * 0.96f)
                            CoverArt(
                                song = song,
                                title = title,
                                size = coverSize,
                                onClick = { showLyrics = true }
                            )
                        }
                    } else {
                        LyricsPane(
                            lyricLines = lyricLines,
                            playerState = playerState,
                            settings = settings,
                            onSeekTo = onSeekTo
                        )
                    }
                }

                // Control deck: track identity, scrubber, transport
                Column(modifier = Modifier.fillMaxWidth()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    text = title,
                                    style = MaterialTheme.typography.headlineSmall,
                                    color = MaterialTheme.colorScheme.onSurface,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f, fill = false)
                                )
                                Spacer(Modifier.width(8.dp))
                                QualityBadge(text = song.selectedQuality.badge, emphasized = true)
                            }
                            Spacer(Modifier.height(4.dp))
                            Text(
                                text = artistLine,
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        FilledTonalIconButton(onClick = { onDownload(song) }) {
                            Icon(
                                imageVector = Icons.Rounded.Download,
                                contentDescription = "下载 " + settings.preferredQuality.label,
                                modifier = Modifier.size(22.dp)
                            )
                        }
                    }

                    Spacer(Modifier.height(2.dp))

                    val duration = playerState.durationMs
                    val durationFloat = duration.coerceAtLeast(1L).toFloat()
                    val displayedPosition = (scrubPosition ?: playerState.positionMs.toFloat())
                        .coerceIn(0f, durationFloat)
                    Slider(
                        value = displayedPosition,
                        onValueChange = { scrubPosition = it },
                        onValueChangeFinished = {
                            scrubPosition?.let { onSeekTo(it.toLong()) }
                            scrubPosition = null
                        },
                        valueRange = 0f..durationFloat,
                        enabled = duration > 0L,
                        modifier = Modifier.fillMaxWidth(),
                        colors = SliderDefaults.colors(
                            thumbColor = MaterialTheme.colorScheme.primary,
                            activeTrackColor = MaterialTheme.colorScheme.primary,
                            inactiveTrackColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.18f),
                            activeTickColor = Color.Transparent,
                            inactiveTickColor = Color.Transparent
                        )
                    )

                    Box(modifier = Modifier.fillMaxWidth()) {
                        Text(
                            text = formatDuration(displayedPosition.toLong()),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.align(Alignment.CenterStart)
                        )
                        if (qualityDetail.isNotBlank()) {
                            Text(
                                text = qualityDetail,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier
                                    .align(Alignment.Center)
                                    .widthIn(max = 160.dp)
                            )
                        }
                        Text(
                            text = formatDuration(duration.coerceAtLeast(0L)),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.align(Alignment.CenterEnd)
                        )
                    }

                    Spacer(Modifier.height(8.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        IconButton(onClick = onToggleShuffle) {
                            Icon(
                                imageVector = Icons.Rounded.Shuffle,
                                contentDescription = if (playerState.shuffleEnabled) "关闭随机播放" else "开启随机播放",
                                tint = if (playerState.shuffleEnabled) {
                                    MaterialTheme.colorScheme.primary
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                }
                            )
                        }

                        IconButton(onClick = onSkipPrevious, modifier = Modifier.size(56.dp)) {
                            Icon(
                                imageVector = Icons.Rounded.SkipPrevious,
                                contentDescription = "上一首",
                                tint = MaterialTheme.colorScheme.onSurface,
                                modifier = Modifier.size(34.dp)
                            )
                        }

                        FilledIconButton(
                            onClick = onTogglePlayPause,
                            modifier = Modifier.size(72.dp),
                            shape = CircleShape,
                            colors = IconButtonDefaults.filledIconButtonColors(
                                containerColor = MaterialTheme.colorScheme.primary,
                                contentColor = MaterialTheme.colorScheme.onPrimary
                            )
                        ) {
                            Icon(
                                imageVector = if (playerState.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                contentDescription = if (playerState.isPlaying) "暂停" else "播放",
                                modifier = Modifier.size(34.dp)
                            )
                        }

                        IconButton(onClick = onSkipNext, modifier = Modifier.size(56.dp)) {
                            Icon(
                                imageVector = Icons.Rounded.SkipNext,
                                contentDescription = "下一首",
                                tint = MaterialTheme.colorScheme.onSurface,
                                modifier = Modifier.size(34.dp)
                            )
                        }

                        IconButton(onClick = onToggleRepeat) {
                            Icon(
                                imageVector = if (playerState.repeatMode == Player.REPEAT_MODE_ONE) {
                                    Icons.Rounded.RepeatOne
                                } else {
                                    Icons.Rounded.Repeat
                                },
                                contentDescription = repeatDescription(playerState.repeatMode),
                                tint = if (playerState.repeatMode != Player.REPEAT_MODE_OFF) {
                                    MaterialTheme.colorScheme.primary
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                }
                            )
                        }
                    }

                    Spacer(Modifier.height(4.dp))
                }
            }
        }
    }
}

@Composable
private fun CoverArt(
    song: Song,
    title: String,
    size: Dp,
    onClick: () -> Unit
) {
    val shape = RoundedCornerShape(24.dp)
    Box(
        modifier = Modifier
            .size(size)
            .shadow(elevation = 18.dp, shape = shape, clip = false)
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .clickable(onClickLabel = "查看歌词", role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        if (song.coverUrl.isNotBlank()) {
            AsyncImage(
                model = song.coverUrl,
                contentDescription = title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Icon(
                imageVector = Icons.Rounded.MusicNote,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.55f),
                modifier = Modifier.size(size * 0.34f)
            )
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .border(1.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f), shape)
        )
    }
}

@Composable
private fun LyricsPane(
    lyricLines: List<LyricLine>,
    playerState: PlayerUiState,
    settings: AppSettings,
    onSeekTo: (Long) -> Unit
) {
    val listState = rememberLazyListState()
    val activeIndex = if (lyricLines.isEmpty()) {
        -1
    } else {
        LrcParser.findActiveLineIndex(lyricLines, playerState.positionMs)
    }

    LaunchedEffect(activeIndex) {
        if (activeIndex >= 0) {
            listState.animateScrollToItem((activeIndex - 2).coerceAtLeast(0))
        }
    }

    if (lyricLines.isEmpty()) {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Column(
                modifier = Modifier.padding(horizontal = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(
                    modifier = Modifier
                        .size(64.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceContainerHigh),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Lyrics,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(28.dp)
                    )
                }
                Spacer(Modifier.height(20.dp))
                Text(
                    text = "这首歌还没有歌词",
                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = MaterialTheme.colorScheme.onSurface,
                    textAlign = TextAlign.Center
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    text = "可以先安静地听一会儿旋律。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center
                )
            }
        }
        return
    }

    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        itemsIndexed(lyricLines) { index, line ->
            val isActive = index == activeIndex
            val showOriginal = settings.lyricsDisplayMode != LyricsDisplayMode.TRANSLATION_ONLY
            val showTranslation = settings.lyricsDisplayMode != LyricsDisplayMode.ORIGINAL_ONLY &&
                !line.translation.isNullOrBlank()

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .clickable(onClickLabel = "跳转到这一句", onClick = { onSeekTo(line.timeMs) })
                    .heightIn(min = 48.dp)
                    .padding(horizontal = 8.dp, vertical = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center
            ) {
                if (showOriginal) {
                    if (isActive && line.words.isNotEmpty() && settings.enableLrcxKaraoke) {
                        val sungColor = MaterialTheme.colorScheme.primary
                        val pendingColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.42f)
                        val karaokeText = buildAnnotatedString {
                            line.words.forEach { word ->
                                val sung = playerState.positionMs >= word.startMs
                                withStyle(
                                    SpanStyle(
                                        color = if (sung) sungColor else pendingColor,
                                        fontWeight = FontWeight.Bold
                                    )
                                ) {
                                    append(word.text)
                                }
                            }
                        }
                        Text(
                            text = karaokeText,
                            style = MaterialTheme.typography.titleLarge.copy(
                                fontSize = 22.sp,
                                lineHeight = 32.sp
                            ),
                            textAlign = TextAlign.Center
                        )
                    } else {
                        Text(
                            text = line.original,
                            style = if (isActive) {
                                MaterialTheme.typography.titleLarge.copy(
                                    fontSize = 22.sp,
                                    lineHeight = 32.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            } else {
                                MaterialTheme.typography.bodyLarge.copy(
                                    fontSize = 16.sp,
                                    lineHeight = 26.sp
                                )
                            },
                            color = if (isActive) {
                                MaterialTheme.colorScheme.primary
                            } else {
                                MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.62f)
                            },
                            textAlign = TextAlign.Center
                        )
                    }
                }
                if (showTranslation) {
                    if (showOriginal) Spacer(Modifier.height(4.dp))
                    Text(
                        text = line.translation.orEmpty(),
                        style = MaterialTheme.typography.bodyMedium,
                        color = if (isActive) {
                            MaterialTheme.colorScheme.onSurface.copy(alpha = 0.88f)
                        } else {
                            MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.48f)
                        },
                        textAlign = TextAlign.Center
                    )
                }
            }
        }
    }
}

private fun repeatDescription(mode: Int): String = when (mode) {
    Player.REPEAT_MODE_ONE -> "单曲循环，点击关闭循环"
    Player.REPEAT_MODE_ALL -> "列表循环，点击切换单曲循环"
    else -> "循环已关闭，点击开启列表循环"
}

private fun formatDuration(ms: Long): String {
    val totalSeconds = (ms / 1000L).coerceAtLeast(0L)
    val minutes = totalSeconds / 60L
    val seconds = totalSeconds % 60L
    return String.format(Locale.US, "%02d:%02d", minutes, seconds)
}
