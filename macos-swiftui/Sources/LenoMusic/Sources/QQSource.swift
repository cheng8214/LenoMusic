import Foundation

enum QQSource {
    static let api = "https://u.y.qq.com/cgi-bin/musicu.fcg"
    static let modSearch = "music.search.SearchCgiService"
    static let methSearch = "DoSearchForQQMusicMobile"
    static let modVkey = "music.vkey.GetVkey"
    static let methVkey = "UrlGetVkey"
    static let lyricURL = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg"
    static let bom = "\u{FEFF}"

    static let headers: [String: String] = [
        "Referer": "https://y.qq.com/",
        "Origin": "https://y.qq.com",
        "Content-Type": "application/json"
    ]

    private static let q36Lock = NSLock()
    private static var _cachedQ36: String = ""
    private static var lastCode: Int = 0

    static func q36(forceRefresh: Bool = false) -> String {
        q36Lock.lock()
        if !forceRefresh && !_cachedQ36.isEmpty {
            let v = _cachedQ36
            q36Lock.unlock()
            return v
        }
        q36Lock.unlock()

        let reg = QQCrypto.registerQimei()
        let finalQ = reg.isEmpty ? QQCrypto.fallbackQ36 : reg
        q36Lock.lock()
        _cachedQ36 = finalQ
        q36Lock.unlock()
        return finalQ
    }

    private static func comm(ct: String) -> [String: Any] {
        [
            "ct": Int(ct) ?? 11,
            "cv": "13020508",
            "v": "13020508",
            "QIMEI36": q36(),
            "tmeAppID": "qqmusic",
            "format": "json",
            "inCharset": "-utf-8",
            "outCharset": "-utf-8",
            "uid": "3931641530"
        ]
    }

    private static func randomSearchID() -> String {
        let t = Int64.random(in: 1...20) * 18_014_398_509_481_984
        let n = Int64.random(in: 0...4_194_304) * 4_294_967_296
        let r = Int64(Date().timeIntervalSince1970) % 86400
        return String(t &+ n &+ r)
    }

    private static let tiers: [(prefix: String, ext: String, sizeKey: String)] = [
        ("F000", "flac", "size_flac"),
        ("A000", "ape", "size_ape"),
        ("M800", "mp3", "size_320mp3"),
        ("O600", "ogg", "size_192ogg"),
        ("M500", "mp3", "size_128mp3")
    ]

    static func parseID(_ songID: String) -> (mid: String, prefix: String) {
        guard let h = songID.firstIndex(of: "#") else { return (songID, "M500") }
        let mid = String(songID[..<h])
        let p = String(songID[songID.index(after: h)...])
        return (mid, p.isEmpty ? "M500" : p)
    }

    static func extFromPrefix(_ prefix: String) -> String {
        switch prefix {
        case "F000": return "flac"
        case "A000": return "ape"
        case "O600": return "ogg"
        default: return "mp3"
        }
    }

    static func coverFromAlbum(_ albummid: String) -> String {
        let mid = albummid.trimmingCharacters(in: .whitespaces)
        guard !mid.isEmpty else { return "" }
        return "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(mid).jpg"
    }

