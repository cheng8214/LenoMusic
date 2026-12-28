import Foundation

enum KugouSource {
    static let searchAPI = "https://mobilecdn.kugou.com/api/v3/search/song?"
    static let webSearchAPI = "https://songsearch.kugou.com/song_search_v2?"
    static let cdnAPI = "https://trackercdn.kugou.com/i/v2/"
    static let krcsAPI = "https://krcs.kugou.com/search?"
    static let lyricsAPI = "https://lyrics.kugou.com/download?"

    private static func tierOK(_ s: [String: Any], hashKey: String, sizeKey: String,
                               payKey: String, priceKey: String, privKey: String) -> Bool {
        !s.str(hashKey).isEmpty
            && s.intVal(sizeKey, 0) > 0
            && s.intVal(payKey, 0) == 0
            && s.intVal(priceKey, 0) == 0
            && s.intVal(privKey, 0) == 0
    }

    static func search(keyword: String, limit: Int) -> [SongRow] {
        let q = Parsing.buildQuery([
            "format": "json", "keyword": keyword, "page": "1",
            "pagesize": String(limit), "showtype": "1"
        ])
        let resp = HTTPClient.syncGet(searchAPI + q, timeout: 20)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let info = root.dict("data")?.array("info") else { return [] }
        var rows: [SongRow] = []
        for it in info {
            guard let s = it as? [String: Any] else { continue }
            let h128 = s.str("hash")
            guard !h128.isEmpty else { continue }
            var id = h128
            var ext = ""
            var sizeB = 0
            if tierOK(s, hashKey: "sqhash", sizeKey: "sqfilesize", payKey: "pay_type_sq", priceKey: "price_sq", privKey: "sqprivilege") {
                id = s.str("sqhash"); ext = "flac"; sizeB = s.intVal("sqfilesize", 0)
            } else if tierOK(s, hashKey: "320hash", sizeKey: "320filesize", payKey: "pay_type_320", priceKey: "price_320", privKey: "320privilege") {
                id = s.str("320hash"); ext = "mp3"; sizeB = s.intVal("320filesize", 0)
            } else if tierOK(s, hashKey: "hash", sizeKey: "filesize", payKey: "pay_type", priceKey: "price", privKey: "privilege") {
                id = h128; ext = "mp3"; sizeB = s.intVal("filesize", 0)
            }
            rows.append(SongRow(
                id: id,
                name: s.str("songname"),
                artist: s.str("singername"),
                album: s.str("album_name"),
                durationSeconds: s.intVal("duration", 0),
                ext: ext,
                sizeText: Parsing.formatSize(sizeB),
                bytes: sizeB,
                src: "kugou"
            ))
        }
        if !rows.isEmpty {
            let wq = Parsing.buildQuery([
                "format": "json", "keyword": keyword, "platform": "WebFilter",
                "page": "1", "pagesize": String(limit)
            ])
            let wresp = HTTPClient.syncGet(webSearchAPI + wq, timeout: 12)
            if wresp.ok,
               let root = try? JSONSerialization.jsonObject(with: wresp.data) as? [String: Any],
               let lists = root.dict("data")?.array("lists") {
                var resMap: [String: (hash: String, size: Int)] = [:]
                var imgMap: [String: String] = [:]
                for it in lists {
                    guard let s = it as? [String: Any] else { continue }
                    let keys = [s.str("FileHash"), s.str("HQFileHash"), s.str("SQFileHash"), s.str("ResFileHash")]
                        .map { $0.uppercased() }.filter { !$0.isEmpty }
                    let rh = s.str("ResFileHash").uppercased()
                    let rs = s.intVal("ResFileSize", 0)
                    if !rh.isEmpty && rs > 0 {
                        for k in keys { resMap[k] = (rh, rs) }
                    }
                    let imgRaw = s.str("Image").isEmpty ? s.str("AlbumImage") : s.str("Image")
                    if imgRaw.contains("imge.kugou.com/stdmusic") {
                        let img = imgRaw.replacingOccurrences(of: "{size}", with: "480")
                        for k in keys { imgMap[k] = img }
                    }
                }
                for i in rows.indices {
                    let key = rows[i].id.uppercased()
                    if !rows[i].ext.isEmpty && rows[i].bytes > 0,
                       let res = resMap[key], res.size > rows[i].bytes {
                        rows[i].id = res.hash
                        rows[i].ext = "flac"
                        rows[i].sizeText = Parsing.formatSize(res.size)
                        rows[i].bytes = res.size
                        rows[i].url = ""
                    }
                    if let cov = imgMap[rows[i].id.uppercased()] {
                        rows[i].cover = cov
                    }
                }
            }
        }
        return rows
    }

    static func probeRow(_ row: inout SongRow, timeout: TimeInterval = 6) {
        guard row.ext.isEmpty else { return }
        if let tp = ThirdPartyResolver.resolve(src: "kugou", songID: row.id, timeout: timeout) {
            row.ext = tp.ext
            if tp.bytes > 0 {
                row.sizeText = Parsing.formatSize(tp.bytes)
                row.bytes = tp.bytes
            }
            row.url = tp.url
        }
    }

    static func cdnKey(_ hash: String) -> String {
        CryptoUtils.md5Hex(hash + "kgcloudv2")
    }

    static func getDirectURL(songID: String) -> String {
        guard !songID.isEmpty else { return "" }
        let url = "\(cdnAPI)?cdnBackup=1&behavior=download&pid=1&cmd=21&appid=1001&hash=\(songID)&key=\(cdnKey(songID))"
        let resp = HTTPClient.syncGet(url, timeout: 15)
        guard resp.ok,
              let d = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              d.intVal("status", -1) == 1,
              let urls = d.array("mp3Url") else { return "" }
        for u in urls {
            let s = String(describing: u)
            if !s.isEmpty { return s }
        }
        return ""
    }

    static func coverURL(songID: String) -> String {
        guard !songID.isEmpty else { return "" }
        let resp = HTTPClient.syncGet("http://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=\(songID)", timeout: 10)
        guard resp.ok,
              let d = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else { return "" }
        let img = d.str("album_img")
        guard img.contains("imge.kugou.com/stdmusic") else { return "" }
        return img.replacingOccurrences(of: "{size}", with: "480")
    }

    static func saveLyric(song: SongRow, targetPath: String) -> Int {
        guard !song.id.isEmpty else { return 0 }
        let q = Parsing.buildQuery([
            "ver": "1", "man": "yes", "client": "mobi",
            "keyword": "\(song.name) - \(song.artist)",
            "duration": String(song.durationSeconds),
            "hash": song.id
        ])
        let r1 = HTTPClient.syncGet(krcsAPI + q, timeout: 15)
        guard r1.ok,
              let j1 = try? JSONSerialization.jsonObject(with: r1.data) as? [String: Any],
              let cands = j1.array("candidates"),
              let first = cands.first as? [String: Any] else { return 0 }
        let lid = String(first.intVal("id", 0))
        let akey = first.str("accesskey")
        guard !lid.isEmpty, lid != "0", !akey.isEmpty else { return 0 }
        let r2 = HTTPClient.syncGet("\(lyricsAPI)ver=1&client=pc&id=\(lid)&accesskey=\(akey)&fmt=lrc&charset=utf8", timeout: 15)
        guard r2.ok,
              let j2 = try? JSONSerialization.jsonObject(with: r2.data) as? [String: Any],
              j2.intVal("status", -1) == 200 else { return 0 }
        let b64 = j2.str("content")
        guard let raw = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
              raw.count > 16 else { return 0 }
        do {
            try raw.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
            return raw.count
        } catch {
            return 0
        }
    }
}
