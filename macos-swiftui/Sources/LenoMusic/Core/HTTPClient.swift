import Foundation

struct HTTPResponse {
    var statusCode: Int = 0
    var data: Data = Data()
    var headers: [String: String] = [:]
    var error: Error?

    var ok: Bool {
        statusCode >= 200 && statusCode < 300 && error == nil
    }

    var bodyString: String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }

    func header(_ name: String) -> String {
        let low = name.lowercased()
        for (k, v) in headers {
            if k.lowercased() == low {
                return v
            }
        }
        return ""
    }
}

private final class InsecureDelegate: NSObject, URLSessionTaskDelegate, URLSessionDelegate {
    let followRedirects: Bool

    init(followRedirects: Bool = true) {
        self.followRedirects = followRedirects
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(followRedirects ? request : nil)
    }
}

enum HTTPClient {
    static let chromeUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
    static let okhttpUA = "okhttp/3.10.0"

    private static let sharedDelegate = InsecureDelegate(followRedirects: true)
    private static let noRedirectDelegate = InsecureDelegate(followRedirects: false)

    private static func makeSession(timeout: TimeInterval, followRedirects: Bool) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 10
        config.httpMaximumConnectionsPerHost = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config,
                          delegate: followRedirects ? sharedDelegate : noRedirectDelegate,
                          delegateQueue: nil)
    }

    // Reuse two shared sessions for connection pooling (TLS keep-alive across searches/probes)
    private static let defaultSession = makeSession(timeout: 20, followRedirects: true)
    private static let noRedirectSession = makeSession(timeout: 20, followRedirects: false)

    static func syncRequest(
        url urlString: String,
        method: String = "GET",
        body: Data? = nil,
        headers: [String: String] = [:],
        userAgent: String = chromeUA,
        timeout: TimeInterval = 20,
        followRedirects: Bool = true
    ) -> HTTPResponse {
        guard let url = URL(string: urlString) else {
            return HTTPResponse(statusCode: 0, error: URLError(.badURL))
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let session = followRedirects ? defaultSession : noRedirectSession
        let sem = DispatchSemaphore(value: 0)
        var result = HTTPResponse()

        let task = session.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse {
                result.statusCode = http.statusCode
                var h: [String: String] = [:]
                for (k, v) in http.allHeaderFields {
                    h[String(describing: k)] = String(describing: v)
                }
                result.headers = h
            }
            if let data { result.data = data }
            result.error = error
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + timeout + 5)
        if result.statusCode == 0 && result.error == nil {
            task.cancel()
            result.error = URLError(.timedOut)
        }
        return result
    }

    static func syncGet(_ url: String, headers: [String: String] = [:], ua: String = chromeUA, timeout: TimeInterval = 20) -> HTTPResponse {
        syncRequest(url: url, method: "GET", headers: headers, userAgent: ua, timeout: timeout)
    }

    static func syncPost(_ url: String, body: String, headers: [String: String] = [:], ua: String = chromeUA, timeout: TimeInterval = 20) -> HTTPResponse {
        syncRequest(url: url, method: "POST", body: Data(body.utf8), headers: headers, userAgent: ua, timeout: timeout)
    }

    static func syncHead(_ url: String, headers: [String: String] = [:], ua: String = chromeUA, timeout: TimeInterval = 10) -> HTTPResponse {
        syncRequest(url: url, method: "HEAD", headers: headers, userAgent: ua, timeout: timeout)
    }

    static func redirectTarget(_ url: String, headers: [String: String] = [:], ua: String = chromeUA, timeout: TimeInterval = 10) -> String {
        let resp = syncRequest(url: url, method: "GET", headers: headers, userAgent: ua, timeout: timeout, followRedirects: false)
        var loc = resp.header("location").trimmingCharacters(in: .whitespacesAndNewlines)
        if loc.isEmpty {
            let trimmed = resp.bodyString.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{"),
               let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let u = obj["url"] as? String {
                loc = u.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard loc.hasPrefix("http"), loc != url else { return "" }
        return loc
    }
}

// MARK: - JSON Safe Accessors

extension Dictionary where Key == String, Value == Any {
    func str(_ key: String, _ dflt: String = "") -> String {
        guard let v = self[key], !(v is NSNull) else { return dflt }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return String(describing: v)
    }

    func intVal(_ key: String, _ dflt: Int = 0) -> Int {
        guard let v = self[key], !(v is NSNull) else { return dflt }
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) ?? dflt }
        return dflt
    }

    func dict(_ key: String) -> [String: Any]? {
        self[key] as? [String: Any]
    }

    func array(_ key: String) -> [Any]? {
        self[key] as? [Any]
    }
}
