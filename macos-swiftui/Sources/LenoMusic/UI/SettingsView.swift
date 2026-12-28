import SwiftUI
import AppKit

@MainActor
private final class SettingsDraft: ObservableObject {
    @Published var workers: Int = 4
    @Published var lyric: Bool = true
    @Published var cover: Bool = true
    @Published var embed: Bool = false
    @Published var trayEnabled: Bool = true
    @Published var closeToTray: Bool = true
    @Published var instantSearch: Bool = false
    @Published var nameOrder: NameOrder = .nameArtist
    @Published var fontScale: Int = 100
    @Published var lyricMode: LyricMode = .both
    @Published var cacheDir: String = ""
    @Published var noteText: String = "并发线程数对下一次开始下载生效"
    @Published var cacheBytes: Int = 0
}

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var d = SettingsDraft()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            TabView {
                downloadTab
                    .tabItem { Text("下载") }
                interfaceTab
                    .tabItem { Text("界面") }
                cacheTab
                    .tabItem { Text("缓存") }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            HStack {
                Text(d.noteText)
                    .font(.system(size: 11))
                    .foregroundColor(.accentColor)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)

            Divider()

            HStack {
                Button("恢复默认") {
                    let def = AppSettings()
                    d.workers = def.workers
                    d.lyric = def.lyric
                    d.cover = def.cover
                    d.embed = def.embed
                    d.trayEnabled = def.trayEnabled
                    d.closeToTray = def.closeToTray
                    d.instantSearch = def.instantSearch
                    d.nameOrder = def.nameOrderEnum
                    d.fontScale = def.fontscale
                    d.lyricMode = def.lyricModeEnum
                    d.cacheDir = ""
                    refreshCacheSize()
                    d.noteText = "已恢复默认值（点击「保存」生效）"
                }
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    saveSettings()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 600, height: 460)
        .onAppear {
            let s = appState.settings
            d.workers = s.workers
            d.lyric = s.lyric
            d.cover = s.cover
            d.embed = s.embed
            d.trayEnabled = s.trayEnabled
            d.closeToTray = s.closeToTray
            d.instantSearch = s.instantSearch
            d.nameOrder = s.nameOrderEnum
            d.fontScale = s.fontscale <= 95 ? 90 : (s.fontscale >= 108 ? 115 : 100)
            d.lyricMode = s.lyricModeEnum
            d.cacheDir = s.cachedir
            refreshCacheSize()
        }
    }

    private var downloadTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("并行下载线程数（多首歌同时下）")
                        .font(.system(size: 13))
                    Spacer()
                    Stepper(value: $d.workers, in: AppSettings.workersMin...AppSettings.workersMax) {
                        Text("\(d.workers) 线程")
                            .font(.system(size: 13, design: .monospaced))
                            .frame(width: 64, alignment: .trailing)
                    }
                }

                Divider()

                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                    GridRow {
                        Toggle("默认同时保存歌词（.lrc）", isOn: $d.lyric)
                        Toggle("打字即搜（停手 600ms）", isOn: $d.instantSearch)
                    }
                    GridRow {
                        Toggle("同时下载封面（同名 .jpg）", isOn: $d.cover)
                        Toggle("内嵌封面与歌词（ID3/FLAC）", isOn: $d.embed)
                    }
                }
                .font(.system(size: 13))

                Divider()

                HStack {
                    Text("下载文件名顺序")
                        .font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $d.nameOrder) {
                        ForEach(NameOrder.allCases, id: \.self) { o in
                            Text(o.displayName).tag(o)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)

                    Button("批量改名…") {
                        let res = HistoryStore.renameFiles(order: d.nameOrder)
                        appState.downloader.reloadHistory()
                        appState.downloader.reloadDownloadedFiles(in: appState.settings.effectiveOutDir)
                        appState.player.refreshLocals(settings: appState.settings)
                        d.noteText = "批量改名完成：成功 \(res.renamed) 个，跳过 \(res.skipped) 个"
                    }
                }

                HStack {
                    Text("歌词保存方式")
                        .font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $d.lyricMode) {
                        ForEach(LyricMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
            }
            .padding(16)
        }
    }

    private var interfaceTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("界面字号")
                        .font(.system(size: 13))
                    Spacer()
                    Picker("", selection: $d.fontScale) {
                        Text("小（90%）").tag(90)
                        Text("标准（100%）").tag(100)
                        Text("大（115%）").tag(115)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                Divider()

                Toggle("启用系统菜单栏图标（托盘）", isOn: $d.trayEnabled)
                    .font(.system(size: 13))
                Toggle("关闭主窗口时最小化到菜单栏（不退出）", isOn: $d.closeToTray)
                    .font(.system(size: 13))
                    .disabled(!d.trayEnabled)
            }
            .padding(16)
        }
    }

    private var cacheTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("试听缓存目录（边下边播的文件放这里，和手动下载分开）")
                    .font(.system(size: 13))
                HStack(spacing: 8) {
                    TextField("默认跟随输出目录下的 试听缓存", text: $d.cacheDir)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Button("选择…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            d.cacheDir = url.path
                            refreshCacheSize()
                        }
                    }
                    Button("默认") {
                        d.cacheDir = ""
                        refreshCacheSize()
                    }
                    Button("打开") {
                        DownloadManager.openFolder(effectiveCache)
                    }
                    Button("清空") {
                        confirmClearCache()
                    }
                }
                Text("当前缓存占用：\(d.cacheBytes > 0 ? Parsing.formatSize(d.cacheBytes) : "0 B")")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Text("默认下载目录：\(appState.settings.effectiveOutDir)")
                    Text("默认缓存目录：\(appState.settings.defaultCacheDir)")
                    Text("配置文件：\(SettingsStore.storePath)")
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .textSelection(.enabled)
            }
            .padding(16)
        }
    }

    private var effectiveCache: String {
        let t = d.cacheDir.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? appState.settings.defaultCacheDir : t
    }

    private func refreshCacheSize() {
        let fm = FileManager.default
        let dir = effectiveCache
        guard fm.fileExists(atPath: dir), let names = try? fm.contentsOfDirectory(atPath: dir) else {
            d.cacheBytes = 0
            return
        }
        var total = 0
        for nm in names {
            let full = (dir as NSString).appendingPathComponent(nm)
            if let attrs = try? fm.attributesOfItem(atPath: full),
               let t = attrs[.type] as? FileAttributeType, t == .typeRegular,
               let sz = attrs[.size] as? Int {
                total += sz
            }
        }
        d.cacheBytes = total
    }

    private func confirmClearCache() {
        let dir = effectiveCache
        let alert = NSAlert()
        alert.messageText = "清空试听缓存"
        alert.informativeText = "会删除缓存目录里的文件（含歌词），不动手动下载目录。\n\(dir)\n当前占用：\(d.cacheBytes > 0 ? Parsing.formatSize(d.cacheBytes) : "0 B")"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            let fm = FileManager.default
            var count = 0
            if let names = try? fm.contentsOfDirectory(atPath: dir) {
                for nm in names {
                    let full = (dir as NSString).appendingPathComponent(nm)
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
                        if (try? fm.removeItem(atPath: full)) != nil { count += 1 }
                    }
                }
            }
            refreshCacheSize()
            d.noteText = "已清空 \(count) 个缓存文件"
        }
    }

    private func saveSettings() {
        var s = appState.settings
        s.workers = d.workers
        s.lyric = d.lyric
        s.cover = d.cover
        s.embed = d.embed
        s.trayEnabled = d.trayEnabled
        s.closeToTray = d.closeToTray
        s.instantSearch = d.instantSearch
        s.nameOrderEnum = d.nameOrder
        s.fontscale = d.fontScale
        s.lyricModeEnum = d.lyricMode
        s.cachedir = d.cacheDir.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.settings = s.clamped()
        TrayManager.shared.setup(appState: appState)
        appState.statusText = "设置已保存"
    }
}
