package com.lenomusic.android.ui.screens

import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Extension
import androidx.compose.material.icons.rounded.FolderOpen
import androidx.compose.material.icons.rounded.FormatSize
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lenomusic.android.domain.NameTemplateEngine
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.FontScaleTier
import com.lenomusic.android.model.LyricsDisplayMode
import com.lenomusic.android.model.MusicSourcePlugin
import com.lenomusic.android.model.Song
import com.lenomusic.android.model.ThemeMode
import com.lenomusic.android.ui.SourceCatalog
import com.lenomusic.android.ui.components.ChoicePill
import com.lenomusic.android.ui.components.Hairline
import com.lenomusic.android.ui.components.PageHeader
import com.lenomusic.android.ui.components.SettingSwitchRow
import com.lenomusic.android.ui.components.SettingsCard
import com.lenomusic.android.ui.components.SettingsSectionLabel

private enum class SettingsPage { HOME, ADVANCED }

private const val GROUP_SOURCES = "sources"
private const val GROUP_DOWNLOADS = "downloads"
private const val GROUP_DISPLAY = "display"
private const val GROUP_AUDIO = "audio"

/**
 * Two-level settings.
 *
 * Home only answers questions a listener asks often: how it looks, how it downloads, how lyrics read.
 * Everything technical or occasional lives behind one clear door: Advanced.
 * All existing callbacks are kept; onPickPluginFile is optional so previews and older call sites still work.
 */
@Composable
fun SettingsScreen(
    settings: AppSettings,
    plugins: List<MusicSourcePlugin>,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit,
    onTogglePlugin: (String) -> Unit,
    onImportPluginUrl: (String) -> Unit,
    onOpenEqualizer: () -> Unit,
    onPickPluginFile: () -> Unit = {}
) {
    var page by rememberSaveable { mutableStateOf(SettingsPage.HOME) }
    var expandedGroup by rememberSaveable { mutableStateOf<String?>(null) }
    var pluginUrlInput by remember(settings.customPluginManifestUrl) {
        mutableStateOf(settings.customPluginManifestUrl)
    }

    BackHandler(enabled = page == SettingsPage.ADVANCED) {
        page = SettingsPage.HOME
    }

    AnimatedContent(
        targetState = page,
        modifier = Modifier.fillMaxSize(),
        transitionSpec = {
            fadeIn(tween(durationMillis = 220)) togetherWith fadeOut(tween(durationMillis = 140))
        },
        label = "settings_page"
    ) { target ->
        when (target) {
            SettingsPage.HOME -> SettingsHome(
                settings = settings,
                onUpdateSettings = onUpdateSettings,
                onOpenAdvanced = { page = SettingsPage.ADVANCED }
            )

            SettingsPage.ADVANCED -> AdvancedSettings(
                settings = settings,
                plugins = plugins,
                expandedGroup = expandedGroup,
                onExpandedGroupChange = { expandedGroup = it },
                pluginUrlInput = pluginUrlInput,
                onPluginUrlChange = { pluginUrlInput = it },
                onUpdateSettings = onUpdateSettings,
                onTogglePlugin = onTogglePlugin,
                onImportPluginUrl = onImportPluginUrl,
                onPickPluginFile = onPickPluginFile,
                onOpenEqualizer = onOpenEqualizer,
                onBack = { page = SettingsPage.HOME }
            )
        }
    }
}

/* -------------------------------------------------------------------------- */
/*  Level 1: everyday settings                                                */
/* -------------------------------------------------------------------------- */

