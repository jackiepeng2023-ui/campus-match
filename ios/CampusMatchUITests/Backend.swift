import Foundation
#if canImport(Glibc)
import Glibc
#endif

// 主線 UI 測試用來扮演「另一位同學」與核對結果的小工具：直接呼叫後端的 API。
// 只用 Foundation 和系統的 socket，Linux 上也能編譯、執行（不靠 Xcode 就能先確認這一段是對的）。

struct Fail: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

func obj(_ any: Any?) -> [String: Any] { any as? [String: Any] ?? [:] }
func arr(_ any: Any?) -> [[String: Any]] { any as? [[String: Any]] ?? [] }
func int(_ any: Any?) -> Int? { (any as? NSNumber)?.intValue }
func str(_ any: Any?) -> String { any as? String ?? "" }
func flag(_ any: Any?) -> Bool { (any as? NSNumber)?.boolValue ?? false }

/// 很小的 HTTP 客戶端。直接用 socket、不經過 URLSession：測試程式自己的 App 沒有放行 http 的設定
/// （App Transport Security），本機的後端又只有 http。用 HTTP/1.0：伺服器回完就關連線，讀到結束就是完整的回應。
/// 不記錄請求的內容（裡面有密碼）。
final class Backend {
    let host: String
    let port: Int
    private var token: String?
    /// 登入的那個人的編號
    private(set) var userId = 0

    init(_ base: String) {
        let url = URLComponents(string: base)
        host = url?.host ?? "localhost"
        port = url?.port ?? 8080
    }

    func login(_ account: String, _ password: String) throws {
        token = nil
        let body: [String: Any] = ["account": account, "password": password]
        let answer = try call("POST", "/auth/login", body)
        guard answer.status == 200, let got = obj(answer.json)["token"] as? String else {
            throw Fail("後端登入 \(account) 失敗（HTTP \(answer.status)）。示範密碼如果改過，用環境變數 APP_DEMO_PASSWORD 帶進來")
        }
        token = got
        userId = int(obj(obj(answer.json)["user"])["id"]) ?? 0
    }

    @discardableResult
    func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> (status: Int, json: Any?) {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        var head = "\(method) /api/v1\(path) HTTP/1.0\r\nHost: \(host):\(port)\r\nAccept: application/json\r\nConnection: close\r\n"
        if let token { head += "Authorization: Bearer \(token)\r\n" }
        if method != "GET" { head += "Content-Type: application/json\r\nContent-Length: \(payload.count)\r\n" }
        head += "\r\n"
        var request = Data(head.utf8)
        request.append(payload)
        let raw = try exchange([UInt8](request))
        guard let cut = raw.range(of: Data("\r\n\r\n".utf8)) else { throw Fail("後端的回應看不懂（\(raw.count) 位元組）") }
        let lines = String(decoding: raw[raw.startIndex..<cut.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count >= 2, let status = Int(first[1]) else { throw Fail("後端的回應看不懂：\(lines[0])") }
        var content = Data(raw[cut.upperBound...])
        if lines.contains(where: { $0.lowercased().hasPrefix("transfer-encoding:") && $0.lowercased().contains("chunked") }) { content = Backend.unchunk(content) }
        let json = content.isEmpty ? nil : try? JSONSerialization.jsonObject(with: content, options: [.fragmentsAllowed])
        return (status, json)
    }

    /// 呼叫一次，不是 200 就當成失敗（訊息帶上伺服器給的原因）
    func ok(_ method: String, _ path: String, _ body: [String: Any]? = nil, _ what: String) throws -> Any? {
        let answer = try call(method, path, body)
        guard answer.status == 200 else { throw Fail("\(what)失敗（HTTP \(answer.status)）：\(str(obj(answer.json)["message"]))") }
        return answer.json
    }

    /// 每半秒問一次，直到 done 說好了，或超過秒數
    func until(_ seconds: Double, _ path: String, _ done: (Any?) -> Bool) throws -> Any? {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let answer = try call("GET", path)
            if answer.status == 200, done(answer.json) { return answer.json }
            if Date() >= deadline { return nil }
            usleep(500_000)
        }
    }

    private func exchange(_ request: [UInt8]) throws -> Data {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &list) == 0, list != nil else { throw Fail("找不到後端的主機 \(host)") }
        defer { freeaddrinfo(list) }
        // localhost 可能先解析成 IPv6（::1）再來才是 127.0.0.1：一個一個試
        var fd: Int32 = -1
        var node = list
        while let n = node {
            let s = socket(n.pointee.ai_family, n.pointee.ai_socktype, n.pointee.ai_protocol)
            if s >= 0 {
                if connect(s, n.pointee.ai_addr, n.pointee.ai_addrlen) == 0 { fd = s; break }
                close(s)
            }
            node = n.pointee.ai_next
        }
        guard fd >= 0 else { throw Fail("連不上後端 \(host):\(port)。後端有在跑嗎？（專案根目錄：docker compose --profile app up -d --build）") }
        defer { close(fd) }
        var wait = timeval(tv_sec: 30, tv_usec: 0)                                 // 最多等 30 秒，不會卡住整個測試
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        #if canImport(Glibc)
        let quiet = Int32(MSG_NOSIGNAL)                                            // 對方先關連線時不要整個程式被 SIGPIPE 結束
        #else
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let quiet: Int32 = 0
        #endif
        var sent = 0
        while sent < request.count {
            let n = request[sent...].withUnsafeBytes { send(fd, $0.baseAddress, $0.count, quiet) }
            if n <= 0 { throw Fail("送不到後端 \(host):\(port)（連線中斷）") }
            sent += n
        }
        var out = Data()
        var chunk = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = chunk.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            if n < 0 { throw Fail("讀不到後端的回應（等太久或連線中斷）") }
            if n == 0 { break }
            out.append(chunk, count: n)
        }
        return out
    }

    /// 分塊傳輸（chunked）的內容接回一整份。用 HTTP/1.0 送出時伺服器不該這樣回，保險起見還是處理
    private static func unchunk(_ data: Data) -> Data {
        var out = Data()
        var at = data.startIndex
        let newline = Data("\r\n".utf8)
        while at < data.endIndex, let lineEnd = data.range(of: newline, in: at..<data.endIndex) {
            let sizeText = String(decoding: data[at..<lineEnd.lowerBound], as: UTF8.self).split(separator: ";").first.map(String.init) ?? ""
            guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16), size > 0 else { break }
            let start = lineEnd.upperBound
            let end = data.index(start, offsetBy: size, limitedBy: data.endIndex) ?? data.endIndex
            out.append(data[start..<end])
            at = data.index(end, offsetBy: 2, limitedBy: data.endIndex) ?? data.endIndex
        }
        return out
    }
}
