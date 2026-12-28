import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.configureMainWindow()
        }
    }

    func configureMainWindow() {
        guard let win = NSApp.windows.first(where: { !($0 is NSPanel) }) else { return }
        win.delegate = self
        win.minSize = NSSize(width: AppSettings.winWMin, height: AppSettings.winHMin)
        if let s = appState?.settings {
            let w = s.winW > 0 ? s.winW : AppSettings.winWDefault
            let h = s.winH > 0 ? s.winH : AppSettings.winHDefault
            win.setContentSize(NSSize(width: w, height: h))
            win.center()
        }
        if let state = appState {
            TrayManager.shared.setup(appState: state)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if TrayManager.shared.shouldInterceptClose {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func windowDidResize(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              let state = appState else { return }
        let size = win.contentRect(forFrameRect: win.frame).size
        if size.width >= CGFloat(AppSettings.winWMin) && size.height >= CGFloat(AppSettings.winHMin) {
            state.settings.winW = Int(size.width)
            state.settings.winH = Int(size.height)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.windows.first(where: { !($0 is NSPanel) })?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        TrayManager.shared.markQuitting()
        TrayManager.shared.teardown()
        if let s = appState?.settings {
            SettingsStore.save(s)
        }
    }
}

@main
struct LenoMusicApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        Window("Leno 音乐下载器 v\(AppVersion.current)", id: "main") {
            MainView(appState: appState)
                .onAppear {
                    delegate.appState = appState
                    delegate.configureMainWindow()
                }
        }
        .defaultSize(width: CGFloat(AppSettings.winWDefault), height: CGFloat(AppSettings.winHDefault))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 LenoMusic") {
                    appState.showAboutSheet = true
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    appState.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("播放") {
                Button("播放 / 暂停") { appState.player.togglePlayPause() }
                    .keyboardShortcut(.space, modifiers: [.command])
                Button("上一曲") { appState.player.previous() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("下一曲") { appState.player.next() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                Divider()
                Button("切换桌面悬浮歌词") { appState.showDesktopLyrics.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("打开下载管理") { appState.openDownloadWindowEmpty() }
                    .keyboardShortcut("d", modifiers: [.command])
            }
        }
    }
}
