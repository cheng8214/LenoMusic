import Foundation

enum LrcParser {
    struct WordScale {
        var a: Int = 1
        var b: Int = 1
    }

    /// Parse `[kuwo:N]` octal scale header
    static func parseKuwoScale(_ raw: String) -> WordScale {
        var sc = WordScale()
        guard raw.contains("[kuwo:") else { return sc }
        for rawLn in raw.split(whereSeparator: \.isNewline) {
            let s = rawLn.trimmingCharacters(in: .whitespaces)
            guard s.hasPrefix("[kuwo:"), let end = s.firstIndex(of: "]") else { continue }
            let start = s.index(s.startIndex, offsetBy: 6)
            guard end > start else { break }
            let num = s[start..<end].trimmingCharacters(in: .whitespaces)
            var v = 0
            var ok = !num.isEmpty
            for ch in num.utf8 {
                if ch < 48 || ch > 55 { ok = false; break }
                v = v * 8 + Int(ch - 48)
            }
            if ok && v > 0 {
                let a = v / 10
                let b = v % 10
                if a > 0 && b > 0 {
                    sc.a = a
                    sc.b = b
                }
            }
            break
        }
        return sc
    }

    private static func parseWordSpan(_ tag: String, scale: WordScale) -> (start: Double, dur: Double)? {
        let parts = tag.split(separator: ",", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        guard parts.count >= 2 else { return nil }
        if let sec = Parsing.parseSecs(parts[0]) {
            return (sec, 0.0)
        }
        guard let x = Int(parts[0]) else { return nil }
        let y = Int(parts[1]) ?? 0
        let sa = max(scale.a, 1)
        let sb = max(scale.b, 1)
        let startMs = abs(Double(x + y)) / Double(sa * 2)
        let durMs = abs(Double(x - y)) / Double(sb * 2)
        return (startMs / 1000.0, durMs / 1000.0)
    }

    static func parse(_ rawInput: String) -> LrcDocument {
        // Strip UTF-8 BOM if present
        var s = rawInput
        if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return LrcDocument()
        }

        let scale = parseKuwoScale(s)
        var rawLines: [(time: Double, text: String, words: [WordTiming])] = []

        for sub in s.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(sub)
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            var idx = line.startIndex
            var timestamps: [Double] = []
            var invalid = false

            while idx < line.endIndex && line[idx] == "[" {
                guard let close = line[idx...].firstIndex(of: "]") else {
                    invalid = true; break
                }
                let inner = String(line[line.index(after: idx)..<close])
                guard let sec = Parsing.parseSecs(inner) else {
                    invalid = true; break
                }
                timestamps.append(sec)
                idx = line.index(after: close)
            }
            if invalid || timestamps.isEmpty { continue }

            // Parse text & inline <x,y> word tags
            var text = ""
            var words: [WordTiming] = []
            var lastStart = -1.0
            var lastEnd = -1.0
            var zeroLead = false
            var seenTag = 0

            while idx < line.endIndex {
                let ch = line[idx]
                if ch == "<" {
                    let next = line.index(after: idx)
                    if let close = line[next...].firstIndex(of: ">") {
                        let tag = String(line[next..<close]).trimmingCharacters(in: .whitespaces)
                        if seenTag == 0, let first = tag.split(separator: ",").first, first.trimmingCharacters(in: .whitespaces) == "0" {
                            zeroLead = true
                        }
                        if let w = parseWordSpan(tag, scale: scale) {
                            lastStart = w.start
                            lastEnd = w.start + w.dur
                        }
                        seenTag += 1
                        idx = line.index(after: close)
                        continue
                    } else {
                        text.append("<")
                        idx = next
                        continue
                    }
                } else {
                    text.append(ch)
                    if lastStart >= 0 {
                        words.append(WordTiming(start: lastStart, end: lastEnd))
                    }
                    idx = line.index(after: idx)
                }
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            if zeroLead, !rawLines.isEmpty {
                rawLines[rawLines.count - 1].text += " " + text
                continue
            }
            for t in timestamps {
                rawLines.append((t, text, words))
            }
        }

        // Stable sort by time
        let sorted = rawLines.enumerated().sorted { a, b in
            if a.element.time != b.element.time { return a.element.time < b.element.time }
            return a.offset < b.offset
        }.map(\.element)

        // Validate and normalize word timings per line
        var finalLines: [LrcLine] = []
        for i in sorted.indices {
            let item = sorted[i]
            var validWords: [WordTiming] = []
            if !item.words.isEmpty {
                let lt = item.time
                var nt = lt + 30.0
                for j in (i + 1)..<sorted.count {
                    if !sorted[j].words.isEmpty {
                        nt = sorted[j].time
                        break
                    }
                }
                let dur = max(nt - lt, 0.3)
                var fixed = item.words
                var mx = -1.0
                for k in fixed.indices {
                    if fixed[k].start < mx {
                        fixed[k].start = mx
                    } else {
                        mx = fixed[k].start
                    }
                }
                let first = fixed[0].start
                let last = fixed[fixed.count - 1].start
                let span = last - first
                let limFirst = max(dur * 1.3 + 0.8, 2.0)
                let limSpan = max(dur * 1.6 + 1.0, 1.5)
                let isAbs = (first >= lt - 1.0 && first <= lt + limFirst && span <= limSpan)
                let isRel = (first <= limFirst && span <= limSpan)
                if isAbs {
                    validWords = fixed
                } else if isRel {
                    validWords = fixed.map { WordTiming(start: lt + $0.start, end: lt + $0.end) }
                }
            }
            finalLines.append(LrcLine(id: i, time: item.time, text: item.text, words: validWords))
        }

        if finalLines.isEmpty {
            // Fallback: untimed plain text lyrics
            var plainLines: [LrcLine] = []
            var idx = 0
            for raw in s.split(separator: "\n") {
                let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { continue }
                if isTagOnlyLine(t) { continue }
                plainLines.append(LrcLine(id: idx, time: -1.0, text: t, words: []))
                idx += 1
            }
            if !plainLines.isEmpty {
                return LrcDocument(lines: plainLines, untimed: true)
            }
        }

        return LrcDocument(lines: finalLines, untimed: false)
    }

