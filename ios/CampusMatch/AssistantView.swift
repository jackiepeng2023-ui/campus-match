import SwiftUI

/// AI 助理（Assistant.vue 整頁的樣子）：說出目標，助理拆步驟（整理技能 → 找比賽 → 找隊友 → 找老師 → 擬開隊草稿），每一步都看得到。
/// 上面兩張卡片是說明和對話紀錄，下面是對話；輸入框跟著內容排在最後，內容比畫面長的時候停在畫面底下。
/// 助理在背景處理，App 每 0.6 秒取一次進度。要開隊或邀請隊友時只準備草稿，本人按確認才會做。
struct AssistantView: View {
    @EnvironmentObject var app: AppState
    @State private var status: AssistantStatus?
    @State private var sessions: [AssistantSessionSummary] = []
    @State private var sid: Int?
    @State private var messages: [AssistantMessage] = []
    @State private var text = ""
    @State private var busy = false
    @State private var openSteps: Set<Int> = []
    /// 正在等哪一則回覆
    @State private var polling: Int?
    /// 草稿確認或取消之後的結果（actionId → 結果）
    @State private var actions: [Int: AssistantAction] = [:]
    @State private var deleting: AssistantSessionSummary?
    /// 這次對話的完整紀錄（準備好的檔案）
    @State private var traceFile: URL?
    @FocusState private var typing: Bool

