import Foundation

enum MusicEngine {
    static let probeConcurrency = 12
    static let probeBudgetSeconds: TimeInterval = 28

    static func searchSource(_ src: MusicSourceID, keyword: String, limit: Int) -> [SongRow] {
        switch src {
        case .kuwo: return KuwoSource.search(keyword: keyword, limit: limit)
        case .netease: return NeteaseSource.search(keyword: keyword, limit: limit)
        case .kugou: return KugouSource.search(keyword: keyword, limit: limit)
        case .qq: return QQSource.search(keyword: keyword, limit: limit)
        case .yinyueku: return YinyuekuSource.search(keyword: keyword, limit: limit)
        }
    }

    static func probeRow(_ row: inout SongRow) {
        // Exception: Netease unauthenticated search only returns 320k mp3; still probe jfjt for true FLAC
        if row.hasSize && row.sourceID != .netease { return }
        switch row.sourceID {
        case .netease: NeteaseSource.probeRow(&row, timeout: 8)
        case .qq: QQSource.probeRow(&row, timeout: 6)
        case .kugou: KugouSource.probeRow(&row, timeout: 6)
        case .yinyueku: YinyuekuSource.probeRow(&row, timeout: 25)
        case .kuwo: break
        }
    }

    /// Parallel round-robin probe with overall time budget
    static func probeRows(_ rows: [SongRow], budget: TimeInterval = probeBudgetSeconds) -> [SongRow] {
        guard !rows.isEmpty else { return rows }
        var result = rows
        let lock = NSLock()
        let deadline = Date().addingTimeInterval(budget)
        let indicesToProbe = rows.indices.filter {
            (!rows[$0].hasSize && rows[$0].sourceID != .kuwo) || rows[$0].sourceID == .netease
        }
        guard !indicesToProbe.isEmpty else { return result }

        let group = DispatchGroup()
        let queue = DispatchQueue(label: "lenomusic.probe", attributes: .concurrent)
        let workers = min(probeConcurrency, indicesToProbe.count)

        for w in 0..<workers {
            group.enter()
            queue.async {
                defer { group.leave() }
                var idx = w
                while idx < indicesToProbe.count {
                    if budget > 0 && Date() > deadline { break }
                    let rowIndex = indicesToProbe[idx]
                    var copy = rows[rowIndex]
                    probeRow(&copy)
                    lock.lock()
                    result[rowIndex] = copy
                    lock.unlock()
                    idx += workers
                }
            }
        }
        group.wait()
        return result
    }

    static func directURL(for song: SongRow) -> String {
        switch song.sourceID {
        case .kuwo: return KuwoSource.getDirectURL(songID: song.id)
        case .netease: return NeteaseSource.getDirectURL(songID: song.id)
        case .kugou: return KugouSource.getDirectURL(songID: song.id)
        case .qq: return QQSource.getDirectURL(songID: song.id)
        case .yinyueku: return YinyuekuSource.getDirectURL(songID: song.id)
        }
    }

    static func coverURL(for song: SongRow) -> String {
        if song.sourceID == .yinyueku {
            return YinyuekuSource.coverURL(songID: song.id)
        }
        if !song.cover.isEmpty { return song.cover }
        switch song.sourceID {
        case .kuwo: return KuwoSource.coverURL(songID: song.id)
        case .netease: return NeteaseSource.coverURL(songID: song.id)
        case .kugou: return KugouSource.coverURL(songID: song.id)
        default: return ""
        }
    }

    static func fetchCover(for song: SongRow, destPath: String) -> Bool {
        if Parsing.isImageFileValid(destPath) { return true }
        try? FileManager.default.removeItem(atPath: destPath)
        let link = coverURL(for: song)
        guard !link.isEmpty else { return false }
        var headers: [String: String] = ["Accept": "*/*"]
        if song.sourceID == .netease { headers["Referer"] = "https://music.163.com/" }
        else if song.sourceID == .qq { headers["Referer"] = "https://y.qq.com/" }
        else if song.sourceID == .kuwo { headers["Referer"] = "https://www.kuwo.cn/" }
        let resp = HTTPClient.syncGet(link, headers: headers, timeout: 15)
        guard resp.ok, Parsing.isImageValid(resp.data) else { return false }
        do {
            try resp.data.write(to: URL(fileURLWithPath: destPath), options: .atomic)
            return Parsing.isImageFileValid(destPath)
        } catch {
            return false
        }
    }

