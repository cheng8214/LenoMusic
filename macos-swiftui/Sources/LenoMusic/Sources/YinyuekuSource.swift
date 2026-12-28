import Foundation

enum YinyuekuSource {
    static let api = "http://yinyueku.cn/api.php"
    static let headers = ["Content-Type": "application/x-www-form-urlencoded"]
    static let bom = "\u{FEFF}"

    static func makeID(usrc: String, sid: String, sign: String, lyricID: String, picID: String = "") -> String {
        let base = "\(usrc)#\(sid)#\(sign)#\(lyricID)"
        return picID.isEmpty ? base : "\(base)#\(picID)"
    }

    static func parseID(_ songID: String) -> (usrc: String, sid: String, sign: String, lyricID: String, picID: String) {
        let parts = songID.split(separator: "#", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        func at(_ i: Int) -> String { i < parts.count ? parts[i] : "" }
        return (at(0), at(1), at(2), at(3), at(4))
    }

    static func search(keyword: String, limit: Int) -> [SongRow] {
        let body = Parsing.formEncode([
            "types": "search", "count": String(limit), "pages": "1", "name": keyword
        ])
        let resp = HTTPClient.syncPost(api, body: body, headers: headers, timeout: 35)
        guard resp.ok,
              let arr = try? JSONSerialization.jsonObject(with: resp.data) as? [Any] else { return [] }
        var rows: [SongRow] = []
        for it in arr {
            guard let s = it as? [String: Any] else { continue }
            let sid = s.str("id")
            let usrc = s.str("source")
            guard !sid.isEmpty, !usrc.isEmpty else { continue }
            let sign = s.str("sign")
            var lyricID = s.str("lyric_id")
            if lyricID.isEmpty { lyricID = sid }
            let picID = s.str("pic_id")
            let artist = (s.array("artist") ?? []).map { String(describing: $0) }.filter { !$0.isEmpty }.joined(separator: "/")
            rows.append(SongRow(
                id: makeID(usrc: usrc, sid: sid, sign: sign, lyricID: lyricID, picID: picID),
                name: s.str("name"),
                artist: artist,
                album: s.str("album"),
                durationSeconds: 0,
                src: "yinyueku"
            ))
        }
        return rows
    }

    static func probeRow(_ row: inout SongRow, timeout: TimeInterval = 25) {
        guard row.ext.isEmpty else { return }
        let link = getDirectURL(songID: row.id, timeout: timeout)
        guard !link.isEmpty else { return }
        row.url = link
        let ext = Parsing.extFromURL(link)
        if !ext.isEmpty { row.ext = ext }
        let n = ThirdPartyResolver.remoteLen(link, timeout: 8)
        if n > 0 {
            row.bytes = n
            row.sizeText = Parsing.formatSize(n)
        }
    }

    static func getDirectURL(songID: String, timeout: TimeInterval = 25) -> String {
        let p = parseID(songID)
        guard !p.usrc.isEmpty, !p.sid.isEmpty else { return "" }
        let body = Parsing.formEncode([
            "types": "url", "id": p.sid, "source": p.usrc, "sign": p.sign
        ])
        let resp = HTTPClient.syncPost(api, body: body, headers: headers, timeout: timeout)
        guard resp.ok else { return "" }
        if let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] {
            let link = root.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
            return link.hasPrefix("http") ? link : ""
        }
        let raw = resp.bodyString.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.hasPrefix("http") ? raw : ""
    }

    static func coverURL(songID: String) -> String {
        let p = parseID(songID)
        guard !p.usrc.isEmpty, !p.sid.isEmpty, !p.sign.isEmpty, !p.picID.isEmpty else { return "" }
        let body = Parsing.formEncode([
            "types": "pic", "id": p.picID, "source": p.usrc, "song": p.sid, "sign": p.sign
        ])
        let resp = HTTPClient.syncPost(api, body: body, headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else { return "" }
        let link = root.str("url")
        guard !link.isEmpty else { return "" }
        let baseStr = link.split(separator: "?", maxSplits: 1).first.map(String.init) ?? link
        return "\(baseStr)?param=500y500"
    }

    static func saveLyric(songID: String, targetPath: String) -> Int {
        let p = parseID(songID)
        let lid = p.lyricID.isEmpty ? p.sid : p.lyricID
        guard !p.usrc.isEmpty, !lid.isEmpty else { return 0 }
        let body = Parsing.formEncode([
            "types": "lyric", "id": lid, "source": p.usrc, "song": p.sid, "sign": p.sign
        ])
        let resp = HTTPClient.syncPost(api, body: body, headers: headers, timeout: 20)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else { return 0 }
        let lrc = root.str("lyric").replacingOccurrences(of: "\r\n", with: "\n")
        let tly = root.str("tlyric").replacingOccurrences(of: "\r\n", with: "\n")
        guard !lrc.isEmpty else { return 0 }
        let merged = bom + NeteaseSource.mergeTranslation(lrc: lrc, tlyric: tly)
        guard let data = merged.data(using: .utf8) else { return 0 }
        do {
            try data.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
            return data.count
        } catch {
            return 0
        }
    }
}
