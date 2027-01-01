package com.lenomusic.android.ui.screens

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Downloading
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.HourglassEmpty
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.DownloadStatus
import com.lenomusic.android.model.DownloadTask
import com.lenomusic.android.model.Song
import com.lenomusic.android.ui.SourceCatalog
import com.lenomusic.android.ui.components.EmptyState
import com.lenomusic.android.ui.components.PageHeader
import com.lenomusic.android.ui.components.SongRow
import kotlin.math.roundToInt

/**
 * Personal library: offline downloads and on-device audio, kept in two quiet segments.
 * Archive naming lives in Settings > Advanced, not on this listening surface.
 */
@Composable
fun LibraryScreen(
    localSongs: List<Song>,
    downloadTasks: List<DownloadTask>,
    settings: AppSettings,
    onRefreshLocal: () -> Unit,
    onPlaySong: (Song) -> Unit,
    currentSongId: String? = null,
    onExplore: (() -> Unit)? = null
) {
    var selectedTab by rememberSaveable { mutableIntStateOf(0) }
    val downloadListState = rememberLazyListState()
    val localListState = rememberLazyListState()

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 20.dp)
    ) {
        Spacer(Modifier.height(12.dp))
        PageHeader(
            title = "我的曲库",
            subtitle = "保存在手机里的音乐，随时离线聆听。",
            trailing = {
                IconButton(
                    onClick = onRefreshLocal,
                    modifier = Modifier.size(48.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = "重新扫描本机音乐",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(22.dp)
                    )
                }
            }
        )
        Spacer(Modifier.height(16.dp))
        LibraryTabs(
            selectedIndex = selectedTab,
            downloadCount = downloadTasks.size,
            localCount = localSongs.size,
            onSelect = { selectedTab = it }
        )
        Spacer(Modifier.height(10.dp))

        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
        ) {
            if (selectedTab == 0) {
                if (downloadTasks.isEmpty()) {
                    EmptyPane(
                        icon = Icons.Rounded.Download,
                        title = "还没有下载任务",
                        message = "在搜索、歌单匹配或播放页点一下下载，歌曲就会出现在这里。",
                        actionLabel = if (onExplore != null) "去发现音乐" else null,
                        onAction = onExplore
                    )
                } else {
                    LazyColumn(
                        state = downloadListState,
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(top = 4.dp, bottom = 32.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        items(downloadTasks, key = { it.id }) { task ->
                            DownloadTaskRow(
                                task = task,
                                onPlay = {
                                    task.savedPath?.let { saved ->
                                        onPlaySong(task.song.copy(localPath = saved))
                                    }
                                }
                            )
                        }
                    }
                }
            } else {
                if (localSongs.isEmpty()) {
                    EmptyPane(
                        icon = Icons.Rounded.LibraryMusic,
                        title = "还没有找到本机音乐",
                        message = "如果手机里已经有音频文件，请允许读取音频权限后重新扫描。",
                        actionLabel = "重新扫描",
                        onAction = onRefreshLocal
                    )
                } else {
                    LazyColumn(
                        state = localListState,
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(top = 4.dp, bottom = 32.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        items(localSongs, key = { it.id }) { song ->
                            SongRow(
                                song = song,
                                isCurrent = song.id == currentSongId,
                                onClick = { onPlaySong(song) },
                                showSource = false
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LibraryTabs(
    selectedIndex: Int,
    downloadCount: Int,
    localCount: Int,
    onSelect: (Int) -> Unit
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        border = BorderStroke(Dp.Hairline, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(4.dp)
                .selectableGroup()
        ) {
            LibraryTab(
                label = "下载队列",
                count = downloadCount,
                selected = selectedIndex == 0,
                onClick = { onSelect(0) },
                modifier = Modifier.weight(1f)
            )
            LibraryTab(
                label = "本机音乐",
                count = localCount,
                selected = selectedIndex == 1,
                onClick = { onSelect(1) },
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun LibraryTab(
    label: String,
    count: Int,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(10.dp)
    val container by animateColorAsState(
        targetValue = if (selected) MaterialTheme.colorScheme.surfaceContainerHigh else Color.Transparent,
        animationSpec = tween(durationMillis = 180),
        label = "library_tab_container"
    )
    val contentColor by animateColorAsState(
        targetValue = if (selected) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
        animationSpec = tween(durationMillis = 180),
        label = "library_tab_content"
    )
    Row(
        modifier = modifier
            .height(48.dp)
            .clip(shape)
            .background(container)
            .selectable(selected = selected, role = Role.Tab, onClick = onClick)
            .padding(horizontal = 6.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge.copy(
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
            ),
            color = contentColor,
            maxLines = 1
        )
        Spacer(Modifier.width(6.dp))
        Box(
            modifier = Modifier
                .clip(CircleShape)
                .background(
                    if (selected) {
                        MaterialTheme.colorScheme.primary.copy(alpha = 0.15f)
                    } else {
                        MaterialTheme.colorScheme.surfaceContainerHighest
                    }
                )
                .padding(horizontal = 6.dp, vertical = 1.dp)
        ) {
            Text(
                text = count.toString(),
                style = MaterialTheme.typography.labelSmall,
                color = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun EmptyPane(
    icon: ImageVector,
    title: String,
    message: String,
    actionLabel: String? = null,
    onAction: (() -> Unit)? = null
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        EmptyState(
            icon = icon,
            title = title,
            message = message,
            actionLabel = actionLabel,
            onAction = onAction
        )
    }
}

@Composable
private fun DownloadTaskRow(
    task: DownloadTask,
    onPlay: () -> Unit
) {
    val playable = task.savedPath != null && task.status == DownloadStatus.COMPLETED
    val shape = RoundedCornerShape(16.dp)
    val title = SourceCatalog.displayTitle(task.song)
    val statusContainer: Color = when (task.status) {
        DownloadStatus.QUEUED, DownloadStatus.DOWNLOADING -> MaterialTheme.colorScheme.surfaceContainerHigh
        DownloadStatus.COMPLETED -> MaterialTheme.colorScheme.primary.copy(alpha = 0.13f)
        DownloadStatus.FAILED -> MaterialTheme.colorScheme.errorContainer
    }
    val statusIcon = when (task.status) {
        DownloadStatus.QUEUED -> Icons.Rounded.HourglassEmpty
        DownloadStatus.DOWNLOADING -> Icons.Rounded.Downloading
        DownloadStatus.COMPLETED -> Icons.Rounded.CheckCircle
        DownloadStatus.FAILED -> Icons.Rounded.ErrorOutline
    }
    val statusTint: Color = when (task.status) {
        DownloadStatus.COMPLETED -> MaterialTheme.colorScheme.primary
        DownloadStatus.FAILED -> MaterialTheme.colorScheme.onErrorContainer
        else -> MaterialTheme.colorScheme.onSurfaceVariant
    }

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .then(
                if (playable) {
                    Modifier
                        .clip(shape)
                        .clickable(role = Role.Button, onClick = onPlay)
                } else {
                    Modifier
                }
            ),
        shape = shape,
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        border = BorderStroke(Dp.Hairline, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.3f))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 14.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(statusContainer),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = statusIcon,
                    contentDescription = null,
                    tint = statusTint,
                    modifier = Modifier.size(22.dp)
                )
            }
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = task.song.artist.ifBlank { "未知歌手" } + " · " + task.quality.label,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )

                when (task.status) {
                    DownloadStatus.QUEUED -> {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = "等待下载",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }

                    DownloadStatus.DOWNLOADING -> {
                        val progress = task.progress.coerceIn(0f, 1f)
                        Spacer(Modifier.height(8.dp))
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(4.dp)
                                .clip(CircleShape)
                                .background(MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f))
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth(progress)
                                    .fillMaxHeight()
                                    .background(MaterialTheme.colorScheme.primary, CircleShape)
                            )
                        }
                        Spacer(Modifier.height(6.dp))
                        Box(modifier = Modifier.fillMaxWidth()) {
                            Text(
                                text = "下载中",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.align(Alignment.CenterStart)
                            )
                            Text(
                                text = (progress * 100f).roundToInt().toString() + "%",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.align(Alignment.CenterEnd)
                            )
                        }
                    }

                    DownloadStatus.COMPLETED -> {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = if (playable) "已保存 · 轻点播放" else "已完成",
                            style = MaterialTheme.typography.labelSmall,
                            color = if (playable) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }

                    DownloadStatus.FAILED -> {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = task.errorMessage?.takeIf { it.isNotBlank() } ?: "下载未完成，请稍后重试",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.error,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
            if (playable) {
                Spacer(Modifier.width(8.dp))
                Icon(
                    imageVector = Icons.Rounded.PlayArrow,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(22.dp)
                )
            }
        }
    }
}
