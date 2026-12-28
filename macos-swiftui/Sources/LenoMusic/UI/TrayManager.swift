import AppKit
import SwiftUI

@MainActor
final class TrayManager: NSObject {
    static let shared = TrayManager()
    private var statusItem: NSStatusItem?
    private weak var appState: AppState?
    private var isQuitting = false

    func setup(appState: AppState) {
        self.appState = appState
        guard appState.settings.trayEnabled else {
            teardown()
            return
        }
        if statusItem != nil { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            let img = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "LenoMusic")
            img?.isTemplate = true
            btn.image = img
            btn.toolTip = "LenoMusic"
        }

        let menu = NSMenu()
        let showItem = NSMenuItem(title: "显示主窗口", action: #selector(showMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let dlItem = NSMenuItem(title: "打开下载窗口", action: #selector(openDownloads), keyEquivalent: "")
        dlItem.target = self
        menu.addItem(dlItem)

        menu.addItem(.separator())

        let playItem = NSMenuItem(title: "播放 / 暂停", action: #selector(togglePlay), keyEquivalent: "")
        playItem.target = self
        menu.addItem(playItem)

        let nextItem = NSMenuItem(title: "下一曲", action: #selector(nextTrack), keyEquivalent: "")
        nextItem.target = self
        menu.addItem(nextItem)

        let lyricItem = NSMenuItem(title: "切换桌面歌词", action: #selector(toggleLyrics), keyEquivalent: "")
        lyricItem.target = self
        menu.addItem(lyricItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 LenoMusic", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    func teardown() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    var shouldInterceptClose: Bool {
        guard !isQuitting, let s = appState else { return false }
        return s.settings.trayEnabled && s.settings.closeToTray && statusItem != nil
    }

    func markQuitting() {
        isQuitting = true
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for win in NSApp.windows where !(win is NSPanel) && win.title.contains("Leno") {
            win.makeKeyAndOrderFront(nil)
            return
        }
        NSApp.windows.first(where: { !($0 is NSPanel) })?.makeKeyAndOrderFront(nil)
    }

    @objc private func openDownloads() {
        NSApp.activate(ignoringOtherApps: true)
        appState?.openDownloadWindowEmpty()
    }

    @objc private func togglePlay() {
        appState?.player.togglePlayPause()
    }

    @objc private func nextTrack() {
        appState?.player.next()
    }

    @objc private func toggleLyrics() {
        appState?.showDesktopLyrics.toggle()
    }

    @objc private func quitApp() {
        isQuitting = true
        NSApp.terminate(nil)
    }
}
