import Foundation

enum NeteaseSource {
    static let base = "https://music.163.com"
    static let searchPath = "/weapi/search/get?csrf_token="
    static let urlPath = "/weapi/song/enhance/player/url/v1?csrf_token="
    static let lyricPath = "/weapi/song/lyric?csrf_token="
    static let level = "exhigh"
    static let bom = "\u{FEFF}"

    static let headers: [String: String] = [
        "Referer": "\(base)/",
        "Content-Type": "application/x-www-form-urlencoded"
    ]

    static func coverWithSize(_ pic: String, size: Int = 500) -> String {
        guard !pic.isEmpty else { return "" }
        let n = max(size, 64)
        let baseStr = pic.split(separator: "?", maxSplits: 1).first.map(String.init) ?? pic
        return "\(baseStr)?param=\(n)y\(n)"
    }

    static func search(keyword: String, limit: Int) -> [SongRow] {
        let obj: [String: Any] = ["s": keyword, "type": "1", "limit": String(limit), "offset": "0"]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: obj),
              let payloadStr = String(data: payloadData, encoding: .utf8) else { return [] }
        let resp = HTTPClient.syncPost(base + searchPath, body: NeteaseCrypto.weapiBody(payloadStr), headers: headers, timeout: 20)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("code", -1) == 200,
              let songs = root.dict("result")?.array("songs") else {
            return []
        }
        var rows: [SongRow] = []
        var ids: [String] = []
        for it in songs {
            guard let d = it as? [String: Any] else { continue }
            let sid = d.intVal("id", 0)
            guard sid != 0 else { continue }
            let sidStr = String(sid)
            let ars = d.array("artists") ?? d.array("ar") ?? []
            let artist = ars.compactMap { ($0 as? [String: Any])?.str("name") }.filter { !$0.isEmpty }.joined(separator: "/")
            let al = d.dict("album") ?? d.dict("al")
            let album = al?.str("name") ?? ""
            let ms = d.intVal("duration", 0) != 0 ? d.intVal("duration", 0) : d.intVal("dt", 0)
            rows.append(SongRow(
                id: sidStr,
                name: d.str("name"),
                artist: artist,
                album: album,
                durationSeconds: ms / 1000,
                src: "netease"
            ))
            ids.append(sidStr)
        }
        guard !rows.isEmpty else { return rows }

