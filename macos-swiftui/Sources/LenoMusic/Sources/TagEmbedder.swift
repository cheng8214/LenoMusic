import Foundation

/// Pure-Swift metadata embedder for MP3 (ID3v2.3) and FLAC (VORBIS_COMMENT + PICTURE)
enum TagEmbedder {
    static let maxEmbedArtBytes = 1_500_000
    static let maxFlacMetaBytes = 4 * 1024 * 1024

    static func embed(audioPath: String, ext: String, title: String, artist: String, album: String, coverPath: String?, lyricText: String) {
        let low = ext.lowercased()
        let artData: Data? = {
            guard let cp = coverPath, !cp.isEmpty,
                  Parsing.isImageFileValid(cp),
                  let d = try? Data(contentsOf: URL(fileURLWithPath: cp)),
                  d.count <= maxEmbedArtBytes else { return nil }
            return d
        }()
        guard artData != nil || !lyricText.isEmpty || !title.isEmpty || !artist.isEmpty || !album.isEmpty else { return }

        if low == "mp3" {
            writeMP3(path: audioPath, title: title, artist: artist, album: album, art: artData, lyric: lyricText)
        } else if low == "flac" {
            writeFLAC(path: audioPath, title: title, artist: artist, album: album, art: artData, lyric: lyricText)
        }
    }

    private static func imageMime(_ data: Data) -> String {
        if data.count >= 4 {
            let b = [UInt8](data.prefix(4))
            if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 {
                return "image/png"
            }
        }
        return "image/jpeg"
    }

    // MARK: - MP3 ID3v2.3

    private static func syncSafe(_ val: Int) -> [UInt8] {
        [
            UInt8((val >> 21) & 0x7F),
            UInt8((val >> 14) & 0x7F),
            UInt8((val >> 7) & 0x7F),
            UInt8(val & 0x7F)
        ]
    }

    private static func readSyncSafe(_ b: [UInt8]) -> Int {
        (Int(b[0] & 0x7F) << 21) | (Int(b[1] & 0x7F) << 14) | (Int(b[2] & 0x7F) << 7) | Int(b[3] & 0x7F)
    }

    private static func be32(_ val: Int) -> [UInt8] {
        [
            UInt8((val >> 24) & 0xFF),
            UInt8((val >> 16) & 0xFF),
            UInt8((val >> 8) & 0xFF),
            UInt8(val & 0xFF)
        ]
    }

    private static func id3Frame(_ id: String, payload: Data) -> Data {
        var f = Data(id.utf8)
        f.append(contentsOf: be32(payload.count))
        f.append(contentsOf: [0, 0]) // flags
        f.append(payload)
        return f
    }

    private static func id3TextFrame(_ id: String, text: String) -> Data {
        var p = Data([0x01]) // UTF-16 with BOM
        p.append(contentsOf: [0xFF, 0xFE])
        if let d = text.data(using: .utf16LittleEndian) {
            p.append(d)
        }
        return id3Frame(id, payload: p)
    }

