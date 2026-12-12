import Foundation

// 3.1 即時通訊的資料模型：對話、訊息、WebSocket 推送的事件。
// 寫入一律走 REST；WebSocket 只收推送（《軟體工程架構 3.1》第 9 節）。只用 Foundation，Linux 上的契約測試會編譯這個檔案。

/// 對話。kind：TALK 是申請或邀請的洽談（兩個人），TEAM 是隊伍群組
struct Conversation: Codable, Identifiable {
    struct Comp: Codable { let id: Int; let name: String; let applyDeadline: String?; let daysLeft: Int? }
    /// 洽談對話掛著的那一筆申請或邀請。role：RESPONDER 是該回覆的人，INITIATOR 是送出的人
    struct Eng: Codable { let id: Int; let roleId: Int; let direction: String; var status: String; let role: String; let dueAt: String }
    struct Last: Codable { let id: Int; let kind: String; let body: String; let senderId: Int?; let senderName: String?; let createdAt: String; let deleted: Bool?; var removed: Bool? = nil }
    struct Peer: Codable { let id: Int; let name: String; let department: String; let college: String; let degree: String; let year: Int }
    struct Team: Codable { let id: Int; let title: String; var status: String }
    struct Member: Codable, Identifiable { let userId: Int; let name: String; let department: String; let college: String; let degree: String; let year: Int; let isOwner: Bool; let joinedAt: String; var id: Int { userId } }
    let id: Int; let kind: String; let isOwner: Bool; var readOnly: Bool; var unread: Int; let lastReadMessageId: Int?
    var lastMessage: Last?; var lastMessageAt: String?; let memberCount: Int?; let peer: Peer?; let team: Team; let competition: Comp?; var engagement: Eng?
    /// 只有單一對話（GET /conversations/{id}）才有
    let members: [Member]?
    /// FR-19（洽談對話才有）：我封鎖了對方；能不能傳訊息（對話結束、或兩人之間有封鎖就不能）
    var blockedByMe: Bool? = nil
    var canMessage: Bool? = nil
}

/// 訊息。kind：TEXT 是同學打的字，SYSTEM 是系統訊息（senderId 可能是空的）
struct ChatMessage: Codable, Identifiable, Equatable {
    let id: Int; let conversationId: Int; let kind: String; let body: String; let senderId: Int?; let senderName: String?
    let createdAt: String; let deleted: Bool?; let clientId: String?
    /// FR-24：管理員處理檢舉時移除；內容是空的
    var removed: Bool? = nil
}
struct ConversationRef: Codable { let conversationId: Int }
struct ReadResult: Codable { let unreadTotal: Int? }
struct SendBody: Encodable { let body: String; let clientId: String }
/// FR-19：檢舉一則訊息、封鎖、封鎖名單
struct ReportBody: Encodable { let reason: String; let note: String; let block: Bool }
struct ReportResult: Codable { let id: Int; let status: String; let blocked: Bool }
struct BlockResult: Codable { let blocked: Bool; let closedEngagements: Int? }
struct BlockedUser: Codable, Identifiable { let userId: Int; let name: String; let department: String; let college: String; let createdAt: String; var id: Int { userId } }
/// FR-01：重新寄驗證信
struct ResendResult: Codable { let verified: Bool; let sent: Bool }
/// 檢舉的原因：和伺服器的清單一樣
enum ReportReason: String, CaseIterable, Identifiable {
    case harassment = "HARASSMENT", spam = "SPAM", inappropriate = "INAPPROPRIATE", other = "OTHER"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .harassment: return L("騷擾或攻擊")
        case .spam: return L("廣告或洗版")
        case .inappropriate: return L("不當內容")
        case .other: return L("其他")
        }
    }
}
struct ReadBody: Encodable { let messageId: Int }

/// WebSocket 推送的事件。type：ready、pong、error、message.new、notification.new、engagement.updated、team.updated、conversation.updated。
/// 每一種事件帶的欄位不同，而且 message 在 message.new 是一則訊息、在 error 是一句話，所以逐欄寬鬆地解：解不開的欄位當成沒有，只有 type 必要。
struct RealtimeEvent: Decodable {
    struct Notice: Decodable { let type: String?; let title: String; let body: String?; let link: String? }
    let type: String
    let userId: Int?; let code: String?; let errorText: String?; let reasons: [String]?
    let conversationId: Int?; let message: ChatMessage?
    let unread: Int?; let notification: Notice?
    let engagementId: Int?; let caseId: Int?; let status: String?; let readOnly: Bool?; let left: Bool?

