import SwiftUI

/// 通知中心（Notifications.vue）：申請、邀請、成隊、報名提醒。要回覆的事放在「待處理」（那不是通知，是現在還在等我回覆的事）
struct NotificationsView: View {
    @EnvironmentObject var app: AppState
    @State private var items: [NotificationItem] = []
    @State private var loaded = false
    @State private var busy = false
    @State private var category = "all"
    @State private var myTeams: [MyTeamSummary] = []

    private struct Category: Identifiable { let id: String; let label: String; let count: Int; let hint: String }
    private var unread: Int { items.filter { $0.isUnread }.count }
    /// 等我回覆的申請（我是隊長）與邀請（我被邀請）：從對話列表來，和訊息頁看到的是同一份；加上還沒給的隊友回饋
    private var todos: [TodoItem] { app.conversations.compactMap { $0.todo } + myTeams.compactMap { $0.reviewTodo } }
    private var categories: [Category] {
        [Category(id: "all", label: L("全部通知"), count: 0, hint: L("最近 50 則，新的在上面。")),
         Category(id: "unread", label: L("未讀"), count: unread, hint: L("還沒看過的通知。")),
         Category(id: "todo", label: L("待處理"), count: todos.count, hint: L("現在還在等你回覆的事。處理完就會從這裡消失。")),
         Category(id: "eng", label: L("申請與邀請"), count: 0, hint: L("申請、邀請，以及對方接受、婉拒、取消、逾時的結果。")),
         Category(id: "team", label: L("隊伍與報名"), count: 0, hint: L("成隊、成員異動、報名截止提醒、比賽結束後的回饋。")),
         Category(id: "other", label: L("帳號與資料"), count: 0, hint: L("課程對照、畢業確認等和帳號有關的通知。"))]
    }
    private var shown: [NotificationItem] {
        category == "all" ? items : category == "unread" ? items.filter { $0.isUnread } : items.filter { $0.group.rawValue == category }
    }

    var body: some View {
        PageScroll {
            PageHeader(title: L("通知中心"), lead: L("申請、邀請、成隊、報名提醒都會出現在這裡。要你回覆的事放在「待處理」。")) { Squirrel(pose: .phone, size: 76) }
            HubSide {                                                                                     // .hub-side：類別
                ForEach(categories) { c in HubButton(text: c.label, on: category == c.id, badge: c.count) { category = c.id } }
                HubButton(text: L("通知設定 ›")) { Task { await app.open(link: "/account?tab=settings") } }
            }
            .mb(22)
            VStack(alignment: .leading, spacing: 0) {                                                     // .hub-main
                let current = categories.first { $0.id == category }
                FlowLayout(spacing: 10, between: true) {
                    H2(current?.label ?? "")
                    if category != "todo" && unread > 0 { Button(L("全部標為已讀")) { Task { await readAll() } }.buttonStyle(.fomo(.white, small: true)).disabled(busy) }
                }
                SubSmall(current?.hint ?? "").mt(6)
                if !loaded { LoadingRow() }
                else if category == "todo" {
                    if todos.isEmpty { EmptyState(title: L("沒有要處理的事"), note: L("有人申請加入你的隊伍，或有隊長邀請你時，會出現在這裡。"), pose: nil) }
                    else { VStack(spacing: 12) { ForEach(todos) { t in todoRow(t) } }.mt(16) }
                } else {
                    if shown.isEmpty { EmptyState(title: L(category == "unread" ? "沒有未讀的通知" : "這一類還沒有通知"), note: category == "unread" ? L("都看過了。") : "", pose: nil) }
                    else { VStack(spacing: 12) { ForEach(shown) { n in noticeRow(n) } }.mt(16) }
                    if items.count >= 50 { Hint(L("只列最近 50 則。")).mt(14).mb(10) }
                }
            }
            .frame(minHeight: 420 - 40, alignment: .top)
            .hubMain()
        }
        .task { await load(); await loadTeams(); if !app.convLoaded { await app.loadConversations() } }
        .task {
            for await event in app.events() {
                switch event {
                case .push(let ev) where ev.type == "notification.new": await load()
                case .resync: await load()
                default: break
                }
            }
        }
        .refreshable { await load(); await loadTeams() }
    }

