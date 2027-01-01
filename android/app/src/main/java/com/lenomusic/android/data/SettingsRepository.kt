package com.lenomusic.android.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.lenomusic.android.model.AppSettings
import com.lenomusic.android.model.AudioQuality
import com.lenomusic.android.model.FontScaleTier
import com.lenomusic.android.model.LyricsDisplayMode
import com.lenomusic.android.model.ThemeMode
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "leno_settings")

class SettingsRepository(private val context: Context) {

    private object Keys {
        val THEME_MODE = stringPreferencesKey("theme_mode")
        val DYNAMIC_COLOR = booleanPreferencesKey("dynamic_color")
        val OLED_PURE_BLACK = booleanPreferencesKey("oled_pure_black")
        val FONT_SCALE = stringPreferencesKey("font_scale")
        val PREFERRED_QUALITY = stringPreferencesKey("preferred_quality")
        val LYRICS_MODE = stringPreferencesKey("lyrics_mode")
        val ENABLE_LRCX = booleanPreferencesKey("enable_lrcx")
        val ENABLE_DEDUPE = booleanPreferencesKey("enable_dedupe")
        val PATH_TEMPLATE = stringPreferencesKey("path_template")
        val NAME_TEMPLATE = stringPreferencesKey("name_template")
        val CUSTOM_PLUGIN_URL = stringPreferencesKey("custom_plugin_url")
    }

    val settingsFlow: Flow<AppSettings> = context.dataStore.data.map { prefs ->
        AppSettings(
            themeMode = prefs[Keys.THEME_MODE]?.let { runCatching { ThemeMode.valueOf(it) }.getOrNull() }
                ?: ThemeMode.DARK,
            dynamicColor = prefs[Keys.DYNAMIC_COLOR] ?: true,
            oledPureBlack = prefs[Keys.OLED_PURE_BLACK] ?: true,
            fontScaleTier = prefs[Keys.FONT_SCALE]?.let { runCatching { FontScaleTier.valueOf(it) }.getOrNull() }
                ?: FontScaleTier.STANDARD,
            preferredQuality = prefs[Keys.PREFERRED_QUALITY]?.let { AudioQuality.fromCode(it) }
                ?: AudioQuality.FLAC,
            lyricsDisplayMode = prefs[Keys.LYRICS_MODE]?.let {
                runCatching { LyricsDisplayMode.valueOf(it) }.getOrNull()
            } ?: LyricsDisplayMode.BILINGUAL,
            enableLrcxKaraoke = prefs[Keys.ENABLE_LRCX] ?: true,
            enableDedupe = prefs[Keys.ENABLE_DEDUPE] ?: true,
            pathTemplate = prefs[Keys.PATH_TEMPLATE] ?: "{artist}/{album}",
            nameTemplate = prefs[Keys.NAME_TEMPLATE] ?: "{title} - {artist}",
            customPluginManifestUrl = prefs[Keys.CUSTOM_PLUGIN_URL] ?: ""
        )
    }

    suspend fun update(transform: (AppSettings) -> AppSettings) {
        context.dataStore.edit { prefs ->
            val current = AppSettings(
                themeMode = prefs[Keys.THEME_MODE]?.let { runCatching { ThemeMode.valueOf(it) }.getOrNull() }
                    ?: ThemeMode.DARK,
                dynamicColor = prefs[Keys.DYNAMIC_COLOR] ?: true,
                oledPureBlack = prefs[Keys.OLED_PURE_BLACK] ?: true,
                fontScaleTier = prefs[Keys.FONT_SCALE]?.let { runCatching { FontScaleTier.valueOf(it) }.getOrNull() }
                    ?: FontScaleTier.STANDARD,
                preferredQuality = prefs[Keys.PREFERRED_QUALITY]?.let { AudioQuality.fromCode(it) }
                    ?: AudioQuality.FLAC,
                lyricsDisplayMode = prefs[Keys.LYRICS_MODE]?.let {
                    runCatching { LyricsDisplayMode.valueOf(it) }.getOrNull()
                } ?: LyricsDisplayMode.BILINGUAL,
                enableLrcxKaraoke = prefs[Keys.ENABLE_LRCX] ?: true,
                enableDedupe = prefs[Keys.ENABLE_DEDUPE] ?: true,
                pathTemplate = prefs[Keys.PATH_TEMPLATE] ?: "{artist}/{album}",
                nameTemplate = prefs[Keys.NAME_TEMPLATE] ?: "{title} - {artist}",
                customPluginManifestUrl = prefs[Keys.CUSTOM_PLUGIN_URL] ?: ""
            )
            val updated = transform(current)
            prefs[Keys.THEME_MODE] = updated.themeMode.name
            prefs[Keys.DYNAMIC_COLOR] = updated.dynamicColor
            prefs[Keys.OLED_PURE_BLACK] = updated.oledPureBlack
            prefs[Keys.FONT_SCALE] = updated.fontScaleTier.name
            prefs[Keys.PREFERRED_QUALITY] = updated.preferredQuality.code
            prefs[Keys.LYRICS_MODE] = updated.lyricsDisplayMode.name
            prefs[Keys.ENABLE_LRCX] = updated.enableLrcxKaraoke
            prefs[Keys.ENABLE_DEDUPE] = updated.enableDedupe
            prefs[Keys.PATH_TEMPLATE] = updated.pathTemplate
            prefs[Keys.NAME_TEMPLATE] = updated.nameTemplate
            prefs[Keys.CUSTOM_PLUGIN_URL] = updated.customPluginManifestUrl
        }
    }
}
