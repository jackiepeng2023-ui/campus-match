import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 即時連線：WebSocket 只負責收推送，寫入一律走 REST（《軟體工程架構 3.1》第 9 節），協定和網頁相同。
/// 連線後第一則訊框送登入憑證；每 25 秒 ping，10 秒沒有回 pong 就當成斷線；
/// 斷線後自動重連（1、2、4…最長 30 秒），重連期間每 10 秒送出一次 poll 事件，畫面改用輪詢；
/// 重連成功時送出 resync 事件，畫面用最後一則訊息的編號補漏。
@MainActor
final class Realtime {
    enum State: String { case idle, connecting, open, polling }
    enum Event {
        /// 連上了（again：這是斷線之後重新連上的，要補漏）
        case resync(again: Bool)
        /// 連不上的期間每 10 秒一次
        case poll
        /// 伺服器推送的事件
        case push(RealtimeEvent)
    }

    var onEvent: (Event) -> Void = { _ in }
    var onState: (State) -> Void = { _ in }
    private(set) var state: State = .idle { didSet { if state != oldValue { onState(state) } } }

    private let api: APIClient
    private var wanted = false
    private var retry = 0
    private var socket: URLSessionWebSocketTask?
    private var reader: Task<Void, Never>?
    private var pinger: Task<Void, Never>?
    private var pongWait: Task<Void, Never>?
    private var retryWait: Task<Void, Never>?
    private var poller: Task<Void, Never>?

    init(api: APIClient = .shared) { self.api = api }

    /// 登入後呼叫；重複呼叫沒有作用
    func connect() {
        if wanted { return }
        wanted = true; retry = 0
        open()
    }

    /// 登出時呼叫
    func disconnect() {
        wanted = false
        cancelTimers(); stopPolling()
        let s = socket; socket = nil
        reader?.cancel(); reader = nil
        s?.cancel(with: .goingAway, reason: nil)
        state = .idle
    }

    /// App 回到前景時：如果連線已經斷了就立刻重連，不等倒數
    func wake() {
        guard wanted, socket == nil else { return }
        retryWait?.cancel(); retryWait = nil
        open()
    }

    static func seconds(_ s: Double) -> UInt64 { UInt64(s * 1_000_000_000) }
    /// 第 n 次重連前等幾秒：1、2、4、8、16、30、30…
    static func backoff(_ n: Int) -> Double { min(30, pow(2, Double(max(0, min(n, 10))))) }

    private func open() {
        guard wanted, let token = api.token, let url = api.socketURL else { return }
        let s = URLSession.shared.webSocketTask(with: url)
        socket = s
        if state != .polling { state = .connecting }
        s.resume()
        reader = Task { [weak self] in
            do {
                let auth = try JSONEncoder().encode(RealtimeFrame(type: "auth", token: token))
                try await s.send(.string(String(decoding: auth, as: UTF8.self)))
                while !Task.isCancelled {
                    let frame = try await s.receive()
                    guard case .string(let text) = frame, let event = Realtime.decode(text) else { continue }
                    self?.handle(event, from: s)
                }
            } catch { /* 斷線：下面統一處理 */ }
            self?.closed(s)
        }
    }

    /// 伺服器送來的一則訊框 → 事件；格式不對就略過
    nonisolated static func decode(_ text: String) -> RealtimeEvent? { try? JSONDecoder().decode(RealtimeEvent.self, from: Data(text.utf8)) }

    private func handle(_ event: RealtimeEvent, from s: URLSessionWebSocketTask) {
        guard s === socket else { return }
        switch event.type {
        case "ready":
            let again = retry > 0 || state == .polling
            retry = 0
            stopPolling()
            state = .open
            startPing(s)
            onEvent(.resync(again: again))
        case "pong":
            pongWait?.cancel(); pongWait = nil
        case "error":
            // 憑證失效：不再重連，API 的 401 會帶回登入頁
            if event.code == "UNAUTHORIZED" { wanted = false }
            // 帳號被停權（FR-24）：不再重連，回登入頁說明原因
            if event.code == "ACCOUNT_SUSPENDED" {
                wanted = false
                NotificationCenter.default.post(name: .accountSuspended, object: APIClient.suspendedText(event.errorText, event.reasons ?? []))
            }
        default:
            onEvent(.push(event))
        }
    }

    private func startPing(_ s: URLSessionWebSocketTask) {
        pinger?.cancel()
        pinger = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Realtime.seconds(25))
                guard !Task.isCancelled, let me = self, me.socket === s else { return }
                try? await s.send(.string("{\"type\":\"ping\"}"))
                me.pongWait?.cancel()
                me.pongWait = Task {
                    try? await Task.sleep(nanoseconds: Realtime.seconds(10))
                    if !Task.isCancelled { s.cancel(with: .abnormalClosure, reason: nil) }      // 10 秒沒回 pong 就當成斷線
                }
            }
        }
    }

    private func closed(_ s: URLSessionWebSocketTask) {
        guard s === socket else { return }
        socket = nil
        cancelTimers()
        if wanted { scheduleRetry() } else { stopPolling(); state = .idle }
    }

    private func scheduleRetry() {
        startPolling()
        let wait = Realtime.backoff(retry)
        retry += 1
        retryWait?.cancel()
        retryWait = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Realtime.seconds(wait))
            if !Task.isCancelled { self?.open() }
        }
    }

    private func startPolling() {
        if poller != nil { return }
        state = .polling
        poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Realtime.seconds(10))
                if Task.isCancelled { return }
                self?.onEvent(.poll)
            }
        }
    }
    private func stopPolling() { poller?.cancel(); poller = nil }
    private func cancelTimers() {
        pinger?.cancel(); pinger = nil
        pongWait?.cancel(); pongWait = nil
        retryWait?.cancel(); retryWait = nil
    }
}
