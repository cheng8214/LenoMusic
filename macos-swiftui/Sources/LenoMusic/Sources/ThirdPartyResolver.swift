import Foundation

enum ThirdPartyResolver {
    static let neteaseLevels = ["jymaster", "hires", "lossless", "exhigh", "standard"]
    static let qqQualities = [14, 13, 12, 11, 10, 9]
    static let kugouBrs = ["2000", "999000"]

    static let jfjtAPI = "https://dm.jfjt.cc/Song_V1"
    static let jfjtHeaders: [String: String] = [
        "Referer": "https://dm.jfjt.cc/",
        "Content-Type": "application/x-www-form-urlencoded"
    ]

    // QQ 直链聚合（无 cookie 完整 FLAC）
    static let qqDirectAPI = "http://music.xn--q35am7h.site/"
    static let qqDirectSource = "QQ音乐"

    // HYW 聚合（酷狗付费曲兜底；key 为上游公开共享卡密）
    static let hywAPI = "http://103.79.184.97/api/music/url"
    static let hywKey = "6C1F-53W0-GRKI-EVFG"

    private static let lock = NSLock()
    private static var _wyNoFlac = false
    private static var wyNoFlac: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _wyNoFlac }
        set { lock.lock(); defer { lock.unlock() }; _wyNoFlac = newValue }
    }

    struct ResolvedLink {
        var url: String
        var ext: String
        var bytes: Int
    }

    static func remoteLen(_ url: String, timeout: TimeInterval = 6) -> Int {
        let r1 = HTTPClient.syncHead(url, timeout: timeout)
        if r1.statusCode >= 200 && r1.statusCode < 300 {
            if let cl = Int(r1.header("content-length").trimmingCharacters(in: .whitespaces)), cl > 0 {
                return cl
            }
        }
        let r2 = HTTPClient.syncHead(url, headers: ["Range": "bytes=0-0"], timeout: timeout)
        if r2.statusCode == 206 {
            let t = Parsing.rangeTotal(r2.header("content-range"))
            if t > 0 { return t }
        } else if r2.statusCode == 200 {
            if let cl = Int(r2.header("content-length").trimmingCharacters(in: .whitespaces)), cl > 0 {
                return cl
            }
        }
        return 0
    }

    static func makePayload(_ link: String, size: Int) -> ResolvedLink {
        let finalSize = size > 0 ? size : remoteLen(link)
        return ResolvedLink(url: link, ext: Parsing.extFromURL(link), bytes: finalSize)
    }

    static func parseSizeText(_ raw: String) -> Int {
        let low = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !low.isEmpty else { return 0 }
        let unit: Double
        let numStr: String
        if low.hasSuffix("gb") { unit = 1_073_741_824; numStr = String(low.dropLast(2)) }
        else if low.hasSuffix("mb") { unit = 1_048_576; numStr = String(low.dropLast(2)) }
        else if low.hasSuffix("kb") { unit = 1_024; numStr = String(low.dropLast(2)) }
        else { unit = 1; numStr = low }
        guard let v = Double(numStr.trimmingCharacters(in: .whitespaces)), v > 0 else { return 0 }
        return Int(v * unit)
    }

    private static func jfjtURL(_ songID: String, timeout: TimeInterval = 8) -> ResolvedLink? {
        let body = "url=\(songID)&level=jymaster&type=json"
        let resp = HTTPClient.syncPost(jfjtAPI, body: body, headers: jfjtHeaders, timeout: timeout)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("status", -1) == 200,
              let d = root.dict("data") else { return nil }
        let link = d.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
        guard link.hasPrefix("http") else { return nil }
        let sz = parseSizeText(d.str("size"))
        return makePayload(link, size: sz)
    }

    static func neteaseURL(_ songID: String, timeout: TimeInterval = 8) -> ResolvedLink? {
        // 1. Primary: jfjt (true lossless FLAC, no daily quota)
        if let jf = jfjtURL(songID, timeout: timeout) {
            return jf
        }
        // 2. Fallback: qinglvai (kept in case it recovers)
        if !wyNoFlac {
            for lv in neteaseLevels {
                let api = "https://music.qinglvai.top/api/index.php?route=/music/url&id=\(songID)&level=\(lv)&use=play&source=netease"
                let resp = HTTPClient.syncGet(api, timeout: timeout)
                guard resp.ok,
                      let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else { continue }
                let code = root.intVal("code", -1)
                if code == 42903 {
                    wyNoFlac = true
                    break
                }
                if code != 0 { continue }
                if let song = root.dict("data")?.dict("song") {
                    let link = song.str("url")
                    if link.hasPrefix("http") {
                        return makePayload(link, size: song.intVal("size", 0))
                    }
                }
            }
        }
        // 3. Fallback: haitangw (may downgrade to mp3)
        let hapi = "https://musicapi.haitangw.net/music/wy.php?id=\(songID)&level=jymaster&type=json"
        let hresp = HTTPClient.syncGet(hapi, timeout: timeout)
        if hresp.ok,
           let root = try? JSONSerialization.jsonObject(with: hresp.data) as? [String: Any],
           let link = root.dict("data")?.str("url"),
           link.hasPrefix("http") {
            return makePayload(link, size: 0)
        }
        return nil
    }

    // MARK: - QQ V2 (api.vkeys.cn/v2/music/tencent)

    private static func vkeysDuration(_ raw: String) -> Int {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return 0 }
        if let m = t.firstIndex(of: "分") {
            let mins = Int(t[..<m].trimmingCharacters(in: .whitespaces)) ?? 0
            let sec = t[t.index(after: m)...].replacingOccurrences(of: "秒", with: "").trimmingCharacters(in: .whitespaces)
            return mins * 60 + (Int(sec) ?? 0)
        }
        if let c = t.firstIndex(of: ":") {
            let mins = Int(t[..<c].trimmingCharacters(in: .whitespaces)) ?? 0
            let sec = Int(t[t.index(after: c)...].trimmingCharacters(in: .whitespaces)) ?? 0
            return mins * 60 + sec
        }
        return Int(t) ?? 0
    }

    static func vkeysSearch(keyword: String, num: Int) -> [SongRow] {
        let q = Parsing.buildQuery(["word": keyword, "num": String(num)])
        let url = "https://api.vkeys.cn/v2/music/tencent?\(q)"
        let resp = HTTPClient.syncGet(url, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("code", -1) == 200,
              let arr = root.array("data") else { return [] }
        var rows: [SongRow] = []
        for it in arr {
            guard let s = it as? [String: Any] else { continue }
            let mid = s.str("mid")
            guard !mid.isEmpty else { continue }
            var artist = s.str("singer")
            if let sl = s.array("singer_list"), !sl.isEmpty {
                let joined = sl.compactMap { ($0 as? [String: Any])?.str("name") }.filter { !$0.isEmpty }.joined(separator: "/")
                if !joined.isEmpty { artist = joined }
            }
            let isFree = s.str("pay") == "免费"
            rows.append(SongRow(
                id: "\(mid)#\(isFree ? "M800" : "")",
                name: s.str("song"),
                artist: artist,
                album: s.str("album"),
                durationSeconds: vkeysDuration(s.str("interval")),
                ext: isFree ? "mp3" : "",
                sizeText: "",
                bytes: 0,
                src: "qq",
                url: "",
                cover: s.str("cover")
            ))
        }
        return rows
    }

    static func vkeysChoose(word: String, quality: Int = 10) -> (url: String, bytes: Int, mid: String)? {
        let q = Parsing.buildQuery(["word": word, "choose": "1", "quality": String(quality)])
        let url = "https://api.vkeys.cn/v2/music/tencent?\(q)"
        let resp = HTTPClient.syncGet(url, timeout: 12)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("code", -1) == 200,
              let d = root.dict("data") else { return nil }
        let link = d.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
        let qualityText = d.str("quality")
        guard link.hasPrefix("http"), qualityText != "音乐试听" else { return nil }
        return (link, parseSizeText(d.str("size")), d.str("mid"))
    }

    static func qqDirectURL(_ mid: String) -> String {
        let q = Parsing.buildQuery([
            "api": "get_song_with_source",
            "id": mid,
            "source": qqDirectSource
        ])
        return "\(qqDirectAPI)?\(q)"
    }

    static func parseQQDirect(_ data: Data) -> (url: String, size: Int, ext: String)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root.array("data") else { return nil }
        for it in arr {
            guard let d = it as? [String: Any] else { continue }
            guard d.str("type").lowercased() == "flac" else { continue }
            let link = d.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
            guard link.hasPrefix("http") else { continue }
            let sz = parseSizeText(d.str("size"))
            return (link, sz, Parsing.extFromURL(link))
        }
        return nil
    }

    static func hywURL(usrc: String, id: String, quality: String) -> String {
        let q = Parsing.buildQuery([
            "source": usrc,
            "songId": id,
            "quality": quality,
            "key": hywKey
        ])
        return "\(hywAPI)?\(q)"
    }

    static func parseHYW(_ data: Data) -> (url: String, size: Int)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root.intVal("code", -1) == 200,
              let d = root.dict("data") else { return nil }
        let link = d.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
        guard link.hasPrefix("http") else { return nil }
        return (link, parseSizeText(d.str("size")))
    }

    static func qqURL(_ mid: String, timeout: TimeInterval = 6) -> ResolvedLink? {
        // 1. QQ direct aggregator (full FLAC without cookie)
        let dResp = HTTPClient.syncGet(qqDirectURL(mid), timeout: timeout)
        if dResp.ok, let p0 = parseQQDirect(dResp.data) {
            return makePayload(p0.url, size: p0.size)
        }
        // 2. vkeys V3
        for q in qqQualities {
            let api = "https://api.vkeys.cn/music/tencent/song/link?mid=\(mid)&quality=\(q)"
            let resp = HTTPClient.syncGet(api, timeout: timeout)
            guard resp.ok,
                  let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let link = root.dict("data")?.str("url"),
                  link.hasPrefix("http") else { continue }
            return makePayload(link, size: 0)
        }
        // 3. baka meting
        let baka = "https://api.baka.plus/meting/?server=tencent&type=url&id=\(mid)&br=999000"
        let link2 = HTTPClient.redirectTarget(baka, timeout: timeout)
        if !link2.isEmpty {
            return makePayload(link2, size: 0)
        }
        return nil
    }

    static func kugouURL(_ hash: String, timeout: TimeInterval = 6) -> ResolvedLink? {
        // 1. baka meting
        for br in kugouBrs {
            let baka = "https://api.baka.plus/meting/?server=kugou&type=url&id=\(hash)&br=\(br)"
            let link = HTTPClient.redirectTarget(baka, timeout: timeout)
            if !link.isEmpty {
                return makePayload(link, size: 0)
            }
        }
        // 2. HYW fallback (full 320k mp3 for select paid tracks)
        let hResp = HTTPClient.syncGet(hywURL(usrc: "kg", id: hash, quality: "flac"), timeout: timeout)
        if hResp.ok, let p = parseHYW(hResp.data) {
            return makePayload(p.url, size: p.size)
        }
        return nil
    }

    static func resolve(src: String, songID: String, timeout: TimeInterval = 8) -> ResolvedLink? {
        guard !songID.isEmpty else { return nil }
        switch src {
        case "netease": return neteaseURL(songID, timeout: timeout)
        case "qq": return qqURL(songID, timeout: timeout)
        case "kugou": return kugouURL(songID, timeout: timeout)
        default: return nil
        }
    }
}
