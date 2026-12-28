import Foundation
import AppKit

@MainActor
final class DownloadManager: ObservableObject {
    @Published var tasks: [DownloadTaskItem] = []
    @Published var history: [HistoryItem] = []
    @Published var downloadedFiles: [DownloadedFileItem] = []
    @Published var isRunning: Bool = false
    @Published var isPaused: Bool = false
    @Published var lyricOnlyMode: Bool = false
    @Published var infoText: String = "还没有任务 —— 在主窗口勾选歌曲后点击「下载勾选」"
    @Published var statusText: String = "下载中会实时显示每一首的进度；暂停/取消随时可用"
    @Published var totalProgress: Double = 0.0
    @Published var activeTab: Int = 0

    var onFileCompleted: ((String) -> Void)?
    var onStatusBroadcast: ((String) -> Void)?

    private var control: DownloadControl?
    private var batchToken: UUID = UUID()
    private var currentOutDir: String = ""
    private var currentFlags: (wantLyric: Bool, wantCover: Bool, wantEmbed: Bool) = (true, true, false)
    private var currentOrder: NameOrder = .nameArtist
    private var currentLyricMode: LyricMode = .both
    private var currentWorkers: Int = 4

    init() {
        history = HistoryStore.load()
    }

    var isIdle: Bool { !isRunning }

    func enqueue(songs: [SongRow], settings: AppSettings, wantLyric: Bool, lyricOnly: Bool = false, autoStart: Bool = false) {
        if isRunning {
            statusText = "当前还有下载任务在运行，请等待完成或先取消后再添加新批次"
            return
        }
        lyricOnlyMode = lyricOnly
        currentOutDir = settings.effectiveOutDir
        currentFlags = (wantLyric || lyricOnly, settings.cover && !lyricOnly, settings.embed && !lyricOnly)
        currentOrder = settings.nameOrderEnum
        currentLyricMode = settings.lyricModeEnum
        currentWorkers = settings.workers
        totalProgress = 0.0
        isPaused = false

        tasks = songs.map { song in
            DownloadTaskItem(
                song: song,
                lyricOnly: lyricOnly,
                gotBytes: 0,
                expectedBytes: max(song.bytes, 0),
                status: .waiting
            )
        }
        updateInfoLine()
        activeTab = 0
        if autoStart && !tasks.isEmpty {
            start()
        }
    }

    func start() {
        guard !isRunning, !tasks.isEmpty else { return }
        let targetIndices = tasks.indices.filter { !tasks[$0].status.isCompleted }
        guard !targetIndices.isEmpty else {
            // Restart whole batch if all completed
            for i in tasks.indices {
                tasks[i].gotBytes = 0
                tasks[i].status = .waiting
                tasks[i].lyricBytes = 0
            }
            start()
            return
        }
        runIndices(targetIndices)
    }

    func retryTask(at index: Int) {
        guard tasks.indices.contains(index), !isRunning else { return }
        tasks[index].gotBytes = 0
        tasks[index].status = .waiting
        tasks[index].lyricBytes = 0
        runIndices([index])
    }

