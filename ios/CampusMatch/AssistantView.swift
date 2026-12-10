import SwiftUI

/// AI 助理：說出目標，助理拆步驟（整理技能 → 找比賽 → 找隊友 → 找老師 → 擬開隊草稿），每一步都看得到。
/// 助理在背景處理，App 每 0.6 秒取一次進度。要開隊或邀請隊友時只準備草稿，本人按確認才會做。
struct AssistantView: View {
    @EnvironmentObject var app: AppState
    @State private var status: AssistantStatus?
    @State private var sessions: [AssistantSessionSummary] = []
    @State private var sid: Int?
    @State private var messages: [AssistantMessage] = []
    @State private var text = ""
    @State private var busy = false
    @State private var history = false
    @State private var openSteps: Set<Int> = []
    /// 正在等哪一則回覆
    @State private var polling: Int?
    /// 草稿確認或取消之後的結果（actionId → 結果）
    @State private var actions: [Int: AssistantAction] = [:]
    @State private var deleting: AssistantSessionSummary?
    /// 這次對話的完整紀錄（準備好的檔案）
    @State private var traceFile: URL?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SegmentBar(options: [(false, L("對話")), (true, L("紀錄"))], selection: $history)
                Button(action: { newSession() }) { Label(L("新對話"), systemImage: "plus") }.buttonStyle(.fomo(.white, small: true))
            }
            .padding(.horizontal, 14).padding(.vertical, 8).background(Fomo.paper)
            .overlay(alignment: .bottom) { Rectangle().fill(Fomo.ink).frame(height: 2) }
            if history { historyList } else { chat }
        }
        .background(Fomo.bg)
        .navigationTitle(L("AI 助理"))
        .toolbar(.hidden, for: .tabBar)
        .task {
            await loadSessions()
            if DevShots.flag("history") { history = true }
            else if sid == nil, let id = DevShots.value("session") ?? app.assistantSession, sessions.contains(where: { $0.id == id }) { await open(id) }      // 離開去看比賽、履歷再回來：接著原本的對話
        }
        .onChange(of: sid) { _, new in app.assistantSession = new; traceFile = nil }
        .task(id: polling) { await poll() }
        .confirmationDialog(deleting?.deleteQuestion ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(L("刪除"), role: .destructive) { if let s = deleting { Task { await remove(s) } } }
            Button(L("先不要"), role: .cancel) {}
        }
    }

    // MARK: 對話

    private var chat: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let s = status { statusCard(s) }
                        if messages.isEmpty { intro }
                        ForEach(messages) { m in
                            if m.isUser { userBubble(m) } else { reply(m) }
                        }
                        if sid != nil, !busy, !messages.isEmpty { traceRow }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.id) { _, _ in if !DevShots.active || DevShots.flag("end") { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } }      // 拍畫面時從頭拍起，不要先捲到底
                .onChange(of: messages.last?.stepList.count) { _, _ in if !DevShots.active { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("例如：我想參加比賽，幫我規劃；幫我找互補的隊友；誰可以指導？"), text: $text, axis: .vertical).lineLimit(1...4).padding(.vertical, 10).fieldBox().focused($typing)
                    .disabled(busy)
                    .onChange(of: text) { _, new in if new.count > 2000 { text = String(new.prefix(2000)) } }
                Button(busy ? L("處理中…") : L("送出")) { Task { await send(text) } }.buttonStyle(.fomo).disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14).padding(.vertical, 10).background(Fomo.paper)
            .overlay(alignment: .top) { Rectangle().fill(Fomo.ink).frame(height: 2) }
        }
    }

    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }

    private func statusCard(_ s: AssistantStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                T("AI 助理").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                Tag(text: s.modeText, tone: s.isLLM ? .purple : .cream)
            }
            if !s.explain.isEmpty { small(s.explain) }
            if s.canEnable { Button(L("到「帳號設定」同意之後，可以改由 AI 模型回覆")) { Task { await app.open(link: "/account?tab=settings") } }.buttonStyle(.fomo(.ghost, small: true)) }
            if !s.abilities.isEmpty { small(F("我能做的事：{0}", s.abilities.joined(separator: P("、")))) }
            small(s.usageText)
        }
        .softCard(padding: 14)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Squirrel(pose: .wink, size: 72)
                VStack(alignment: .leading, spacing: 6) {
                    T("說出你的目標，我來拆步驟").font(.title3.weight(.black)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                    T("我會先整理你的技能，再找適合的比賽、互補的隊友和專長相符的老師，每一步都看得到；要開隊或邀請隊友時，我只會準備草稿，由你按確認。")
                        .font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(AssistantStarters.all, id: \.self) { q in Button(L(q)) { Task { await send(L(q)) } }.buttonStyle(.fomo(.white, small: true)).disabled(busy) }
            }
        }
        .card()
    }

    private func userBubble(_ m: AssistantMessage) -> some View {
        HStack {
            Spacer(minLength: 40)
            Text(m.content).font(.subheadline).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10).background(Fomo.peach).clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(Fomo.ink, lineWidth: 1.5) }
        }
    }

    /// 助理的一則回覆：狀態、步驟、文字、卡片、回饋
    @ViewBuilder private func reply(_ m: AssistantMessage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 6) {
                Tag(text: m.headline, tone: m.mode == "LLM" ? .purple : .cream)
                if let stop = m.stopNote { Tag(text: stop, tone: .peach) }
                if let c = m.checkNote { Tag(text: c.text, tone: c.ok ? .green : .red) }
            }
            if !m.running { small(m.costText) }
            if let n = m.notice, !n.isEmpty { Text(S(n)).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
            if m.running || !m.stepList.isEmpty { steps(m) }
            if !m.content.isEmpty { Text(m.content).font(.subheadline).foregroundStyle(Fomo.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            ForEach(Array(m.cardList.enumerated()), id: \.offset) { i, card in
                AssistantCardView(card: card, last: m.lastCard("competitions") == i && !busy, result: card["actionId"].int.flatMap { actions[$0] },
                                  ask: { q in Task { await send(q) } }, decide: { id, what, payload in Task { await decide(id, what, payload) } })
            }
            if !m.running {
                HStack(spacing: 6) {
                    small(L("這則回覆有幫助嗎？"))
                    Button(L("有幫助")) { Task { await feedback(m, 1) } }.buttonStyle(.fomo(m.feedback == 1 ? .white : .ghost, small: true))
                    Button(L("沒幫助")) { Task { await feedback(m, -1) } }.buttonStyle(.fomo(m.feedback == -1 ? .white : .ghost, small: true))
                }
            }
        }
        .card(padding: 14)
    }

    /// 這次對話的完整紀錄（每一步查了什麼、拿到什麼）：先向伺服器要，再用系統的分享視窗存檔或傳出去
    @ViewBuilder private var traceRow: some View {
        if let url = traceFile { ShareLink(item: url) { Text(L("儲存或分享紀錄檔")) }.buttonStyle(.fomo(.white, small: true)) }
        else { Button(L("下載這次對話的完整紀錄")) { Task { await exportTrace() } }.buttonStyle(.fomo(.ghost, small: true)) }
    }

    @ViewBuilder private func steps(_ m: AssistantMessage) -> some View {
        let shown = m.running || openSteps.contains(m.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(m.stepsTitle).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                if !m.running {
                    Button(L(shown ? "收起來" : "看步驟")) { if shown { openSteps.remove(m.id) } else { openSteps.insert(m.id) } }.buttonStyle(.fomo(.ghost, small: true))
                }
            }
            if shown {
                ForEach(m.stepList) { s in
                    HStack(alignment: .top, spacing: 6) {
                        Text(s.ok ? "✓" : "✗").font(.footnote.weight(.black)).foregroundStyle(s.ok ? Fomo.green : Fomo.red).accessibilityLabel(Text(L(s.ok ? "完成" : "沒有成功")))
                        Tag(text: s.title, tone: s.agent == "COMPETITION" ? .blue : s.agent == "STUDENT" ? .green : s.agent == "TEACHER" ? .purple : s.agent == "ACTION" ? .peach : .cream)
                        Text(S(s.summary)).font(.caption).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if m.running { HStack(spacing: 8) { ProgressView().tint(Fomo.orange); small(m.thinkingText) } }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 紀錄

    private var historyList: some View {
        PageScroll {
            if sessions.isEmpty { T("還沒有對話紀錄。問過問題之後，會列在這裡。").font(.subheadline).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            ForEach(sessions) { s in
                HStack(spacing: 8) {
                    Button(action: { Task { await open(s.id); history = false } }) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Text(s.line).font(.caption).foregroundStyle(Fomo.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Button(action: { deleting = s }) { Image(systemName: "xmark").font(.system(size: 13, weight: .black)).foregroundStyle(Fomo.ink).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).disabled(busy).accessibilityLabel(Text(F("刪除對話「{0}」", s.name)))
                }
                .padding(.horizontal, 14).padding(.vertical, 8).background(s.id == sid ? Fomo.cream : Fomo.card).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).stroke(s.id == sid ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
            }
            if !sessions.isEmpty { small(L("對話存在本系統，只有你看得到；刪除後訊息一併清除。")) }
        }
    }

    // MARK: 動作

    private func loadSessions() async {
        await app.run {
            sessions = try await app.api.get("/assistant/sessions", as: [AssistantSessionSummary].self)
            status = try await app.api.get("/assistant/status", as: AssistantStatus.self)
        }
    }
    private func newSession() { sid = nil; messages = []; openSteps = []; actions = [:]; history = false; polling = nil; busy = false }

    private func open(_ id: Int) async {
        await app.run {
            let s = try await app.api.get("/assistant/sessions/\(id)", as: AssistantSession.self)
            sid = id; messages = s.messages; openSteps = []; actions = [:]
            if let run = s.messages.first(where: { $0.running }) { busy = true; polling = run.id } else { busy = false; polling = nil }
        }
    }
    private func exportTrace() async {
        guard let id = sid else { return }
        await app.run {
            let data = try await app.api.raw("GET", "/assistant/sessions/\(id)/trace")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ai-chat-\(id).json")
            try TraceFile.pretty(data).write(to: url, options: .atomic)
            traceFile = url
        }
    }
    private func remove(_ s: AssistantSessionSummary) async {
        await app.run {
            _ = try await app.api.raw("DELETE", "/assistant/sessions/\(s.id)")
            if sid == s.id { newSession(); history = true }
            sessions = try await app.api.get("/assistant/sessions", as: [AssistantSessionSummary].self)
        }
    }

    private func send(_ question: String) async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        busy = true; text = ""; typing = false
        do {
            let r = try await app.api.post("/assistant/messages", MessageBody(sessionId: sid, text: q), as: AssistantPosted.self)
            sid = r.sessionId
            messages.append(.mine(r.userMessageId, q)); messages.append(.pending(r.assistantMessageId))
            polling = r.assistantMessageId
        } catch { app.fail(error); busy = false }
    }

    /// 每 0.6 秒取一次進度，步驟與卡片會逐步出現；完成後步驟收起來，按「看步驟」再展開
    private func poll() async {
        guard let id = polling else { return }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            do {
                let m = try await app.api.get("/assistant/messages/\(id)", as: AssistantMessage.self)
                if let i = messages.firstIndex(where: { $0.id == id }) { messages[i] = m }
                if !m.running { busy = false; traceFile = nil; await loadSessions(); polling = nil; return }        // 先更新清單與用量再停：polling 一變，這個工作就會被取消
            } catch {
                if error.isCancellation { return }
                app.fail(error); busy = false; polling = nil
                return
            }
        }
    }

    private func feedback(_ m: AssistantMessage, _ value: Int) async {
        let ok = await app.run { _ = try await app.api.raw("POST", "/assistant/messages/\(m.id)/feedback", body: FeedbackBody(value: value)) }
        if ok, let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i].feedback = value; app.notify(L("已記錄，謝謝"), .success) }
    }

    /// 草稿：本人按確認才會開隊、送出邀請
    private func decide(_ id: Int, _ what: String, _ payload: ActionPayload) async {
        busy = true; defer { busy = false }
        await app.run {
            let r = try await app.api.post("/assistant/actions/\(id)/\(what)", as: AssistantAction.self)
            actions[id] = r
            app.notify(payload.doneText(r.status, error: r.result?.error), r.status == "FAILED" ? .error : .success)
            await loadSessions()
        }
    }
}

/// 助理回覆裡的一張卡片：技能、推薦的比賽、單一比賽、搜尋到的比賽、互補的隊友、指導老師、待確認的開隊草稿。
/// 卡片只有白話的理由、階級與可信狀態，沒有分數。欄位對不上的卡片略過，不讓整則回覆失敗。
struct AssistantCardView: View {
    @EnvironmentObject var app: AppState
    let card: JSONValue
    /// 這是最後一張推薦比賽的卡片：底下放「找這場比賽的隊友」「找指導老師」
    let last: Bool
    /// 草稿確認或取消之後的結果
    let result: AssistantAction?
    let ask: (String) -> Void
    let decide: (Int, String, ActionPayload) -> Void

    var body: some View {
        switch card["type"].str ?? "" {
        case "profile": if let c = card.decode(ProfileCard.self) { profile(c) }
        case "competitions": if let c = card.decode(CompetitionsCard.self) { competitions(c) }
        case "competition": if let c = card.decode(CompetitionsCard.Item.self) { single(c) }
        case "competition_list": if let c = card.decode(CompetitionListCard.self) { list(c) }
        case "teammates": if let c = card.decode(TeammatesCard.self) { teammates(c) }
        case "teachers": if let c = card.decode(TeachersCard.self) { teachers(c) }
        case "action": if let c = card.decode(ActionCard.self) { action(c) }
        default: EmptyView()
        }
    }

    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
    private func box<Content: View>(_ tag: String, _ tone: Tag.Tone, _ title: String, sub: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) {
                Tag(text: tag, tone: tone)
                Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.vertical, 3)
            }
            if !sub.isEmpty { small(sub) }
            content()
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Fomo.line, lineWidth: 1.5) }
    }
    private func bullets(_ items: [String], tone: Color = Fomo.ink) -> some View {
        VStack(alignment: .leading, spacing: 3) { ForEach(items, id: \.self) { r in Text("• " + S(r)).font(.caption).foregroundStyle(tone).fixedSize(horizontal: false, vertical: true) } }
    }

    private func profile(_ c: ProfileCard) -> some View {
        box(L("整理技能"), .cream, c.title, sub: c.summary) {
            FlowLayout(spacing: 6) { ForEach(c.top) { s in Tag(text: S(s.name) + " " + S(s.tier) + P("・") + S(s.trustLabel), tone: .line) } }
            Button(L("看全部技能與佐證 →")) { Task { await app.open(link: "/profile") } }.buttonStyle(.fomo(.ghost, small: true))
        }
    }

    private func competitions(_ c: CompetitionsCard) -> some View {
        box(L("找比賽"), .blue, L("推薦的比賽"), sub: c.subtitle) {
            small(L("排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。"))
            ForEach(c.recommended) { x in
                Rectangle().fill(Fomo.line).frame(height: 1)
                row(x, reasons: false)
                if last {
                    FlowLayout(spacing: 8) {
                        Button(L("找這場比賽的隊友")) { ask(x.askTeammates()) }.buttonStyle(.fomo(.white, small: true))
                        Button(L("找指導老師")) { ask(x.askTeachers()) }.buttonStyle(.fomo(.white, small: true))
                    }
                }
            }
            if c.recommended.isEmpty { small(L("目前沒有你符合資格、和你的技能相關、而且還能報名的比賽。")) }
            if let s = c.skippedText { small(s) }
        }
    }
    private func single(_ c: CompetitionsCard.Item) -> some View {
        box(L("找比賽"), .blue, L("這場比賽適不適合")) {
            row(c, reasons: true)
            small(c.checkedText)
            if let url = c.officialLink { Link(L("官方公告 ↗"), destination: url).font(.caption.weight(.heavy)).tint(Fomo.orangeDark) }
        }
    }
    private func list(_ c: CompetitionListCard) -> some View {
        box(L("找比賽"), .blue, F("搜尋「{0}」：{1} 場", c.keyword ?? "", c.items.count)) {
            ForEach(c.items) { x in
                Rectangle().fill(Fomo.line).frame(height: 1)
                row(x, reasons: false)
            }
        }
    }

    /// 一場比賽：比對過我的技能的，只講已具備、還不夠、還缺；適合程度用清單的先後表示，不顯示分數
    @ViewBuilder private func row(_ c: CompetitionsCard.Item, reasons: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { Task { await app.open(link: "/competitions/\(c.id)") } }) {
                Text(c.displayName).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).underline().multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            FlowLayout(spacing: 6) {
                Tag(text: S(c.category), tone: .yellow)
                if let lv = c.levelText { Tag(text: lv) }
                Tag(text: c.stateText, tone: c.status == "OPEN" ? ((c.daysLeft ?? 99) <= 14 ? .peach : .green) : c.status == "CLOSED" ? .red : .cream)
            }
            small(c.metaText)
            if c.rated == true {
                FlowLayout(spacing: 6) {
                    small(L("已具備"))
                    ForEach(c.strengths ?? []) { s in Tag(text: s.haveText, tone: .green) }
                    if (c.strengths ?? []).isEmpty { small(L("還沒有")) }
                }
                if let weak = c.weaknesses, !weak.isEmpty { FlowLayout(spacing: 6) { small(L("還不夠")); ForEach(weak) { s in Tag(text: s.weakText, tone: .peach) } } }
                if let gaps = c.gaps, !gaps.isEmpty { FlowLayout(spacing: 6) { small(L("還缺")); ForEach(gaps) { s in Tag(text: s.gapText, tone: .red) } } }
                if let b = c.blockedBy, !b.isEmpty { bullets(b.map { F("不能報名：{0}", S($0)) }, tone: Fomo.red) }
                if reasons, let n = c.notes, !n.isEmpty { bullets(n) }
            } else if let need = c.skills, !need.isEmpty {
                FlowLayout(spacing: 6) { ForEach(need) { s in Tag(text: s.needText, tone: s.importance == "CORE" ? .peach : .line) } }
            }
        }
    }

    private func teammates(_ c: TeammatesCard) -> some View {
        box(L("找隊友"), .green, L("互補的隊友"), sub: c.subtitle) {
            if let t = c.contextText { small(F("這次要找：{0}", t)) }
            if let cov = c.coverage, !cov.isEmpty {
                T("需要的技能").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
                FlowLayout(spacing: 6) { ForEach(cov) { x in Tag(text: x.text, tone: x.met ? .green : .red) } }
            }
            if !c.suggestedTeam.picks.isEmpty {
                T("建議組合").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
                FlowLayout(spacing: 6) { ForEach(c.suggestedTeam.picks) { p in Tag(text: p.text, tone: .line) } }
                small("→ " + c.remainingText)
            }
            if c.candidates.isEmpty { small(L("目前沒有時間配得上、身分符合，又能補上這些技能的同學。")) }
            else { small(L("可以補上的同學，越前面越推薦：")) }
            ForEach(c.candidates.prefix(4)) { p in
                Rectangle().fill(Fomo.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Button(action: { app.push(.resume(p.userId)) }) { Text(p.name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).underline() }.buttonStyle(.plain)
                    small(joined([p.who, p.hoursText], " · "))
                    bullets(p.why)
                }
            }
            if let b = c.blockedText { small(b) }
        }
    }

    private func teachers(_ c: TeachersCard) -> some View {
        box(L("找老師"), .purple, L("指導老師"), sub: c.subtitle) {
            if c.teachers.isEmpty { small(L("老師名單裡沒有專長相符的老師。")) }
            else { small(L("越前面越優先：先看專長和需要的技能相不相符，再看指導經驗與系所。順序不是對老師的評價。")) }
            ForEach(c.teachers) { t in
                Rectangle().fill(Fomo.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                    small(t.who)
                    if let url = t.link { Link(L("系所網頁 ↗"), destination: url).font(.caption.weight(.heavy)).tint(Fomo.orangeDark) }
                    if !t.reasons.isEmpty { T("相符的原因").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink); bullets(t.reasons) }
                    if !t.toConfirm.isEmpty { T("要先確認").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink); bullets(t.toConfirm, tone: Fomo.orangeDark) }
                }
            }
            small(L("老師不是平台的使用者，平台不會替你聯絡老師；請自己聯絡，並逐項確認。"))
        }
    }

    /// 待確認的開隊草稿：助理只能提出草稿，本人按確認才會開隊、送出邀請
    @ViewBuilder private func action(_ c: ActionCard) -> some View {
        let status = result?.status ?? c.status
        let outcome = result?.result ?? c.result
        let p = c.payload
        box(AssistantLabels.actionState(status), status == "PENDING" ? .peach : status == "DONE" ? .green : status == "FAILED" ? .red : .grey, c.title) {
            if let name = p.competitionName {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    small(L("比賽") + P("："))
                    if let id = p.competitionId {
                        Button(action: { Task { await app.open(link: "/competitions/\(id)") } }) { Text(S(name)).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink).underline().multilineTextAlignment(.leading) }.buttonStyle(.plain)
                    } else { small(S(name)) }
                }
            }
            small(L("隊伍") + P("：") + p.summary)
            T("要找的人").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(p.roles, id: \.roleName) { r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.text).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                        if !r.conditionText.isEmpty { small(r.conditionText) }
                    }
                }
            }
            small(p.advisorLine)
            if status == "PENDING" {
                Text(p.confirmNote).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    Button(p.confirmLabel) { decide(c.actionId, "confirm", p) }.buttonStyle(.fomo(.primary, small: true))
                    Button(L("取消")) { decide(c.actionId, "cancel", p) }.buttonStyle(.fomo(.white, small: true))
                }
            } else if let r = outcome {
                if let id = r.caseId { Button(F("已經開隊：{0}", r.title ?? "")) { Task { await app.open(link: "/teams/\(id)") } }.buttonStyle(.fomo(.white, small: true)) }
                if let t = r.invitedText { small(t) }
                if let t = r.failedText { Text(t).font(.caption).foregroundStyle(Fomo.red).fixedSize(horizontal: false, vertical: true) }
                if let e = r.error, !e.isEmpty { Text(S(e)).font(.caption).foregroundStyle(Fomo.red).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}