    /// 輸入那一張卡片原本排在哪裡（在捲動區裡的位置）
    private struct ComposerY: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }
    private let composerHeight: CGFloat = 75                     // 輸入框 47 ＋ 卡片的 padding 12 × 2 ＋ 框 2 × 2（網頁 74.7）

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let s = status { statusCard(s) }                                                   // .chat-side
                    sessionsCard
                    if messages.isEmpty { intro }
                    ForEach(messages) { m in
                        if m.isUser { userBubble(m) } else { reply(m) }
                    }
                    Color.clear.frame(height: composerHeight)                                             // 輸入的卡片畫在上面那一層，這裡先留位置
                        .background { GeometryReader { g in Color.clear.preference(key: ComposerY.self, value: g.frame(in: .named("assistant")).minY) } }
                        .id("bottom")
                }
                .padding(.horizontal, Fomo.gutter).padding(.top, 20).padding(.bottom, 50)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .coordinateSpace(.named("assistant"))
            .scrollDismissesKeyboard(.interactively)
            .overlayPreferenceValue(ComposerY.self, alignment: .topLeading) { y in                        // position: sticky; bottom: 12px
                GeometryReader { vp in composer.padding(.horizontal, Fomo.gutter).offset(y: min(y, vp.size.height - composerHeight - 12)) }
            }
            .onChange(of: messages.last?.id) { _, _ in if !DevShots.active { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } }      // 拍畫面時從頭拍起，不要先捲到底
            .onChange(of: messages.last?.stepList.count) { _, _ in if !DevShots.active { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } }
        }
        .background(Fomo.bg)
        .task {
            await loadSessions()
            if sid == nil, let id = DevShots.value("session") ?? app.assistantSession, sessions.contains(where: { $0.id == id }) { await open(id) }      // 離開去看比賽、履歷再回來：接著原本的對話
        }
        .onChange(of: sid) { _, new in app.assistantSession = new; traceFile = nil }
        .task(id: polling) { await poll() }
        .confirmationDialog(deleting?.deleteQuestion ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(L("刪除"), role: .destructive) { if let s = deleting { Task { await remove(s) } } }
            Button(L("先不要"), role: .cancel) {}
        }
    }

    // MARK: 上面兩張卡片

    private func statusCard(_ s: AssistantStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                Para(L("AI 助理"), 15, 700)
                Tag(text: s.modeText, tone: s.isLLM ? .purple : .cream)
            }
            if !s.explain.isEmpty { SubSmall(s.explain).mt(6) }
            if s.canEnable { LinkText(L("到「帳號設定」同意之後，可以改由 AI 模型回覆"), to: "/account?tab=settings", size: 13, weight: 400).css(13).mt(6) }
            VStack(alignment: .leading, spacing: 0) {
                SubSmall(L("我能做的事："))
                ForEach(s.abilities, id: \.self) { name in SubSmall("· " + name) }
            }
            .mt(8)
            SubSmall(s.usageText).mt(8)
        }
        .card(padding: 14)
    }

    /// 新對話，和以前的對話（點一則接著聊，× 刪掉）
    private var sessionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(L("＋ 新對話")) { newSession() }.buttonStyle(.fomo(.white, small: true, block: true))
            ForEach(sessions) { s in
                HStack(alignment: .center, spacing: 2) {
                    Button(action: { Task { await open(s.id) } }) {
                        Text(s.name).css(13, s.id == sid ? 800 : 400).lineLimit(1).block()
                            .padding(.horizontal, 10).padding(.vertical, 9).frame(minHeight: 44)
                            .background(s.id == sid ? Fomo.peach : Color.clear).clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(s.id == sid ? .isSelected : [])
                    Button(action: { deleting = s }) { Text("×").font(.px(16)).foregroundStyle(Fomo.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).disabled(busy).opacity(busy ? 0.4 : 1).accessibilityLabel(Text(F("刪除對話「{0}」", (s.title ?? "").isEmpty ? L("未命名") : (s.title ?? ""))))
                }
            }
            if !sessions.isEmpty { SubSmall(L("對話存在本系統，只有你看得到；刪除後訊息一併清除。")).padding(.horizontal, 4).mt(8) }
        }
        .card(padding: 10)
    }

    // MARK: 對話

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {                                                        // .with-art.intro
                Squirrel(pose: .wink, size: 60)
                VStack(alignment: .leading, spacing: 0) {
                    H2(L("說出你的目標，我來拆步驟")).mb(12)
                    Sub(L("我會先整理你的技能，再找適合的比賽、互補的隊友和專長相符的老師，每一步都看得到；要開隊或邀請隊友時，我只會準備草稿，由你按確認。"))
                }
            }
            FlowLayout(spacing: 8) {                                                                      // .suggest
                ForEach(AssistantStarters.all, id: \.self) { q in Button(L(q)) { Task { await send(L(q)) } }.buttonStyle(SuggestButtonStyle()).disabled(busy) }
            }
            .mt(14)
        }
        .card()
    }

    /// .bubble：我問的那一句，靠右、淺橘底，右下角是尖的
    private func userBubble(_ m: AssistantMessage) -> some View {
        Para(m.content, 15).multilineTextAlignment(.leading)
            .padding(.horizontal, 14).padding(.vertical, 10).background(Fomo.peach)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 4, topTrailingRadius: 16))
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 30)
    }

    /// 助理的一則回覆：狀態、步驟、文字、卡片、回饋
    @ViewBuilder private func reply(_ m: AssistantMessage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                FlowLayout(spacing: 10) {
                    Tag(text: m.headline, tone: m.mode == "LLM" ? .purple : .cream)
                    if let stop = m.stopNote { Tag(text: stop, tone: .yellow) }
                    if let c = m.checkNote { Tag(text: c.text, tone: c.ok ? .green : .red, wraps: true) }
                }
                if !m.running { SubSmall(m.costText) }
            }
            if let n = m.notice, !n.isEmpty { Para(S(n), 13, color: Fomo.orangeDark).mt(8) }
            if m.running || !m.stepList.isEmpty { steps(m).mt(10) }
            if !m.content.isEmpty { Para(m.content, 15, lh: 1.7, selectable: true).mt(12) }
            if !m.cardList.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(m.cardList.enumerated()), id: \.offset) { i, card in
                        AssistantCardView(card: card, last: m.lastCard("competitions") == i && !busy, result: card["actionId"].int.flatMap { actions[$0] }, busy: busy,
                                          ask: { q in Task { await send(q) } }, decide: { id, what, payload in Task { await decide(id, what, payload) } })
                    }
                }
                .mt(12)
            }
            if !m.running {
                FlowLayout(spacing: 10, between: true) {
                    FlowLayout(spacing: 10) {
                        SubSmall(L("這則回覆有幫助嗎？"))
                        Button(L("有幫助")) { Task { await feedback(m, 1) } }.buttonStyle(.fomo(.ghost, small: true))
                        Button(L("沒幫助")) { Task { await feedback(m, -1) } }.buttonStyle(.fomo(.ghost, small: true))
                    }
                    if let url = traceFile { ShareLink(item: url) { Text(L("儲存或分享紀錄檔")) }.buttonStyle(.fomo(.ghost, small: true)) }
                    else { Button(L("下載這次對話的完整紀錄")) { Task { await exportTrace() } }.buttonStyle(.fomo(.ghost, small: true)) }
                }
                .mt(12)
            }
        }
        .card()
    }

    /// .trace：這一則回覆做了哪幾步（做完之後收起來，按「看步驟」再展開）
    @ViewBuilder private func steps(_ m: AssistantMessage) -> some View {
        let shown = m.running || openSteps.contains(m.id)
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                Para(m.stepsTitle, 13, 700)
                if !m.running {
                    Button(L(shown ? "收起來" : "看步驟")) { if shown { openSteps.remove(m.id) } else { openSteps.insert(m.id) } }.buttonStyle(.fomo(.ghost, small: true))
                        .padding(.vertical, -8).padding(.trailing, -8).accessibilityAddTraits(shown ? .isSelected : [])
                }
            }
            if shown {
                ForEach(Array(m.stepList.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { DashedRule() }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {                                   // .st：22px、92px、其餘
                        Para(s.ok ? "✓" : "✗", 13).frame(width: 22, alignment: .leading).accessibilityLabel(Text(L(s.ok ? "完成" : "沒有成功")))
                        Text(s.title).css(12, 800).lineLimit(I18n.isEn ? nil : 1).padding(.horizontal, 11).padding(.vertical, 4).frame(width: 92, alignment: .leading)      // 英文比較長，在 92 寬裡換行（網頁的 .pill 在英文介面可以換行）
                            .background(s.agent == "COMPETITION" ? Fomo.blueBg : s.agent == "STUDENT" ? Fomo.greenBg : s.agent == "TEACHER" ? Fomo.purpleBg : s.agent == "ACTION" ? Fomo.yellow : Fomo.cream)
                            .clipShape(Capsule())
                        Para(S(s.summary), 13).block()
                    }
                    .padding(.vertical, 4)
                }
                if m.running {
                    if !m.stepList.isEmpty { DashedRule() }
                    HStack(alignment: .center, spacing: 8) { Spinner().frame(width: 22, alignment: .leading); SubSmall(m.thinkingText) }.padding(.vertical, 4)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).block().background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// 輸入那一張卡片（form.card）：輸入框和「送出」
    private var composer: some View {
        HStack(alignment: .center, spacing: 10) {
            InputField($text, L("例如：我想參加比賽，幫我規劃；幫我找互補的隊友；誰可以指導？")).focused($typing).disabled(busy).submitLabel(.send)
                .fieldBox()
                .onSubmit { Task { await send(text) } }
                .onChange(of: text) { _, new in if new.count > 2000 { text = String(new.prefix(2000)) } }
            Button(busy ? L("處理中…") : L("送出")) { Task { await send(text) } }.buttonStyle(.fomo).disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .card(padding: 12)
    }

    // MARK: 動作

    private func loadSessions() async {
        await app.run {
            sessions = try await app.api.get("/assistant/sessions", as: [AssistantSessionSummary].self)
            status = try await app.api.get("/assistant/status", as: AssistantStatus.self)
        }
    }
    private func newSession() { sid = nil; messages = []; openSteps = []; actions = [:]; polling = nil; busy = false }

    private func open(_ id: Int) async {
        await app.run {
            let s = try await app.api.get("/assistant/sessions/\(id)", as: AssistantSession.self)
            sid = id; messages = s.messages; openSteps = []; actions = [:]
            if DevShots.value("session") != nil, let first = s.messages.first(where: { !$0.running && !$0.stepList.isEmpty }) { openSteps = [first.id] }      // 畫面快照：第一則回覆的步驟打開（網頁對照也是點開第一個），才看得到步驟那一塊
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
            if sid == s.id { newSession() }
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

/// .suggest button：建議的問法——白底淡框的膠囊
struct SuggestButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.css(13, 700).multilineTextAlignment(.leading)
            .padding(.horizontal, 14 + Fomo.thin).padding(.vertical, 8 + Fomo.thin).frame(minHeight: 44)
            .background(configuration.isPressed ? Fomo.cream : Fomo.card).clipShape(Capsule())
            .overlay { Capsule().strokeBorder(Fomo.line, lineWidth: Fomo.thin) }
    }
}
/// 步驟和步驟之間的虛線
struct DashedRule: View {
    var body: some View {
        GeometryReader { g in
            Path { p in p.move(to: CGPoint(x: 0, y: 0.5)); p.addLine(to: CGPoint(x: g.size.width, y: 0.5)) }.stroke(Fomo.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .frame(height: 1)
    }
}
/// .spin：處理中的小圈圈
struct Spinner: View {
    @State private var turning = false
    var body: some View {
        ZStack {
            Circle().strokeBorder(Fomo.line, lineWidth: 2)
            Circle().trim(from: 0, to: 0.25).stroke(Fomo.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round)).padding(1).rotationEffect(.degrees(turning ? 360 : 0))
        }
        .frame(width: 12, height: 12)
        .onAppear { withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { turning = true } }
        .accessibilityHidden(true)
    }
}

/// 助理回覆裡的一張卡片（.acard）：技能、推薦的比賽、單一比賽、搜尋到的比賽、互補的隊友、指導老師、待確認的開隊草稿。
/// 卡片只有白話的理由、階級與可信狀態，沒有分數。欄位對不上的卡片略過，不讓整則回覆失敗。
struct AssistantCardView: View {
    @EnvironmentObject var app: AppState
    let card: JSONValue
    /// 這是最後一張推薦比賽的卡片：底下放「找這場比賽的隊友」「找指導老師」
    let last: Bool
    /// 草稿確認或取消之後的結果
    let result: AssistantAction?
    let busy: Bool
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

    /// .acard h4：小標籤、標題，後面可以接一段淡色的小字（寫在 h4 裡面，所以也是粗體）
    private func head(_ tag: String, _ tone: Tag.Tone, _ title: String, sub: String = "") -> some View {
        FlowLayout(spacing: 8) {
            Tag(text: tag, tone: tone)
            Para(title, 14, 800)
            if !sub.isEmpty { Para(sub, 13, 800, color: Fomo.muted) }
        }
        .mb(8)
    }
    /// .kv 的一列：左邊 76 寬的淡色標題
    private func kv<Value: View>(_ key: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Para(key, 13, color: Fomo.muted).frame(width: 76, alignment: .leading)
            value().block()
        }
    }
    /// .tag-req：核心
    private var core: some View { ChipText(L("核心"), 800, size: 11, color: Fomo.red) }
    /// .lv：階級（橘色、最粗）；.muted：只換顏色
    private func level(_ text: String) -> some View { ChipText(text, 900, color: Fomo.orangeDark) }
    private func muted(_ text: String) -> some View { ChipText(text, color: Fomo.muted) }
    /// .kv 右邊那一格裡的一串 .chip：一個接一個排，每個右邊和下面各留 4（最後一列下面也有）
    private func chips<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        FlowLayout(spacing: 4) { content() }.padding(.trailing, 4).mb(4)          // 每個 .chip 右邊有 4 的 margin：自己一列時最寬只到框的寬度減 4
    }
    /// .item-row：清單裡的一筆，上面一條線（第一筆沒有）
    private func itemRow<Content: View>(first: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }.block().padding(.top, first ? 0 : 10).padding(.bottom, 10).ruleTop(Fomo.line, first ? 0 : 1)
    }

    private func profile(_ c: ProfileCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("整理技能"), .cream, c.title, sub: c.summary)
            FlowLayout(spacing: 10) {
                ForEach(c.top) { s in
                    Chip { ChipText(S(s.name)); level(S(s.tier)); Tag(text: S(s.trustLabel), tone: trustTone(s.trustLabel)) }
                }
                LinkText(L("看全部技能與佐證 →"), to: "/profile", size: 13, weight: 400).css(13)
            }
        }
        .acard()
    }

    private func competitions(_ c: CompetitionsCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("找比賽"), .blue, L("推薦的比賽"), sub: c.subtitle)
            SubSmall(L("排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。")).mb(8)
            ForEach(Array(c.recommended.enumerated()), id: \.element.id) { i, x in
                itemRow(first: i == 0) {
                    row(x, reasons: false)
                    if last {
                        FlowLayout(spacing: 8) {
                            Button(L("找這場比賽的隊友")) { ask(x.askTeammates()) }.buttonStyle(SuggestButtonStyle())
                            Button(L("找指導老師")) { ask(x.askTeachers()) }.buttonStyle(SuggestButtonStyle())
                        }
                        .mt(6)
                    }
                }
            }
            if c.recommended.isEmpty { SubSmall(L("目前沒有你符合資格、和你的技能相關、而且還能報名的比賽。")) }
            if let s = c.skippedText { SubSmall(s).mt(8) }
        }
        .acard()
    }
    private func single(_ c: CompetitionsCard.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("找比賽"), .blue, L("這場比賽適不適合"))
            itemRow(first: true) { row(c, reasons: true) }
            Group {
                if let url = c.officialLink, let at = c.checkedAt {
                    Text(F("資料查證日 {0}，日期與資格以", at)) + WebLinkText(L("官方公告"), url) + Text(L("為準。"))
                } else { Text(c.checkedText) }
            }
            .css(13, color: Fomo.muted).mt(6)
        }
        .acard()
    }
    private func list(_ c: CompetitionListCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("找比賽"), .blue, F("搜尋「{0}」：{1} 場", c.keyword ?? "", c.items.count))
            ForEach(Array(c.items.enumerated()), id: \.element.id) { i, x in itemRow(first: i == 0) { row(x, reasons: false) } }
        }
        .acard()
    }

    /// CompetitionCard.vue：一場比賽。比對過我的技能的，只講已具備、還不夠、還缺；適合程度用清單的先後表示，不顯示分數
    @ViewBuilder private func row(_ c: CompetitionsCard.Item, reasons: Bool) -> some View {
        FlowLayout(spacing: 0) {                                                                         // 網頁是一行字接著排：名稱、領域（左邊 6）、層級（隔一個空白）、報名狀態（左邊 4）；換行沒有多的間隔
            LinkText(c.displayName, to: "/competitions/\(c.id)", size: 15, weight: 700).css(15)
            Tag(text: S(c.category)).padding(.leading, 6)
            if let lv = c.levelText { Tag(text: lv).padding(.leading, 4) }
            Tag(text: c.stateText, tone: c.status == "OPEN" ? ((c.daysLeft ?? 99) <= 14 ? .yellow : .green) : c.status == "CLOSED" ? .red : .cream).padding(.leading, 4)
        }
        SubSmall(c.metaText).mt(2)
        if c.rated == true {
            VStack(alignment: .leading, spacing: 4) {                                                     // .kv
                kv(L("已具備")) {
                    if (c.strengths ?? []).isEmpty { Para(L("還沒有"), 13, color: Fomo.muted) }
                    else {
                        chips {
                            ForEach(c.strengths ?? []) { s in
                                Chip { ChipText(S(s.name)); if s.core { core }; level(S(s.mine ?? "")); if let t = s.trust { Tag(text: S(t), tone: trustTone(t)) } }
                            }
                        }
                    }
                }
                if let weak = c.weaknesses, !weak.isEmpty {
                    kv(L("還不夠")) {
                        chips { ForEach(weak) { s in Chip { ChipText(S(s.name)); if s.core { core }; muted(F("目前{0}，需要{1}", S(s.mine ?? ""), S(s.required))) } } }
                    }
                }
                if let gaps = c.gaps, !gaps.isEmpty {
                    kv(L("還缺")) {
                        chips { ForEach(gaps) { s in Chip(fill: Fomo.redBg) { ChipText(S(s.name)); if s.core { core }; muted(F("需要{0}", S(s.required))) } } }
                    }
                }
            }
            .mt(8)
            if let b = c.blockedBy, !b.isEmpty { BulletList(items: b.map { F("不能報名：{0}", S($0)) }, size: 13, color: Fomo.red).mt(4) }
            if reasons, let n = c.notes, !n.isEmpty { BulletList(items: n.map { S($0) }, size: 13, color: Fomo.muted).mt(4) }
        } else if let need = c.skills, !need.isEmpty {
            FlowLayout(spacing: 10) {
                ForEach(need) { s in
                    Chip {
                        ChipText(S(s.name)); level(S(s.tier))
                        ChipText(L(Labels.importance[s.importance] ?? s.importance), s.importance == "CORE" ? 800 : 700, size: 11, color: s.importance == "CORE" ? Fomo.red : Fomo.muted)
                    }
                }
            }
            .mt(6)
        }
    }

    /// TeammatesCard.vue：互補的隊友
    private func teammates(_ c: TeammatesCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("找隊友"), .green, L("互補的隊友"), sub: c.subtitle)
            VStack(alignment: .leading, spacing: 4) {
                if let t = c.contextText { kv(L("這次要找")) { Para(t, 13) } }
                if let cov = c.coverage, !cov.isEmpty {
                    kv(L("需要的技能")) {
                        chips { ForEach(cov) { x in Chip(fill: x.met ? Fomo.greenBg : Fomo.redBg) { ChipText(S(x.name)); if x.importance == "CORE" { core }; muted(x.stateText) } } }
                    }
                }
                if !c.suggestedTeam.picks.isEmpty {
                    kv(L("建議組合")) {
                        VStack(alignment: .leading, spacing: 0) {
                            chips { ForEach(c.suggestedTeam.picks) { p in Chip { ChipText(p.name, 900); ChipText(p.tail) } } }
                            SubSmall("→ " + c.remainingText)
                        }
                    }
                }
            }
            if c.candidates.isEmpty { SubSmall(L("目前沒有時間配得上、身分符合，又能補上這些技能的同學。")).mt(8) }
            else { SubSmall(L("可以補上的同學，越前面越推薦：")).mt(10) }
            ForEach(Array(c.candidates.prefix(4).enumerated()), id: \.element.id) { _, p in
                itemRow(first: false) {                                                                   // 網頁的「第一筆不畫線」在這張卡片對到的是上面那個 .kv，所以每一筆都有線
                    FlowLayout(spacing: 10, between: true) {
                        // label 是不換行的橫排、裡面的字都是粗的。姓名不跟著縮（flex: none），放不下時只有後面的系所那一段換行
                        FlexRow(spacing: 8) { LinkText(p.name, to: "/users/\(p.userId)", size: 14, weight: 700).css(14).fixedSize(horizontal: true, vertical: false); Para(p.who, 13, 800, color: Fomo.muted) }
                        if let h = p.hoursText { SubSmall(h) }
                    }
                    BulletList(items: p.why.map { S($0) }, size: 13, color: Fomo.muted).mt(4)
                }
                .mt(8)
            }
            if let b = c.blockedText { SubSmall(b).mt(8) }
        }
        .acard()
    }

    /// TeachersCard.vue：指導老師
    private func teachers(_ c: TeachersCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(L("找老師"), .purple, L("指導老師"), sub: c.subtitle)
            if c.teachers.isEmpty { SubSmall(L("老師名單裡沒有專長相符的老師。")) }
            else { SubSmall(L("越前面越優先：先看專長和需要的技能相不相符，再看指導經驗與系所。順序不是對老師的評價。")).mb(8) }
            ForEach(Array(c.teachers.enumerated()), id: \.element.id) { i, t in
                itemRow(first: i == 0) {
                    FlowLayout(spacing: 8) {
                        Para(t.name, 14, 700)
                        SubSmall(t.who)
                        if let url = t.link { Link(destination: url) { Para(L("系所網頁 ↗"), 13).underline() } }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        kv(L("相符的原因")) { BulletList(items: t.reasons.map { S($0) }, size: 13, color: Fomo.muted) }
                        kv(L("要先確認")) { BulletList(items: t.toConfirm.map { S($0) }, size: 13, color: Fomo.orangeDark) }
                    }
                    .mt(6)
                }
            }
            SubSmall(L("老師不是平台的使用者，平台不會替你聯絡老師；請自己聯絡，並逐項確認。")).mt(8)
        }
        .acard()
    }

    /// ActionCard.vue：待確認的開隊草稿。助理只能提出草稿，本人按確認才會開隊、送出邀請
    @ViewBuilder private func action(_ c: ActionCard) -> some View {
        let status = result?.status ?? c.status
        let outcome = result?.result ?? c.result
        let p = c.payload
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 8) {
                Tag(text: AssistantLabels.actionState(status), tone: status == "PENDING" ? .yellow : status == "DONE" ? .green : status == "FAILED" ? .red : .cream)
                Para(c.title, 14, 800)
            }
            .mb(8)
            VStack(alignment: .leading, spacing: 4) {
                kv(L("比賽")) {
                    if let id = p.competitionId { LinkText(S(p.competitionName ?? ""), to: "/competitions/\(id)", size: 13, weight: 400).css(13) } else { Para(S(p.competitionName ?? ""), 13) }
                }
                kv(L("隊伍")) { Para(p.summary, 13) }
                kv(L("要找的人")) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(p.roles, id: \.roleName) { r in
                            let who = P("：") + r.inviteText + " "
                            (Text(r.roleName).font(.px(13, 700)) + Text(who) + Text(r.conditionText).foregroundColor(Fomo.muted)).css(13)
                        }
                    }
                }
                kv(L("指導老師")) { Para(p.advisorName ?? L("尚未決定（確認後可在隊伍頁補上）"), 13) }
            }
            if status == "PENDING" {
                Para(p.confirmNote, 13, color: Fomo.orangeDark).mt(10).mb(8)
                FlowLayout(spacing: 10) {
                    Button(p.confirmLabel) { decide(c.actionId, "confirm", p) }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                    Button(L("取消")) { decide(c.actionId, "cancel", p) }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                }
            } else if let r = outcome {
                VStack(alignment: .leading, spacing: 0) {
                    if let id = r.caseId { (Text(L("已經開隊：")) + LinkText(r.title ?? "", to: "/teams/\(id)", size: 13, weight: 400)).css(13) }
                    if let t = r.invitedText { Para(t, 13) }
                    if let t = r.failedText { Para(t, 13, color: Fomo.red) }
                    if let e = r.error, !e.isEmpty { Para(S(e), 13, color: Fomo.red) }
                }
                .mt(10)
            }
        }
        .box(fill: status == "PENDING" ? Color(hex: 0xFFFAF2) : status == "DONE" ? Color(hex: 0xF3FBF5) : Fomo.bg,
             border: status == "PENDING" ? Fomo.orange : status == "DONE" ? Fomo.green : Fomo.line, width: 2, radius: 14, padding: EdgeInsets(14))
    }
}
