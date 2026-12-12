import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// REST 客戶端：與網頁共用同一套 /api/v1。登入憑證放在鑰匙圈（Linux 上的契約測試沒有鑰匙圈，改放 UserDefaults）。
final class APIClient {
    static let shared = APIClient()
    private let defaults = UserDefaults.standard

    /// 沒設定過伺服器網址時連哪一台：
    /// 開發版（Xcode 按 Run、模擬器、UI 測試）連這台 Mac 上 Docker 的後端；
    /// 正式版（Product → Archive，送 TestFlight／App Store）連 Azure 示範主機。登入頁的「API 伺服器設定」都可以改。
    static let defaultBase: String = {
        #if DEBUG
        return "http://localhost:8080"
        #else
        return "https://campus-match-9800-4d2c19.azurewebsites.net"
        #endif
    }()

    var baseURL: String {
        get { defaults.string(forKey: "apiBase") ?? APIClient.defaultBase }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/+$", with: "", options: .regularExpression), forKey: "apiBase") }
    }
    private var cached: String??
    var token: String? {
        get { if let c = cached { return c }; let t = TokenStore.read(); cached = .some(t); return t }
        set { cached = .some(newValue); TokenStore.write(newValue) }
    }
    /// WebSocket 端點：和 API 同一個主機
    var socketURL: URL? { URL(string: baseURL.replacingOccurrences(of: "^http", with: "ws", options: .regularExpression) + "/ws") }

    struct RequestError: LocalizedError {
        let status: Int; let code: String; let message: String; let reasons: [String]
        var errorDescription: String? { reasons.isEmpty ? S(message) : S(message) + P("：") + reasons.map { S($0) }.joined(separator: P("；")) }
    }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    func request<T: Decodable>(_ method: String, _ path: String, body: Encodable? = nil, as type: T.Type) async throws -> T {
        let data = try await raw(method, path, body: body)
        if T.self == EmptyResponse.self { return EmptyResponse() as! T }
        do { return try decoder.decode(T.self, from: data) }
        catch { throw RequestError(status: 200, code: "DECODE", message: F("資料格式解析失敗：{0}", "\(error)"), reasons: []) }
    }

    @discardableResult
    func raw(_ method: String, _ path: String, body: Encodable? = nil) async throws -> Data {
        guard let url = URL(string: baseURL + "/api/v1" + path) else { throw RequestError(status: 0, code: "URL", message: L("API 網址無效"), reasons: []) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let t = token { req.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        if let body = body { req.httpBody = try encoder.encode(AnyEncodable(body)) }
        let (data, response) = try await URLSession.shared.data(for: req)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        ServerClock.sync(header: http?.value(forHTTPHeaderField: "X-Server-Time"))
        if status >= 400 {
            let err = try? decoder.decode(APIError.self, from: data)
            if status == 401 && !path.hasPrefix("/auth/") { token = nil; NotificationCenter.default.post(name: .sessionExpired, object: nil) }
            // FR-24：帳號被停權。清掉登入憑證、回登入頁，把原因帶過去
            if status == 403 && err?.code == "ACCOUNT_SUSPENDED" && !path.hasPrefix("/auth/") {
                token = nil
                NotificationCenter.default.post(name: .accountSuspended, object: APIClient.suspendedText(err?.message, err?.reasons ?? []))
            }
            throw RequestError(status: status, code: err?.code ?? "HTTP_\(status)", message: err?.message ?? "HTTP \(status)", reasons: err?.reasons ?? [])
        }
        return data
    }

    func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T { try await request("GET", path, as: type) }
    func post<T: Decodable>(_ path: String, _ body: Encodable? = EmptyBody(), as type: T.Type) async throws -> T { try await request("POST", path, body: body, as: type) }
    func put<T: Decodable>(_ path: String, _ body: Encodable? = EmptyBody(), as type: T.Type) async throws -> T { try await request("PUT", path, body: body, as: type) }
    func delete<T: Decodable>(_ path: String, as type: T.Type) async throws -> T { try await request("DELETE", path, as: type) }
    func delete(_ path: String) async throws { _ = try await raw("DELETE", path) }

    /// 查詢字串：["q": "簡報", "page": "1"] → "?page=1&q=%E7%B0%A1%E5%A0%B1"；值是空的那一項不帶
    static func query(_ items: [String: String?]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        let parts = items.compactMap { k, v -> String? in
            guard let v = v, !v.isEmpty else { return nil }
            return k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.sorted()
        return parts.isEmpty ? "" : "?" + parts.joined(separator: "&")
    }
}

struct EmptyBody: Encodable {}
struct EmptyResponse: Decodable { init() {} }

/// 讓任何 Encodable 都能被 JSONEncoder 編碼
struct AnyEncodable: Encodable {
    private let encodeFn: (Encoder) throws -> Void
    init(_ value: Encodable) { encodeFn = value.encode }
    func encode(to encoder: Encoder) throws { try encodeFn(encoder) }
}

extension Notification.Name {
    static let sessionExpired = Notification.Name("sessionExpired")
    /// 帳號被停權（API 的 403 或即時連線的 error）；object 是給登入頁顯示的那句話
    static let accountSuspended = Notification.Name("accountSuspended")
}

extension APIClient {
    /// 停權的說明：伺服器的那句話加上原因與聯絡信箱（中文的部分照字典換成英文）
    static func suspendedText(_ message: String?, _ reasons: [String]) -> String {
        ([S(message ?? "這個帳號已經停權，暫時不能使用")] + reasons.map { S($0) }).joined(separator: " ")
    }
}

extension Error {
    /// 畫面離開（或重新出現）時，還沒回來的請求會被取消；那不是錯誤，不要跳訊息、也不要把人帶離這一頁
    var isCancellation: Bool { self is CancellationError || (self as? URLError)?.code == .cancelled }
}

/// 登入憑證的存放處：iOS 用鑰匙圈（裝置第一次解鎖之後才讀得到，不會跟著備份到別的裝置）
enum TokenStore {
    private static let service = "io.github.jackiepeng2023-ui.fomo", account = "token"

    static func read() -> String? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data { return String(data: data, encoding: .utf8) }
        return nil
        #else
        return UserDefaults.standard.string(forKey: "token")
        #endif
    }

    static func write(_ value: String?) {
        #if canImport(Security)
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value = value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
        #else
        UserDefaults.standard.set(value, forKey: "token")
        #endif
    }
}
