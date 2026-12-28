import Foundation
import AVFoundation
import AppKit

@MainActor
final class AudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var queue: [QueueItem] = []
    @Published var currentIndex: Int = -1
    @Published var isPlaying: Bool = false
    @Published var position: Double = 0.0
    @Published var duration: Double = 0.0
    @Published var volume: Double = 0.8 {
        didSet {
            let v = Float(max(0, min(1, volume)))
            player?.volume = isMuted ? 0 : v
        }
    }
    @Published var isMuted: Bool = false {
        didSet {
            player?.volume = isMuted ? 0 : Float(max(0, min(1, volume)))
        }
    }
    @Published var loopMode: LoopMode = .all
    @Published var currentTitle: String = "未播放"
    @Published var currentArtist: String = ""
    @Published var currentCover: NSImage?
    @Published var errorMessage: String = ""

    // Lyrics
    @Published var lyricDoc: LrcDocument = LrcDocument()
    @Published var currentLyricIndex: Int = -1
    @Published var lyricStageText: String = ""
    @Published var lyricShift: Double = 0.0

    // Play-while-downloading state
    @Published var isStreaming: Bool = false
    @Published var isBuffering: Bool = false
    @Published var bufferRatio: Double = 0.0
    @Published var streamHintText: String = ""

    var onStateChanged: (() -> Void)?
    var onQueueChanged: (() -> Void)?
    var getSettings: (() -> AppSettings)?

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var streamControl: DownloadControl?
    private var streamPath: String = ""
    private var streamGot: Int = 0
    private var streamTotal: Int = 0
    private var streamDone: Bool = false
    private var streamBuiltBytes: Int = 0
    private var streamOpened: Bool = false
    private var streamToken: UUID = UUID()
    private var waitTargetPos: Double = 0.0
    private var waitForSeek: Bool = false
    private var lastLyricFile: String = ""
    private var lastLyricMtime: Date?
    private var lastLyricSize: Int = -1
    private var currentLocalPath: String = ""

    override init() {
        super.init()
        startTimer()
    }

    deinit {
        timer?.invalidate()
    }

    var currentItem: QueueItem? {
        guard queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    var progressRatio: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(position / duration, 1.0))
    }

    // MARK: - Queue Setup

    func playTable(rows: [SongRow], startRow: Int, settings: AppSettings) {
        guard rows.indices.contains(startRow) else { return }
        let order = settings.nameOrderEnum
        let locals = MusicEngine.resolveLocals(
            rows: rows,
            manualDir: settings.effectiveOutDir,
            cacheDir: settings.effectiveCacheDir,
            order: order
        )
        queue = rows.enumerated().map { idx, row in
            QueueItem(
                song: row,
                label: row.displayLabel,
                tag: row.baseName(order: order),
                localPath: locals[idx]
            )
        }
        onQueueChanged?()
        playIndex(startRow)
    }

    func rescanLocalFolder(dir: String, order: NameOrder) {
        stopAll()
        let files = MusicEngine.scanDownloadedFiles(in: dir)
        queue = files.map { f in
            let stem = Parsing.stripExt(f.name)
            let parts = splitStem(stem)
            let song = SongRow(
                id: f.path,
                name: parts.title,
                artist: parts.artist,
                album: "",
                durationSeconds: 0,
                ext: (f.name as NSString).pathExtension.lowercased(),
                sizeText: f.sizeText,
                bytes: f.sizeBytes,
                src: "local",
                url: "",
                cover: ""
            )
            return QueueItem(song: song, label: stem, tag: stem, localPath: f.path)
        }
        if !queue.isEmpty {
            currentIndex = 0
            updateDisplayMeta(queue[0])
        } else {
            currentIndex = -1
            currentTitle = "未播放"
            currentArtist = ""
            currentCover = nil
        }
        onQueueChanged?()
    }

    func refreshLocals(settings: AppSettings) {
        guard !queue.isEmpty else { return }
        let rows = queue.map(\.song)
        let locals = MusicEngine.resolveLocals(
            rows: rows,
            manualDir: settings.effectiveOutDir,
            cacheDir: settings.effectiveCacheDir,
            order: settings.nameOrderEnum
        )
        for i in queue.indices where queue[i].song.src != "local" {
            queue[i].localPath = locals[i]
        }
    }

    private func splitStem(_ stem: String) -> (title: String, artist: String) {
        if let range = stem.range(of: " - ", options: .backwards) {
            return (String(stem[..<range.lowerBound]), String(stem[range.upperBound...]))
        }
        return (stem, "")
    }

    // MARK: - Transport Controls

    func playIndex(_ idx: Int) {
        guard queue.indices.contains(idx) else { return }
        stopStream()
        currentIndex = idx
        let item = queue[idx]
        updateDisplayMeta(item)
        errorMessage = ""
        position = 0
        lyricDoc = LrcDocument()
        currentLyricIndex = -1
        lastLyricFile = ""
        lastLyricMtime = nil
        lastLyricSize = -1
        lyricShift = 0

        if !item.localPath.isEmpty && FileManager.default.fileExists(atPath: item.localPath) {
            isStreaming = false
            isBuffering = false
            bufferRatio = 1.0
            streamHintText = ""
            loadAndPlayLocal(item.localPath, seekTo: 0)
            loadCover(for: item)
            loadLyricsIfAvailable(for: item)
        } else if item.song.src != "local" {
            startStreaming(item)
            loadCover(for: item)
            loadLyricsIfAvailable(for: item)
        } else {
            errorMessage = "本地文件不存在"
            isPlaying = false
        }
    }

    func togglePlayPause() {
        if player == nil && currentIndex >= 0 {
            playIndex(currentIndex)
            return
        }
        if isPlaying {
            player?.pause()
            isPlaying = false
        } else {
            if isStreaming && isBuffering {
                isPlaying = true
                return
            }
            if let p = player {
                p.play()
                isPlaying = true
            }
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        let idx = (currentIndex + 1) % queue.count
        playIndex(idx)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        let idx = (currentIndex - 1 + queue.count) % queue.count
        playIndex(idx)
    }

    func cycleLoopMode() {
        loopMode = loopMode.next()
        onStateChanged?()
    }

    func seek(toRatio ratio: Double) {
        let clamped = max(0, min(ratio, 1.0))
        guard duration > 0 else { return }
        let target = clamped * duration
        seek(toTime: target)
    }

    func seek(toTime target: Double) {
        guard duration > 0 else { return }
        let clamped = max(0, min(target, duration))
        if isStreaming && !streamDone && streamTotal > 0 {
            let safeRatio = max(0, Double(streamGot) / Double(streamTotal) - 0.02)
            let safeTime = safeRatio * duration
            if clamped > safeTime {
                // Target is in unbuffered area
                player?.pause()
                position = clamped
                waitTargetPos = clamped
                waitForSeek = true
                isBuffering = true
                streamHintText = "正在缓冲目标位置…"
                return
            }
        }
        player?.currentTime = clamped
        position = clamped
        isBuffering = false
        updateLyricPosition()
    }

    func stopAll() {
        stopStream()
        player?.stop()
        player = nil
        isPlaying = false
        position = 0
        duration = 0
        isStreaming = false
        isBuffering = false
        bufferRatio = 0
        streamHintText = ""
    }

    private func updateDisplayMeta(_ item: QueueItem) {
        currentTitle = item.song.name.isEmpty ? item.label : item.song.name
        currentArtist = item.song.artist
    }

    // MARK: - Local Playback

    private func loadAndPlayLocal(_ path: String, seekTo: Double) {
        currentLocalPath = path
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            newPlayer.delegate = self
            newPlayer.volume = isMuted ? 0 : Float(max(0, min(1, volume)))
            newPlayer.prepareToPlay()
            if seekTo > 0 && seekTo < newPlayer.duration {
                newPlayer.currentTime = seekTo
            }
            newPlayer.play()
            player = newPlayer
            duration = newPlayer.duration
            position = newPlayer.currentTime
            isPlaying = true
            errorMessage = ""
        } catch {
            // Check OGG hint
            if path.lowercased().hasSuffix(".ogg") {
                errorMessage = "macOS 原生播放器暂不支持 .ogg，请选择 flac/mp3/m4a"
            } else {
                errorMessage = "无法播放：\(error.localizedDescription)"
            }
            isPlaying = false
        }
    }

    // MARK: - Streaming (Play-while-Downloading)

    private func stopStream() {
        streamControl?.cancel()
        streamControl = nil
        streamToken = UUID()
        isStreaming = false
        isBuffering = false
        streamOpened = false
        streamDone = false
        streamGot = 0
        streamTotal = 0
        streamBuiltBytes = 0
        streamPath = ""
    }

    private func startStreaming(_ item: QueueItem) {
        let settings = getSettings?() ?? SettingsStore.load()
        let cacheDir = settings.effectiveCacheDir
        try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)

        let token = UUID()
        streamToken = token
        let ctrl = DownloadControl()
        streamControl = ctrl
        isStreaming = true
        isBuffering = true
        isPlaying = true
        bufferRatio = 0
        streamDone = false
        streamOpened = false
        streamGot = 0
        streamTotal = max(item.song.bytes, 0)
        streamBuiltBytes = 0
        waitTargetPos = 0
        waitForSeek = false
        duration = Double(item.song.durationSeconds)
        streamHintText = "边下边播 · 取直链中…"

        let song = item.song
        let order = settings.nameOrderEnum
        let lmode = settings.lyricModeEnum
        let wantLyric = settings.lyric

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ChunkedDownloader.downloadOne(
                song: song,
                outDir: cacheDir,
                nameOrder: order,
                lyricMode: lmode,
                wantLyric: wantLyric,
                lyricOnly: false,
                wantCover: false,
                wantEmbed: false,
                control: ctrl,
                onResolving: {
                    Task { @MainActor [weak self] in
                        guard let self, self.streamToken == token else { return }
                        self.streamHintText = "边下边播 · 取直链中…"
                    }
                },
                onStart: { expected, path in
                    Task { @MainActor [weak self] in
                        guard let self, self.streamToken == token else { return }
                        self.streamPath = path
                        if expected > 0 { self.streamTotal = expected }
                        self.streamHintText = "边下边播 · 正在缓冲…"
                    }
                },
                onProgress: { got, total, path in
                    Task { @MainActor [weak self] in
                        guard let self, self.streamToken == token else { return }
                        self.streamPath = path
                        self.streamGot = got
                        if total > 0 { self.streamTotal = total }
                        self.bufferRatio = self.streamTotal > 0 ? min(Double(got) / Double(self.streamTotal), 1.0) : 0
                        let pct = Int((self.bufferRatio * 100).rounded())
                        if self.isBuffering {
                            self.streamHintText = "边下边播 · 缓冲 \(pct)%"
                        } else {
                            self.streamHintText = "边下边播 · 已缓存 \(pct)%"
                        }
                        self.tryOpenOrResumeStream()
                    }
                },
                onLyricDone: { _, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.streamToken == token, let cur = self.currentItem else { return }
                        self.loadLyricsIfAvailable(for: cur)
                    }
                }
            )

            Task { @MainActor [weak self] in
                guard let self, self.streamToken == token else { return }
                if result.cancelled { return }
                if result.success {
                    self.streamDone = true
                    self.streamPath = result.finalPath
                    self.streamGot = result.finalBytes
                    self.streamTotal = max(result.totalBytes, result.finalBytes)
                    self.bufferRatio = 1.0
                    self.streamHintText = ""
                    if self.queue.indices.contains(self.currentIndex) {
                        self.queue[self.currentIndex].localPath = result.finalPath
                    }
                    self.currentLocalPath = result.finalPath
                    // If sound wasn't opened or was built on partial bytes, rebuild seamlessly
                    if !self.streamOpened || self.streamBuiltBytes < self.streamGot {
                        let keepPos = self.position
                        self.rebuildStreamPlayer(path: result.finalPath, seekTo: keepPos)
                    }
                    if let cur = self.currentItem {
                        self.loadLyricsIfAvailable(for: cur)
                    }
                } else {
                    self.isBuffering = false
                    self.isPlaying = false
                    self.streamHintText = ""
                    self.errorMessage = result.errorReason.isEmpty ? "边下边播失败" : result.errorReason
                }
            }
        }
    }

    private func tryOpenOrResumeStream() {
        guard isStreaming, !streamPath.isEmpty, FileManager.default.fileExists(atPath: streamPath) else { return }
        if !streamOpened {
            // Wait for at least ~256KB before first playback (or smaller if done)
            guard streamGot >= 262_144 || streamDone else { return }
            rebuildStreamPlayer(path: streamPath, seekTo: 0)
            return
        }
        if isBuffering {
            if waitForSeek && streamTotal > 0 && duration > 0 {
                let availSec = Double(streamGot) / Double(streamTotal) * duration
                if availSec >= waitTargetPos + 1.5 || streamDone {
                    waitForSeek = false
                    rebuildStreamPlayer(path: streamPath, seekTo: waitTargetPos)
                }
            } else if streamGot > streamBuiltBytes + 196_608 || streamDone {
                rebuildStreamPlayer(path: streamPath, seekTo: position)
            }
        }
    }

    private func rebuildStreamPlayer(path: String, seekTo: Double) {
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            newPlayer.delegate = self
            newPlayer.volume = isMuted ? 0 : Float(max(0, min(1, volume)))
            newPlayer.prepareToPlay()
            if seekTo > 0 && seekTo < newPlayer.duration {
                newPlayer.currentTime = seekTo
            }
            if isPlaying {
                newPlayer.play()
            }
            player = newPlayer
            streamOpened = true
            streamBuiltBytes = streamGot
            isBuffering = false
            if newPlayer.duration > 0 {
                // Keep declared duration if partial file reports shorter duration
                if streamDone || duration <= 0 || newPlayer.duration > duration {
                    duration = newPlayer.duration
                }
            }
            position = newPlayer.currentTime
            errorMessage = ""
            if streamDone {
                streamHintText = ""
            }
        } catch {
            // Wait for more bytes to accumulate before retrying
            if streamDone {
                errorMessage = "解码失败：\(error.localizedDescription)"
                isPlaying = false
                isBuffering = false
            }
        }
    }

    // MARK: - Cover & Lyrics Loading

    private func loadCover(for item: QueueItem) {
        currentCover = nil
        // 1. Check local sidecar .jpg
        let localDir = !item.localPath.isEmpty
            ? URL(fileURLWithPath: item.localPath).deletingLastPathComponent().path
            : (getSettings?().effectiveOutDir ?? "")
        if !localDir.isEmpty {
            let covPath = (localDir as NSString).appendingPathComponent("\(item.tag).jpg")
            if let img = NSImage(contentsOfFile: covPath) {
                currentCover = img
                return
            }
        }
        // 2. Fetch remotely
        let song = item.song
        guard song.src != "local" else { return }
        let idx = currentIndex
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let urlStr = MusicEngine.coverURL(for: song)
            guard !urlStr.isEmpty else { return }
            var hdrs: [String: String] = ["Accept": "*/*"]
            if song.sourceID == .netease { hdrs["Referer"] = "https://music.163.com/" }
            else if song.sourceID == .kuwo { hdrs["Referer"] = "https://www.kuwo.cn/" }
            else if song.sourceID == .qq { hdrs["Referer"] = "https://y.qq.com/" }
            let resp = HTTPClient.syncGet(urlStr, headers: hdrs, timeout: 10)
            guard resp.ok, let img = NSImage(data: resp.data) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.currentIndex == idx else { return }
                self.currentCover = img
            }
        }
    }

    func fetchCurrentLyricNow() {
        guard let item = currentItem, item.song.src != "local" else { return }
        let settings = getSettings?() ?? SettingsStore.load()
        let outDir = settings.effectiveOutDir
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        let target = (outDir as NSString).appendingPathComponent("\(item.tag).lrc")
        let song = item.song
        let mode = settings.lyricModeEnum
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let n = MusicEngine.saveLyric(for: song, targetPath: target, mode: mode)
            if n > 0 {
                Task { @MainActor [weak self] in
                    guard let self, let cur = self.currentItem, cur.id == item.id else { return }
                    self.lastLyricMtime = nil
                    self.loadLyricsIfAvailable(for: cur)
                }
            }
        }
    }

    func loadLyricsIfAvailable(for item: QueueItem) {
        let settings = getSettings?() ?? SettingsStore.load()
        var candidates: [String] = []
        if !item.localPath.isEmpty {
            let stem = Parsing.stripExt(item.localPath)
            candidates.append(stem + ".lrcx")
            candidates.append(stem + ".lrc")
        }
        let manual = settings.effectiveOutDir
        let cache = settings.effectiveCacheDir
        candidates.append((manual as NSString).appendingPathComponent("\(item.tag).lrcx"))
        candidates.append((manual as NSString).appendingPathComponent("\(item.tag).lrc"))
        candidates.append((cache as NSString).appendingPathComponent("\(item.tag).lrcx"))
        candidates.append((cache as NSString).appendingPathComponent("\(item.tag).lrc"))

        let fm = FileManager.default
        guard let hit = candidates.first(where: { fm.fileExists(atPath: $0) }) else {
            return
        }
        let attrs = try? fm.attributesOfItem(atPath: hit)
        let mtime = attrs?[.modificationDate] as? Date
        let sz = (attrs?[.size] as? Int) ?? -1
        if hit == lastLyricFile && mtime == lastLyricMtime && sz == lastLyricSize {
            return
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: hit)),
              let text = String(data: data, encoding: .utf8) ?? CryptoUtils.decodeGB18030(data) else {
            return
        }
        lastLyricFile = hit
        lastLyricMtime = mtime
        lastLyricSize = sz
        lyricDoc = LrcParser.parse(text)
        updateLyricPosition()
    }

    // MARK: - Periodic Tick

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func tick() {
        if let p = player {
            if isPlaying && !isBuffering {
                position = p.currentTime
                if !isStreaming && p.duration > 0 {
                    duration = p.duration
                }
            }
            updateLyricPosition()
        }
        // Check if late-arriving lyric file appeared
        if let item = currentItem, lyricDoc.isEmpty {
            loadLyricsIfAvailable(for: item)
        }
    }

    private func updateLyricPosition() {
        let p = position - lyricShift
        let idx = LrcParser.indexAt(lyricDoc, time: p)
        if idx != currentLyricIndex {
            currentLyricIndex = idx
        }
        let stage = LrcParser.stageHint(position: p, doc: lyricDoc, currentIndex: idx)
        if stage != lyricStageText {
            lyricStageText = stage
        }
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.isStreaming && (!self.streamDone || self.streamBuiltBytes < self.streamGot) {
                // Reached end of partial buffer, wait or rebuild
                if self.streamDone && !self.streamPath.isEmpty {
                    self.rebuildStreamPlayer(path: self.streamPath, seekTo: self.position)
                } else {
                    self.isBuffering = true
                    self.streamHintText = "等待缓冲…"
                }
                return
            }
            self.handleTrackEnded()
        }
    }

    private func handleTrackEnded() {
        guard !queue.isEmpty else {
            isPlaying = false
            return
        }
        switch loopMode {
        case .one:
            playIndex(currentIndex)
        case .all:
            next()
        case .off:
            if currentIndex + 1 < queue.count {
                next()
            } else {
                isPlaying = false
                position = duration
            }
        }
    }
}
