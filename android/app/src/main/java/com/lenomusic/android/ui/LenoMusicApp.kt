package com.lenomusic.android.ui

import android.app.Activity
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.QueueMusic
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.LibraryMusic
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.rounded.Explore
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lenomusic.android.ui.components.MiniPlayerBar
import com.lenomusic.android.ui.components.NowPlayingSheet
import com.lenomusic.android.ui.screens.ImportScreen
import com.lenomusic.android.ui.screens.LibraryScreen
import com.lenomusic.android.ui.screens.SearchScreen
import com.lenomusic.android.ui.screens.SettingsScreen

private data class NavDestination(
    val label: String,
    val selectedIcon: ImageVector,
    val icon: ImageVector
)

private val DESTINATIONS = listOf(
    NavDestination("发现", Icons.Rounded.Explore, Icons.Outlined.Explore),
    NavDestination("歌单", Icons.AutoMirrored.Rounded.QueueMusic, Icons.AutoMirrored.Outlined.QueueMusic),
    NavDestination("曲库", Icons.Rounded.LibraryMusic, Icons.Outlined.LibraryMusic),
    NavDestination("设置", Icons.Rounded.Settings, Icons.Outlined.Settings)
)

@Composable
fun LenoMusicApp(
    viewModel: MainViewModel,
    onPickPluginFile: () -> Unit = {}
) {
    val context = LocalContext.current
    val activity = context as? Activity

    val settings by viewModel.settings.collectAsStateWithLifecycle()
    val plugins by viewModel.plugins.collectAsStateWithLifecycle()
    val searchQuery by viewModel.searchQuery.collectAsStateWithLifecycle()
    val searchResults by viewModel.searchResults.collectAsStateWithLifecycle()
    val isSearching by viewModel.isSearching.collectAsStateWithLifecycle()
    val localSongs by viewModel.localSongs.collectAsStateWithLifecycle()
    val downloadTasks by viewModel.downloadTasks.collectAsStateWithLifecycle()
    val importRawText by viewModel.importRawText.collectAsStateWithLifecycle()
    val importItems by viewModel.importItems.collectAsStateWithLifecycle()
    val playerState by viewModel.playerState.collectAsStateWithLifecycle()
    val showNowPlaying by viewModel.showNowPlaying.collectAsStateWithLifecycle()
    val snackbarMessage by viewModel.snackbarMessage.collectAsStateWithLifecycle()

    var currentTab by rememberSaveable { mutableIntStateOf(0) }
    val snackbarHostState = remember { SnackbarHostState() }
    val tabStateHolder = rememberSaveableStateHolder()

    LaunchedEffect(snackbarMessage) {
        val message = snackbarMessage ?: return@LaunchedEffect
        snackbarHostState.showSnackbar(message)
        viewModel.clearMessage()
    }

    // Hardware back returns to the listening home before leaving the app.
    BackHandler(enabled = currentTab != 0) {
        currentTab = 0
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.surface,
        snackbarHost = {
            SnackbarHost(hostState = snackbarHostState) { data ->
                Snackbar(
                    snackbarData = data,
                    shape = RoundedCornerShape(14.dp),
                    containerColor = MaterialTheme.colorScheme.inverseSurface,
                    contentColor = MaterialTheme.colorScheme.inverseOnSurface
                )
            }
        },
        bottomBar = {
            Column {
                if (playerState.currentSong != null) {
                    MiniPlayerBar(
                        playerState = playerState,
                        onOpenNowPlaying = { viewModel.openNowPlaying(true) },
                        onTogglePlayPause = { viewModel.playerController.togglePlayPause() },
                        onSkipNext = { viewModel.playerController.skipNext() }
                    )
                }
                HorizontalDivider(
                    thickness = Dp.Hairline,
                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f)
                )
                NavigationBar(
                    containerColor = MaterialTheme.colorScheme.surface,
                    tonalElevation = 0.dp
                ) {
                    DESTINATIONS.forEachIndexed { index, destination ->
                        val selected = currentTab == index
                        NavigationBarItem(
                            selected = selected,
                            onClick = { currentTab = index },
                            icon = {
                                Icon(
                                    imageVector = if (selected) destination.selectedIcon else destination.icon,
                                    contentDescription = null,
                                    modifier = Modifier.size(24.dp)
                                )
                            },
                            label = {
                                Text(
                                    text = destination.label,
                                    style = MaterialTheme.typography.labelMedium.copy(
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                                    ),
                                    maxLines = 1
                                )
                            },
                            alwaysShowLabel = true,
                            colors = NavigationBarItemDefaults.colors(
                                selectedIconColor = MaterialTheme.colorScheme.primary,
                                selectedTextColor = MaterialTheme.colorScheme.primary,
                                indicatorColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.12f),
                                unselectedIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                unselectedTextColor = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        )
                    }
                }
            }
        }
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            tabStateHolder.SaveableStateProvider(currentTab) {
                when (currentTab) {
                    0 -> SearchScreen(
                        query = searchQuery,
                        results = searchResults,
                        isSearching = isSearching,
                        plugins = plugins,
                        settings = settings,
                        currentSongId = playerState.currentSong?.id,
                        onQueryChange = viewModel::onSearchQueryChange,
                        onSearchSubmit = { viewModel.performSearch() },
                        onTogglePlugin = viewModel::togglePlugin,
                        onToggleDedupe = {
                            viewModel.updateSettings { it.copy(enableDedupe = !it.enableDedupe) }
                            viewModel.performSearch()
                        },
                        onSelectQuality = { quality ->
                            viewModel.updateSettings { it.copy(preferredQuality = quality) }
                        },
                        onPlaySong = { viewModel.playSong(it, searchResults) },
                        onDownloadSong = { viewModel.downloadSong(it) },
                        onOpenSources = { currentTab = 3 }
                    )

                    1 -> ImportScreen(
                        rawText = importRawText,
                        items = importItems,
                        onTextChange = viewModel::onImportTextChange,
                        onFillSample = viewModel::fillSamplePlaylist,
                        onMatchAll = viewModel::parseAndMatchImports,
                        onBatchDownload = viewModel::batchDownloadMatchedImports,
                        onPlaySong = { viewModel.playSong(it) },
                        onDownloadSong = { viewModel.downloadSong(it) }
                    )

                    2 -> LibraryScreen(
                        localSongs = localSongs,
                        downloadTasks = downloadTasks,
                        settings = settings,
                        onRefreshLocal = viewModel::refreshLocalLibrary,
                        onPlaySong = { viewModel.playSong(it, localSongs) },
                        currentSongId = playerState.currentSong?.id,
                        onExplore = { currentTab = 0 }
                    )

                    3 -> SettingsScreen(
                        settings = settings,
                        plugins = plugins,
                        onUpdateSettings = viewModel::updateSettings,
                        onTogglePlugin = viewModel::togglePlugin,
                        onImportPluginUrl = viewModel::importPluginManifest,
                        onOpenEqualizer = { viewModel.openEqualizer(activity) },
                        onPickPluginFile = onPickPluginFile
                    )
                }
            }
        }
    }

    if (showNowPlaying && playerState.currentSong != null) {
        NowPlayingSheet(
            playerState = playerState,
            settings = settings,
            onDismiss = { viewModel.openNowPlaying(false) },
            onTogglePlayPause = { viewModel.playerController.togglePlayPause() },
            onSeekTo = { viewModel.playerController.seekTo(it) },
            onSkipNext = { viewModel.playerController.skipNext() },
            onSkipPrevious = { viewModel.playerController.skipPrevious() },
            onToggleRepeat = { viewModel.playerController.toggleRepeatMode() },
            onToggleShuffle = { viewModel.playerController.toggleShuffle() },
            onDownload = { viewModel.downloadSong(it) },
            onOpenEqualizer = { viewModel.openEqualizer(activity) }
        )
    }
}