    private static func writeMP3(path: String, title: String, artist: String, album: String, art: Data?, lyric: String) {
        guard let original = try? Data(contentsOf: URL(fileURLWithPath: path)), original.count > 10 else { return }
        var audioStart = 0
        if original.prefix(3) == Data("ID3".utf8) {
            let sz = readSyncSafe([UInt8](original.subdata(in: 6..<10)))
            let skip = 10 + sz
            if skip < original.count { audioStart = skip }
        }
        var frames = Data()
        if !title.isEmpty { frames.append(id3TextFrame("TIT2", text: title)) }
        if !artist.isEmpty { frames.append(id3TextFrame("TPE1", text: artist)) }
        if !album.isEmpty { frames.append(id3TextFrame("TALB", text: album)) }
        if !lyric.isEmpty {
            var p = Data([0x01]) // UTF-16 BOM
            p.append(contentsOf: Data("eng".utf8))
            p.append(contentsOf: [0xFF, 0xFE, 0x00, 0x00]) // empty descriptor
            p.append(contentsOf: [0xFF, 0xFE])
            if let d = lyric.data(using: .utf16LittleEndian) { p.append(d) }
            frames.append(id3Frame("USLT", payload: p))
        }
        if let art {
            var p = Data([0x00]) // ISO-8859-1 mime & desc
            p.append(contentsOf: imageMime(art).utf8)
            p.append(0x00)
            p.append(0x03) // Front cover
            p.append(0x00) // empty description
            p.append(art)
            frames.append(id3Frame("APIC", payload: p))
        }
        var tag = Data("ID3".utf8)
        tag.append(contentsOf: [0x03, 0x00, 0x00]) // v2.3.0
        tag.append(contentsOf: syncSafe(frames.count))
        tag.append(frames)
        tag.append(original.subdata(in: audioStart..<original.count))
        try? tag.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    // MARK: - FLAC

    private static func le32(_ val: Int) -> [UInt8] {
        [
            UInt8(val & 0xFF),
            UInt8((val >> 8) & 0xFF),
            UInt8((val >> 16) & 0xFF),
            UInt8((val >> 24) & 0xFF)
        ]
    }

    private static func be24(_ val: Int) -> [UInt8] {
        [
            UInt8((val >> 16) & 0xFF),
            UInt8((val >> 8) & 0xFF),
            UInt8(val & 0xFF)
        ]
    }

    private static func writeFLAC(path: String, title: String, artist: String, album: String, art: Data?, lyric: String) {
        guard let original = try? Data(contentsOf: URL(fileURLWithPath: path)),
              original.count > 8,
              original.prefix(4) == Data("fLaC".utf8) else { return }

        var blocks: [(type: UInt8, data: Data)] = []
        var pos = 4
        var isLast = false
        while !isLast && pos + 4 <= original.count {
            let hdr = original[pos]
            isLast = (hdr & 0x80) != 0
            let btype = hdr & 0x7F
            let blen = (Int(original[pos + 1]) << 16) | (Int(original[pos + 2]) << 8) | Int(original[pos + 3])
            pos += 4
            guard pos + blen <= original.count else { return }
            let body = original.subdata(in: pos..<(pos + blen))
            pos += blen
            // Keep STREAMINFO (0) and SEEKTABLE (3); replace VORBIS_COMMENT (4) and PICTURE (6)
            if btype == 0 || btype == 3 {
                blocks.append((btype, body))
            } else if btype == 6 && art == nil {
                blocks.append((btype, body))
            }
        }
        let audioFrames = original.subdata(in: pos..<original.count)

        // Build VORBIS_COMMENT
        var comments: [String] = []
        if !title.isEmpty { comments.append("TITLE=\(title)") }
        if !artist.isEmpty { comments.append("ARTIST=\(artist)") }
        if !album.isEmpty { comments.append("ALBUM=\(album)") }
        if !lyric.isEmpty { comments.append("LYRICS=\(lyric)") }
        if !comments.isEmpty {
            var vc = Data()
            let vendor = Data("LenoMusicMac".utf8)
            vc.append(contentsOf: le32(vendor.count))
            vc.append(vendor)
            vc.append(contentsOf: le32(comments.count))
            for c in comments {
                let d = Data(c.utf8)
                vc.append(contentsOf: le32(d.count))
                vc.append(d)
            }
            blocks.append((4, vc))
        }

        // Build PICTURE block
        if let art {
            let mime = Data(imageMime(art).utf8)
            var pic = Data()
            pic.append(contentsOf: be32(3)) // Front cover
            pic.append(contentsOf: be32(mime.count))
            pic.append(mime)
            pic.append(contentsOf: be32(0)) // desc length
            pic.append(contentsOf: be32(0)) // width
            pic.append(contentsOf: be32(0)) // height
            pic.append(contentsOf: be32(0)) // color depth
            pic.append(contentsOf: be32(0)) // indexed colors
            pic.append(contentsOf: be32(art.count))
            pic.append(art)
            blocks.append((6, pic))
        }

        let totalMeta = blocks.reduce(0) { $0 + 4 + $1.data.count }
        guard totalMeta < maxFlacMetaBytes else { return }

        var out = Data("fLaC".utf8)
        for (idx, b) in blocks.enumerated() {
            let lastBit: UInt8 = (idx == blocks.count - 1) ? 0x80 : 0x00
            out.append(lastBit | (b.type & 0x7F))
            out.append(contentsOf: be24(b.data.count))
            out.append(b.data)
        }
        out.append(audioFrames)
        try? out.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
