import Foundation
import AppKit
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            SettingsStore.save(settings)
        }
    }
    @Published var keyword: String = ""
    @Published var filterText: String = ""
    @Published var showHidden: Bool = false
    @Published var selectedFormat: String = "" // "" = all formats

    @Published var allRows: [SongRow] = []
    @Published var keptRows: [SongRow] = []
    @Published var checkedKeys: Set<String> = []
    @Published var selectedKeys: Set<String> = []

    @Published var isSearching: Bool = false
    @Published var isRetryingHidden: Bool = false
    @Published var searchProgress: Double = 0.0
    @Published var statusText: String = "就绪 — 输入关键词并按回车搜索（双击歌曲可边下边播）"
    @Published var hiddenNoLink: Int = 0
    @Published var hiddenTrial: Int = 0
    @Published var availableUpdate: AppVersion.UpdateInfo?
    @Published var dismissUpdateBanner: Bool = false

    // Sheets / overlays
    @Published var showDownloadsWindow: Bool = false
    @Published var showSettingsSheet: Bool = false
    @Published var showAboutSheet: Bool = false
    @Published var showLyricPopover: Bool = false
    @Published var showQueuePopover: Bool = false
    @Published var showDesktopLyrics: Bool = false {
        didSet {
            if showDesktopLyrics {
                DesktopLyricPanelController.shared.show(player: player)
            } else {
                DesktopLyricPanelController.shared.hide()
            }
        }
    }

    // Sort
    @Published var sortOrder: [KeyPathComparator<SongRow>] = []

    let downloader = DownloadManager()
    let player = AudioPlayer()
    private var searchToken: UUID = UUID()
    private var lastSearchTime: Date = .distantPast
    private var instantSearchWorkItem: DispatchWorkItem?
    private var lastSearchedKeyword: String = ""

    init() {
        let loaded = SettingsStore.load()
        self.settings = loaded
        self.selectedFormat = loaded.fmt

        player.volume = Double(loaded.volume) / 100.0
        player.loopMode = loaded.loopModeEnum
        player.getSettings = { [weak self] in
            self?.settings ?? SettingsStore.load()
        }
        player.onStateChanged = { [weak self] in
            guard let self else { return }
            self.settings.volume = Int((self.player.volume * 100).rounded())
            self.settings.loop = self.player.loopMode.rawValue
        }

        downloader.onFileCompleted = { [weak self] _ in
            guard let self else { return }
            self.player.refreshLocals(settings: self.settings)
        }
        downloader.onStatusBroadcast = { [weak self] msg in
            self?.statusText = msg
        }

        // Initial local folder scan for player bar
        player.rescanLocalFolder(dir: loaded.effectiveOutDir, order: loaded.nameOrderEnum)
        downloader.reloadDownloadedFiles(in: loaded.effectiveOutDir)

        // Background version check (silent on failure)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let info = AppVersion.checkForUpdate() else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.availableUpdate = info
                self.statusText = "发现新版本 v\(info.version)（当前 v\(AppVersion.current)）"
                if let win = NSApp.windows.first(where: { !($0 is NSPanel) }) {
                    win.title = "Leno 音乐下载器 v\(AppVersion.current) · 新版本 v\(info.version)"
                }
            }
        }
    }

    // MARK: - Computed Lists

    var currentSourceRows: [SongRow] {
        showHidden ? allRows : keptRows
    }

    var displayedRows: [SongRow] {
        let base = currentSourceRows.filter { Parsing.matchFilter($0, query: filterText) }
        if sortOrder.isEmpty { return base }
        return base.sorted(using: sortOrder)
    }

    var availableFormats: [String] {
        var set = Set<String>()
        for r in currentSourceRows where !r.ext.isEmpty {
            set.insert(r.ext.lowercased())
        }
        return set.sorted()
    }

    func formatMatches(_ row: SongRow) -> Bool {
        selectedFormat.isEmpty || row.ext.lowercased() == selectedFormat.lowercased()
    }

    var checkedCount: Int {
        displayedRows.filter { checkedKeys.contains($0.uniqueKey) }.count
    }

    var checkedTotalBytes: Int {
        displayedRows
            .filter { checkedKeys.contains($0.uniqueKey) && formatMatches($0) }
            .reduce(0) { $0 + max($1.bytes, 0) }
    }

    var enabledSources: [MusicSourceID] {
        if !settings.sourcesSet {
            return MusicSourceID.allCases
        }
        return MusicSourceID.allCases.filter { settings.sources.contains($0.rawValue) }
    }

    func isSourceEnabled(_ src: MusicSourceID) -> Bool {
        if !settings.sourcesSet { return true }
        return settings.sources.contains(src.rawValue)
    }

    func setSource(_ src: MusicSourceID, enabled: Bool) {
        var set = Set(settings.sourcesSet ? settings.sources : MusicSourceID.allCases.map(\.rawValue))
        if enabled { set.insert(src.rawValue) } else { set.remove(src.rawValue) }
        settings.sources = MusicSourceID.allCases.map(\.rawValue).filter { set.contains($0) }
        settings.sourcesSet = true
    }

    // MARK: - Search (Two-phase parallel pipeline)

    func scheduleInstantSearchIfNeeded() {
        instantSearchWorkItem?.cancel()
        guard settings.instantSearch else { return }
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, kw != lastSearchedKeyword else { return }
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.settings.instantSearch, !self.isSearching else { return }
                let cur = self.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cur.isEmpty && cur != self.lastSearchedKeyword {
                    self.performSearch()
                }
            }
        }
        instantSearchWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    func performSearch() {
        instantSearchWorkItem?.cancel()
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else {
            statusText = "请输入搜索关键词"
            return
        }
        lastSearchedKeyword = kw
        let srcs = enabledSources
        guard !srcs.isEmpty else {
            statusText = "请至少勾选一个音源"
            return
        }

        let token = UUID()
        searchToken = token
        lastSearchTime = Date()
        isSearching = true
        searchProgress = 0.08
        allRows = []
        keptRows = []
        checkedKeys = []
        selectedKeys = []
        hiddenNoLink = 0
        hiddenTrial = 0
        statusText = "正在并发搜索 \(srcs.map(\.displayName).joined(separator: "、"))…"

        let limit = settings.limit
        let group = DispatchGroup()
        let lock = NSLock()
        var collected: [SongRow] = []
        var finishedSrc = 0
        var errorMsgs: [String] = []

        for src in srcs {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                defer { group.leave() }
                let rows = MusicEngine.searchSource(src, keyword: kw, limit: limit)
                lock.lock()
                collected.append(contentsOf: rows)
                finishedSrc += 1
                let snap = collected
                let prog = 0.1 + 0.45 * (Double(finishedSrc) / Double(srcs.count))
                let doneCount = finishedSrc
                if rows.isEmpty { errorMsgs.append(src.displayName) }
                lock.unlock()

                // Progressive UI update as each source returns!
                Task { @MainActor [weak self] in
                    guard let self, self.searchToken == token else { return }
                    self.searchProgress = prog
                    self.applyRows(snap, finalize: false)
                    self.statusText = "阶段 1/2：已完成 \(doneCount)/\(srcs.count) 个音源，已搜到 \(snap.count) 首，正在补充直链与音质…"
                }
            }
        }

        group.notify(queue: .global(qos: .userInitiated)) { [weak self] in
            let needProbe = collected.contains { !$0.hasSize && $0.sourceID != .kuwo }
            if needProbe {
                Task { @MainActor [weak self] in
                    guard let self, self.searchToken == token else { return }
                    self.searchProgress = 0.65
                    self.statusText = "阶段 2/2：已搜到 \(collected.count) 首，正在并发探测无损直链与体积…"
                }
                let probed = MusicEngine.probeRows(collected, budget: MusicEngine.probeBudgetSeconds)
                Task { @MainActor [weak self] in
                    guard let self, self.searchToken == token else { return }
                    self.finishSearch(probed, errorSources: errorMsgs)
                }
            } else {
                Task { @MainActor [weak self] in
                    guard let self, self.searchToken == token else { return }
                    self.finishSearch(collected, errorSources: errorMsgs)
                }
            }
        }
    }

    private func applyRows(_ rows: [SongRow], finalize: Bool) {
        allRows = rows
        var kept: [SongRow] = []
        var noLink = 0
        var trial = 0
        for r in rows {
            if !r.hasSize {
                noLink += 1
            } else if r.isTrialClip {
                trial += 1
            } else {
                kept.append(r)
            }
        }
        keptRows = kept
        hiddenNoLink = noLink
        hiddenTrial = trial
        if finalize {
            if !selectedFormat.isEmpty && !availableFormats.contains(selectedFormat.lowercased()) {
                selectedFormat = ""
            }
        }
    }

    private func finishSearch(_ rows: [SongRow], errorSources: [String]) {
        isSearching = false
        searchProgress = 1.0
        applyRows(rows, finalize: true)
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(lastSearchTime))
        var msg = "搜索完成（\(elapsed)s）：显示 \(keptRows.count) 首"
        let hidden = hiddenNoLink + hiddenTrial
        if hidden > 0 {
            msg += "（已隐藏 \(hidden) 首：无直链 \(hiddenNoLink) / 试听 \(hiddenTrial)）"
        }
        if !errorSources.isEmpty && keptRows.isEmpty {
            msg += " · 无结果：\(errorSources.joined(separator: "、"))"
        }
        statusText = msg
    }

    func retryHiddenRows() {
        guard !isSearching, !isRetryingHidden else { return }
        let hiddenIndices = allRows.indices.filter { !allRows[$0].isDownloadable }
        guard !hiddenIndices.isEmpty else {
            statusText = "没有需要重试的隐藏项"
            return
        }
        isRetryingHidden = true
        statusText = "正在重试 \(hiddenIndices.count) 首隐藏曲目的直链…"
        let snapshot = allRows
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let targets = hiddenIndices.map { snapshot[$0] }
            let probed = MusicEngine.probeRows(targets, budget: 35)
            var updated = snapshot
            for (k, origIdx) in hiddenIndices.enumerated() {
                updated[origIdx] = probed[k]
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let oldCount = self.keptRows.count
                self.isRetryingHidden = false
                self.applyRows(updated, finalize: true)
                let gained = self.keptRows.count - oldCount
                self.statusText = "重试完成：找回 \(max(gained, 0)) 首，当前可下载 \(self.keptRows.count) 首"
            }
        }
    }

    // MARK: - Selection Helpers

    func checkAll() {
        checkedKeys = Set(displayedRows.map(\.uniqueKey))
    }

    func checkNone() {
        checkedKeys = []
    }

    func toggleCheck(_ row: SongRow) {
        if checkedKeys.contains(row.uniqueKey) {
            checkedKeys.remove(row.uniqueKey)
        } else {
            checkedKeys.insert(row.uniqueKey)
        }
    }

    func pickedCheckedRows() -> [SongRow] {
        displayedRows.filter { checkedKeys.contains($0.uniqueKey) && formatMatches($0) }
    }

    func pickedSelectedRows(filterByFormat: Bool) -> [SongRow] {
        displayedRows.filter {
            selectedKeys.contains($0.uniqueKey) && (!filterByFormat || formatMatches($0))
        }
    }

    // MARK: - Download Triggers

    func openDownloadWindowEmpty() {
        showDownloadsWindow = true
        DownloadWindowController.shared.show(appState: self)
    }

    func downloadChecked() {
        let jobs = pickedCheckedRows()
        if jobs.isEmpty {
            statusText = checkedCount == 0 ? "请先勾选要下载的歌曲" : "所勾歌曲中没有符合当前格式过滤（\(selectedFormat)）的项"
            return
        }
        startBatch(jobs: jobs, lyricOnly: false)
    }

    func downloadSelected() {
        let jobs = pickedSelectedRows(filterByFormat: true)
        if jobs.isEmpty {
            statusText = "请先在列表中选中要下载的行"
            return
        }
        startBatch(jobs: jobs, lyricOnly: false)
    }

    func downloadSingle(_ row: SongRow) {
        startBatch(jobs: [row], lyricOnly: false)
    }

    func downloadLyricOnly(_ rows: [SongRow]) {
        guard !rows.isEmpty else {
            statusText = "请先选择要下载歌词的歌曲"
            return
        }
        startBatch(jobs: rows, lyricOnly: true)
    }

    private func startBatch(jobs: [SongRow], lyricOnly: Bool) {
        if downloader.isRunning {
            DownloadWindowController.shared.show(appState: self)
            statusText = "下载窗口正在运行上一批任务，请完成后再试"
            return
        }
        downloader.enqueue(songs: jobs, settings: settings, wantLyric: settings.lyric, lyricOnly: lyricOnly, autoStart: true)
        DownloadWindowController.shared.show(appState: self)
        statusText = lyricOnly ? "已开始下载 \(jobs.count) 首歌曲歌词" : "已开始下载 \(jobs.count) 首歌曲"
    }

    // MARK: - Output Folder

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择下载目录"
        panel.directoryURL = URL(fileURLWithPath: settings.effectiveOutDir)
        if panel.runModal() == .OK, let url = panel.url {
            settings.outdir = url.path
            player.refreshLocals(settings: settings)
            downloader.reloadDownloadedFiles(in: settings.effectiveOutDir)
            statusText = "输出目录已切换为：\(url.path)"
        }
    }

    // MARK: - Playback Triggers

    func playRow(_ row: SongRow) {
        let rows = displayedRows
        guard let idx = rows.firstIndex(where: { $0.uniqueKey == row.uniqueKey }) else { return }
        player.playTable(rows: rows, startRow: idx, settings: settings)
    }

    func revealSong(_ row: SongRow) {
        let p = MusicEngine.findLocal(for: row, in: settings.effectiveOutDir, order: settings.nameOrderEnum)
        if p.isEmpty {
            statusText = "本地还没有这首（\(row.displayLabel)）"
        } else {
            DownloadManager.revealInFinder(p)
        }
    }

    func deleteLocalSong(_ row: SongRow) {
        let p = MusicEngine.findLocal(for: row, in: settings.effectiveOutDir, order: settings.nameOrderEnum)
        if p.isEmpty {
            statusText = "本地还没有这首，无需删除"
            return
        }
        let alert = NSAlert()
        alert.messageText = "删除本地文件"
        alert.informativeText = "确定删除「\(row.displayLabel)」及同名歌词/封面文件吗？\n\(p)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            if downloader.deleteLocalFile(p, in: settings.effectiveOutDir) {
                player.refreshLocals(settings: settings)
                statusText = "已删除：\(row.displayLabel)"
            } else {
                statusText = "删除失败：\(p)"
            }
        }
    }

    func organizeLegacyLyrics() {
        let n = MusicEngine.migrateTaggedLrc(in: settings.effectiveOutDir)
        statusText = n > 0 ? "已整理 \(n) 份旧歌词（拆分为干净 .lrc + 逐字 .lrcx）" : "未发现需要整理的旧版逐字歌词"
    }
}