    private func runIndices(_ indices: [Int]) {
        isRunning = true
        isPaused = false
        let token = UUID()
        batchToken = token
        let ctrl = DownloadControl()
        control = ctrl

        let snapshotTasks = tasks
        let outDir = currentOutDir
        let flags = currentFlags
        let order = currentOrder
        let lmode = currentLyricMode
        let lyricOnly = lyricOnlyMode
        let workers = min(max(currentWorkers, 1), max(indices.count, 1))

        statusText = "正在下载…"
        let queue = DispatchQueue(label: "lenomusic.dl.batch", attributes: .concurrent)
        let group = DispatchGroup()

        let statsLock = NSLock()
        var okCount = 0
        var failCount = 0
        var lrcCount = 0
        var newHistory: [HistoryItem] = []

        for shard in 0..<workers {
            group.enter()
            queue.async { [weak self] in
                defer { group.leave() }
                var pos = shard
                while pos < indices.count {
                    let taskIdx = indices[pos]
                    if ctrl.isCancelled { break }
                    let song = snapshotTasks[taskIdx].song
                    let taskID = snapshotTasks[taskIdx].id

                    let result = ChunkedDownloader.downloadOne(
                        song: song,
                        outDir: outDir,
                        nameOrder: order,
                        lyricMode: lmode,
                        wantLyric: flags.wantLyric,
                        lyricOnly: lyricOnly,
                        wantCover: flags.wantCover,
                        wantEmbed: flags.wantEmbed,
                        control: ctrl,
                        onResolving: {
                            Task { @MainActor [weak self] in
                                guard let self, self.batchToken == token,
                                      let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                                self.tasks[i].status = .resolving
                            }
                        },
                        onStart: { expected, path in
                            Task { @MainActor [weak self] in
                                guard let self, self.batchToken == token,
                                      let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                                self.tasks[i].status = .downloading
                                if expected > 0 { self.tasks[i].expectedBytes = expected }
                                self.tasks[i].filePath = path
                                self.infoText = "正在下载：\(song.displayLabel)"
                            }
                        },
                        onProgress: { got, total, path in
                            Task { @MainActor [weak self] in
                                guard let self, self.batchToken == token,
                                      let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                                self.tasks[i].gotBytes = got
                                if total > 0 { self.tasks[i].expectedBytes = total }
                                self.tasks[i].filePath = path
                                self.recomputeTotalProgress()
                            }
                        },
                        onLyricDone: { lb, _ in
                            Task { @MainActor [weak self] in
                                guard let self, self.batchToken == token,
                                      let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                                self.tasks[i].lyricBytes = lb
                            }
                        }
                    )

                    let nowSec = Int(Date().timeIntervalSince1970)
                    let histExt = lyricOnly ? "lrc" : (Parsing.extFromURL(result.finalPath).isEmpty ? song.ext : Parsing.extFromURL(result.finalPath))
                    let histSize = result.finalBytes > 0 ? Parsing.formatSize(result.finalBytes) : "-"
                    let histStatus: String
                    if result.cancelled {
                        histStatus = "已取消"
                    } else if result.success {
                        histStatus = "完成"
                    } else {
                        histStatus = "失败：\(result.errorReason)"
                    }

                    statsLock.lock()
                    if result.success { okCount += 1 }
                    else if !result.cancelled { failCount += 1 }
                    if result.lyricBytes > 0 { lrcCount += 1 }
                    newHistory.append(HistoryItem(
                        label: song.displayLabel,
                        ext: histExt,
                        sizeText: histSize,
                        status: histStatus,
                        path: result.finalPath,
                        timestamp: nowSec
                    ))
                    statsLock.unlock()

                    Task { @MainActor [weak self] in
                        guard let self, self.batchToken == token,
                              let i = self.tasks.firstIndex(where: { $0.id == taskID }) else { return }
                        if result.cancelled {
                            self.tasks[i].status = .cancelled
                        } else if result.success {
                            self.tasks[i].gotBytes = result.finalBytes
                            self.tasks[i].expectedBytes = max(result.totalBytes, result.finalBytes)
                            self.tasks[i].filePath = result.finalPath
                            self.tasks[i].status = .completed(lyricBytes: result.lyricBytes)
                            self.onFileCompleted?(result.finalPath)
                        } else {
                            self.tasks[i].status = .failed(reason: result.errorReason)
                        }
                        self.recomputeTotalProgress()
                    }
                    pos += workers
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self, self.batchToken == token else { return }
            self.isRunning = false
            self.isPaused = false
            self.control = nil
            self.totalProgress = 1.0
            self.history = HistoryStore.append(newHistory.reversed())
            self.reloadDownloadedFiles(in: outDir)
            let summary = "成功 \(okCount) 首，失败 \(failCount) 首，歌词 \(lrcCount) 首"
            if ctrl.isCancelled {
                self.statusText = "已取消：\(summary)"
            } else {
                self.statusText = "下载结束：\(summary)"
            }
            self.infoText = "全部任务已处理完，可点击「打开目录」查看"
            self.onStatusBroadcast?("下载结束：\(summary)")
        }
    }

    func togglePause() {
        guard isRunning, let ctrl = control else { return }
        if isPaused {
            isPaused = false
            ctrl.resume()
            statusText = "已继续"
            for i in tasks.indices where tasks[i].status == .paused {
                tasks[i].status = .downloading
            }
        } else {
            isPaused = true
            ctrl.pause()
            statusText = "已暂停（当前分片完成后停在原处，可继续）"
            for i in tasks.indices where tasks[i].status == .downloading {
                tasks[i].status = .paused
            }
        }
    }

    func cancel() {
        guard isRunning else { return }
        control?.cancel()
        statusText = "正在取消…"
    }

    func clearTasks() {
        if isRunning {
            control?.cancel()
            isRunning = false
            isPaused = false
            control = nil
        }
        batchToken = UUID()
        tasks = []
        totalProgress = 0.0
        updateInfoLine()
        statusText = "任务列表已清空（未删除已下载文件）"
    }

    func recomputeTotalProgress() {
        guard !tasks.isEmpty else {
            totalProgress = 0.0
            return
        }
        let sum = tasks.reduce(0.0) { $0 + $1.progress }
        totalProgress = sum / Double(tasks.count)
    }

    func updateInfoLine() {
        if tasks.isEmpty {
            infoText = "还没有任务 —— 回结果表勾选歌曲（或右键某一行「下载这一首」），再点「下载勾选」"
            return
        }
        let nw = min(max(currentWorkers, 1), tasks.count)
        var s = "共 \(tasks.count) 首"
        if nw > 1 { s += "，\(nw) 线程并行下" }
        if lyricOnlyMode {
            infoText = s + "（仅下载歌词 .lrc）"
        } else {
            let totalBytes = tasks.reduce(0) { $0 + max($1.song.bytes, 0) }
            if totalBytes > 0 { s += "（合计约 \(Parsing.formatSize(totalBytes))）" }
            if currentFlags.wantLyric { s += " · 同时下载歌词" }
            infoText = s
        }
    }

    // MARK: - History & Files

    func reloadHistory() {
        history = HistoryStore.load()
    }

    func removeHistory(at index: Int) {
        history = HistoryStore.remove(at: index)
    }

    func clearHistory() {
        HistoryStore.clear()
        history = []
    }

    func reloadDownloadedFiles(in dir: String) {
        downloadedFiles = MusicEngine.scanDownloadedFiles(in: dir)
    }

    func deleteLocalFile(_ path: String, in dir: String) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return false }
        let url = URL(fileURLWithPath: path)
        let folder = url.deletingLastPathComponent().path
        let stem = url.deletingPathExtension().lastPathComponent
        do {
            try fm.removeItem(atPath: path)
            for side in ["lrc", "lrcx", "jpg"] {
                let sp = (folder as NSString).appendingPathComponent("\(stem).\(side)")
                try? fm.removeItem(atPath: sp)
            }
            reloadDownloadedFiles(in: dir)
            return true
        } catch {
            return false
        }
    }

    static func revealInFinder(_ path: String) {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func openFolder(_ path: String) {
        guard !path.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
