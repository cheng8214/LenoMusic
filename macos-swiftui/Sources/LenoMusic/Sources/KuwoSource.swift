import Foundation

enum KuwoSource {
    static let searchBase = "http://www.kuwo.cn/search/searchMusicBykeyWord"
    static let signedURL = "http://nmobi.kuwo.cn/mobi.s?f=web&type=convert_url_with_sign"
    static let lyricURL = "http://newlyric.kuwo.cn/newlyric.lrc?"
    static let lyricKey = Array("yeelion".utf8)
    static let minAudioBytes = 131_072

    static let signedSources = [
        "kwplayerhd_ar_4.3.0.8_tianbao_T1A_qirui.apk",
        "kwplayercar_ar_6.0.0.9_B_jiakong_vh.apk",
        "kwplayercar_ar_6.0.1.0_apk_keluze.apk",
        "kwplayer_ar_4.4.2.7_B_nuoweida_vh.apk"
    ]

    static func isTrialPreviewSize(_ sz: Int) -> Bool {
        sz == 252_992 || sz == 208_879
    }

    static func playableFormat(_ fmt: String) -> Bool {
        switch fmt.lowercased() {
        case "mp3", "flac", "m4a", "ogg", "wav", "ape": return true
        default: return false
        }
    }

    // MARK: - MINFO parsing

    private static func fieldOf(_ text: String, key: String) -> String {
        let needle = "\(key):"
        guard let r = text.range(of: needle) else { return "" }
        let after = text[r.upperBound...]
        let end = after.firstIndex(where: { $0 == "," || $0 == ";" }) ?? after.endIndex
        return String(after[..<end]).trimmingCharacters(in: .whitespaces)
    }

    static func parseCellSize(_ raw: String) -> Int {
        var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !s.isEmpty else { return -1 }
        let factor: Double
        if s.hasSuffix("kb") {
            factor = 1024
            s = String(s.dropLast(2))
        } else if s.hasSuffix("mb") {
            factor = 1_048_576
            s = String(s.dropLast(2))
        } else if s.hasSuffix("gb") {
            factor = 1_073_741_824
            s = String(s.dropLast(2))
        } else if s.hasSuffix("b") {
            factor = 1
            s = String(s.dropLast(1))
        } else {
            return -1
        }
        s = s.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty,
              s.filter({ $0 == "." }).count <= 1,
              s.allSatisfy({ $0 == "." || ($0 >= "0" && $0 <= "9") }),
              let val = Double(s) else {
            return -1
        }
        return Int(val * factor)
    }

    private static func bestInfo(_ minfo: String) -> (format: String, sizeRaw: String, sizeBytes: Int) {
        var best = -1
        var bestFmt = ""
        var bestSize = ""
        for level in minfo.split(separator: ";") {
            let lv = String(level)
            let szRaw = fieldOf(lv, key: "size")
            let sz = parseCellSize(szRaw)
            if sz > best {
                best = sz
                bestFmt = fieldOf(lv, key: "format").lowercased()
                bestSize = szRaw
            }
        }
        return (bestFmt, normalizeSize(bestSize), max(best, 0))
    }