    private enum Key: String, CodingKey { case type, userId, code, reasons, message, conversationId, unread, notification, engagementId, caseId, status, readOnly, left }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        type = try c.decode(String.self, forKey: .type)
        userId = try? c.decode(Int.self, forKey: .userId)
        code = try? c.decode(String.self, forKey: .code)
        message = try? c.decode(ChatMessage.self, forKey: .message)
        errorText = try? c.decode(String.self, forKey: .message)
        reasons = try? c.decode([String].self, forKey: .reasons)
        conversationId = try? c.decode(Int.self, forKey: .conversationId)
        unread = try? c.decode(Int.self, forKey: .unread)
        notification = try? c.decode(Notice.self, forKey: .notification)
        engagementId = try? c.decode(Int.self, forKey: .engagementId)
        caseId = try? c.decode(Int.self, forKey: .caseId)
        status = try? c.decode(String.self, forKey: .status)
        readOnly = try? c.decode(Bool.self, forKey: .readOnly)
        left = try? c.decode(Bool.self, forKey: .left)
    }
}
/// 送給伺服器的訊框：連線後第一則是 auth，之後每 25 秒一則 ping
struct RealtimeFrame: Encodable { let type: String; var token: String? = nil }

// ---------- 通知 ----------
struct NotificationItem: Codable, Identifiable { let id: Int; let type: String; let title: String; let body: String; let link: String?; let createdAt: String; var readAt: String? }
struct NotificationList: Codable { var unread: Int; var items: [NotificationItem] }
/// 單則標為已讀之後的回應：剩下幾則未讀
struct ReadNotice: Codable { let unread: Int }

// ---------- 顯示用文字：對話 ----------
extension Conversation {
    var isTeam: Bool { kind == "TEAM" }
    var title: String { isTeam ? team.title : (peer?.name ?? "") }
    /// 洽談對話的一句話：誰申請、誰邀請，或結果
    var contextText: String {
        guard let e = engagement else { return team.title }
        if e.status == "PENDING" {
            if e.direction == "APPLY" { return isOwner ? F("申請加入 {0}", team.title) : F("你申請加入 {0}", team.title) }
            return isOwner ? F("你邀請加入 {0}", team.title) : F("邀請你加入 {0}", team.title)
        }
        return Labels.engName(e.status, iAmOwner: isOwner) + " · " + team.title
    }
    /// 列表的第二行
    var subtitle: String {
        if isTeam { return joined([competition?.name, memberCount.map { F("{0} 人", $0) }], " · ") }
        return contextText + (engagement?.status == "PENDING" ? L(" · 等回覆") : "")
    }
    /// 列表的第三行：最後一則訊息。同學打的字照原文顯示
    func preview(myId: Int?) -> String {
        guard let m = lastMessage else { return "" }
        if m.removed == true { return L("（訊息已被管理員移除）") }
        if m.deleted == true { return L("（訊息已過保存期限）") }
        if m.kind == "SYSTEM" { return S(m.body) }
        return (m.senderId == myId ? L("你") : (m.senderName ?? "")) + P("：") + m.body
    }
    /// 等我回覆的申請或邀請
    var awaitingMe: Bool { kind == "TALK" && !readOnly && engagement?.status == "PENDING" && engagement?.role == "RESPONDER" }
    /// 我送出、還在等對方回覆的
    var awaitingPeer: Bool { kind == "TALK" && engagement?.status == "PENDING" && engagement?.role == "INITIATOR" }
    /// 取消鈕的文字與確認的問句
    var withdrawText: (button: String, question: String) {
        engagement?.direction == "INVITE" ? (L("取消邀請"), L("要取消這筆邀請嗎？")) : (L("取消申請"), L("要取消這筆申請嗎？"))
    }
    /// 對話最下面的一行說明
    var noteText: String {
        if blockedByMe == true { return L("你已封鎖對方：兩人之間不能互相申請、邀請或在這裡傳訊息。") }
        if readOnly { return L(isTeam ? "隊伍已經結束，這個群組只能看、不能再傳訊息。" : "這個對話已經結束，不能再傳訊息。") }
        if canMessage == false { return L("目前無法傳訊息給對方。") }
        guard kind == "TALK", let e = engagement, e.status == "PENDING" else { return "" }
        let hours = Fmt.hoursLeft(e.dueAt)
        if e.role == "RESPONDER" {
            return isOwner ? F("接受後，{0} 會加入隊伍群組；婉拒後這個對話改成唯讀。還有 {1} 小時可以回覆。", peer?.name ?? "", hours)
                           : F("接受後，你會加入隊伍群組；婉拒後這個對話改成唯讀。還有 {0} 小時可以回覆。", hours)
        }
        return F("對方還有 {0} 小時可以回覆，逾時會自動失效。", hours)
    }
    /// 搜尋用：隊名、對方姓名、比賽名稱
    func matches(_ keyword: String) -> Bool {
        let kw = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        return kw.isEmpty || (team.title + (peer?.name ?? "") + (competition?.name ?? "")).lowercased().contains(kw)
    }
}
extension Conversation.Peer { var whoLine: String { S(department) + " " + Fmt.grade(degree, year) } }