    static func saveLyric(for song: SongRow, targetPath: String, mode: LyricMode) -> Int {
        switch song.sourceID {
        case .kuwo: return KuwoSource.saveLyric(songID: song.id, targetPath: targetPath, mode: mode)
        case .netease: return NeteaseSource.saveLyric(songID: song.id, targetPath: targetPath, mode: mode)
        case .kugou: return KugouSource.saveLyric(song: song, targetPath: targetPath)
        case .qq: return QQSource.saveLyric(songID: song.id, targetPath: targetPath)
        case .yinyueku: return YinyuekuSource.saveLyric(songID: song.id, targetPath: targetPath)
        }
    }

    static func isLyricFilename(_ name: String) -> Bool {
        let low = name.lowercased()
        return low.hasSuffix(".lrc") || low.hasSuffix(".lrcx")
    }

    static func isAudioFilename(_ name: String) -> Bool {
        guard !name.hasPrefix("@") else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return ["mp3", "flac", "wav", "ogg", "m4a", "ape"].contains(ext)
    }

    private static func isTrialLocalFile(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let sz = attrs[.size] as? Int else { return false }
        return KuwoSource.isTrialPreviewSize(sz)
    }

    static func findLocal(for song: SongRow, in dir: String, order: NameOrder) -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir),
              let names = try? fm.contentsOfDirectory(atPath: dir) else { return "" }
        let base = song.baseName(order: order)
        guard !base.isEmpty else { return "" }
        for nm in names {
            if nm.hasPrefix("@") || !isAudioFilename(nm) { continue }
            if nm.count > base.count + 1 && nm.hasPrefix(base + ".") {
                let full = (dir as NSString).appendingPathComponent(nm)
                if fm.fileExists(atPath: full) && !isTrialLocalFile(full) {
                    return full
                }
            }
        }
        return ""
    }

    static func resolveLocals(rows: [SongRow], manualDir: String, cacheDir: String, order: NameOrder) -> [String] {
        let fm = FileManager.default
        func listDir(_ d: String) -> [String] {
            guard fm.fileExists(atPath: d), let ls = try? fm.contentsOfDirectory(atPath: d) else { return [] }
            return ls.filter { !$0.hasPrefix("@") && isAudioFilename($0) }
        }
        let mNames = listDir(manualDir)
        let cNames = listDir(cacheDir)

        func match(_ base: String, in names: [String], dir: String) -> String {
            guard !base.isEmpty else { return "" }
            for nm in names where nm.count > base.count + 1 && nm.hasPrefix(base + ".") {
                let full = (dir as NSString).appendingPathComponent(nm)
                if fm.fileExists(atPath: full) && !isTrialLocalFile(full) { return full }
            }
            return ""
        }

        return rows.map { row in
            let base = row.baseName(order: order)
            let hit = match(base, in: mNames, dir: manualDir)
            return hit.isEmpty ? match(base, in: cNames, dir: cacheDir) : hit
        }
    }

    /// Split legacy tagged .lrc files into clean .lrc + sidecar .lrcx
    static func migrateTaggedLrc(in outDir: String) -> Int {
        let fm = FileManager.default
        guard !outDir.isEmpty, fm.fileExists(atPath: outDir),
              let names = try? fm.contentsOfDirectory(atPath: outDir) else { return 0 }
        var count = 0
        for nm in names where nm.lowercased().hasSuffix(".lrc") {
            let p = (outDir as NSString).appendingPathComponent(nm)
            guard let text = try? String(contentsOfFile: p, encoding: .utf8),
                  text.contains("<") else { continue }
            let clean = KuwoSource.stripTagsText(text)
            guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let side = (outDir as NSString).appendingPathComponent(Parsing.stripExt(nm) + ".lrcx")
            if !fm.fileExists(atPath: side) {
                try? text.data(using: .utf8)?.write(to: URL(fileURLWithPath: side), options: .atomic)
            }
            do {
                try clean.data(using: .utf8)?.write(to: URL(fileURLWithPath: p), options: .atomic)
                count += 1
            } catch {
                continue
            }
        }
        return count
    }

    static func scanDownloadedFiles(in dir: String) -> [DownloadedFileItem] {
        let fm = FileManager.default
        guard !dir.isEmpty, fm.fileExists(atPath: dir),
              let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var items: [DownloadedFileItem] = []
        for nm in names where isAudioFilename(nm) {
            let full = (dir as NSString).appendingPathComponent(nm)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue else { continue }
            let attrs = try? fm.attributesOfItem(atPath: full)
            let sz = (attrs?[.size] as? Int) ?? 0
            let mod = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            items.append(DownloadedFileItem(name: nm, path: full, sizeBytes: sz, modifiedAt: mod))
        }
        return items.sorted { $0.modifiedAt > $1.modifiedAt }
    }
}
