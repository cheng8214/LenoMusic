import Foundation

enum HistoryStore {
    static let maxItems = 500

    static var storePath: String {
        (SettingsStore.appDir as NSString).appendingPathComponent("history.json")
    }

    static func load() -> [HistoryItem] {
        guard FileManager.default.fileExists(atPath: storePath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: storePath)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[Any]] else {
            return []
        }
        return items.map { HistoryItem.fromArray($0) }
    }

    @discardableResult
    static func saveAll(_ items: [HistoryItem]) -> Bool {
        do {
            try FileManager.default.createDirectory(atPath: SettingsStore.appDir, withIntermediateDirectories: true)
            let root: [String: Any] = [
                "version": 1,
                "items": items.prefix(maxItems).map { $0.toArray() }
            ]
            let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted])
            try data.write(to: URL(fileURLWithPath: storePath), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func append(_ newItems: [HistoryItem]) -> [HistoryItem] {
        guard !newItems.isEmpty else { return load() }
        var combined = newItems + load()
        if combined.count > maxItems {
            combined = Array(combined.prefix(maxItems))
        }
        saveAll(combined)
        return combined
    }

    @discardableResult
    static func clear() -> Bool {
        saveAll([])
    }

    static func remove(at idx: Int) -> [HistoryItem] {
        var cur = load()
        guard idx >= 0, idx < cur.count else { return cur }
        cur.remove(at: idx)
        saveAll(cur)
        return cur
    }

    /// Batch rename files tracked in history according to new filename order, including .lrc/.lrcx/.jpg sidecars
    static func renameFiles(order: NameOrder) -> (renamed: Int, skipped: Int) {
        let fm = FileManager.default
        var items = load()
        var ok = 0
        var skip = 0
        for i in items.indices {
            let p = items[i].path
            guard !p.isEmpty, fm.fileExists(atPath: p) else { skip += 1; continue }
            let nb = Parsing.labelBase(items[i].label, order: order)
            guard !nb.isEmpty else { skip += 1; continue }
            let url = URL(fileURLWithPath: p)
            let dir = url.deletingLastPathComponent().path
            let ext = url.pathExtension
            let stem = url.deletingPathExtension().lastPathComponent
            let newPath = (dir as NSString).appendingPathComponent(ext.isEmpty ? nb : "\(nb).\(ext)")
            if newPath != p && fm.fileExists(atPath: newPath) {
                skip += 1
                continue
            }
            if newPath != p {
                do {
                    try fm.moveItem(atPath: p, toPath: newPath)
                } catch {
                    skip += 1
                    continue
                }
            }
            for sideExt in ["lrc", "lrcx", "jpg"] {
                let ol = (dir as NSString).appendingPathComponent("\(stem).\(sideExt)")
                let nl = (dir as NSString).appendingPathComponent("\(nb).\(sideExt)")
                if fm.fileExists(atPath: ol), ol != nl, !fm.fileExists(atPath: nl) {
                    try? fm.moveItem(atPath: ol, toPath: nl)
                }
            }
            items[i].path = newPath
            ok += 1
        }
        saveAll(items)
        return (ok, skip)
    }
}
