import SwiftUI
import AppKit

@MainActor
final class DownloadWindowController {
    static let shared = DownloadWindowController()
    private var window: NSWindow?

    func show(appState: AppState) {
        if let win = window {
            win.makeKeyAndOrderFront(nil)
            return
        }
        let view = DownloadWindowView(appState: appState, downloader: appState.downloader, onClose: { [weak self] in
            self?.window?.close()
        })
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "下载管理 — LenoMusic"
        win.minSize = NSSize(width: 720, height: 420)
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: view)
        win.center()
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }
}

struct DownloadWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var downloader: DownloadManager
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $downloader.activeTab) {
                Text("下载任务 (\(downloader.tasks.count))").tag(0)
                Text("下载历史 (\(downloader.history.count))").tag(1)
                Text("已下载 (\(downloader.downloadedFiles.count))").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .onChange(of: downloader.activeTab) { newTab in
                if newTab == 1 { downloader.reloadHistory() }
                if newTab == 2 { downloader.reloadDownloadedFiles(in: appState.settings.effectiveOutDir) }
            }

            Divider()

            Group {
                switch downloader.activeTab {
                case 0: tasksTab
                case 1: historyTab
                default: downloadedTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            downloader.reloadHistory()
            downloader.reloadDownloadedFiles(in: appState.settings.effectiveOutDir)
        }
    }

    // MARK: - Tab 0: Tasks

    private var tasksTab: some View {
        VStack(spacing: 10) {
            if downloader.tasks.isEmpty {
                Spacer()
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 36))
                    .foregroundColor(.secondary.opacity(0.6))
                Text("还没有下载任务")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                Text("在主窗口勾选歌曲后点击「下载勾选」，或右键单曲「下载这一首」")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary.opacity(0.8))
                Spacer()
            } else {
                List {
                    ForEach(Array(downloader.tasks.enumerated()), id: \.element.id) { idx, task in
                        HStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .foregroundColor(.green)
                                .frame(width: 18)
                            Text(task.song.displayLabel)
                                .lineLimit(1)
                                .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                            Text(task.lyricOnly ? "-" : task.song.ext)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 48)
                            Text(task.lyricOnly ? "-" : (task.expectedBytes > 0 ? Parsing.formatSize(task.expectedBytes) : task.song.sizeText))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 82, alignment: .trailing)
                            HStack(spacing: 6) {
                                ProgressView(value: task.progress)
                                    .frame(width: 88)
                                Text("\(task.percentInt)%")
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 34, alignment: .trailing)
                            }
                            Text(task.status.displayText)
                                .font(.system(size: 12))
                                .foregroundColor(statusColor(task.status))
                                .lineLimit(1)
                                .frame(width: 160, alignment: .leading)
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            if !downloader.isRunning && !task.status.isCompleted {
                                Button("重试这一首") { downloader.retryTask(at: idx) }
                            }
                            Button("复制文件名") { DownloadManager.copyText(task.song.displayLabel) }
                            if !task.filePath.isEmpty && FileManager.default.fileExists(atPath: task.filePath) {
                                Button("在 Finder 中显示") { DownloadManager.revealInFinder(task.filePath) }
                            }
                            Divider()
                            Button("打开输出目录") { DownloadManager.openFolder(appState.settings.effectiveOutDir) }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: downloader.totalProgress)
                HStack {
                    Text(downloader.infoText)
                        .font(.system(size: 12))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                }
                Text(downloader.statusText)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Button(downloader.lyricOnlyMode ? "开始下载歌词" : "开始下载") {
                        downloader.start()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(downloader.isRunning || downloader.tasks.isEmpty)

                    Button(downloader.isPaused ? "继续" : "暂停") {
                        downloader.togglePause()
                    }
                    .disabled(!downloader.isRunning)

                    Button("取消") {
                        downloader.cancel()
                    }
                    .disabled(!downloader.isRunning)

                    Button("清空") {
                        if downloader.isRunning {
                            let alert = NSAlert()
                            alert.messageText = "清空任务列表"
                            alert.informativeText = "当前有任务正在下载，清空会取消它们（不会删除已下载的文件）。确定继续吗？"
                            alert.addButton(withTitle: "清空")
                            alert.addButton(withTitle: "取消")
                            if alert.runModal() == .alertFirstButtonReturn {
                                downloader.clearTasks()
                            }
                        } else {
                            downloader.clearTasks()
                        }
                    }
                    .disabled(downloader.tasks.isEmpty)

                    Spacer()

                    Button("打开目录") {
                        DownloadManager.openFolder(appState.settings.effectiveOutDir)
                    }
                    Button("关闭", action: onClose)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .padding(.top, 8)
    }

    // MARK: - Tab 1: History

    private var historyTab: some View {
        VStack(spacing: 10) {
            if downloader.history.isEmpty {
                Spacer()
                Text("暂无下载历史")
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(Array(downloader.history.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 10) {
                            Text(item.label)
                                .lineLimit(1)
                                .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                            Text(item.ext)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 48)
                            Text(item.sizeText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 82, alignment: .trailing)
                            Text(item.status)
                                .font(.system(size: 12))
                                .foregroundColor(item.status.hasPrefix("完成") ? .green : (item.status.hasPrefix("失败") ? .red : .secondary))
                                .lineLimit(1)
                                .frame(width: 170, alignment: .leading)
                            Text(item.timeText)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 120, alignment: .trailing)
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("复制文件名") { DownloadManager.copyText(item.label) }
                            if !item.path.isEmpty && FileManager.default.fileExists(atPath: item.path) {
                                Button("在 Finder 中显示") { DownloadManager.revealInFinder(item.path) }
                            }
                            Divider()
                            Button("删除此条记录") { downloader.removeHistory(at: idx) }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            HStack {
                Text("共 \(downloader.history.count) 条记录（右键可定位文件 / 复制文件名 / 删除）")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
                Button("刷新") { downloader.reloadHistory() }
                Button("清空历史") {
                    let alert = NSAlert()
                    alert.messageText = "清空下载历史"
                    alert.informativeText = "确定清空所有下载历史记录吗？（不会删除已下载的音频文件）"
                    alert.addButton(withTitle: "清空")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        downloader.clearHistory()
                    }
                }
                .disabled(downloader.history.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .padding(.top, 8)
    }

    // MARK: - Tab 2: Downloaded Files

    private var downloadedTab: some View {
        VStack(spacing: 10) {
            if downloader.downloadedFiles.isEmpty {
                Spacer()
                Text("输出目录中暂无音频文件")
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(downloader.downloadedFiles) { f in
                        HStack(spacing: 10) {
                            Image(systemName: "waveform")
                                .foregroundColor(.accentColor)
                                .frame(width: 18)
                            Text(f.name)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(f.sizeText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 90, alignment: .trailing)
                            Text(f.modifiedText)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 130, alignment: .trailing)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            appState.player.rescanLocalFolder(dir: appState.settings.effectiveOutDir, order: appState.settings.nameOrderEnum)
                            if let idx = appState.player.queue.firstIndex(where: { $0.localPath == f.path }) {
                                appState.player.playIndex(idx)
                            }
                        }
                        .contextMenu {
                            Button("播放") {
                                appState.player.rescanLocalFolder(dir: appState.settings.effectiveOutDir, order: appState.settings.nameOrderEnum)
                                if let idx = appState.player.queue.firstIndex(where: { $0.localPath == f.path }) {
                                    appState.player.playIndex(idx)
                                }
                            }
                            Button("复制文件名") { DownloadManager.copyText(f.name) }
                            Button("在 Finder 中显示") { DownloadManager.revealInFinder(f.path) }
                            Divider()
                            Button("删除文件（含同名歌词/封面）", role: .destructive) {
                                _ = downloader.deleteLocalFile(f.path, in: appState.settings.effectiveOutDir)
                                appState.player.refreshLocals(settings: appState.settings)
                            }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            HStack {
                Text("共 \(downloader.downloadedFiles.count) 首 · 目录：\(appState.settings.effectiveOutDir)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("整理旧歌词") {
                    appState.organizeLegacyLyrics()
                }
                .help("把旧版本里带 <x,y> 标签的 .lrc 拆分为干净 .lrc 和逐字 .lrcx")
                Button("刷新") { downloader.reloadDownloadedFiles(in: appState.settings.effectiveOutDir) }
                Button("打开目录") { DownloadManager.openFolder(appState.settings.effectiveOutDir) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .padding(.top, 8)
    }

    private func statusColor(_ status: DownloadStatus) -> Color {
        switch status {
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        case .paused: return .orange
        case .downloading, .resolving: return .accentColor
        case .waiting: return .secondary
        }
    }
}
