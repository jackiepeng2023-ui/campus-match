import SwiftUI

/// 主選單五格：找比賽、找隊友、找老師、訊息、個人頁（和網頁相同）
enum AppTab: String, Hashable, CaseIterable {
    case competitions, teams, teachers, messages, profile
    var title: String {
        switch self {
        case .competitions: return L("找比賽")
        case .teams: return L("找隊友")
        case .teachers: return L("找老師")
        case .messages: return L("訊息")
        case .profile: return L("個人頁")
        }
    }
    var icon: String {
        switch self {
        case .competitions: return "trophy"
        case .teams: return "person.2"
        case .teachers: return "graduationcap"
        case .messages: return "bubble.left"
        case .profile: return "person"
        }
    }
}

/// 分頁裡往下一層的畫面
enum Route: Hashable {
    case competition(Int)
    case team(Int)
    case chat(Int)
    case resume(Int)
    case review(Int)
    case notifications
    case account
    case assistant
}

/// 畫面上方跳出來的一行訊息
struct Toast: Identifiable, Equatable {
    enum Kind { case info, success, error }
    let id = UUID()
    let message: String
    let kind: Kind
}

/// 全域狀態：登入者、參考資料、通知未讀數、對話列表（訊息分頁的紅點由它算）、即時連線、目前在哪一頁
@MainActor
final class AppState: ObservableObject {
    @Published var me: Me?
    @Published var meta: Meta?
    @Published var booting = true
    @Published var toast: Toast?
    @Published var unread = 0
    @Published var conversations: [Conversation] = []
    @Published var convLoaded = false
    @Published var online: Realtime.State = .idle
    @Published var tab: AppTab = .competitions
    @Published var paths: [AppTab: [Route]] = [:]
    /// 找老師的排序依據要帶哪一場比賽（從比賽頁、報名追蹤連過來時設定）
    @Published var teacherCompetition: Int?
    /// 找隊友那一格停在「找同學」（否則是「找隊伍」）
    @Published var teamsPeople = false
    /// 「找同學」一打開要先篩哪一項技能（成長方向的「找會這項技能的隊友」帶過來）
    @Published var peopleSkill: Int?
    /// 個人頁停在哪一個分頁、編輯履歷停在哪一段
    @Published var profileTab = ProfileTab.view
    @Published var profileSection = EditSection.basic
    /// 個人管理中心停在「帳號設定」（否則是「我的找隊友」）
    @Published var accountSettings = false
    /// 找比賽那一格要不要打開「投稿比賽」
    @Published var showSubmit = false
    /// AI 助理上一次開著的對話：離開去看比賽、履歷再回來，接著原本的對話（不影響畫面，不用 @Published）
    var assistantSession: Int?
    /// 目前開著的對話：這個對話的新訊息不算未讀
    var activeConversation: Int?

    let api = APIClient.shared
    let realtime = Realtime()
    private var listeners: [UUID: (Realtime.Event) -> Void] = [:]
    private var reloadSoon: Task<Void, Never>?

    var unreadMessages: Int { conversations.reduce(0) { $0 + $1.unread } }
    var isStudent: Bool { me?.isAdmin == false }

    init() {
        realtime.onEvent = { [weak self] event in self?.handle(event) }
        realtime.onState = { [weak self] state in self?.online = state }
    }

    // MARK: 登入、登出

    func bootstrap() async {
        if meta == nil { meta = try? await api.get("/meta", as: Meta.self) }
        if api.token != nil { await reloadMe() }
        booting = false
        if me != nil { started() }
    }

    func reloadMe() async {
        do { let m = try await api.get("/me", as: Me.self); me = m; unread = m.unreadNotifications }
        catch { if api.token == nil && !error.isCancellation && !DevShots.active { me = nil } }      // 憑證失效（401）才登出；請求被取消不算
    }

    /// 登入或註冊成功之後
    func signedIn(_ auth: AuthResponse) {
        api.token = auth.token
        me = auth.user
        unread = auth.user.unreadNotifications
        tab = .competitions
        paths = [:]
        started()
        if let t = UserDefaults.standard.string(forKey: "deviceToken") {
            Task { _ = try? await api.post("/me/device-tokens", DeviceTokenBody(token: t), as: EmptyResponse.self) }
        }
    }

    func logout() {
        realtime.disconnect()
        api.token = nil
        me = nil
        conversations = []; convLoaded = false; unread = 0
        paths = [:]; tab = .competitions
        teamsPeople = false; peopleSkill = nil; profileTab = .view; profileSection = .basic; accountSettings = false; showSubmit = false; assistantSession = nil
    }

    /// 登入後連上即時通道、載入對話列表
    private func started() {
        guard isStudent, !DevShots.active else { return }
        realtime.connect()
        Task { await loadConversations() }
    }

    // MARK: 訊息

    /// 成功或提示
    func notify(_ message: String, _ kind: Toast.Kind = .info) {
        let t = Toast(message: message, kind: kind)
        toast = t
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }
    /// 畫面離開時還沒回來的請求會被取消，那不是錯誤，不跳訊息
    func fail(_ error: Error) {
        if error.isCancellation { return }
        notify(error.localizedDescription, .error)
    }

