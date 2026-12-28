import Foundation

enum Parsing {
    static let fileSafeChars = CharacterSet(charactersIn: "\\/:*?\"<>|")

    static func formatDuration(_ secs: Int) -> String {
        guard secs > 0 else { return "-:-" }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    static func formatTime(_ secs: Double) -> String {
        guard secs.isFinite, secs > 0 else { return "0:00" }
        let s = Int(secs)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func formatSize(_ bytes: Int) -> String {
        guard bytes > 0 else { return "" }
        if bytes >= 1_073_741_824 {
            let h = Double(bytes) / 1_073_741_824.0
            return String(format: "%.2f GB", h)
        }
        if bytes >= 1_048_576 {
            let h = Double(bytes) / 1_048_576.0
            return String(format: "%.2f MB", h)
        }
        return "\(bytes / 1024) KB"
    }

    static func sanitizeFilename(_ raw: String) -> String {
        var out = ""
        for ch in raw.unicodeScalars {
            if fileSafeChars.contains(ch) {
                out.append("_")
            } else {
                out.unicodeScalars.append(ch)
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extract extension from URL path before query string
    static func extFromURL(_ link: String) -> String {
        var low = link.lowercased()
        if let q = low.firstIndex(of: "?") {
            low = String(low[..<q])
        }
        for ext in ["flac", "mp3", "m4a", "ogg", "wav", "ape"] {
            if low.hasSuffix(".\(ext)") {
                return ext
            }
        }
        return ""
    }

    /// Parse "bytes 0-63/55397039" -> 55397039
    static func rangeTotal(_ cr: String?) -> Int {
        guard let cr, let slash = cr.lastIndex(of: "/") else { return -1 }
        let tail = cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard !tail.isEmpty, tail != "*", tail.allSatisfy(\.isASCII), tail.allSatisfy(\.isNumber) else {
            return -1
        }
        return Int(tail) ?? -1
    }

    /// Verify leading bytes match audio format magic headers
    static func audioHeadOK(_ data: Data, wantFlac: Bool) -> Bool {
        guard data.count >= 4 else { return false }
        let b = [UInt8](data.prefix(12))
        if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 { return true } // fLaC
        if wantFlac { return false }
        if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 { return true } // ID3
        if b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53 { return true } // OggS
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 { return true } // RIFF
        if b.count >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 { return true } // ftyp
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 { return true } // MP3 frame sync
        return false
    }

    /// Search page filter: space-separated AND keywords; supports 歌手:/专辑:/歌名: (artist/album/name/title)
    static func matchFilter(_ row: SongRow, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "　", with: " ")
        if q.isEmpty { return true }
        let words = q.split(separator: " ")
        for w in words {
            let one = String(w).trimmingCharacters(in: .whitespaces)
            if one.isEmpty { continue }
            var field = ""
            var val = one
            if let k = one.firstIndex(where: { $0 == ":" || $0 == "：" }), k > one.startIndex {
                field = String(one[..<k]).lowercased()
                val = String(one[one.index(after: k)...])
            }
            let hay: String
            switch field {
            case "歌手", "artist":
                hay = row.artist
            case "专辑", "album":
                hay = row.album
            case "歌名", "name", "title":
                hay = row.name
            default:
                hay = "\(row.name) \(row.artist) \(row.album)"
            }
            if !hay.lowercased().contains(val.lowercased()) {
                return false
            }
        }
        return true
    }

    /// Strict mm:ss[.frac] parser -> seconds
    static func parseSecs(_ tag: String) -> Double? {
        let bytes = Array(tag.utf8)
        var i = 0
        var mm = 0
        var d = 0
        while i < bytes.count, bytes[i] >= 48, bytes[i] <= 57 {
            mm = mm * 10 + Int(bytes[i] - 48)
            i += 1
            d += 1
        }
        guard d > 0, i < bytes.count, bytes[i] == 58 else { return nil } // ':'
        i += 1
        var ss = 0
        d = 0
        while i < bytes.count, bytes[i] >= 48, bytes[i] <= 57 {
            ss = ss * 10 + Int(bytes[i] - 48)
            i += 1
            d += 1
        }
        guard d > 0 else { return nil }
        var frac = 0.0
        if i < bytes.count, bytes[i] == 46 { // '.'
            i += 1
            var cs = 0
            var n = 0
            while i < bytes.count, bytes[i] >= 48, bytes[i] <= 57 {
                cs = cs * 10 + Int(bytes[i] - 48)
                i += 1
                n += 1
            }
            if n > 0 {
                frac = Double(cs) / pow(10.0, Double(n))
            }
        }
        guard i == bytes.count else { return nil }
        return Double(mm * 60 + ss) + frac
    }

    /// Historical label ("歌名 - 歌手") -> sanitized base name for chosen order
    static func labelBase(_ label: String, order: NameOrder) -> String {
        guard let r = label.range(of: " - ") else {
            return sanitizeFilename(label)
        }
        let n = String(label[..<r.lowerBound])
        let a = String(label[r.upperBound...])
        return sanitizeFilename(order == .artistName ? "\(a) - \(n)" : "\(n) - \(a)")
    }

    static func stripExt(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot > name.startIndex else { return name }
        return String(name[..<dot])
    }

    static func buildQuery(_ params: [String: String]) -> String {
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps.percentEncodedQuery ?? ""
    }

    static func formEncode(_ params: [String: String]) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return params.map { key, val in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = val.addingPercentEncoding(withAllowedCharacters: allowed) ?? val
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    static func isImageValid(_ data: Data) -> Bool {
        guard data.count >= 400 else { return false }
        let b = [UInt8](data.prefix(4))
        // JPEG: FF D8 FF, PNG: 89 50 4E 47
        return (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF)
            || (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47)
    }

    static func isImageFileValid(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let sz = attrs[.size] as? Int, sz >= 400,
              let fh = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? fh.close() }
        let head = fh.readData(ofLength: 4)
        guard head.count >= 3 else { return false }
        let b = [UInt8](head)
        return (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF)
            || (b.count >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47)
    }
}