    private static func normalizeSize(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return "" }
        let low = s.lowercased()
        if low.hasSuffix("kb") || low.hasSuffix("mb") || low.hasSuffix("gb") {
            let num = s.dropLast(2)
            let unit = s.suffix(2).uppercased()
            return "\(num) \(unit)"
        }
        return s
    }

    static func coverFromShort(_ short: String) -> String {
        var s = short.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return "" }
        if s.hasPrefix("120/") {
            s = "500/" + s.dropFirst(4)
        }
        let low = s.lowercased()
        if low.hasPrefix("http://") || low.hasPrefix("https://") {
            return s
        }
        return "https://img2.kuwo.cn/star/albumcover/\(s)"
    }

    // MARK: - Search

    static func search(keyword: String, limit: Int) -> [SongRow] {
        let q = Parsing.buildQuery([
            "vipver": "1", "client": "kt", "ft": "music", "cluster": "0", "strategy": "2012",
            "encoding": "utf8", "rformat": "json", "mobi": "1", "issubtitle": "1",
            "show_copyright_off": "1", "pn": "0", "rn": String(limit), "all": keyword
        ])
        let resp = HTTPClient.syncGet("\(searchBase)?\(q)", timeout: 20)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let abslist = root.array("abslist") else {
            return []
        }
        var out: [SongRow] = []
        for item in abslist {
            guard let d = item as? [String: Any] else { continue }
            let rid = d.str("MUSICRID").replacingOccurrences(of: "MUSIC_", with: "")
            guard !rid.isEmpty else { continue }
            let info = bestInfo(d.str("MINFO"))
            out.append(SongRow(
                id: rid,
                name: d.str("SONGNAME"),
                artist: d.str("ARTIST"),
                album: d.str("ALBUM"),
                durationSeconds: d.intVal("DURATION", 0),
                ext: info.format,
                sizeText: info.sizeRaw,
                bytes: info.sizeBytes,
                src: "kuwo",
                url: "",
                cover: coverFromShort(d.str("web_albumpic_short"))
            ))
        }
        return out
    }

    // MARK: - Direct URL

    private static func signedBr(_ fmt: String) -> String {
        if fmt == "flac" || fmt == "2000kflac" { return "2000kflac" }
        if fmt == "mp3128" || fmt == "128kmp3" { return "128kmp3" }
        return "320kmp3"
    }

    private static func linkOK(_ link: String, wantFlac: Bool) -> Bool {
        let ext = Parsing.extFromURL(link)
        guard !link.isEmpty, !ext.isEmpty else { return false }
        if wantFlac && ext != "flac" { return false }
        let r = HTTPClient.syncGet(link, headers: ["Range": "bytes=0-63"], timeout: 10)
        guard r.ok || r.statusCode == 206 else { return false }
        let total: Int
        if r.statusCode == 206 {
            total = Parsing.rangeTotal(r.header("content-range"))
        } else {
            total = r.data.count
        }
        if total > 0 {
            if total < minAudioBytes { return false }
            if isTrialPreviewSize(total) { return false }
        }
        return Parsing.audioHeadOK(r.data, wantFlac: wantFlac)
    }

    private static func signedDirectURL(songID: String, fmt: String) -> String {
        let br = signedBr(fmt)
        let wantFlac = (fmt == "flac" || fmt == "2000kflac")
        for ch in signedSources {
            let u = "\(signedURL)&br=\(br)&rid=\(songID)&source=\(ch)&user=0"
            let resp = HTTPClient.syncGet(u, headers: ["Accept": "*/*"], timeout: 15)
            guard resp.ok,
                  let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  root.intVal("code", 0) == 200,
                  let d = root.dict("data") else { continue }
            let link = d.str("url")
            guard link.hasPrefix("http") else { continue }
            let rfmt = d.str("format").lowercased()
            if wantFlac && rfmt != "flac" { continue }
            if !playableFormat(rfmt) { continue }
            if Parsing.extFromURL(link).isEmpty { continue }
            if d.intVal("bitrate", 0) <= 1 { continue }
            if !linkOK(link, wantFlac: wantFlac) { continue }
            return link
        }
        return ""
    }

    private static func extractURLFromMobi(_ body: String) -> String {
        for rawLine in body.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("url=") else { continue }
            let link = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
            let cut = link.firstIndex(where: { $0 == "$" || $0 == " " }) ?? link.endIndex
            let cand = String(link[..<cut]).trimmingCharacters(in: .whitespaces)
            if cand.hasPrefix("http") { return cand }
        }
        return ""
    }

    private static func legacyURL(songID: String, fmt: String) -> String {
        let query = "user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk&p2p=1&type=convert_url2&sig=0&format=\(fmt)&rid=\(songID)"
        let enc = KuwoDES.encryptQuery(query)
        let resp = HTTPClient.syncGet("http://mobi.kuwo.cn/mobi.s?f=kuwo&q=\(enc)", ua: HTTPClient.okhttpUA, timeout: 20)
        guard resp.ok else { return "" }
        let link = extractURLFromMobi(resp.bodyString)
        let wantFlac = (fmt == "flac" || fmt == "2000kflac")
        guard !link.isEmpty, !Parsing.extFromURL(link).isEmpty else { return "" }
        if wantFlac && Parsing.extFromURL(link) != "flac" { return "" }
        return linkOK(link, wantFlac: wantFlac) ? link : ""
    }

    static func getDirectURL(songID: String) -> String {
        for fmt in ["flac", "mp3"] {
            let s = signedDirectURL(songID: songID, fmt: fmt)
            if !s.isEmpty { return s }
            let l = legacyURL(songID: songID, fmt: fmt)
            if !l.isEmpty { return l }
        }
        // Third-party fallbacks: nxinxz -> haitangw
        let apis = [
            "http://music.nxinxz.com/kw.php?id=\(songID)&level=lossless&type=json",
            "https://musicapi.haitangw.net/music/kw.php?id=\(songID)&level=lossless&type=json"
        ]
        for api in apis {
            let resp = HTTPClient.syncGet(api, headers: ["Accept": "*/*"], timeout: 12)
            guard resp.ok,
                  let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let link = root.dict("data")?.str("url"),
                  link.hasPrefix("http"),
                  !Parsing.extFromURL(link).isEmpty,
                  linkOK(link, wantFlac: false) else { continue }
            return link
        }
        return ""
    }

    // MARK: - Cover

    static func coverURL(songID: String, size: Int = 500) -> String {
        guard !songID.isEmpty else { return "" }
        let want = String(max(size, 120))
        let r = HTTPClient.syncGet(
            "http://wapi.kuwo.cn/api/www/music/musicInfo?mid=\(songID)&httpsStatus=1",
            headers: ["Cookie": "kw_token=hideme", "csrf": "hideme", "Referer": "https://www.kuwo.cn/"],
            timeout: 12
        )
        if r.ok,
           let root = try? JSONSerialization.jsonObject(with: r.data) as? [String: Any],
           let d = root.dict("data") {
            let u = d.str("pic").isEmpty ? d.str("albumpic") : d.str("pic")
            if !u.isEmpty {
                return u.replacingOccurrences(of: "/500/", with: "/\(want)/")
                    .replacingOccurrences(of: "/120/", with: "/\(want)/")
            }
        }
        let r2 = HTTPClient.syncGet("http://www.kuwo.cn/play_detail/\(songID)", headers: ["Referer": "http://www.kuwo.cn/"], timeout: 12)
        if r2.ok, let range = r2.bodyString.range(of: "pic120:\"") {
            let after = r2.bodyString[range.upperBound...]
            if let end = after.firstIndex(of: "\"") {
                let u = String(after[..<end]).replacingOccurrences(of: "\\u002F", with: "/")
                if !u.isEmpty {
                    return u.replacingOccurrences(of: "/120/", with: "/\(want)/")
                }
            }
        }
        return ""
    }

    // MARK: - Lyrics (standard + lrcx word-by-word)

    private static func encryptLyricParams(songID: String, lrcx: Bool) -> String {
        var plain = "user=12345,web,web,web&requester=localhost&req=1&rid=MUSIC_\(songID)"
        if lrcx { plain += "&lrcx=1" }
        let data = Array(plain.utf8)
        let mixed = data.enumerated().map { $0.element ^ lyricKey[$0.offset % lyricKey.count] }
        return Data(mixed).base64EncodedString().replacingOccurrences(of: "+", with: "%2B")
    }

    private static func unzlibLyricBody(_ raw: Data) -> Data? {
        guard raw.count >= 16 else { return nil }
        let prefix = String(data: raw.prefix(10), encoding: .ascii) ?? ""
        guard prefix == "tp=content" else { return nil }
        let sepCRLF = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let sepLF = Data([0x0A, 0x0A])
        let zStart: Int
        if let r = raw.range(of: sepCRLF) {
            zStart = r.upperBound
        } else if let r = raw.range(of: sepLF) {
            zStart = r.upperBound
        } else {
            return nil
        }
        guard zStart + 2 < raw.count else { return nil }
        let zBody = raw.subdata(in: zStart..<raw.count)
        guard (zBody[zBody.startIndex] & 0x0F) == 8 else { return nil }
        return CryptoUtils.zlibDecompress(zBody)
    }

    static func fetchLyric(songID: String, lrcx: Bool) -> String {
        guard !songID.isEmpty else { return "" }
        let param = encryptLyricParams(songID: songID, lrcx: lrcx)
        let resp = HTTPClient.syncGet(lyricURL + param, headers: ["Referer": "http://www.kuwo.cn/"], timeout: 15)
        guard resp.ok, let inner = unzlibLyricBody(resp.data) else { return "" }
        if !lrcx {
            return CryptoUtils.decodeGB18030(inner) ?? ""
        }
        // lrcx adds another base64 + xor layer
        guard let innerStr = String(data: inner, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let bin = Data(base64Encoded: innerStr, options: .ignoreUnknownCharacters) else {
            return ""
        }
        let xored = Data(bin.enumerated().map { $0.element ^ lyricKey[$0.offset % lyricKey.count] })
        guard let txt = CryptoUtils.decodeGB18030(xored),
              txt.contains("[0"), txt.contains("<") else {
            return ""
        }
        return txt
    }

    static func isTransLine(_ line: String) -> Bool {
        guard let idx = line.firstIndex(of: "]") else { return false }
        let rest = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
        return rest.hasPrefix("<0,0>")
    }

    static func stripAngleTags(_ line: String) -> String {
        var out = ""
        var inTag = false
        for ch in line {
            if ch == "<" {
                inTag = true
            } else if ch == ">" {
                inTag = false
            } else if !inTag {
                out.append(ch)
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripTagsText(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { stripAngleTags(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: "\r\n") + "\r\n"
    }

    static func filterLrcx(_ text: String, mode: LyricMode) -> String {
        guard !text.isEmpty, mode != .both else { return text }
        var keep: [String] = []
        var hasTrans = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let ln = String(raw)
            guard !ln.isEmpty else { continue }
            let tr = isTransLine(ln)
            if tr { hasTrans = true }
            if mode == .orig && !tr {
                keep.append(ln)
            } else if mode == .trans && tr {
                keep.append(stripAngleTags(ln))
            }
        }
        if mode == .trans && (!hasTrans || keep.isEmpty) {
            return text
        }
        return keep.joined(separator: "\r\n") + "\r\n"
    }

    static func saveLyric(songID: String, targetPath: String, mode: LyricMode) -> Int {
        let rawLrcx = fetchLyric(songID: songID, lrcx: true)
        let wordy = !rawLrcx.isEmpty
        let text = wordy ? rawLrcx : fetchLyric(songID: songID, lrcx: false)
        guard !text.isEmpty else { return 0 }
        let filtered = filterLrcx(text, mode: mode)
        let clean = stripTagsText(filtered)
        guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        do {
            try clean.data(using: .utf8)?.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
        } catch {
            return 0
        }
        if wordy && mode != .trans && filtered.contains("<") && filtered != clean {
            let side = Parsing.stripExt(targetPath) + ".lrcx"
            try? filtered.data(using: .utf8)?.write(to: URL(fileURLWithPath: side), options: .atomic)
        }
        return clean.utf8.count
    }
}
