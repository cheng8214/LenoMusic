import Foundation

enum SettingsStore {
    static var appDir: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path
            ?? (NSHomeDirectory() + "/Library/Application Support")
        return (base as NSString).appendingPathComponent("LenoMusicDl")
    }

    static var storePath: String {
        (appDir as NSString).appendingPathComponent("settings.json")
    }

    static func load() -> AppSettings {
        var s = AppSettings()
        let path = storePath
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return s
        }
        if let v = obj["workers"] as? Int { s.workers = v }
        if let v = obj["lyric"] as? Bool { s.lyric = v }
        if let v = obj["limit"] as? Int { s.limit = v }
        if let arr = obj["sources"] as? [Any] {
            s.sources = arr.map { String(describing: $0) }.filter { !$0.isEmpty }
        }
        if let v = obj["sourcesSet"] as? Bool { s.sourcesSet = v }
        if let v = obj["volume"] as? Int { s.volume = v }
        if let v = obj["loop"] as? Int { s.loop = v }
        if let v = obj["outdir"] as? String { s.outdir = v }
        if let v = obj["fmt"] as? String { s.fmt = v }
        if let v = obj["winW"] as? Int { s.winW = v }
        if let v = obj["winH"] as? Int { s.winH = v }
        if let v = obj["cachedir"] as? String { s.cachedir = v }
        if let v = obj["nameorder"] as? String { s.nameorder = v }
        if let v = obj["fontscale"] as? Int { s.fontscale = v }
        if let v = obj["lyricmode"] as? String { s.lyricmode = v }
        if let v = obj["cover"] as? Bool { s.cover = v }
        if let v = obj["embed"] as? Bool { s.embed = v }
        if let v = obj["trayEnabled"] as? Bool { s.trayEnabled = v }
        if let v = obj["closeToTray"] as? Bool { s.closeToTray = v }
        if let v = obj["instantSearch"] as? Bool { s.instantSearch = v }
        return s.clamped()
    }

    @discardableResult
    static func save(_ settings: AppSettings) -> Bool {
        let clamped = settings.clamped()
        do {
            try FileManager.default.createDirectory(atPath: appDir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(clamped)
            try data.write(to: URL(fileURLWithPath: storePath), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
