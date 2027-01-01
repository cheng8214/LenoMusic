package com.lenomusic.android

import android.app.Application
import com.lenomusic.android.data.DownloadManager
import com.lenomusic.android.data.PluginSourceRepository
import com.lenomusic.android.data.SettingsRepository
import com.lenomusic.android.player.PlayerController

class LenoMusicApplication : Application() {
    lateinit var settingsRepository: SettingsRepository
        private set
    lateinit var pluginRepository: PluginSourceRepository
        private set
    lateinit var downloadManager: DownloadManager
        private set
    lateinit var playerController: PlayerController
        private set

    override fun onCreate() {
        super.onCreate()
        settingsRepository = SettingsRepository(this)
        pluginRepository = PluginSourceRepository(this)
        downloadManager = DownloadManager(this)
        playerController = PlayerController(this)
    }
}
