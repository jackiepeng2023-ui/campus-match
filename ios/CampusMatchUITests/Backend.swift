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
/// 秒數寫到小數一位
func tenths(_ seconds: Double) -> String { String(format: "%.1f", seconds) }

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

    // MARK: 連線

    /// 一個可以連的位址（localhost 會解析出 IPv4 的 127.0.0.1 和 IPv6 的 ::1 兩個）
    private struct Address {
        let family: Int32, type: Int32, proto: Int32
        let bytes: [UInt8]
        var name: String { family == AF_INET ? "IPv4" : family == AF_INET6 ? "IPv6" : "family \(family)" }
    }
    /// 第一次連線時挑好的那一個位址，之後都用它
    private var chosen: Address?
    /// 挑位址時每一個試出來的結果（寫進測試結果，連不上時查原因用）
    private(set) var probes: [String] = []

    private func resolve() throws -> [Address] {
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
        var out: [Address] = []
        var node = list
        while let n = node {
            if let a = n.pointee.ai_addr {
                let raw = UnsafeRawBufferPointer(start: UnsafeRawPointer(a), count: Int(n.pointee.ai_addrlen))
                out.append(Address(family: n.pointee.ai_family, type: n.pointee.ai_socktype, proto: n.pointee.ai_protocol, bytes: [UInt8](raw)))
            }
            node = n.pointee.ai_next
        }
        return out.filter { $0.family == AF_INET } + out.filter { $0.family != AF_INET }      // 先試 IPv4
    }

    /// 連上一個位址，回傳 socket；seconds 秒內連不上就丟錯誤
    private func open(_ a: Address, seconds: Int32) throws -> Int32 {
        let fd = socket(a.family, a.type, a.proto)
        guard fd >= 0 else { throw Fail("開不了 socket（errno \(errno)）") }
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)                                  // 先不等待：連線自己算時間，不會卡很久
        let started = a.bytes.withUnsafeBytes { connect(fd, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t(a.bytes.count)) }
        if started != 0 {
            guard errno == EINPROGRESS else { let e = errno; close(fd); throw Fail("連不上（errno \(e)）") }
            var waiting = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&waiting, 1, seconds * 1000) > 0 else { close(fd); throw Fail("\(seconds) 秒內連不上") }
            var problem: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &problem, &size)
            guard problem == 0 else { close(fd); throw Fail("連不上（errno \(problem)）") }
        }
        _ = fcntl(fd, F_SETFL, flags)
        #if !canImport(Glibc)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))      // 對方先關連線時不要整個程式被 SIGPIPE 結束
        #endif
        return fd
    }

    /// 在一條連線上送出請求、讀回應。收到的長度夠了（Content-Length）就不再等對方關連線；
    /// 標頭已經收完之後才斷線或被重置，當成正常結束（有的轉接程式關連線時送的是 RST）
    private func talk(_ fd: Int32, _ request: [UInt8], seconds: Int) throws -> Data {
        var wait = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        #if canImport(Glibc)
        let quiet = Int32(MSG_NOSIGNAL)
        #else
        let quiet: Int32 = 0
        #endif
        var sent = 0
        while sent < request.count {
            let n = request[sent...].withUnsafeBytes { send(fd, $0.baseAddress, $0.count, quiet) }
            if n <= 0 { throw Fail("請求送不出去（errno \(errno)，已送 \(sent) 位元組）") }
            sent += n
        }
        var out = Data()
        var chunk = [UInt8](repeating: 0, count: 16384)
        let split = Data("\r\n\r\n".utf8)
        var need: Int?                                                               // 整份回應應該有多長（標頭＋Content-Length）
        while true {
            if let need, out.count >= need { break }
            let n = chunk.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            if n == 0 { break }
            if n < 0 {
                if out.range(of: split) != nil { break }
                throw Fail(out.isEmpty ? "\(seconds) 秒內沒有收到任何回應（errno \(errno)）" : "回應讀到一半斷了（errno \(errno)，收到 \(out.count) 位元組）")
            }
            out.append(chunk, count: n)
            if need == nil, let cut = out.range(of: split) {
                let head = String(decoding: out[out.startIndex..<cut.lowerBound], as: UTF8.self).lowercased()
                if let line = head.components(separatedBy: "\r\n").first(where: { $0.hasPrefix("content-length:") }),
                   let length = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) {
                    need = out.distance(from: out.startIndex, to: cut.upperBound) + length
                }
            }
        }
        return out
    }

    /// 第一次：每個位址用「查健康狀態」試一遍（這個請求重送幾次都沒關係），挑第一個有回應的。
    /// 有的環境 localhost 的其中一種位址連得上卻不會回應，所以不能只看連不連得上
    private func choose() throws -> Address {
        if let chosen { return chosen }
        let ask = [UInt8]("GET /api/v1/health HTTP/1.0\r\nHost: \(host):\(port)\r\nAccept: application/json\r\nConnection: close\r\n\r\n".utf8)
        for a in try resolve() {
            let started = Date()
            do {
                let fd = try open(a, seconds: 4)
                defer { close(fd) }
                let answer = try talk(fd, ask, seconds: 6)
                guard String(decoding: answer.prefix(12), as: UTF8.self).hasPrefix("HTTP/") else { throw Fail("回的不是 HTTP") }
                probes.append("\(a.name) 有回應（\(tenths(Date().timeIntervalSince(started))) 秒）")
                chosen = a
                return a
            } catch {
                probes.append("\(a.name) 不行：\(error)（\(tenths(Date().timeIntervalSince(started))) 秒）")
            }
        }
        throw Fail("連不上後端 \(host):\(port)（\(probes.joined(separator: "；"))）。後端有在跑嗎？（專案根目錄：docker compose --profile app up -d --build）")
    }

    private func exchange(_ request: [UInt8]) throws -> Data {
        let a = try choose()
        let fd: Int32
        do { fd = try open(a, seconds: 6) } catch { throw Fail("連不上後端 \(host):\(port)（\(a.name)）：\(error)") }
        defer { close(fd) }
        // 最多等兩分鐘：重置示範資料在比較慢的機器上（Docker、電腦正忙）要二三十秒以上
        do { return try talk(fd, request, seconds: 120) } catch { throw Fail("後端 \(host):\(port)（\(a.name)）：\(error)") }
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
