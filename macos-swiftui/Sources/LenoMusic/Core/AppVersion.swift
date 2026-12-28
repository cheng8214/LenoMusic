import Foundation

enum AppVersion {
    static let current = "0.2.14"

    // 服务端版本清单地址（gitee 为主，GitHub 备用；扩展名必须为 .txt，gitee raw 对 .json 一律 404）
    static let versionURLs = [
        "https://gitee.com/cheng8214/LenoMusic/raw/main/version.txt",
        "https://raw.githubusercontent.com/cheng8214/LenoMusic/main/version.txt"
    ]

    static let downloadURL = "https://github.com/cheng8214/LenoMusic/releases"

    struct UpdateInfo: Equatable {
        let version: String
        let url: String
        let note: String
    }

    /// "0.2.14" -> [0, 2, 14]; empty / invalid -> []
    static func parseVersion(_ raw: String) -> [Int] {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("v") || t.hasPrefix("V") {
            t.removeFirst()
        }
        guard !t.isEmpty else { return [] }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return [] }
        var out: [Int] = []
        for p in parts {
            let one = p.trimmingCharacters(in: .whitespaces)
            guard !one.isEmpty,
                  one.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let n = Int(one), n >= 0 else {
                return []
            }
            out.append(n)
        }
        return out
    }

    /// Returns true strictly when remote > current (missing segments treated as 0).
    static func isNewer(remote: String, current: String = AppVersion.current) -> Bool {
        let a = parseVersion(remote)
        let b = parseVersion(current)
        guard !a.isEmpty, !b.isEmpty else { return false }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x > y { return true }
            if x < y { return false }
        }
        return false
    }

    /// Parse version.txt JSON body into UpdateInfo.
    static func parseLatest(_ data: Data) -> UpdateInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let ver = root.str("version").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parseVersion(ver).isEmpty else { return nil }
        var url = root.str("url").trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.hasPrefix("http") {
            url = downloadURL
        }
        let note = root.str("note").trimmingCharacters(in: .whitespacesAndNewlines)
        return UpdateInfo(version: ver, url: url, note: note)
    }

    /// Synchronous remote update check (call from a background queue).
    static func checkForUpdate(timeout: TimeInterval = 8) -> UpdateInfo? {
        for url in versionURLs {
            let resp = HTTPClient.syncGet(url, timeout: timeout)
            guard resp.ok else { continue }
            if let info = parseLatest(resp.data), isNewer(remote: info.version, current: current) {
                return info
            }
        }
        return nil
    }
}
