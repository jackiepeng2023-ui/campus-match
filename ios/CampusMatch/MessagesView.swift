import SwiftUI

/// 訊息中心：申請、邀請和隊伍群組都在這裡，新訊息會即時出現
struct MessagesView: View {
    @EnvironmentObject var app: AppState
    @State private var keyword = ""
    @State private var category = "all"
    @State private var showEnded = false

    private func unread(_ kind: String) -> Int { app.conversations.filter { $0.kind == kind }.reduce(0) { $0 + $1.unread } }
    private var visible: [Conversation] { app.conversations.filter { (category == "all" || $0.kind == category) && $0.matches(keyword) } }

    var body: some View {
        PageScroll {
            PageHeader(title: L("訊息中心"), lead: L("申請、邀請和隊伍群組都在這裡，新訊息會即時出現。"))
            VStack(alignment: .leading, spacing: 12) {
                TextField(L("搜尋對話或成員"), text: $keyword).autocorrectionDisabled().textInputAutocapitalization(.never).fieldBox()
                FlowLayout(spacing: 8) {
                    FilterPill(text: L("全部"), on: category == "all") { category = "all" }
                    FilterPill(text: L("洽談"), on: category == "TALK", badge: unread("TALK")) { category = "TALK" }
                    FilterPill(text: L("隊伍群組"), on: category == "TEAM", badge: unread("TEAM")) { category = "TEAM" }
                }
                if !app.convLoaded { LoadingRow() }
                else if app.conversations.isEmpty {
                    EmptyState(title: L("還沒有對話"), note: L("申請加入一隊、開隊，或收到邀請之後，對話會出現在這裡。"), pose: .phone) {
                        Button(L("去找隊友")) { app.tab = .teams }.buttonStyle(.fomo(.primary, small: true))
                    }
                } else {
                    let all = visible
                    group(L("我的隊伍"), all.filter { $0.isTeam && !$0.readOnly })
                    group(L("洽談中"), all.filter { !$0.isTeam && !$0.readOnly })
                    let ended = all.filter { $0.readOnly }
                    if !ended.isEmpty {
                        Button(action: { showEnded.toggle() }) {
                            HStack {
                                Text(F("已結束的對話（{0}）", ended.count)).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                                Spacer(minLength: 0)
                                Image(systemName: showEnded ? "chevron.up" : "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Fomo.ink)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .top) { Rectangle().fill(Fomo.line).frame(height: 1.5) }
                        if showEnded { ForEach(ended) { c in row(c) } }
                    }
                }
            }
            .card(padding: 14)
        }
        .task { if !app.convLoaded { await app.loadConversations() } }
        .refreshable { await app.loadConversations() }
    }

    @ViewBuilder private func group(_ title: String, _ items: [Conversation]) -> some View {
        if !items.isEmpty {
            Text(title).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.muted).padding(.top, 4)
            ForEach(items) { c in row(c) }
        }
    }

    private func row(_ c: Conversation) -> some View {
        Button(action: { app.push(.chat(c.id)) }) {
            HStack(alignment: .top, spacing: 12) {
                if c.isTeam { TeamAvatar(size: 42) } else { AvatarView(name: c.peer?.name, size: 42, ring: true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).lineLimit(1)
                    Text(c.subtitle).font(.caption).foregroundStyle(Fomo.muted).lineLimit(1)
                    Text(c.preview(myId: app.me?.id)).font(.footnote).foregroundStyle(Fomo.ink).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Fmt.shortTime(c.lastMessageAt)).font(.caption).foregroundStyle(Fomo.muted)
                    if c.unread > 0 { CountBadge(count: c.unread) }
                }
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 一個對話：洽談（申請或邀請的兩個人）或隊伍群組
struct ChatView: View {
    @EnvironmentObject var app: AppState
    let conversationId: Int
    @State private var conv: Conversation?
    @State private var team: TeamDetail?
    @State private var peer: Resume?
    @State private var log = ChatLog()
    @State private var hasMore = false
    @State private var loadingOld = false
    @State private var draft = ""
    @State private var busy = false
    @State private var asking: String?
    @FocusState private var typing: Bool
    private let pageSize = 50

    var body: some View {
        VStack(spacing: 0) {
            if let c = conv {
                header(c)
                if c.isTeam, let t = team, t.isMember, t.active { RegistrationTrackView(team: t) { team = $0 } }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if hasMore { Button(L("看更早的訊息")) { Task { await loadOlder(proxy) } }.buttonStyle(.fomo(.white, small: true)).disabled(loadingOld).frame(maxWidth: .infinity) }
                            ForEach(log.display) { entry in
                                switch entry {
                                case .day(let label, _): SystemLine(text: label, time: "")
                                case .row(let r): row(r)
                                }
                            }
                            if log.rows.isEmpty { T("還沒有訊息，打個招呼吧。").font(.subheadline).foregroundStyle(Fomo.muted).frame(maxWidth: .infinity).padding(.vertical, 30) }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                    }
                    .background(Fomo.bg)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: log.rows.last?.id) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                if !c.noteText.isEmpty {
                    Text(c.noteText).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8).background(Fomo.cream)
                }
                if !c.readOnly { composer }
            } else {
                LoadingRow().frame(maxHeight: .infinity).background(Fomo.bg)
            }
        }
        .background(Fomo.bg)
        .navigationTitle(conv?.title ?? L("訊息")).navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await open() }
        .task {
            for await event in app.events() { await handle(event) }
        }
        .onDisappear { if app.activeConversation == conversationId { app.activeConversation = nil } }
        .confirmationDialog(asking == "decline" ? L("婉拒後這個對話會改成唯讀。") : (conv?.withdrawText.question ?? ""), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
            if asking == "decline" { Button(L("婉拒"), role: .destructive) { Task { await respond("decline") } } }
            else { Button(conv?.withdrawText.button ?? "", role: .destructive) { Task { await respond("withdraw") } } }
            Button(L("取消"), role: .cancel) {}
        }
    }

    // MARK: 上面那一塊：這是誰、可以做什麼

    @ViewBuilder private func header(_ c: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if c.isTeam {
                FlowLayout(spacing: 6) {
                    if let comp = c.competition { Tag(text: comp.name, tone: .yellow) }
                    if let t = team { Tag(text: Labels.statusName(t.status) + (t.status == "OPEN" ? F(" · 還缺 {0} 人", t.need) : ""), tone: statusTone(t.status)) }
                }
                HStack(spacing: 8) {
                    HStack(spacing: -6) { ForEach((c.members ?? []).prefix(4)) { m in AvatarView(name: m.name, size: 28, ring: true) } }
                    Text(F("{0} 人", "\((c.members ?? []).count)" + (team.map { F("／{0}", $0.teamSize) } ?? ""))).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                    Spacer(minLength: 0)
                    Button(L("成員與邀請")) { app.push(.team(c.team.id), on: .teams) }.buttonStyle(.fomo(.white, small: true))
                }
            } else {
                Tag(text: c.contextText, tone: .peach)
                if let p = c.peer {
                    FlowLayout(spacing: 6) {
                        Text(p.whoLine).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.vertical, 4)
                        ForEach((peer?.skills ?? []).prefix(4)) { s in Tag(text: S(s.name) + " " + S(s.tier), tone: .line) }
                    }
                }
                HStack(spacing: 8) {
                    if c.awaitingMe {
                        Button(L("接受")) { Task { await respond("accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                        Button(L("婉拒")) { asking = "decline" }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                    } else if c.awaitingPeer {
                        Button(c.withdrawText.button) { asking = "withdraw" }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                    }
                    Spacer(minLength: 0)
                    if let p = c.peer { Button(L("看履歷")) { app.push(.resume(p.id)) }.buttonStyle(.fomo(.ghost, small: true)) }
                    Button(L("看隊伍")) { app.push(.team(c.team.id), on: .teams) }.buttonStyle(.fomo(.white, small: true))
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Fomo.paper)
        .overlay(alignment: .bottom) { Rectangle().fill(Fomo.ink).frame(height: 2) }
    }

    // MARK: 訊息

    @ViewBuilder private func row(_ r: ChatRow) -> some View {
        let m = r.message
        if m.kind == "SYSTEM" { SystemLine(text: S(m.body), time: Fmt.clock(m.createdAt)) }
        else {
            let mine = m.senderId == app.me?.id
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                Text((mine ? L("你") : (m.senderName ?? "")) + " · " + (r.state == .sending ? L("傳送中") : r.state == .failed ? L("沒有送出") : Fmt.clock(m.createdAt)))
                    .font(.caption2).foregroundStyle(Fomo.muted)
                // 同學打的字照原文顯示，不翻譯
                Text(m.deleted == true ? L("（這則訊息已過保存期限）") : m.body)
                    .font(.subheadline).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).textSelection(.enabled)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(mine ? Fomo.peach : Fomo.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).stroke(mine ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
                    .opacity(r.state == .sending ? 0.6 : 1)
                if r.state == .failed {
                    HStack(spacing: 6) {
                        Text(r.error ?? "").font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark)
                        Button(L("再送一次")) { resend(r) }.buttonStyle(.fomo(.white, small: true))
                        Button(L("刪掉")) { log.drop(r.id) }.buttonStyle(.fomo(.ghost, small: true))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .padding(mine ? .leading : .trailing, 44)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(L("輸入訊息…"), text: $draft, axis: .vertical).lineLimit(1...5).focused($typing).padding(.vertical, 10).fieldBox()
            Button(L("傳送")) { send() }.buttonStyle(.fomo).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Fomo.paper)
        .overlay(alignment: .top) { Rectangle().fill(Fomo.ink).frame(height: 2) }
        .onChange(of: draft) { _, new in if new.count > 2000 { draft = String(new.prefix(2000)) } }
    }

    // MARK: 載入、補漏、已讀

    private func open() async {
        app.activeConversation = conversationId
        do {
            async let detail = app.api.get("/conversations/\(conversationId)", as: Conversation.self)
            async let messages = app.api.get("/conversations/\(conversationId)/messages?limit=\(pageSize)", as: [ChatMessage].self)
            let (d, m) = try await (detail, messages)
            conv = d; log.reset(m); hasMore = m.count == pageSize
            await markRead()
            if d.isTeam { team = try? await app.api.get("/cases/\(d.team.id)", as: TeamDetail.self) }
            else if let p = d.peer { peer = try? await app.api.get("/users/\(p.id)/resume", as: Resume.self) }      // 只拿技能階級；不含分數
        } catch {
            if error.isCancellation { return }                  // 畫面剛出現時 SwiftUI 可能先取消再重跑一次；重跑的那一次會把資料載回來
            let gone = (error as? APIClient.RequestError)?.status == 404
            app.notify(gone ? L("找不到這個對話，可能已經離開隊伍") : error.localizedDescription, .error)
            app.popToRoot(.messages)
        }
    }

    private func refresh() async {
        guard conv != nil else { return }
        do {
            let d = try await app.api.get("/conversations/\(conversationId)", as: Conversation.self)
            conv = d
            if d.isTeam { team = try? await app.api.get("/cases/\(d.team.id)", as: TeamDetail.self) }
        } catch {
            if (error as? APIClient.RequestError)?.status == 404 { app.notify(L("你已經不在這個對話"), .error); app.popToRoot(.messages) }
        }
    }

    /// 斷線重連或輪詢時，用最後一則訊息的編號把漏掉的補回來
    private func catchUp() async {
        guard conv != nil else { return }
        guard let more = try? await app.api.get("/conversations/\(conversationId)/messages?after=\(log.lastId)&limit=200", as: [ChatMessage].self) else { return }
        var other = false
        for m in more where log.add(m) { if m.senderId != app.me?.id { other = true } }
        if other { await markRead() }
    }

    private func loadOlder(_ proxy: ScrollViewProxy) async {
        guard let first = log.firstId else { return }
        loadingOld = true; defer { loadingOld = false }
        let anchor = log.rows.first?.id
        await app.run {
            let old = try await app.api.get("/conversations/\(conversationId)/messages?before=\(first)&limit=\(pageSize)", as: [ChatMessage].self)
            log.prepend(old); hasMore = old.count == pageSize
        }
        if let a = anchor { proxy.scrollTo(a, anchor: .top) }      // 畫面停在原來那一則
    }

    private func markRead() async {
        let last = log.lastId
        guard last > 0 else { return }
        app.markRead(conversation: conversationId)
        _ = try? await app.api.post("/conversations/\(conversationId)/read", ReadBody(messageId: last), as: ReadResult.self)
    }

    private func handle(_ event: Realtime.Event) async {
        switch event {
        case .push(let ev):
            if ev.type == "message.new", ev.conversationId == conversationId, let m = ev.message, conv != nil {
                if log.add(m), m.senderId != app.me?.id { await markRead() }
            } else if (ev.type == "conversation.updated" || ev.type == "engagement.updated") && ev.conversationId == conversationId { await refresh() }
            else if ev.type == "team.updated", conv?.isTeam == true, ev.caseId == conv?.team.id { await refresh() }
        case .resync, .poll: await catchUp()
        }
    }

    // MARK: 送出

    private func send() {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, let c = conv, !c.readOnly, let me = app.me else { return }
        let clientId = String(UUID().uuidString.prefix(36))
        let row = ChatRow(pending: body, clientId: clientId, conversationId: conversationId, senderId: me.id, senderName: me.name, createdAt: ISO8601DateFormatter().string(from: ServerClock.now))
        log.addPending(row); draft = ""
        Task { await deliver(row) }
    }

    private func deliver(_ row: ChatRow) async {
        do {
            let saved = try await app.api.post("/conversations/\(conversationId)/messages", SendBody(body: row.message.body, clientId: row.message.clientId ?? ""), as: ChatMessage.self)
            log.add(saved)
            app.markRead(conversation: conversationId)
        } catch {
            log.mark(row.id, .failed, error: error.localizedDescription)
            if (error as? APIClient.RequestError)?.code == "READ_ONLY" { await refresh() }
        }
    }

    /// 用同一個 clientId 重送：伺服器已經收到的話不會變成兩則
    private func resend(_ row: ChatRow) {
        log.mark(row.id, .sending)
        Task { await deliver(row) }
    }

    // MARK: 申請與邀請的回覆

    private func respond(_ what: String) async {
        guard let e = conv?.engagement else { return }
        busy = true; defer { busy = false }
        do {
            _ = try await app.api.raw("POST", "/engagements/\(e.id)/\(what)", body: EmptyBody())
            app.notify(what == "accept" ? L("成為隊友了，隊伍群組已經加好") : what == "decline" ? L("已婉拒") : L("已取消"), .success)
        } catch { app.fail(error) }
        await refresh()
        await app.loadConversations()
    }
}

/// 對話中間的一行：日期，或系統訊息
struct SystemLine: View {
    let text: String
    let time: String
    var body: some View {
        (Text(text) + Text(time.isEmpty ? "" : P("　") + time).foregroundStyle(Fomo.faint))
            .font(.caption).foregroundStyle(Fomo.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Fomo.cream).clipShape(Capsule())
            .frame(maxWidth: .infinity)
    }
}
