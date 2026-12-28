import Foundation

final class DownloadControl: @unchecked Sendable {
    private let lock = NSLock()
    private let cond = NSCondition()
    private var paused = false
    private var cancelled = false

    func pause() {
        cond.lock()
        paused = true
        cond.unlock()
    }

    func resume() {
        cond.lock()
        paused = false
        cond.broadcast()
        cond.unlock()
    }

    func cancel() {
        cond.lock()
        cancelled = true
        paused = false
        cond.broadcast()
        cond.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Blocks while paused; returns false if cancelled
    func waitIfPaused() -> Bool {
        cond.lock()
        while paused && !cancelled {
            cond.wait()
        }
        let ok = !cancelled
        cond.unlock()
        return ok
    }
}

enum ChunkedDownloader {
    static let chunkSize = 1_048_576 // 1 MB
    static let maxRetries = 3
    static let minValidAudioBytes = 32_768

    struct DownloadResult {
        var success: Bool
        var cancelled: Bool
        var finalBytes: Int
        var totalBytes: Int
        var finalPath: String
        var errorReason: String
        var lyricBytes: Int
        var lyricPath: String
    }

    private static func fileSize(_ path: String) -> Int {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let sz = attrs[.size] as? Int else { return 0 }
        return sz
    }

    private static func requestHeaders(for src: MusicSourceID) -> [String: String] {
        switch src {
        case .netease: return ["Referer": "https://music.163.com/"]
        case .qq: return ["Referer": "https://y.qq.com/", "Origin": "https://y.qq.com"]
        case .kugou: return [:]
        case .yinyueku: return [:]
        case .kuwo: return [:]
        }
    }

    static func downloadOne(
        song: SongRow,
        outDir: String,
        nameOrder: NameOrder,
        lyricMode: LyricMode,
        wantLyric: Bool,
        lyricOnly: Bool,
        wantCover: Bool,
        wantEmbed: Bool,
        control: DownloadControl,
        onResolving: () -> Void,
        onStart: (_ expectedBytes: Int, _ path: String) -> Void,
        onProgress: (_ gotBytes: Int, _ totalBytes: Int, _ path: String) -> Void,
        onLyricDone: (_ lyricBytes: Int, _ lyricPath: String) -> Void
    ) -> DownloadResult {
        let fm = FileManager.default
        if !fm.fileExists(atPath: outDir) {
            do {
                try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
            } catch {
                return DownloadResult(success: false, cancelled: false, finalBytes: 0, totalBytes: song.bytes, finalPath: "", errorReason: "无法创建目录", lyricBytes: 0, lyricPath: "")
            }
        }

        let base = song.baseName(order: nameOrder)
        let lrcOut = (outDir as NSString).appendingPathComponent("\(base).lrc")

        if lyricOnly {
            onStart(0, lrcOut)
            let lb = MusicEngine.saveLyric(for: song, targetPath: lrcOut, mode: lyricMode)
            if lb > 0 {
                onLyricDone(lb, lrcOut)
                return DownloadResult(success: true, cancelled: false, finalBytes: lb, totalBytes: lb, finalPath: lrcOut, errorReason: "", lyricBytes: lb, lyricPath: lrcOut)
            } else {
                return DownloadResult(success: false, cancelled: false, finalBytes: 0, totalBytes: 0, finalPath: "", errorReason: "这首没有歌词", lyricBytes: 0, lyricPath: "")
            }
        }

        if !control.waitIfPaused() {
            return DownloadResult(success: false, cancelled: true, finalBytes: 0, totalBytes: song.bytes, finalPath: "", errorReason: "已取消", lyricBytes: 0, lyricPath: "")
        }

        onResolving()
        let link = song.url.isEmpty ? MusicEngine.directURL(for: song) : song.url
        var audioPath = ""
        var audioExt = ""
        var finalBytes = 0
        var knownTotal = song.bytes
        var errorReason = ""
        var wasCancelled = false

        if link.isEmpty {
            errorReason = "取直链失败"
        } else {
            let realExt = {
                let e = Parsing.extFromURL(link)
                if !e.isEmpty { return e }
                if !song.ext.isEmpty { return song.ext.lowercased() }
                return "flac"
            }()
            audioExt = realExt
            let finalPath = (outDir as NSString).appendingPathComponent("\(base).\(realExt)")
            let tempPath = (outDir as NSString).appendingPathComponent("@\(base).\(realExt)")
            let outPath = (fileSize(tempPath) <= 0 && fileSize(finalPath) > 0) ? finalPath : tempPath

            onStart(song.bytes, outPath)

            let baseHeaders = requestHeaders(for: song.sourceID)
            var got = fileSize(outPath)
            var total = -1
            var retries = 0

            chunkLoop: while true {
                if !control.waitIfPaused() {
                    wasCancelled = true
                    break chunkLoop
                }
                let end = got + chunkSize - 1
                var hdrs = baseHeaders
                hdrs["Range"] = "bytes=\(got)-\(end)"
                let resp = HTTPClient.syncGet(link, headers: hdrs, timeout: 120)

                // 200: server ignored Range and returned full body. Only treat as complete if no transport error.
                if resp.statusCode == 200 && resp.error == nil {
                    do {
                        try resp.data.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                        got = fileSize(outPath)
                        total = got
                        onProgress(got, total, outPath)
                    } catch {
                        errorReason = "写入文件失败"
                    }
                    break chunkLoop
                }

                // 416: Range not satisfiable; verify local length against remote total
                if resp.statusCode == 416 {
                    let t = Parsing.rangeTotal(resp.header("content-range"))
                    if got > 0 && (t <= 0 || got >= t) { break chunkLoop }
                    retries += 1
                    if retries > maxRetries {
                        errorReason = "远端范围异常"
                        break chunkLoop
                    }
                    continue chunkLoop
                }

                // 206: Partial content
                if resp.statusCode == 206 {
                    let raw = resp.data
                    let t = Parsing.rangeTotal(resp.header("content-range"))
                    if t > 0 { total = t }

                    if resp.error != nil {
                        // Save valid prefix for resume, but never treat errored transfer as completed
                        if !raw.isEmpty && (total <= 0 || got + raw.count <= total) {
                            do {
                                if got == 0 {
                                    try raw.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                                } else if let fh = FileHandle(forWritingAtPath: outPath) {
                                    fh.seekToEndOfFile(); fh.write(raw); try? fh.close()
                                }
                                got = fileSize(outPath)
                                onProgress(got, total > 0 ? total : knownTotal, outPath)
                                retries = 0
                            } catch {
                                errorReason = "磁盘写入失败"
                                break chunkLoop
                            }
                        } else {
                            retries += 1
                            if retries > maxRetries {
                                errorReason = "下载失败（网络中断或直链失效）"
                                break chunkLoop
                            }
                        }
                        continue chunkLoop
                    }

                    if raw.isEmpty {
                        if total > 0 && got >= total { break chunkLoop }
                        retries += 1
                        if retries > maxRetries {
                            errorReason = "空响应体"
                            break chunkLoop
                        }
                        continue chunkLoop
                    }

                    // Validate Content-Range start matches got to prevent duplicate-prefix corruption
                    if let cr = resp.header("content-range").split(separator: "/").first {
                        let s = cr.trimmingCharacters(in: .whitespaces).lowercased()
                        let cleaned = s.hasPrefix("bytes ") ? String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces) : s
                        if let dash = cleaned.firstIndex(of: "-"),
                           let startOffset = Int(cleaned[..<dash].trimmingCharacters(in: .whitespaces)),
                           startOffset != got {
                            retries += 1
                            if retries > maxRetries {
                                errorReason = "分片偏移不一致"
                                break chunkLoop
                            }
                            continue chunkLoop
                        }
                    }

                    do {
                        if got == 0 {
                            try raw.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                        } else if let fh = FileHandle(forWritingAtPath: outPath) {
                            fh.seekToEndOfFile()
                            fh.write(raw)
                            try? fh.close()
                        } else {
                            try raw.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                        }
                    } catch {
                        errorReason = "磁盘写入失败"
                        break chunkLoop
                    }

                    got = fileSize(outPath)
                    onProgress(got, total > 0 ? total : knownTotal, outPath)
                    retries = 0

                    if total > 0 {
                        knownTotal = total
                        if got >= total { break chunkLoop }
                        continue chunkLoop
                    } else if raw.count < chunkSize {
                        break chunkLoop
                    }
                    continue chunkLoop
                }

                // Other errors / 5xx / rate limit
                retries += 1
                if retries > maxRetries {
                    errorReason = "下载失败（网络中断或直链失效）"
                    break chunkLoop
                }
                Thread.sleep(forTimeInterval: 0.4)
                continue chunkLoop
            }

            if !wasCancelled && errorReason.isEmpty {
                if got > 0 && got < minValidAudioBytes {
                    try? fm.removeItem(atPath: outPath)
                    errorReason = "资源暂时无法播放（只拿到提示音）"
                } else if got > 0 {
                    var realPath = outPath
                    if outPath != finalPath {
                        try? fm.removeItem(atPath: finalPath)
                        do {
                            try fm.moveItem(atPath: outPath, toPath: finalPath)
                            realPath = finalPath
                        } catch {
                            realPath = outPath
                        }
                    }
                    audioPath = realPath
                    finalBytes = got
                } else {
                    errorReason = "下载失败（文件为空）"
                }
            }
        }

