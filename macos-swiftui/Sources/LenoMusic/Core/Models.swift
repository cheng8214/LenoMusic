import Foundation

// MARK: - Music Source Enum

enum MusicSourceID: String, CaseIterable, Identifiable, Codable {
    case kuwo = "kuwo"
    case netease = "netease"
    case kugou = "kugou"
    case qq = "qq"
    case yinyueku = "yinyueku"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .kuwo: return "酷我"
        case .netease: return "网易云"
        case .kugou: return "酷狗"
        case .qq: return "QQ音乐"
        case .yinyueku: return "音乐库"
        }
    }

    var descriptionText: String {
        switch self {
        case .kuwo: return "官方 mobi.s 取链（签名通道 + DES 兜底）+ 第三方兜底"
        case .netease: return "weapi（AES×2 + RSA）；未登录 320k mp3，无损走第三方聚合"
        case .kugou: return "移动端搜索 + Web 母带升级 + CDN 免签名取链"
        case .qq: return "官方 musicu.fcg（QIMEI36）+ 第三方母带聚合"
        case .yinyueku: return "聚合站 api.php（免登录免签名）；需逐首探体积"
        }
    }
}

// MARK: - Song Row

struct SongRow: Identifiable, Hashable {
    var id: String = ""
    var name: String = ""
    var artist: String = ""
    var album: String = ""
    var durationSeconds: Int = 0
    var ext: String = ""
    var sizeText: String = ""
    var bytes: Int = 0
    var src: String = "kuwo"
    var url: String = ""
    var cover: String = ""

    /// Unique UI identity combining source + song id + name/artist to avoid collisions across sources
    var uniqueKey: String {
        "\(src)::\(id)::\(name)::\(artist)::\(album)"
    }

    var sourceID: MusicSourceID {
        MusicSourceID(rawValue: src) ?? .kuwo
    }

    var sourceName: String {
        sourceID.displayName
    }

    var displayLabel: String {
        "\(name) - \(artist)"
    }

    var durationText: String {
        Parsing.formatDuration(durationSeconds)
    }

    var hasSize: Bool {
        !sizeText.isEmpty && bytes > 0
    }

    var isTrialClip: Bool {
        guard durationSeconds >= 60, bytes > 0 else { return false }
        let e = ext.lowercased()
        let minBps = (e == "flac" || e == "wav" || e == "ape") ? 20_000 : 5_500
        return bytes < durationSeconds * minBps
    }

    var isDownloadable: Bool {
        hasSize && !isTrialClip
    }

    func baseName(order: NameOrder) -> String {
        let raw: String
        switch order {
        case .artistName:
            raw = "\(artist) - \(name)"
        case .nameArtist:
            raw = "\(name) - \(artist)"
        }
        return Parsing.sanitizeFilename(raw)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(uniqueKey)
    }

    static func == (lhs: SongRow, rhs: SongRow) -> Bool {
        lhs.uniqueKey == rhs.uniqueKey && lhs.ext == rhs.ext && lhs.bytes == rhs.bytes && lhs.url == rhs.url && lhs.cover == rhs.cover
    }
}

// MARK: - Settings

enum NameOrder: String, Codable, CaseIterable {
    case nameArtist = "name_artist"
    case artistName = "artist_name"

    var displayName: String {
        switch self {
        case .nameArtist: return "歌名 - 歌手"
        case .artistName: return "歌手 - 歌名"
        }
    }
}

enum LyricMode: String, Codable, CaseIterable {
    case both = "both"
    case orig = "orig"
    case trans = "trans"

    var displayName: String {
        switch self {
        case .both: return "双语（原文 + 译文）"
        case .orig: return "只要原文"
        case .trans: return "只要译文"
        }
    }
}

enum LoopMode: Int, Codable, CaseIterable {
    case off = 0
    case all = 1
    case one = 2