/// 訊息畫面的一則：伺服器回來的訊息，或自己剛送出、還在等回應的那一則（用 clientId 對上）
struct ChatRow: Identifiable, Equatable {
    enum State { case sent, sending, failed }
    let id: String
    var message: ChatMessage
    var state: State = .sent
    var error: String? = nil
    init(_ m: ChatMessage) { id = "m\(m.id)"; message = m }
    init(pending body: String, clientId: String, conversationId: Int, senderId: Int, senderName: String, createdAt: String) {
        id = "t" + clientId
        message = ChatMessage(id: Int.max, conversationId: conversationId, kind: "TEXT", body: body, senderId: senderId, senderName: senderName, createdAt: createdAt, deleted: nil, clientId: clientId)
        state = .sending
    }
}
/// 一個對話目前載入的訊息：依編號去重、排序；自己剛送出的排最後
struct ChatLog {
    private(set) var rows: [ChatRow] = []
    /// 已經存到伺服器的最後一則的編號（補漏用）
    var lastId: Int { rows.filter { $0.state == .sent }.map { $0.message.id }.max() ?? 0 }
    var firstId: Int? { rows.first { $0.state == .sent }?.message.id }
    mutating func reset(_ list: [ChatMessage]) { rows = list.map { ChatRow($0) } }
    mutating func prepend(_ older: [ChatMessage]) {
        let have = Set(rows.map { $0.id })
        rows = older.map { ChatRow($0) }.filter { !have.contains($0.id) } + rows
    }
    /// 加一則伺服器來的訊息。回傳 false 表示已經有了
    @discardableResult mutating func add(_ m: ChatMessage) -> Bool {
        if rows.contains(where: { $0.state == .sent && $0.message.id == m.id }) { return false }
        if let c = m.clientId { rows.removeAll { $0.state != .sent && $0.message.clientId == c } }
        rows.append(ChatRow(m))
        rows.sort { a, b in
            if (a.state == .sent) != (b.state == .sent) { return a.state == .sent }
            return a.state == .sent ? a.message.id < b.message.id : false
        }
        return true
    }
    mutating func addPending(_ row: ChatRow) { rows.append(row) }
    mutating func mark(_ rowId: String, _ state: ChatRow.State, error: String? = nil) {
        if let i = rows.firstIndex(where: { $0.id == rowId }) { rows[i].state = state; rows[i].error = error }
    }
    mutating func drop(_ rowId: String) { rows.removeAll { $0.id == rowId } }
    /// 畫面上的列：每換一天插一條日期
    var display: [Entry] {
        var out: [Entry] = []
        var day = ""
        for r in rows {
            let label = Fmt.dayLabel(r.message.createdAt)
            if label != day { day = label; out.append(.day(label, r.id)) }
            out.append(.row(r))
        }
        return out
    }
    enum Entry: Identifiable {
        case day(String, String)
        case row(ChatRow)
        var id: String { switch self { case .day(let label, let before): return "d" + label + before; case .row(let r): return r.id } }
    }
}