    /// 統一處理 API 動作：成功回傳 true，失敗跳出錯誤訊息
    @discardableResult
    func run(_ work: () async throws -> Void) async -> Bool {
        do { try await work(); return true } catch { fail(error); return false }
    }

    // MARK: 對話列表與未讀數

    @discardableResult
    func loadConversations() async -> [Conversation] {
        guard isStudent else { return [] }
        if let list = try? await api.get("/conversations", as: [Conversation].self) { conversations = list; convLoaded = true }
        return conversations
    }
    /// 短時間內來好幾個事件時只重新載入一次
    func loadConversationsSoon() {
        reloadSoon?.cancel()
        reloadSoon = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            if !Task.isCancelled { await self?.loadConversations() }
        }
    }
    func refreshUnread() async {
        if let list = try? await api.get("/me/notifications", as: NotificationList.self) { unread = list.unread }
    }
    /// 這個對話的訊息都看過了
    func markRead(conversation id: Int) {
        if let i = conversations.firstIndex(where: { $0.id == id }), conversations[i].unread != 0 { conversations[i].unread = 0 }
    }

    // MARK: 即時事件

    /// 畫面訂閱即時事件：for await event in app.events() { … }；畫面消失、task 取消時自動退訂
    func events() -> AsyncStream<Realtime.Event> {
        AsyncStream { continuation in
            let id = UUID()
            listeners[id] = { continuation.yield($0) }
            continuation.onTermination = { [weak self] _ in Task { @MainActor in self?.listeners[id] = nil } }
        }
    }

    private func handle(_ event: Realtime.Event) {
        guard let me = me else { return }
        switch event {
        case .push(let ev):
            switch ev.type {
            case "message.new":
                if let m = ev.message, let i = conversations.firstIndex(where: { $0.id == ev.conversationId }) {
                    var c = conversations.remove(at: i)
                    let preview = String(m.body.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(60))
                    c.lastMessage = Conversation.Last(id: m.id, kind: m.kind, body: preview, senderId: m.senderId, senderName: m.senderName, createdAt: m.createdAt, deleted: m.deleted)
                    c.lastMessageAt = m.createdAt
                    if m.senderId != me.id && activeConversation != c.id { c.unread += 1 }
                    conversations.insert(c, at: 0)
                } else { loadConversationsSoon() }
            case "conversation.updated", "engagement.updated", "team.updated":
                loadConversationsSoon()
            case "notification.new":
                if let n = ev.unread { unread = n }
                if let note = ev.notification { notify(S(note.title)) }
            default: break
            }
        case .resync, .poll:
            loadConversationsSoon()
            Task { await refreshUnread() }
        }
        for listener in listeners.values { listener(event) }
    }

    // MARK: 換頁

    func push(_ route: Route, on tab: AppTab? = nil) {
        let t = tab ?? self.tab
        if t != self.tab { self.tab = t }
        var path = paths[t] ?? []
        if path.last != route { path.append(route) }
        paths[t] = path
    }
    func popToRoot(_ tab: AppTab) { paths[tab] = [] }

    /// 通知與系統訊息裡的連結（和網頁的路徑相同）→ App 的畫面。認不得的回傳 false
    @discardableResult
    func open(link: String) async -> Bool {
        switch AppLink(link) {
        case .engagement(let id):
            var c = conversations.first { $0.kind == "TALK" && $0.engagement?.id == id }
            if c == nil { c = await loadConversations().first { $0.kind == "TALK" && $0.engagement?.id == id } }
            guard let found = c else { notify(L("找不到這個對話"), .error); return false }
            paths[.messages] = [.chat(found.id)]; tab = .messages
        case .conversation(let id): paths[.messages] = [.chat(id)]; tab = .messages
        case .messages: paths[.messages] = []; tab = .messages
        case .team(let id): paths[.teams] = [.team(id)]; tab = .teams
        case .review(let id): paths[.teams] = [.team(id), .review(id)]; tab = .teams
        case .teams: teamsPeople = false; paths[.teams] = []; tab = .teams
        case .people(let skill): teamsPeople = true; peopleSkill = skill; paths[.teams] = []; tab = .teams
        case .competition(let id): paths[.competitions] = [.competition(id)]; tab = .competitions
        case .competitions: paths[.competitions] = []; tab = .competitions
        case .submissions: showSubmit = true; paths[.competitions] = []; tab = .competitions
        case .teachers(let competition): teacherCompetition = competition; paths[.teachers] = []; tab = .teachers
        case .resume(let id): push(.resume(id))
        case .profile: profileTab = .view; paths[.profile] = []; tab = .profile
        case .profileEdit(let section):
            profileTab = .edit
            if let s = section.flatMap({ EditSection(rawValue: $0) }) { profileSection = s }
            paths[.profile] = []; tab = .profile
        case .growth: profileTab = .growth; paths[.profile] = []; tab = .profile
        case .account: accountSettings = false; push(.account)
        case .accountSettings: accountSettings = true; push(.account)
        case .notifications: push(.notifications)
        case .assistant: push(.assistant)
        case .unknown: return false
        }
        return true
    }
}