    var displayName: String {
        switch self {
        case .off: return "顺序播放"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }

    var symbolName: String {
        switch self {
        case .off: return "arrow.right.to.line"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    func next() -> LoopMode {
        LoopMode(rawValue: (rawValue + 1) % 3) ?? .all
    }
}

struct AppSettings: Codable, Equatable {
    static let workersMin = 1
    static let workersMax = 16
    static let limitMin = 5
    static let limitMax = 50
    static let limitDefault = 20
    static let volumeMin = 0
    static let volumeMax = 100
    static let volumeDefault = 80
    static let fontMin = 80
    static let fontMax = 120
    static let fontDefault = 100
    static let winWMin = 820
    static let winHMin = 520
    static let winWDefault = 1080
    static let winHDefault = 700

    var version: Int = 1
    var workers: Int = 4
    var lyric: Bool = true
    var limit: Int = 20
    var sources: [String] = MusicSourceID.allCases.map(\.rawValue)
    var sourcesSet: Bool = false
    var volume: Int = 80
    var loop: Int = 1
    var outdir: String = ""
    var fmt: String = ""
    var winW: Int = 0
    var winH: Int = 0
    var cachedir: String = ""
    var nameorder: String = NameOrder.nameArtist.rawValue
    var fontscale: Int = 100
    var lyricmode: String = LyricMode.both.rawValue
    var cover: Bool = true
    var embed: Bool = false
    var trayEnabled: Bool = true
    var closeToTray: Bool = true
    var instantSearch: Bool = false

    var nameOrderEnum: NameOrder {
        get { NameOrder(rawValue: nameorder) ?? .nameArtist }
        set { nameorder = newValue.rawValue }
    }

    var lyricModeEnum: LyricMode {
        get { LyricMode(rawValue: lyricmode) ?? .both }
        set { lyricmode = newValue.rawValue }
    }

    var loopModeEnum: LoopMode {
        get { LoopMode(rawValue: loop) ?? .all }
        set { loop = newValue.rawValue }
    }

    var fontScaleFactor: CGFloat {
        CGFloat(clamped().fontscale) / 100.0
    }

    var effectiveOutDir: String {
        if !outdir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return outdir
        }
        let musicURL = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
        let base = musicURL?.appendingPathComponent("LenoMusic", isDirectory: true).path
            ?? (NSHomeDirectory() + "/Music/LenoMusic")
        return base
    }

    var defaultCacheDir: String {
        (effectiveOutDir as NSString).appendingPathComponent("试听缓存")
    }

    var effectiveCacheDir: String {
        let trimmed = cachedir.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultCacheDir : trimmed
    }

    func clamped() -> AppSettings {
        var s = self
        s.workers = min(max(s.workers, Self.workersMin), Self.workersMax)
        s.limit = min(max(s.limit, Self.limitMin), Self.limitMax)
        s.volume = min(max(s.volume, Self.volumeMin), Self.volumeMax)
        s.loop = min(max(s.loop, 0), 2)
        s.fontscale = min(max(s.fontscale, Self.fontMin), Self.fontMax)
        if s.winW > 0 { s.winW = min(max(s.winW, Self.winWMin), 10000) }
        if s.winH > 0 { s.winH = min(max(s.winH, Self.winHMin), 10000) }
        if s.nameorder != NameOrder.artistName.rawValue { s.nameorder = NameOrder.nameArtist.rawValue }
        if s.lyricmode != LyricMode.orig.rawValue && s.lyricmode != LyricMode.trans.rawValue {
            s.lyricmode = LyricMode.both.rawValue
        }
        return s
    }
}

// MARK: - Download Task & History

enum DownloadStatus: Equatable {
    case waiting
    case resolving
    case downloading
    case paused
    case completed(lyricBytes: Int)
    case failed(reason: String)
    case cancelled

    var isFinished: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        default: return false
        }
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var displayText: String {
        switch self {
        case .waiting: return "等待中"
        case .resolving: return "取直链…"
        case .downloading: return "下载中…"
        case .paused: return "已暂停"
        case .completed(let lb):
            if lb > 0 { return "完成 +歌词 \(Parsing.formatSize(lb))" }
            return "完成"
        case .failed(let reason): return "失败：\(reason)"
        case .cancelled: return "已取消"
        }
    }
}

struct DownloadTaskItem: Identifiable {
    let id = UUID()
    var song: SongRow
    var lyricOnly: Bool = false
    var gotBytes: Int = 0
    var expectedBytes: Int = 0
    var status: DownloadStatus = .waiting
    var filePath: String = ""
    var lyricBytes: Int = 0

    var progress: Double {
        if lyricOnly {
            return status.isFinished ? 1.0 : 0.0
        }
        if status.isCompleted { return 1.0 }
        guard expectedBytes > 0, gotBytes > 0 else { return 0.0 }
        return min(Double(gotBytes) / Double(expectedBytes), 1.0)
    }

    var percentInt: Int {
        Int((progress * 100.0).rounded())
    }
}

struct HistoryItem: Identifiable, Equatable {
    let id = UUID()
    var label: String
    var ext: String
    var sizeText: String
    var status: String
    var path: String
    var timestamp: Int

    var timeText: String {
        guard timestamp > 0 else { return "" }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    func toArray() -> [String] {
        [label, ext, sizeText, status, path, String(timestamp)]
    }

    static func fromArray(_ arr: [Any]) -> HistoryItem {
        func str(_ i: Int) -> String {
            i < arr.count ? String(describing: arr[i]) : ""
        }
        return HistoryItem(
            label: str(0),
            ext: str(1),
            sizeText: str(2),
            status: str(3),
            path: str(4),
            timestamp: Int(str(5)) ?? 0
        )
    }
}

struct DownloadedFileItem: Identifiable, Equatable {
    var id: String { path }
    var name: String
    var path: String
    var sizeBytes: Int
    var modifiedAt: Date

    var sizeText: String {
        Parsing.formatSize(sizeBytes)
    }

    var modifiedText: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: modifiedAt)
    }
}

// MARK: - Lyrics Models

struct WordTiming: Equatable {
    var start: Double
    var end: Double
}

struct LrcLine: Identifiable, Equatable {
    let id: Int
    var time: Double        // -1.0 means untimed plain text
    var text: String
    var words: [WordTiming] = []
}

struct LrcDocument: Equatable {
    var lines: [LrcLine] = []
    var untimed: Bool = false

    var isEmpty: Bool { lines.isEmpty }
}

// MARK: - Playback Queue Item

struct QueueItem: Identifiable, Equatable {
    let id = UUID()
    var song: SongRow
    var label: String
    var tag: String
    var localPath: String
}