    private static func isTagOnlyLine(_ s: String) -> Bool {
        var idx = s.startIndex
        while idx < s.endIndex && s[idx] == "[" {
            guard let close = s[idx...].firstIndex(of: "]") else { return false }
            idx = s.index(after: close)
        }
        return idx >= s.endIndex
    }

    static func indexAt(_ doc: LrcDocument, time: Double) -> Int {
        guard !doc.untimed else { return -1 }
        var hit = -1
        for (i, line) in doc.lines.enumerated() {
            guard line.time >= 0 else { continue }
            if line.time <= time {
                hit = i
            } else {
                return hit
            }
        }
        return hit
    }

    /// Fractional sung character count for karaoke highlighting
    static func wordSungCount(line: LrcLine, at time: Double, nextLineTime: Double) -> Double {
        let totalChars = line.text.count
        guard totalChars > 0 else { return 0 }
        if !line.words.isEmpty {
            let n = line.words.count
            var res = 0.0
            for m in 0..<n {
                let ws = line.words[m].start
                if ws <= time {
                    var e = line.words[m].end
                    let nx = (m + 1 < n) ? line.words[m + 1].start : -1.0
                    if e <= ws + 0.001 { e = nx }
                    if e > ws + 0.001 && nx > ws && e > nx { e = nx }
                    if e <= ws + 0.001 {
                        res = Double(m + 1)
                    } else if time >= e {
                        res = Double(m + 1)
                    } else {
                        res = Double(m) + min((time - ws) / (e - ws), 1.0)
                    }
                }
            }
            return min(res, Double(totalChars))
        }
        // Linear fallback when no word timing exists
        let span = max(nextLineTime - line.time, 0.5)
        let frac = max(0, min((time - line.time) / span, 1.0))
        return frac * Double(totalChars)
    }

    static func stageHint(position: Double, doc: LrcDocument, currentIndex: Int) -> String {
        guard !doc.untimed, !doc.lines.isEmpty else { return "" }
        if currentIndex < 0 {
            if let first = doc.lines.first, first.time - position > 1.5 {
                return "前奏中…"
            }
            return ""
        }
        guard currentIndex + 1 < doc.lines.count else { return "" }
        let curT = doc.lines[currentIndex].time
        let nextT = doc.lines[currentIndex + 1].time
        if nextT - position > 6.0 && position - curT > 2.5 {
            return "间奏中…"
        }
        return ""
    }
}