        var lyricBytes = 0
        var savedLyricPath = ""
        if wantLyric && !wasCancelled {
            let lb = MusicEngine.saveLyric(for: song, targetPath: lrcOut, mode: lyricMode)
            if lb > 0 {
                lyricBytes = lb
                savedLyricPath = lrcOut
                onLyricDone(lb, lrcOut)
            }
        }

        // Cover download & tag embedding (best-effort; never fails audio result)
        if !audioPath.isEmpty && (wantCover || wantEmbed) && !wasCancelled {
            let covPath = (outDir as NSString).appendingPathComponent("\(base).jpg")
            var haveCov = false
            if wantCover {
                haveCov = MusicEngine.fetchCover(for: song, destPath: covPath)
            }
            if wantEmbed && (audioExt == "mp3" || audioExt == "flac") {
                var embPath: String? = haveCov ? covPath : nil
                var tempCov = false
                if embPath == nil && !wantCover {
                    let tmp = (outDir as NSString).appendingPathComponent("\(base).jpg.embed")
                    if MusicEngine.fetchCover(for: song, destPath: tmp) {
                        embPath = tmp
                        tempCov = true
                    }
                }
                let lyrText = (wantLyric && fm.fileExists(atPath: lrcOut))
                    ? ((try? String(contentsOfFile: lrcOut, encoding: .utf8)) ?? "")
                    : ""
                TagEmbedder.embed(
                    audioPath: audioPath,
                    ext: audioExt,
                    title: song.name,
                    artist: song.artist,
                    album: song.album,
                    coverPath: embPath,
                    lyricText: lyrText
                )
                if tempCov, let ep = embPath {
                    try? fm.removeItem(atPath: ep)
                }
            }
        }

        return DownloadResult(
            success: !audioPath.isEmpty && !wasCancelled,
            cancelled: wasCancelled,
            finalBytes: finalBytes,
            totalBytes: max(knownTotal, finalBytes),
            finalPath: audioPath,
            errorReason: errorReason,
            lyricBytes: lyricBytes,
            lyricPath: savedLyricPath
        )
    }
}