@Composable
private fun SettingsHome(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit,
    onOpenAdvanced: () -> Unit
) {
    val listState = rememberLazyListState()
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 36.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item(key = "settings_header") {
            PageHeader(title = "设置", subtitle = "调整外观、下载音质与歌词显示。")
        }
        item(key = "label_appearance") {
            SettingsSectionLabel("外观", Modifier.padding(top = 8.dp))
        }
        item(key = "card_appearance") {
            AppearanceCard(settings = settings, onUpdateSettings = onUpdateSettings)
        }
        item(key = "label_quality") {
            SettingsSectionLabel("音质偏好", Modifier.padding(top = 8.dp))
        }
        item(key = "card_quality") {
            QualityCard(settings = settings, onUpdateSettings = onUpdateSettings)
        }
        item(key = "label_lyrics") {
            SettingsSectionLabel("歌词", Modifier.padding(top = 8.dp))
        }
        item(key = "card_lyrics") {
            LyricsCard(settings = settings, onUpdateSettings = onUpdateSettings)
        }
        item(key = "advanced_entry") {
            AdvancedEntry(
                onClick = onOpenAdvanced,
                modifier = Modifier.padding(top = 10.dp)
            )
        }
        item(key = "settings_footer") {
            BrandFooter()
        }
    }
}

@Composable
private fun AppearanceCard(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit
) {
    val dynamicSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
    SettingsCard {
        Text(
            text = "主题模式",
            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
            color = MaterialTheme.colorScheme.onSurface
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            ThemeMode.entries.forEach { mode ->
                val label = when (mode) {
                    ThemeMode.SYSTEM -> "跟随系统"
                    ThemeMode.DARK -> "深色"
                    ThemeMode.LIGHT -> "浅色"
                }
                ChoicePill(
                    label = label,
                    selected = settings.themeMode == mode,
                    onClick = { onUpdateSettings { it.copy(themeMode = mode) } },
                    modifier = Modifier.weight(1f)
                )
            }
        }
        Hairline(Modifier.padding(vertical = 2.dp))
        SettingSwitchRow(
            title = "动态取色",
            subtitle = if (dynamicSupported) {
                "跟随壁纸色调，自动适配深浅色"
            } else {
                "需要 Android 12 及以上系统"
            },
            checked = settings.dynamicColor && dynamicSupported,
            onCheckedChange = { value ->
                onUpdateSettings { it.copy(dynamicColor = value) }
            },
            enabled = dynamicSupported
        )
        SettingSwitchRow(
            title = "纯黑背景",
            subtitle = "深色模式下使用纯黑背景，适合 OLED 屏幕",
            checked = settings.oledPureBlack,
            onCheckedChange = { value ->
                onUpdateSettings { it.copy(oledPureBlack = value) }
            },
            enabled = settings.themeMode != ThemeMode.LIGHT
        )
    }
}