    /// .nitem.unread：待處理的一件事
    private func todoRow(_ t: TodoItem) -> some View {
        FlowLayout(spacing: 16, lineSpacing: 12, between: true) {
            VStack(alignment: .leading, spacing: 0) {
                Text(t.title).css(16, 800).mb(4)
                SubSmall(t.body)
            }
            .frame(minWidth: 280, alignment: .leading)
            FlowLayout(spacing: 7) {
                if let e = t.engagementId {
                    Button(L("接受")) { Task { await respond(e, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(e, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                }
                Button(t.go) { Task { await app.open(link: t.link) } }.buttonStyle(.fomo(.white, small: true))
            }
        }
        .box(fill: Fomo.cream, border: Fomo.lineStrong, width: Fomo.thin, radius: 16, padding: EdgeInsets(v: 15, h: 17))
    }

    /// .nitem：一則通知。沒看過的是淺橘底，標題後面有「未讀」
    private func noticeRow(_ n: NotificationItem) -> some View {
        FlowLayout(spacing: 16, lineSpacing: 12, between: true) {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 0, lineSpacing: 0) {                                                  // 標題後面接「未讀」：同一段行內的字，標題換行之後標籤接在最後一行後面
                    InlineText(S(n.title) + " ", size: 16, weight: 800)
                    if n.isUnread { Tag(text: L("未讀"), tone: .yellow).padding(.leading, 6) }
                }
                .mb(4)
                SubSmall(S(n.body))
                SubSmall(n.kindText + " · " + Fmt.time(n.createdAt)).mt(4)
            }
            .frame(minWidth: 280, alignment: .leading)
            FlowLayout(spacing: 7) {
                if n.target != .unknown { Button(L("查看")) { Task { await open(n) } }.buttonStyle(.fomo(.white, small: true)) }
                if n.isUnread { Button(L("標為已讀")) { Task { await read(n) } }.buttonStyle(.fomo(.white, small: true)).disabled(busy) }
            }
        }
        .box(fill: n.isUnread ? Fomo.cream : Fomo.card, border: n.isUnread ? Fomo.lineStrong : Fomo.line, width: Fomo.thin, radius: 16, padding: EdgeInsets(v: 15, h: 17))
    }

    private func load() async {
        await app.run {
            let r = try await app.api.get("/me/notifications", as: NotificationList.self)
            items = r.items; app.unread = r.unread
        }
        loaded = true
    }
    private func loadTeams() async {
        if let list = try? await app.api.get("/cases?member=true", as: [MyTeamSummary].self) { myTeams = list.filter { ($0.pendingReviews ?? 0) > 0 } }
    }
    private func read(_ n: NotificationItem) async {
        guard n.isUnread else { return }
        busy = true; defer { busy = false }
        await app.run {
            let r = try await app.api.post("/me/notifications/\(n.id)/read", as: ReadNotice.self)
            if let i = items.firstIndex(where: { $0.id == n.id }) { items[i].readAt = ISO8601DateFormatter().string(from: ServerClock.now) }
            app.unread = r.unread
        }
    }
    private func open(_ n: NotificationItem) async {
        await read(n)
        if let link = n.link { await app.open(link: link) }
    }
    private func readAll() async {
        busy = true; defer { busy = false }
        await app.run {
            _ = try await app.api.raw("POST", "/me/notifications/read-all", body: EmptyBody())
            let now = ISO8601DateFormatter().string(from: ServerClock.now)
            for i in items.indices where items[i].readAt == nil { items[i].readAt = now }
            app.unread = 0
        }
    }
    private func respond(_ engagementId: Int, _ what: String) async {
        busy = true; defer { busy = false }
        do {
            _ = try await app.api.raw("POST", "/engagements/\(engagementId)/\(what)", body: EmptyBody())
            app.notify(what == "accept" ? L("成為隊友了，隊伍群組已經加好") : L("已婉拒"), .success)
        } catch { app.fail(error) }
        await app.loadConversations()
        await load()
    }
}