        let covers = batchCovers(ids: ids)
        let sizes = batchSizes(ids: ids)
        for i in rows.indices {
            let sid = rows[i].id
            if let cov = covers[sid] { rows[i].cover = cov }
            if let sz = sizes[sid], sz > 0 {
                rows[i].ext = "mp3"
                rows[i].sizeText = Parsing.formatSize(sz)
                rows[i].bytes = sz
            }
        }
        return rows
    }

    static func probeRow(_ row: inout SongRow, timeout: TimeInterval = 8) {
        if let tp = ThirdPartyResolver.resolve(src: "netease", songID: row.id, timeout: timeout) {
            if row.bytes > 0 && !row.ext.isEmpty {
                let isUpgrade = tp.ext == "flac" && row.ext != "flac"
                if !isUpgrade && tp.bytes <= row.bytes { return }
            }
            row.ext = tp.ext
            if tp.bytes > 0 {
                row.sizeText = Parsing.formatSize(tp.bytes)
                row.bytes = tp.bytes
            }
            row.url = tp.url
        }
    }

    static func batchSizes(ids: [String]) -> [String: Int] {
        guard !ids.isEmpty else { return [:] }
        let payload = "{\"ids\":\"[\(ids.joined(separator: ","))]\",\"level\":\"\(level)\",\"encodeType\":\"mp3\"}"
        let resp = HTTPClient.syncPost(base + urlPath, body: NeteaseCrypto.weapiBody(payload), headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let dataArr = root.array("data") else { return [:] }
        var out: [String: Int] = [:]
        for it in dataArr {
            guard let d = it as? [String: Any] else { continue }
            let sid = String(d.intVal("id", 0))
            let sz = d.intVal("size", 0)
            if sid != "0" && sz > 0 { out[sid] = sz }
        }
        return out
    }

    static func batchCovers(ids: [String]) -> [String: String] {
        guard !ids.isEmpty else { return [:] }
        let cj = "[" + ids.map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
        let q = Parsing.buildQuery(["c": cj])
        let resp = HTTPClient.syncGet("\(base)/api/v3/song/detail?\(q)", headers: headers, timeout: 12)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let songs = root.array("songs") else { return [:] }
        var out: [String: String] = [:]
        for it in songs {
            guard let d = it as? [String: Any] else { continue }
            let sid = String(d.intVal("id", 0))
            let pic = d.dict("al")?.str("picUrl") ?? d.dict("album")?.str("picUrl") ?? ""
            if sid != "0" && !pic.isEmpty {
                out[sid] = coverWithSize(pic, size: 500)
            }
        }
        return out
    }

    static func coverURL(songID: String) -> String {
        guard !songID.isEmpty else { return "" }
        return batchCovers(ids: [songID])[songID] ?? ""
    }

    static func getDirectURL(songID: String) -> String {
        let payload = "{\"ids\":\"[\(songID)]\",\"level\":\"\(level)\",\"encodeType\":\"mp3\"}"
        let resp = HTTPClient.syncPost(base + urlPath, body: NeteaseCrypto.weapiBody(payload), headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let dataArr = root.array("data") else { return "" }
        for it in dataArr {
            guard let d = it as? [String: Any] else { continue }
            if String(d.intVal("id", 0)) == songID {
                return d.str("url")
            }
        }
        return ""
    }

    // MARK: - Lyrics

    private static func tagOf(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { return "" }
        let tag = String(trimmed[...close])
        guard tag.count >= 6, tag.contains(":") else { return "" }
        let inner = tag.dropFirst().dropLast()
        if inner.allSatisfy({ $0 == ":" || $0 == "." || ($0 >= "0" && $0 <= "9") }) {
            return tag
        }
        return ""
    }

    static func mergeTranslation(lrc: String, tlyric: String) -> String {
        guard !tlyric.isEmpty else { return lrc }
        var trans: [String: String] = [:]
        for raw in tlyric.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let tag = tagOf(line)
            guard !tag.isEmpty, let r = line.range(of: tag) else { continue }
            let text = String(line[r.upperBound...])
            if !text.isEmpty { trans[tag] = text }
        }
        guard !trans.isEmpty else { return lrc }
        var out = ""
        for raw in lrc.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            guard !line.isEmpty else { continue }
            out += line + "\r\n"
            let tag = tagOf(line)
            if !tag.isEmpty, let tv = trans[tag] {
                out += tag + tv + "\r\n"
            }
        }
        return out
    }

    static func composeLrc(lrc: String, tlyric: String, mode: LyricMode) -> String {
        guard !lrc.isEmpty else { return "" }
        func toCRLF(_ s: String) -> String {
            s.split(whereSeparator: \.isNewline).filter { !$0.isEmpty }.map(String.init).joined(separator: "\r\n") + "\r\n"
        }
        if mode == .orig || tlyric.isEmpty { return toCRLF(lrc) }
        if mode == .trans { return toCRLF(tlyric) }
        return mergeTranslation(lrc: lrc, tlyric: tlyric)
    }

    static func fetchLyric(songID: String, mode: LyricMode) -> String {
        let payload = "{\"id\":\"\(songID)\",\"lv\":\"-1\",\"kv\":\"-1\",\"tv\":\"-1\",\"csrf_token\":\"\"}"
        let resp = HTTPClient.syncPost(base + lyricPath, body: NeteaseCrypto.weapiBody(payload), headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("code", -1) == 200 else { return "" }
        let lrc = root.dict("lrc")?.str("lyric").replacingOccurrences(of: "\r\n", with: "\n") ?? ""
        let tly = root.dict("tlyric")?.str("lyric").replacingOccurrences(of: "\r\n", with: "\n") ?? ""
        guard !lrc.isEmpty else { return "" }
        return bom + composeLrc(lrc: lrc, tlyric: tly, mode: mode)
    }

    static func saveLyric(songID: String, targetPath: String, mode: LyricMode) -> Int {
        let text = fetchLyric(songID: songID, mode: mode)
        guard !text.isEmpty else { return 0 }
        guard let data = text.data(using: .utf8) else { return 0 }
        do {
            try data.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
            return data.count
        } catch {
            return 0
        }
    }
}