@Composable
private fun QualityCard(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit
) {
    SettingsCard {
        Text(
            text = "下载与缓存音质",
            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
            color = MaterialTheme.colorScheme.onSurface
        )
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            AudioQuality.entries.chunked(2).forEach { pair ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .selectableGroup(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    pair.forEach { quality ->
                        QualityTile(
                            quality = quality,
                            selected = settings.preferredQuality == quality,
                            onClick = { onUpdateSettings { it.copy(preferredQuality = quality) } },
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
        Text(
            text = "支持的音源会优先按此音质下载，实际以音源提供为准。",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun QualityTile(
    quality: AudioQuality,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(12.dp)
    val container by animateColorAsState(
        targetValue = if (selected) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent,
        animationSpec = tween(durationMillis = 180),
        label = "quality_tile_container"
    )
    val borderColor by animateColorAsState(
        targetValue = if (selected) {
            MaterialTheme.colorScheme.primary.copy(alpha = 0.55f)
        } else {
            MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.8f)
        },
        animationSpec = tween(durationMillis = 180),
        label = "quality_tile_border"
    )
    Box(
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(shape)
            .background(container)
            .border(Dp.Hairline, borderColor, shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        contentAlignment = Alignment.CenterStart
    ) {
        Text(
            text = quality.label,
            style = MaterialTheme.typography.labelLarge.copy(
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
            ),
            color = if (selected) {
                MaterialTheme.colorScheme.onSecondaryContainer
            } else {
                MaterialTheme.colorScheme.onSurface
            },
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun LyricsCard(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit
) {
    SettingsCard {
        Text(
            text = "默认显示",
            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
            color = MaterialTheme.colorScheme.onSurface
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            LyricsDisplayMode.entries.forEach { mode ->
                val label = when (mode) {
                    LyricsDisplayMode.BILINGUAL -> "双语"
                    LyricsDisplayMode.ORIGINAL_ONLY -> "原文"
                    LyricsDisplayMode.TRANSLATION_ONLY -> "译文"
                }
                ChoicePill(
                    label = label,
                    selected = settings.lyricsDisplayMode == mode,
                    onClick = { onUpdateSettings { it.copy(lyricsDisplayMode = mode) } },
                    modifier = Modifier.weight(1f)
                )
            }
        }
        Hairline(Modifier.padding(vertical = 2.dp))
        SettingSwitchRow(
            title = "逐字歌词",
            subtitle = "支持的歌曲会随旋律逐字点亮",
            checked = settings.enableLrcxKaraoke,
            onCheckedChange = { value ->
                onUpdateSettings { it.copy(enableLrcxKaraoke = value) }
            }
        )
    }
}

@Composable
private fun AdvancedEntry(
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val shape = MaterialTheme.shapes.large
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .clickable(role = Role.Button, onClick = onClick),
        shape = shape,
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        border = BorderStroke(Dp.Hairline, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 76.dp)
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(22.dp)
                )
            }
            Spacer(Modifier.width(14.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "高级设置",
                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = MaterialTheme.colorScheme.onSurface
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = "字号、音源插件、下载归档与均衡器",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun BrandFooter() {
    Text(
        text = "LENOMUSIC",
        style = MaterialTheme.typography.labelSmall.copy(
            letterSpacing = 2.2.sp,
            fontWeight = FontWeight.Medium
        ),
        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.55f),
        textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 16.dp, bottom = 4.dp)
    )
}

/* -------------------------------------------------------------------------- */
/*  Level 2: advanced settings                                                */
/* -------------------------------------------------------------------------- */

@Composable
private fun AdvancedSettings(
    settings: AppSettings,
    plugins: List<MusicSourcePlugin>,
    expandedGroup: String?,
    onExpandedGroupChange: (String?) -> Unit,
    pluginUrlInput: String,
    onPluginUrlChange: (String) -> Unit,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit,
    onTogglePlugin: (String) -> Unit,
    onImportPluginUrl: (String) -> Unit,
    onPickPluginFile: () -> Unit,
    onOpenEqualizer: () -> Unit,
    onBack: () -> Unit
) {
    val listState = rememberLazyListState()
    val enabledCount = plugins.count { it.enabled }
    val toggleGroup: (String) -> Unit = { key ->
        onExpandedGroupChange(if (expandedGroup == key) null else key)
    }

    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 36.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item(key = "advanced_header") {
            Column(modifier = Modifier.fillMaxWidth()) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier.offset(x = (-12).dp)
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "返回设置",
                        tint = MaterialTheme.colorScheme.onSurface
                    )
                }
                Spacer(Modifier.height(2.dp))
                Text(
                    text = "高级设置",
                    style = MaterialTheme.typography.headlineLarge,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = "音源插件、下载归档与播放工具。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }

        item(key = "group_sources") {
            ExpandableGroupCard(
                title = "音源与插件",
                summary = enabledCount.toString() + " / " + plugins.size + " 个音源已启用",
                icon = Icons.Rounded.Extension,
                expanded = expandedGroup == GROUP_SOURCES,
                onToggle = { toggleGroup(GROUP_SOURCES) }
            ) {
                SourcesGroupContent(
                    settings = settings,
                    plugins = plugins,
                    pluginUrlInput = pluginUrlInput,
                    onPluginUrlChange = onPluginUrlChange,
                    onUpdateSettings = onUpdateSettings,
                    onTogglePlugin = onTogglePlugin,
                    onImportPluginUrl = onImportPluginUrl,
                    onPickPluginFile = onPickPluginFile
                )
            }
        }

        item(key = "group_downloads") {
            ExpandableGroupCard(
                title = "下载与归档",
                summary = "保存目录与文件命名",
                icon = Icons.Rounded.FolderOpen,
                expanded = expandedGroup == GROUP_DOWNLOADS,
                onToggle = { toggleGroup(GROUP_DOWNLOADS) }
            ) {
                DownloadsGroupContent(settings = settings, onUpdateSettings = onUpdateSettings)
            }
        }

        item(key = "group_display") {
            ExpandableGroupCard(
                title = "显示与字号",
                summary = "当前字号：" + settings.fontScaleTier.label,
                icon = Icons.Rounded.FormatSize,
                expanded = expandedGroup == GROUP_DISPLAY,
                onToggle = { toggleGroup(GROUP_DISPLAY) }
            ) {
                DisplayGroupContent(settings = settings, onUpdateSettings = onUpdateSettings)
            }
        }

        item(key = "group_audio") {
            ExpandableGroupCard(
                title = "音效与均衡器",
                summary = "系统均衡器",
                icon = Icons.Rounded.GraphicEq,
                expanded = expandedGroup == GROUP_AUDIO,
                onToggle = { toggleGroup(GROUP_AUDIO) }
            ) {
                AudioGroupContent(onOpenEqualizer = onOpenEqualizer)
            }
        }
    }
}

@Composable
private fun ExpandableGroupCard(
    title: String,
    summary: String,
    icon: ImageVector,
    expanded: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    val shape = MaterialTheme.shapes.large
    val borderColor by animateColorAsState(
        targetValue = if (expanded) {
            MaterialTheme.colorScheme.primary.copy(alpha = 0.38f)
        } else {
            MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f)
        },
        animationSpec = tween(durationMillis = 200),
        label = "group_border"
    )
    val iconTint by animateColorAsState(
        targetValue = if (expanded) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
        animationSpec = tween(durationMillis = 180),
        label = "group_icon_tint"
    )
    val iconContainer by animateColorAsState(
        targetValue = if (expanded) {
            MaterialTheme.colorScheme.primary.copy(alpha = 0.13f)
        } else {
            MaterialTheme.colorScheme.surfaceContainerHigh
        },
        animationSpec = tween(durationMillis = 180),
        label = "group_icon_container"
    )
    val chevronRotation by animateFloatAsState(
        targetValue = if (expanded) 180f else 0f,
        animationSpec = tween(durationMillis = 220),
        label = "group_chevron"
    )

    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = shape,
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        border = BorderStroke(Dp.Hairline, borderColor)
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(
                        onClickLabel = if (expanded) "收起分组" else "展开分组",
                        role = Role.Button,
                        onClick = onToggle
                    )
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(40.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(iconContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = iconTint,
                        modifier = Modifier.size(21.dp)
                    )
                }
                Spacer(Modifier.width(14.dp))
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
                        text = summary,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Spacer(Modifier.width(8.dp))
                Icon(
                    imageVector = Icons.Rounded.KeyboardArrowDown,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier
                        .size(24.dp)
                        .rotate(chevronRotation)
                )
            }

            AnimatedVisibility(
                visible = expanded,
                enter = expandVertically(tween(durationMillis = 240)) + fadeIn(tween(durationMillis = 200)),
                exit = shrinkVertically(tween(durationMillis = 200)) + fadeOut(tween(durationMillis = 140))
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 16.dp, end = 16.dp, bottom = 16.dp)
                ) {
                    Hairline()
                    Spacer(Modifier.height(12.dp))
                    content()
                }
            }
        }
    }
}

/* ----------------------------- sources group ------------------------------ */

@Composable
private fun ColumnScope.SourcesGroupContent(
    settings: AppSettings,
    plugins: List<MusicSourcePlugin>,
    pluginUrlInput: String,
    onPluginUrlChange: (String) -> Unit,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit,
    onTogglePlugin: (String) -> Unit,
    onImportPluginUrl: (String) -> Unit,
    onPickPluginFile: () -> Unit
) {
    if (plugins.isEmpty()) {
        Text(
            text = "还没有可用的音源，可在下方安装插件。",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
    plugins.forEachIndexed { index, plugin ->
        PluginRow(plugin = plugin, onToggle = { onTogglePlugin(plugin.id) })
        if (index != plugins.lastIndex) {
            Hairline(Modifier.padding(vertical = 4.dp))
        }
    }

    Spacer(Modifier.height(8.dp))
    SettingSwitchRow(
        title = "合并重复曲目",
        subtitle = "同一首歌只展示一个最佳版本",
        checked = settings.enableDedupe,
        onCheckedChange = { value ->
            onUpdateSettings { it.copy(enableDedupe = value) }
        }
    )

    Spacer(Modifier.height(6.dp))
    Hairline()
    Spacer(Modifier.height(12.dp))

    Text(
        text = "安装音源插件",
        style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
        color = MaterialTheme.colorScheme.onSurface
    )
    Spacer(Modifier.height(4.dp))
    Text(
        text = "支持 .lmp 插件包。安装后自动启用，并出现在首页的音源选择中。",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
    Spacer(Modifier.height(12.dp))

    FilledTonalButton(
        onClick = onPickPluginFile,
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
    ) {
        Icon(
            imageVector = Icons.Rounded.FolderOpen,
            contentDescription = null,
            modifier = Modifier.size(18.dp)
        )
        Spacer(Modifier.width(8.dp))
        Text("从本地文件导入", style = MaterialTheme.typography.labelLarge)
    }

    Spacer(Modifier.height(12.dp))
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Hairline(Modifier.weight(1f))
        Text(
            text = "或通过链接安装",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 10.dp),
            maxLines = 1
        )
        Hairline(Modifier.weight(1f))
    }
    Spacer(Modifier.height(12.dp))

    OutlinedTextField(
        value = pluginUrlInput,
        onValueChange = onPluginUrlChange,
        modifier = Modifier.fillMaxWidth(),
        label = { Text("插件链接") },
        placeholder = {
            Text(
                text = "https://example.com/source.lmp",
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        },
        supportingText = { Text("粘贴开发者提供的 .lmp 插件地址") },
        singleLine = true,
        shape = RoundedCornerShape(12.dp),
        colors = fieldColors()
    )
    Spacer(Modifier.height(8.dp))
    OutlinedButton(
        onClick = { onImportPluginUrl(pluginUrlInput) },
        enabled = pluginUrlInput.isNotBlank(),
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
    ) {
        Icon(
            imageVector = Icons.Rounded.Link,
            contentDescription = null,
            modifier = Modifier.size(18.dp)
        )
        Spacer(Modifier.width(8.dp))
        Text("从链接安装", style = MaterialTheme.typography.labelLarge)
    }
}

@Composable
private fun PluginRow(
    plugin: MusicSourcePlugin,
    onToggle: () -> Unit
) {
    val copy = remember(
        plugin.id,
        plugin.name,
        plugin.description,
        plugin.version,
        plugin.origin,
        plugin.isBuiltIn,
        plugin.capabilities
    ) {
        SourceCatalog.copyFor(plugin)
    }
    val icon = when (plugin.id) {
        "itunes_official" -> Icons.Rounded.Language
        "open_demo" -> Icons.Rounded.GraphicEq
        "local_device" -> Icons.Rounded.MusicNote
        else -> Icons.Rounded.Extension
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .toggleable(
                value = plugin.enabled,
                role = Role.Switch,
                onValueChange = { onToggle() }
            )
            .padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(RoundedCornerShape(11.dp))
                .background(MaterialTheme.colorScheme.surfaceContainerHigh),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(20.dp)
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = copy.name,
                style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                color = MaterialTheme.colorScheme.onSurface,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = copy.description,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            if (copy.meta.isNotBlank()) {
                Spacer(Modifier.height(4.dp))
                Text(
                    text = copy.meta,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.85f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Spacer(Modifier.width(10.dp))
        Switch(checked = plugin.enabled, onCheckedChange = null)
    }
}

/* ---------------------------- downloads group ----------------------------- */

@Composable
private fun ColumnScope.DownloadsGroupContent(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit
) {
    TemplateField(
        label = "保存目录",
        value = settings.pathTemplate,
        onValueChange = { value -> onUpdateSettings { it.copy(pathTemplate = value) } },
        supporting = "用 / 分隔文件夹。可用 {artist} {album} {platform} {playlist} {quality}"
    )
    Spacer(Modifier.height(10.dp))
    TemplateField(
        label = "文件命名",
        value = settings.nameTemplate,
        onValueChange = { value -> onUpdateSettings { it.copy(nameTemplate = value) } },
        supporting = "可用 {title} {artist} {artists} {album} {year} {track:02}"
    )
    Spacer(Modifier.height(12.dp))
    ArchivePreview(
        pathTemplate = settings.pathTemplate,
        nameTemplate = settings.nameTemplate,
        quality = settings.preferredQuality
    )
}

@Composable
private fun TemplateField(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    supporting: String
) {
    var text by remember(value) { mutableStateOf(value) }
    OutlinedTextField(
        value = text,
        onValueChange = { updated ->
            text = updated
            onValueChange(updated)
        },
        modifier = Modifier.fillMaxWidth(),
        label = { Text(label) },
        supportingText = { Text(supporting) },
        singleLine = true,
        shape = RoundedCornerShape(12.dp),
        colors = fieldColors()
    )
}

@Composable
private fun ArchivePreview(
    pathTemplate: String,
    nameTemplate: String,
    quality: AudioQuality
) {
    val preview = remember(pathTemplate, nameTemplate, quality) {
        runCatching {
            NameTemplateEngine.preview(
                song = Song(
                    id = "archive_preview",
                    title = "夜曲",
                    artist = "示例歌手",
                    album = "经典专辑",
                platform = "精选试听"
                ),
                quality = quality,
                pathTemplate = pathTemplate,
                nameTemplate = nameTemplate
            )
        }.getOrDefault("")
    }
    if (preview.isBlank()) return
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp)
        ) {
            Text(
                text = "保存示例",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(Modifier.height(3.dp))
            Text(
                text = "Music/LenoMusic/" + preview,
                style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
                color = MaterialTheme.colorScheme.onSurface,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

/* ----------------------------- display group ------------------------------ */

@Composable
private fun ColumnScope.DisplayGroupContent(
    settings: AppSettings,
    onUpdateSettings: ((AppSettings) -> AppSettings) -> Unit
) {
    Text(
        text = "界面字号",
        style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
        color = MaterialTheme.colorScheme.onSurface
    )
    Spacer(Modifier.height(8.dp))
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        FontScaleTier.entries.forEach { tier ->
            ChoicePill(
                label = tier.label,
                selected = settings.fontScaleTier == tier,
                onClick = { onUpdateSettings { it.copy(fontScaleTier = tier) } },
                modifier = Modifier.weight(1f)
            )
        }
    }
    Spacer(Modifier.height(8.dp))
    Text(
        text = "调整后立即生效，各页面文字会一并用上这个字号。",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
}

/* ------------------------------ audio group ------------------------------- */

@Composable
private fun ColumnScope.AudioGroupContent(
    onOpenEqualizer: () -> Unit
) {
    val shape = RoundedCornerShape(12.dp)
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .clickable(role = Role.Button, onClick = onOpenEqualizer),
        shape = shape,
        color = MaterialTheme.colorScheme.surfaceContainerHigh
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Rounded.GraphicEq,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(20.dp)
            )
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "打开系统均衡器",
                    style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium),
                    color = MaterialTheme.colorScheme.onSurface
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = "调整系统音效与均衡曲线",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.OpenInNew,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(18.dp)
            )
        }
    }
    Spacer(Modifier.height(8.dp))
    Text(
        text = "均衡器由系统提供，可调选项取决于机型。",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
}

@Composable
private fun fieldColors() = OutlinedTextFieldDefaults.colors(
    focusedContainerColor = Color.Transparent,
    unfocusedContainerColor = Color.Transparent,
    disabledContainerColor = Color.Transparent,
    focusedBorderColor = MaterialTheme.colorScheme.primary,
    unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.8f),
    cursorColor = MaterialTheme.colorScheme.primary,
    focusedLabelColor = MaterialTheme.colorScheme.primary,
    unfocusedLabelColor = MaterialTheme.colorScheme.onSurfaceVariant,
    focusedTextColor = MaterialTheme.colorScheme.onSurface,
    unfocusedTextColor = MaterialTheme.colorScheme.onSurface,
    focusedSupportingTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
    unfocusedSupportingTextColor = MaterialTheme.colorScheme.onSurfaceVariant
)