// ---------- 通知 ----------
enum NotificationGroup: String, CaseIterable { case eng, team, other }
extension NotificationItem {
    private static let groups: [String: NotificationGroup] = [
        "INVITE": .eng, "APPLY": .eng, "REMINDER": .eng, "ACCEPTED": .eng, "DECLINED": .eng, "WITHDRAWN": .eng, "EXPIRED": .eng, "FULL": .eng, "JOINED_OTHER": .eng, "HOURS_FULL": .eng,
        "FORMED": .team, "CASE_CANCELLED": .team, "CASE_EXPIRED": .team, "MEMBER_JOINED": .team, "MEMBER_LEFT": .team, "MEMBER_REMOVED": .team,
        "REGISTERED": .team, "REG_REMINDER": .team, "REVIEW": .team,
    ]
    var group: NotificationGroup { NotificationItem.groups[type] ?? .other }
    var kindText: String { L(group == .eng ? "申請與邀請" : group == .team ? "隊伍與報名" : "帳號與資料") }
    var isUnread: Bool { readAt == nil }
    var target: AppLink { AppLink(link) }
}
/// 「待處理」的一列：現在還在等我回覆的申請、邀請，或還沒給的隊友回饋（不是通知）
struct TodoItem: Identifiable {
    let id: String; let engagementId: Int?; let link: String; let go: String; let title: String; let body: String
}
extension Conversation {
    var todo: TodoItem? {
        guard awaitingMe, let e = engagement else { return nil }
        let title = e.direction == "INVITE" ? F("{0} 邀請你加入「{1}」", peer?.name ?? L("隊長"), team.title) : F("{0} 申請加入「{1}」", peer?.name ?? L("有同學"), team.title)
        return TodoItem(id: "e\(e.id)", engagementId: e.id, link: "/messages/\(id)", go: L("去聊聊"), title: title,
                        body: F("還有 {0} 小時可以回覆，逾時會自動失效。可以先聊聊再決定。", Fmt.hoursLeft(e.dueAt)))
    }
}

/// 通知與系統訊息裡的連結：後端給的是網頁的路徑，App 依路徑換到對應的畫面
enum AppLink: Equatable {
    case engagement(Int), conversation(Int), messages
    case team(Int), review(Int), teams, people(Int?)
    case competition(Int), competitions, submissions
    case teachers(Int?)
    case resume(Int), profile, profileEdit(String?), growth, account, accountSettings, notifications, assistant
    case unknown

    init(_ link: String?) {
        guard let link = link, link.hasPrefix("/") else { self = .unknown; return }
        let pieces = link.split(separator: "?", maxSplits: 1).map(String.init)
        let parts = (pieces.first ?? "").split(separator: "/").map(String.init)
        var query: [String: String] = [:]
        if pieces.count > 1 { for kv in pieces[1].split(separator: "&") { let p = kv.split(separator: "=", maxSplits: 1).map(String.init); if p.count == 2 { query[p[0]] = p[1] } } }
        let number = parts.count > 1 ? Int(parts[1]) : nil
        switch parts.first ?? "" {
        case "": self = .competitions
        case "messages":
            if let e = query["e"].flatMap({ Int($0) }) { self = .engagement(e) }
            else if let id = number { self = .conversation(id) }
            else { self = .messages }
        case "cases", "teams":
            if let id = number { self = parts.count > 2 && parts[2] == "review" ? .review(id) : .team(id) } else { self = query["tab"] == "people" ? .people(query["skill"].flatMap { Int($0) }) : .teams }
        case "competitions": self = number.map { .competition($0) } ?? (query["submit"] != nil ? .submissions : .competitions)
        case "teachers": self = .teachers(query["competition"].flatMap { Int($0) })
        case "users": self = number.map { .resume($0) } ?? .unknown
        case "profile": self = query["tab"] == "edit" ? .profileEdit(query["sec"]) : query["tab"] == "growth" ? .growth : .profile
        case "growth": self = .growth
        case "account": self = query["tab"] == "settings" ? .accountSettings : .account
        case "notifications": self = .notifications
        case "assistant": self = .assistant
        default: self = .unknown
        }
    }
}