    private static func searchOnce(keyword: String, limit: Int) -> [SongRow] {
        lastCode = 0
        let reqObj: [String: Any] = [
            "comm": comm(ct: "11"),
            "\(modSearch).\(methSearch)": [
                "module": modSearch,
                "method": methSearch,
                "param": [
                    "searchid": randomSearchID(),
                    "query": keyword,
                    "search_type": 0,
                    "num_per_page": limit,
                    "page_num": 1,
                    "highlight": 1,
                    "grp": 1
                ]
            ]
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: reqObj),
              let bodyStr = String(data: bodyData, encoding: .utf8) else { return [] }
        let resp = HTTPClient.syncPost(api, body: bodyStr, headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let dataDict = root.dict("\(modSearch).\(methSearch)")?.dict("data") else {
            return []
        }
        lastCode = dataDict.intVal("code", 0)
        guard lastCode == 0,
              let items = dataDict.dict("body")?.array("item_song") else {
            return []
        }
        var rows: [SongRow] = []
        for it in items {
            guard let s = it as? [String: Any] else { continue }
            let mid = s.str("mid")
            guard !mid.isEmpty, let f = s.dict("file") else { continue }
            let paydown = s.dict("pay")?.intVal("pay_down", 0) ?? 0
            let artist = (s.array("singer") ?? []).compactMap { ($0 as? [String: Any])?.str("name") }
                .filter { !$0.isEmpty }.joined(separator: "/")
            let al = s.dict("album")
            let album = al?.str("name") ?? ""
            var albummid = al?.str("mid") ?? ""
            if albummid.isEmpty { albummid = al?.str("albummid") ?? "" }
            if albummid.isEmpty { albummid = s.str("albummid") }

            var prefix = ""
            var ext = ""
            var sizeB = 0
            if paydown == 0 {
                for t in tiers {
                    let sz = f.intVal(t.sizeKey, 0)
                    if sz > 0 {
                        prefix = t.prefix; ext = t.ext; sizeB = sz
                        break
                    }
                }
            }
            rows.append(SongRow(
                id: "\(mid)#\(prefix)",
                name: s.str("name"),
                artist: artist,
                album: album,
                durationSeconds: s.intVal("interval", 0),
                ext: ext,
                sizeText: Parsing.formatSize(sizeB),
                bytes: sizeB,
                src: "qq",
                url: "",
                cover: coverFromAlbum(albummid)
            ))
        }
        return rows
    }

    static func search(keyword: String, limit: Int) -> [SongRow] {
        let rows = searchOnce(keyword: keyword, limit: limit)
        if !rows.isEmpty { return rows }
        // First empty/rate-limited result -> immediately try vkeys V2 (~0.5s)
        let fb = ThirdPartyResolver.vkeysSearch(keyword: keyword, num: limit)
        if !fb.isEmpty { return fb }
        // If V2 also failed, refresh QIMEI36 and retry official once after brief backoff
        if lastCode == 2001 {
            _ = q36(forceRefresh: true)
        }
        Thread.sleep(forTimeInterval: 1.2)
        let retry = searchOnce(keyword: keyword, limit: limit)
        if !retry.isEmpty { return retry }
        return ThirdPartyResolver.vkeysSearch(keyword: keyword, num: limit)
    }

    static func probeRow(_ row: inout SongRow, timeout: TimeInterval = 6) {
        let mid = parseID(row.id).mid
        // 1. Third-party aggregator (lossless when available)
        if let tp = ThirdPartyResolver.resolve(src: "qq", songID: mid, timeout: timeout) {
            let oldExt = row.ext
            row.ext = tp.ext
            if tp.bytes > 0 {
                row.sizeText = Parsing.formatSize(tp.bytes)
                row.bytes = tp.bytes
            } else if oldExt != tp.ext {
                row.sizeText = ""
                row.bytes = 0
            }
            row.url = tp.url
            return
        }
        // 2. Official vkey + HEAD remoteLen
        let link = getDirectURL(songID: row.id)
        if !link.isEmpty {
            let p = ThirdPartyResolver.makePayload(link, size: 0)
            if p.bytes > 0 {
                row.ext = p.ext
                row.sizeText = Parsing.formatSize(p.bytes)
                row.bytes = p.bytes
                row.url = link
                return
            }
        }
        // 3. vkeys V2 choose (verify mid matches, reject 30s preview)
        let word = row.artist.isEmpty ? row.name : "\(row.name) \(row.artist)"
        guard !word.trimmingCharacters(in: .whitespaces).isEmpty, !mid.isEmpty,
              let ch = ThirdPartyResolver.vkeysChoose(word: word, quality: 10),
              ch.mid == mid else { return }
        let p2 = ThirdPartyResolver.makePayload(ch.url, size: ch.bytes)
        guard p2.bytes > 0 else { return }
        row.ext = p2.ext
        row.sizeText = Parsing.formatSize(p2.bytes)
        row.bytes = p2.bytes
        row.url = p2.url
    }

    private static func vkey(mid: String, prefix: String) -> String {
        let filename = "\(prefix)\(mid).\(extFromPrefix(prefix))"
        let reqObj: [String: Any] = [
            "comm": comm(ct: "19"),
            "\(modVkey).\(methVkey)": [
                "module": modVkey,
                "method": methVkey,
                "param": [
                    "guid": "1000000000",
                    "songmid": [mid],
                    "songtype": [0],
                    "uin": "0",
                    "loginflag": 1,
                    "platform": "20",
                    "filename": [filename]
                ]
            ]
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: reqObj),
              let bodyStr = String(data: bodyData, encoding: .utf8) else { return "" }
        let resp = HTTPClient.syncPost(api, body: bodyStr, headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let d = root.dict("\(modVkey).\(methVkey)")?.dict("data") else { return "" }
        let sip = (d.array("sip") ?? []).map { String(describing: $0) }.first { !$0.isEmpty } ?? ""
        let purl = (d.array("midurlinfo") ?? []).compactMap { ($0 as? [String: Any])?.str("purl") }.first { !$0.isEmpty } ?? ""
        guard !sip.isEmpty, !purl.isEmpty else { return "" }
        return sip + purl
    }

    static func getDirectURL(songID: String) -> String {
        let (mid, want) = parseID(songID)
        let candidates = [want, "M800", "M500"].reduce(into: [String]()) { acc, p in
            if !acc.contains(p) { acc.append(p) }
        }
        for p in candidates {
            let link = vkey(mid: mid, prefix: p)
            if !link.isEmpty { return link }
        }
        return ""
    }

    static func saveLyric(songID: String, targetPath: String) -> Int {
        let mid = parseID(songID).mid
        guard !mid.isEmpty else { return 0 }
        let url = "\(lyricURL)?songmid=\(mid)&format=json&g_tk=5381&loginUin=0&hostUin=0&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0"
        let resp = HTTPClient.syncGet(url, headers: ["Referer": "https://y.qq.com/portal/player.html"], timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root.intVal("retcode", -1) == 0,
              let raw = Data(base64Encoded: root.str("lyric"), options: .ignoreUnknownCharacters),
              var lrc = String(data: raw, encoding: .utf8),
              !lrc.isEmpty else { return 0 }
        lrc = lrc.replacingOccurrences(of: "\r\n", with: "\n")
        if !lrc.hasPrefix(bom) { lrc = bom + lrc }
        guard let data = lrc.data(using: .utf8) else { return 0 }
        do {
            try data.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
            return data.count
        } catch {
            return 0
        }
    }
}
