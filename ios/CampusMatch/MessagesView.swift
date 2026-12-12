import SwiftUI

/// .im：訊息頁那一張大卡片——白底、深色框、圓角 16、黃色位移陰影，高度佔滿頁首和底部選單之間（網頁用 100dvh 算，這裡直接填滿）
struct ImCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)      // .im 的高度固定、overflow: hidden：上面那幾塊比畫面高的時候從下面截掉，不是上下各截一半
            .background(Fomo.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(2)
            .background { RoundedRectangle(cornerRadius: 16).fill(Fomo.yellow).offset(x: 3, y: 4) }
            .background { RoundedRectangle(cornerRadius: 16).fill(Fomo.card) }
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Fomo.ink, lineWidth: 2) }
    }
}

/// 訊息中心（Messages.vue 的列表）：申請、邀請和隊伍群組都在這裡，新訊息會即時出現
struct MessagesView: View {
    @EnvironmentObject var app: AppState
    @State private var keyword = ""
    @State private var category = "all"
    @State private var showEnded = false

    private func unread(_ kind: String) -> Int { app.conversations.filter { $0.kind == kind }.reduce(0) { $0 + $1.unread } }
    private var visible: [Conversation] { app.conversations.filter { (category == "all" || $0.kind == category) && $0.matches(keyword) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {                                                     // .head
                H1(L("訊息中心")).mb(6)
                Lead(L("申請、邀請和隊伍群組都在這裡，新訊息會即時出現。"))
            }
            .mb(10)
            ImCard {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { list }.padding(14).frame(maxWidth: .infinity, alignment: .leading)   // .im-list
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await app.loadConversations() }
            }
        }
        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 2)                                   // 網頁的 .im 高度是「畫面高 − 214」：卡片的下緣離底部選單 2
        .background(Fomo.bg)
        .task { if !app.convLoaded { await app.loadConversations() } }
    }

    @ViewBuilder private var list: some View {
        InputField($keyword, L("搜尋對話或成員"), search: true).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).searchBox()
        FlowLayout(spacing: 6) {                                                                          // .im-cats
            FilterPill(text: L("全部"), on: category == "all", fontSize: 12, padding: EdgeInsets(v: 5, h: 12)) { category = "all" }
            FilterPill(text: L("洽談"), on: category == "TALK", badge: unread("TALK"), fontSize: 12, padding: EdgeInsets(v: 5, h: 12)) { category = "TALK" }
            FilterPill(text: L("隊伍群組"), on: category == "TEAM", badge: unread("TEAM"), fontSize: 12, padding: EdgeInsets(v: 5, h: 12)) { category = "TEAM" }
        }
        .mt(10)                                                                                           // .im-cats 下面的 2 會和下一塊上面的間距合併（標題的 14、已結束那一列的 10），只有下面兩種情況才真的留 2
        if !app.convLoaded { LoadingRow().mt(2) }
        else if app.conversations.isEmpty {
            EmptyState(title: L("還沒有對話"), note: L("申請加入一隊、開隊，或收到邀請之後，對話會出現在這裡。"), pose: .phone, size: 124) {
                Button(L("去找隊友")) { app.go(.teams) }.buttonStyle(.fomo(.primary, small: true)).mt(12)
            }
            .mt(2)
        } else {
            let all = visible
            group(L("我的隊伍"), all.filter { $0.isTeam && !$0.readOnly })
            group(L("洽談中"), all.filter { !$0.isTeam && !$0.readOnly })
            let ended = all.filter { $0.readOnly }
            if !ended.isEmpty {
                Button(action: { showEnded.toggle() }) {
                    HStack(alignment: .center, spacing: 10) {
                        Para(F("已結束的對話（{0}）", ended.count), 13, 800).block()
                        Ico(name: "down", size: 18).foregroundStyle(Fomo.ink).rotationEffect(.degrees(showEnded ? 180 : 0))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain).ruleTop(Fomo.line, Fomo.thin).mt(10)
                .accessibilityAddTraits(showEnded ? .isSelected : [])
                if showEnded { ForEach(ended) { c in row(c) } }
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [Conversation]) -> some View {
        if !items.isEmpty {
            Para(title, 12, 800, color: Fomo.muted).padding(.horizontal, 4).mt(14).mb(6)                 // .im-list h4
            ForEach(items) { c in row(c) }
        }
    }

    /// .im-item：頭像、對話名稱、一行說明、最後一則訊息；右邊是時間和未讀數
    private func row(_ c: Conversation) -> some View {
        Button(action: { app.push(.chat(c.id)) }) {
            HStack(alignment: .top, spacing: 10) {
                if c.isTeam { AvatarDot(team: true) } else { AvatarDot(name: c.peer?.name, ring: true) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(c.title).css(15, 800).lineLimit(1)
                    Text(c.subtitle).css(12, color: Fomo.muted).lineLimit(1)
                    Text(c.preview(myId: app.me?.id)).css(13).lineLimit(1)
                }
                .block()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Fmt.shortTime(c.lastMessageAt)).css(12, color: Fomo.muted).nowrap()
                    if c.unread > 0 { CountBadge(count: c.unread, ring: .white) }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 11).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 一個對話（Messages.vue 打開對話的樣子）：洽談（申請或邀請的兩個人）或隊伍群組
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
    /// FR-19：正在檢舉的那一則（開著檢舉彈窗）
    @State private var reporting: ChatMessage?
    @FocusState private var typing: Bool
    private let pageSize = 50
    /// 報名追蹤那一區的內容有多高（量出來的）。放得下就這麼高；放不下就只給剩下的高度，在自己那一區捲動
    @State private var trackHeight: CGFloat = 50

    var body: some View {
        ImCard {
            if let c = conv {
                header(c)
                if c.isTeam, let t = team, t.active {
                    // .im-main > .track：展開之後比卡片剩下的高度還高時，在自己那一區捲動；輸入列和至少 88 高的訊息留在卡片裡（網頁 style.css 同一條規則）。
                    // 這一區先拿高度（layoutPriority），其餘的照最少要的高度留著
                    ScrollView {
                        RegistrationTrackView(team: t) { team = $0 }
                            .background { GeometryReader { g in Color.clear.onChange(of: g.size.height, initial: true) { _, h in if h > 0 { trackHeight = h } } } }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: trackHeight)
                    .layoutPriority(1)
                }
                if !c.isTeam, let p = c.peer { strip(c, p) }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {                                    // .im-body
                            if hasMore { Button(L("看更早的訊息")) { Task { await loadOlder(proxy) } }.buttonStyle(.fomoTiny()).disabled(loadingOld).block(.center) }
                            ForEach(log.display) { entry in
                                switch entry {
                                case .day(let label, _): SystemLine(text: label, time: "")
                                case .row(let r): row(r)
                                }
                            }
                            if log.rows.isEmpty { Para(L("還沒有訊息，打個招呼吧。"), 15, color: Fomo.muted).block(.center).padding(.vertical, 30) }
                            Color.clear.frame(height: 0).id("bottom")
                        }
                        .padding(12)
                    }
                    .frame(minHeight: 88)                                                                 // .im-body 的 min-height：報名追蹤再高，也留一小段訊息
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: log.rows.last?.id) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: typing) { _, on in if on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } } }
                    .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                if !note(c).isEmpty { Para(note(c), 12, color: Fomo.muted).multilineTextAlignment(.center).block(.center).padding(.top, 2).padding(.bottom, 6) }      // .im-note
                if canSend(c) { composer }
            } else {
                LoadingRow().frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 14)
        .background(Fomo.bg)
        .task { await open() }
        .task {
            for await event in app.events() { await handle(event) }
        }
        .onDisappear { if app.activeConversation == conversationId { app.activeConversation = nil } }
        .fomoModal(item: $reporting, head: { _ in H2(L("檢舉這則訊息")) }) { m in
            ReportForm(message: m, canBlock: conv.map { !$0.isTeam && $0.blockedByMe != true } ?? false) { result in
                reporting = nil
                if result.blocked { Task { await refresh(); await app.loadConversations() } }
            }
        }
    }

    /// 能不能傳訊息：對話沒結束、兩人之間沒有封鎖（FR-19）、信箱驗證過了（FR-01）
    private func canSend(_ c: Conversation) -> Bool { !c.readOnly && c.canMessage != false && app.me?.needsVerification != true }
    private func note(_ c: Conversation) -> String {
        if c.noteText.isEmpty && !c.readOnly && app.me?.needsVerification == true { return L("驗證信箱之後才能傳訊息：到「帳號設定」重新寄驗證信。") }
        return c.noteText
    }
    /// 別人傳的文字訊息才能檢舉（自己的、系統訊息、已移除或過期的不行）
    private func canReport(_ m: ChatMessage) -> Bool { m.kind == "TEXT" && m.senderId != nil && m.senderId != app.me?.id && m.removed != true && m.deleted != true && m.id != Int.max }

    // MARK: 上面那一塊：這是誰、可以做什麼

    /// .im-head
    @ViewBuilder private func header(_ c: Conversation) -> some View {
        FlowLayout(spacing: 14, lineSpacing: 10, between: true) {
            FlowLayout(spacing: 10) {                                                                     // .who
                Button(action: { app.back() }) { Ico(name: "back", size: 16) }.buttonStyle(.fomoTiny()).accessibilityLabel(Text(L("回對話列表")))
                if c.isTeam {
                    AvatarDot(team: true)
                    Para(c.team.title, 17, 700)
                    if let t = team { Tag(text: Labels.statusName(t.status) + (t.status == "OPEN" ? F(" · 還缺 {0} 人", t.need) : ""), tone: statusTone(t.status)) }
                } else {
                    AvatarDot(name: c.peer?.name, ring: true)
                    Para(c.peer?.name ?? "", 17, 700)
                    Tag(text: c.contextText, tone: .peach)
                }
            }
            FlowLayout(spacing: 10) {                                                                     // .row
                if c.isTeam {
                    HStack(spacing: 4) { ForEach((c.members ?? []).prefix(4)) { m in AvatarDot(name: m.name, small: true, ring: true) } }
                    Para(F("{0} 人", "\((c.members ?? []).count)" + (team.map { F("／{0}", $0.teamSize) } ?? "")), 13, 800)
                    Button(L("成員與邀請")) { app.push(.team(c.team.id), on: .teams) }.buttonStyle(.fomo(.white, small: true))
                } else {
                    if c.awaitingMe {
                        Button(L("接受")) { Task { await respond("accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                        ConfirmButton(title: L("婉拒"), question: L("婉拒後這個對話會改成唯讀。"), yes: L("婉拒")) { Task { await respond("decline") } }.disabled(busy)
                    } else if c.engagement?.status == "PENDING" {
                        ConfirmButton(title: c.withdrawText.button, question: c.withdrawText.question, yes: c.withdrawText.button) { Task { await respond("withdraw") } }.disabled(busy)
                    }
                    Button(L("看隊伍")) { app.push(.team(c.team.id), on: .teams) }.buttonStyle(.fomo(.white, small: true))
                    if c.blockedByMe == true {
                        Button(L("解除封鎖")) { Task { await setBlocked(false) } }.buttonStyle(.fomo(.white, small: true)).disabled(busy).accessibilityIdentifier("btn-unblock")
                    } else {
                        ConfirmButton(title: L("封鎖"), question: L("封鎖後，兩人不能互相申請、邀請或傳訊息；對方不會收到通知。"), yes: L("封鎖"), danger: true) { Task { await setBlocked(true) } }
                            .disabled(busy).accessibilityIdentifier("btn-block")
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .block().ruleBottom(Fomo.line, Fomo.thin)
    }

    /// .im-strip：洽談對象的系級與幾項技能，右邊可以看履歷
    private func strip(_ c: Conversation, _ p: Conversation.Peer) -> some View {
        FlowLayout(spacing: 8, pushLast: true) {
            Para(p.whoLine, 13, 800)
            ForEach((peer?.skills ?? []).prefix(4)) { s in Tag(text: S(s.name) + " " + S(s.tier), tone: .line) }
            Button(action: { app.push(.resume(p.id)) }) { Para(L("看履歷"), 13, 800).underline() }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .block().background(Fomo.cream).ruleBottom(Fomo.line, Fomo.thin)
    }

    // MARK: 訊息

    /// .im-msg：上面一行「誰 · 幾點」，下面是泡泡。自己的靠右、淺橘底
    @ViewBuilder private func row(_ r: ChatRow) -> some View {
        let m = r.message
        if m.kind == "SYSTEM" { SystemLine(text: S(m.body), time: Fmt.clock(m.createdAt)) }
        else {
            let mine = m.senderId == app.me?.id
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                Para((mine ? L("你") : (m.senderName ?? "")) + " · " + (r.state == .sending ? L("傳送中") : r.state == .failed ? L("沒有送出") : Fmt.clock(m.createdAt)), 12, color: Fomo.muted)
                // 同學打的字照原文顯示，不翻譯
                Para(verbatim: m.removed == true ? L("（這則訊息已被管理員移除）") : m.deleted == true ? L("（這則訊息已過保存期限）") : m.body, 15, selectable: true).multilineTextAlignment(.leading)
                    .fitWidth(wraps: true)                                                                         // 一行放得下：泡泡只到字那麼寬；換了行：佔滿最寬的寬度（和網頁一樣，不縮到最長那一行）
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(r.state == .failed ? Fomo.redBg : mine ? Fomo.peach : Fomo.greyBg)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .opacity(r.state == .sending ? 0.6 : 1)
                if canReport(m) {                                                                                      // FR-19：別人的訊息下面有「檢舉」
                    Button(L("檢舉")) { reporting = m }.buttonStyle(.fomoTiny()).opacity(0.7)
                        .accessibilityLabel(Text(F("檢舉 {0} 的這則訊息", m.senderName ?? "")))
                }
                if r.state == .failed {
                    FlowLayout(spacing: 6) {
                        Para(r.error ?? "", 13, 800, color: Fomo.orangeDark)
                        Button(L("再送一次")) { resend(r) }.buttonStyle(.fomoTiny())
                        Button(L("刪掉")) { log.drop(r.id) }.buttonStyle(.fomoTiny())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .padding(mine ? .leading : .trailing, 35)                                                          // .im-msg 的 max-width: 90%
        }
    }

    /// .im-foot：輸入框（字跟著外面的 label，13px 粗體）和「傳送」
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("", text: $draft, prompt: Placeholder(L("輸入訊息…"), search: true), axis: .vertical).lineLimit(1...5).focused($typing)
                .font(.px(13, 800)).foregroundStyle(Fomo.ink).tint(Fomo.orange)
                .padding(.horizontal, 13 + Fomo.thin).padding(.vertical, 10 + Fomo.thin).frame(minHeight: 44)
                .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(typing ? Fomo.ink : Fomo.lineStrong, lineWidth: Fomo.thin) }
                .background { if typing { RoundedRectangle(cornerRadius: 15).fill(Fomo.yellow).padding(-3) } }
                .accessibilityLabel(Text(L("輸入訊息"))).accessibilityIdentifier("chat-input")
                .padding(.bottom, 6.5)                                                                             // textarea 下面瀏覽器留的那一段（見 TextArea）；「傳送」對齊的是這一格的下緣
            Button(L("傳送")) { send() }.buttonStyle(.fomo).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(10).ruleTop(Fomo.line, Fomo.thin)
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
        guard !body.isEmpty, let c = conv, canSend(c), let me = app.me else { return }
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
            let code = (error as? APIClient.RequestError)?.code
            if code == "READ_ONLY" || code == "BLOCKED" { await refresh() }
            if code == "EMAIL_NOT_VERIFIED" { await app.reloadMe() }
        }
    }

    /// 用同一個 clientId 重送：伺服器已經收到的話不會變成兩則
    private func resend(_ row: ChatRow) {
        log.mark(row.id, .sending)
        Task { await deliver(row) }
    }

    // MARK: 封鎖（FR-19）

    private func setBlocked(_ on: Bool) async {
        guard let p = conv?.peer else { return }
        busy = true; defer { busy = false }
        do {
            if on { _ = try await app.api.post("/users/\(p.id)/block", as: BlockResult.self); app.notify(L("已封鎖。可以在「帳號設定」的封鎖名單解除"), .success) }
            else { try await app.api.delete("/users/\(p.id)/block"); app.notify(L("已解除封鎖"), .success) }
        } catch { app.fail(error) }
        await refresh()
        await app.loadConversations()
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

/// .im-sys：對話中間的一行——日期，或系統訊息（後面接時間）
struct SystemLine: View {
    let text: String
    let time: String
    var body: some View {
        (Text(text) + Text(time.isEmpty ? "" : "  " + time))
            .css(12, color: Fomo.muted).multilineTextAlignment(.center)
            .fitWidth(wraps: true, .center)                                                                        // 換了行就佔滿最寬的寬度（max-width: 92%）
            .padding(.horizontal, 13).padding(.vertical, 5)
            .background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 20))
            .block(.center).padding(.horizontal, 14)
    }
}

/// 檢舉一則訊息（FR-19）：原因四選一、補充說明、洽談對話可以同時封鎖對方。管理員只看得到這一則
struct ReportForm: View {
    @EnvironmentObject var app: AppState
    let message: ChatMessage
    let canBlock: Bool
    let done: (ReportResult) -> Void
    @State private var reason: ReportReason?
    @State private var note = ""
    @State private var block = false
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Para(L("管理員只會看到這一則訊息、誰傳的與你選的原因，看不到整段對話；對方不會知道是誰檢舉的。"), 14)
            Para(verbatim: message.body, 14).padding(.horizontal, 12).padding(.vertical, 9).background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 12))
            Para(L("原因"), 13, 800)
            ForEach(ReportReason.allCases) { r in ChoiceBox(text: r.label, on: reason == r, radio: true) { reason = r } }
            Para(L("補充說明（選填，最多 300 字）"), 13, 800)
            TextArea(text: $note, limit: 300, rows: 3)
            if canBlock { ChoiceBox(text: L("同時封鎖對方"), on: block) { block.toggle() } }
            HStack(spacing: 10) {
                Button(L("送出檢舉")) { Task { await send() } }.buttonStyle(.fomo).disabled(busy || reason == nil).accessibilityIdentifier("btn-send-report")
            }
        }
    }
    private func send() async {
        guard let r = reason else { return }
        busy = true; defer { busy = false }
        do {
            let result = try await app.api.post("/messages/\(message.id)/report", ReportBody(reason: r.rawValue, note: note.trimmingCharacters(in: .whitespacesAndNewlines), block: block), as: ReportResult.self)
            app.notify(result.blocked ? L("已送出檢舉，也封鎖了對方。管理員會處理") : L("已送出檢舉，管理員會處理"), .success)
            done(result)
        } catch { app.fail(error) }
    }
}
