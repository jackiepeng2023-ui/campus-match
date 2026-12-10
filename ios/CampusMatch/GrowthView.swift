import SwiftUI
import UIKit

/// 個人頁的「成長方向」（Profile.vue 的成長分頁）：想參加的比賽還缺哪些技能（固定規則計算，不經過 AI），加上 AI 成長建議
struct GrowthView: View {
    @EnvironmentObject var app: AppState
    @State private var wanted: [Competition]?
    @State private var limit = 20
    @State private var gaps: [Competition]?
    @State private var showRec = false
    @State private var busy = false

    /// 系統推薦、而且我還沒選的
    private var recs: [Competition] { (gaps ?? []).filter { c in !(wanted ?? []).contains { $0.id == c.id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {                                                     // .panel
                H2(L("想參加的比賽，還缺哪些技能")).mb(6)
                SubSmall(L("拿比賽需要的技能和你的技能階級比對，由固定規則計算，不經過 AI。先列你自己選的比賽；還沒選的時候，列系統推薦的幾場。")).mb(10)
                if let mine = wanted, gaps != nil {
                    if mine.isEmpty { SubSmall(L("你還沒有選想參加的比賽，所以先列系統推薦的。看到想參加的按「想參加」，之後這裡就先列你選的。")).mb(10) }
                    else {
                        SubSmall(F("這 {0} 場是你自己選的（最多 {1} 場），照報名截止日排，近的在前；已經截止的排最後。在「找比賽」或比賽頁按「想參加」可以再加。", mine.count, limit)).mb(10)
                        ForEach(Array(mine.enumerated()), id: \.element.id) { i, c in item(c, mine: true, first: i == 0) }
                        Button(L(showRec ? "收起系統推薦的比賽" : "看系統推薦的比賽")) { showRec.toggle() }.buttonStyle(.fomo(.white, small: true)).mt(14)
                    }
                    if mine.isEmpty || showRec { recommended(hasMine: !mine.isEmpty) }
                } else { Text(L("整理中…")).css(15, color: Fomo.muted).block(.center).padding(.vertical, 30) }
            }
            .panel()
            GrowthPromptView()
        }
        .task { await load() }
    }

    @ViewBuilder private func recommended(hasMine: Bool) -> some View {
        if hasMine { H3(L("系統推薦的比賽")).mt(18) }
        SubSmall(L("排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。學制不符、報名已截止、和你的技能沒有重疊的比賽不列。")).mb(10)
        if recs.isEmpty {
            let any = !(gaps ?? []).isEmpty
            EmptyState(title: L(any ? "推薦的幾場你都選了" : "目前沒有可以比對的比賽"), note: L(any ? "到「找比賽」可以看全部的比賽。" : "先到「編輯履歷」做技能自評，或到「找比賽」看看。"), pose: nil)
        }
        ForEach(Array(recs.enumerated()), id: \.element.id) { i, c in item(c, mine: false, first: i == 0 && !hasMine) }
    }

    /// .gap-item：一場比賽——已具備、還缺，可以找隊友或看比賽。每一場上面一條線（第一場沒有）
    @ViewBuilder private func item(_ c: Competition, mine: Bool, first: Bool) -> some View {
        let lacking = c.lacking
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 10, between: true) {
                H3(c.displayName)
                SubSmall(c.growthDeadline)
            }
            if mine, let w = c.growthWarning { Text(w).css(13, 800, color: Fomo.orangeDark) }
            FlowLayout(spacing: 8) {
                SubSmall(L("已具備"))
                ForEach(c.strengths ?? []) { s in Tag(text: S(s.name), tone: .green) }
                if (c.strengths ?? []).isEmpty { SubSmall(L("還沒有")) }
            }
            FlowLayout(spacing: 8) {
                SubSmall(L("還缺"))
                ForEach(lacking) { s in Tag(text: s.lackText, tone: .peach) }
                if lacking.isEmpty { SubSmall(L("都具備了")) }
            }
            FlowLayout(spacing: 10) {
                if !mine { Button(L("想參加")) { Task { await setWant(c, true) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy) }
                if let first = lacking.first {
                    Button(F("找會「{0}」的隊友", S(first.name))) { Task { await app.open(link: "/teams?tab=people&skill=\(first.skillId)") } }.buttonStyle(.fomo(mine ? .primary : .white, small: true))
                }
                Button(L("看這場比賽")) { Task { await app.open(link: "/competitions/\(c.id)") } }.buttonStyle(.fomo(.white, small: true))
                if mine { Button(L("不想參加了")) { Task { await setWant(c, false) } }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy) }
            }
        }
        .block().padding(.top, first ? 6 : 16).padding(.bottom, 16).ruleTop(Fomo.line, first ? 0 : Fomo.thin)
    }

    private func load() async {
        await app.run {
            async let w = app.api.get("/me/wanted-competitions", as: WantedList.self)
            async let r = app.api.get("/agents/competitions?limit=6", as: CompetitionRecommendation.self)
            let (mine, rec) = try await (w, r)
            wanted = mine.items; limit = mine.limit; gaps = rec.recommended
        }
    }

    /// 加入或移除「想參加的比賽」，做完重新整理這一頁的兩份清單
    private func setWant(_ c: Competition, _ on: Bool) async {
        busy = true; defer { busy = false }
        let ok = await app.run {
            if on { _ = try await app.api.put("/me/wanted-competitions/\(c.id)", as: WantResult.self) } else { _ = try await app.api.delete("/me/wanted-competitions/\(c.id)", as: WantResult.self) }
        }
        if ok { await load(); app.notify(on ? F("已加入想參加的比賽：{0}", c.displayName) : F("已移除：{0}", c.displayName), .success) }
    }
}

extension AdvicePreview: Identifiable { var id: String { digest } }

/// AI 成長建議：兩種方式並存，兩種都不保存內容。
/// 方式一「請 AI 回答」：要先有「AI 助理使用外部語言模型」的同意；後端只送階級版，每一次送出前都先列出內容、本人按「同意並送出」才送。
/// 方式二「自己複製去貼」：後端只組字串，不呼叫任何外部服務。
struct GrowthPromptView: View {
    @EnvironmentObject var app: AppState
    @State private var goal = ""
    @State private var question = ""
    @State private var status: GrowthAdviceStatus?
    @State private var picked: Set<String> = []
    @State private var confirm: AdvicePreview?
    @State private var sending = false
    @State private var answer: AdviceAnswer?
    @State private var prompt = ""
    @State private var notice = ""
    @State private var fallback = ""
    @State private var busy = false

    private var ready: Bool { !goal.trimmingCharacters(in: .whitespaces).isEmpty && !question.trimmingCharacters(in: .whitespaces).isEmpty }
    private var request: AdviceBody { AdviceBody(goal: goal, question: question, sections: (status?.sections ?? []).map { $0.key }.filter { picked.contains($0) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {                                                         // section.card
            H3(L("AI 成長建議")).mb(8)
            SubSmall(L("先填成長目標與想問的問題，再選一種方式。兩種方式平台都不保存內容與回答。")).mb(10)
            VStack(alignment: .leading, spacing: 12) {
                LabeledField(label: L("成長目標")) {
                    InputField($goal, L("例：畢業後成為前端工程師")).fieldBox()
                        .onChange(of: goal) { _, new in let m = status?.maxGoal ?? 200; if new.count > m { goal = String(new.prefix(m)) } }
                }
                LabeledField(label: L("我想問的問題")) {
                    InputField($question, L("例：下學期該補什麼、該參加哪種比賽？")).fieldBox()
                        .onChange(of: question) { _, new in let m = status?.maxQuestion ?? 500; if new.count > m { question = String(new.prefix(m)) } }
                }
            }
            if !ready { Hint(L("兩格都填了才能繼續。請不要寫別人的姓名或聯絡方式。")).mt(4) }                    // 這一段下面的 10 和 .way 上面的 18 合併成 18，不另外加
            VStack(alignment: .leading, spacing: 8) { wayOne }.block().padding(.top, 16).ruleTop(Fomo.line, Fomo.thin).mt(18)      // .way
            VStack(alignment: .leading, spacing: 8) { wayTwo }.block().padding(.top, 16).ruleTop(Fomo.line, Fomo.thin).mt(18)
        }
        .card()
        .task {
            await loadStatus(first: true)
            if DevShots.active, DevShots.flag("advice") || DevShots.flag("answer") || DevShots.flag("prompt") {      // 畫面快照：直接帶到確認視窗、回答或 Prompt（開發工具用的文字，不翻譯）
                goal = DevShots.sampleGoal; question = DevShots.sampleQuestion
                if DevShots.flag("prompt") { await gen() } else { await ask() }
                if DevShots.flag("answer"), let p = confirm { await send(p) }
            }
        }
        .fomoModal(item: $confirm, head: { _ in H2(L("送出前請確認")) }, content: { p in confirmBody(p) }, footer: { p in
            FlowLayout(spacing: 10) {
                Button(action: { Task { await send(p) } }) { Text(sending ? L("AI 回答中，請稍等…") : L("同意並送出")) }.buttonStyle(.fomo).disabled(sending)
                Button(L("取消")) { if !sending { confirm = nil } }.buttonStyle(.fomo(.white)).disabled(sending)
            }
        })
    }

    private func urgent(_ text: String) -> some View { Text(text).css(13, 800, color: Fomo.orangeDark) }

    // MARK: 方式一：請 AI 回答

    @ViewBuilder private var wayOne: some View {
        FlowLayout(spacing: 10, between: true) {
            H4(L("方式一：請 AI 回答"))
            if let s = status, s.available { Tag(text: s.leftText) }
        }
        if let s = status {
            if s.reason == "NO_CONSENT" {
                (Text(L("你還沒開啟「AI 助理使用外部語言模型」的同意，所以這裡不會把資料送到外部的 AI。要用的話先到")) + LinkText(L("帳號設定"), to: "/account?tab=settings", size: 13, weight: 400)
                 + Text(L("開啟；不開啟也可以用方式二自己複製去貼。"))).css(13, color: Fomo.muted)
            } else if let off = s.offText { SubSmall(off) }
            else {
                SubSmall(L("系統只送「階級版」的資料：不含姓名、學號、Email、技能分數與修課成績。按下按鈕後會先列出這一次要送出的全部內容，你按「同意並送出」才會送。"))
                VStack(alignment: .leading, spacing: 0) {                                                 // fieldset.picks
                    Text(L("要帶哪些資料（目標與問題一定會帶）")).css(13, 800).mb(6)
                    FlowLayout(spacing: 18, lineSpacing: 6) {
                        ForEach(s.sections) { sec in
                            PickChip(text: S(sec.label), on: picked.contains(sec.key), plain: true) { if picked.contains(sec.key) { picked.remove(sec.key) } else { picked.insert(sec.key) } }
                        }
                    }
                }
                .mt(4)
                FlowLayout(spacing: 10) {
                    Button(L("請 AI 回答")) { Task { await ask() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || !ready || s.left <= 0)
                    if s.left <= 0 { Hint(s.usedUpText) }
                }
                .mt(10)                                                                                   // 這一列自己的 margin-top 10，加上 .way 每一塊之間的 8
            }
        } else { SubSmall(L("確認中…")) }
        if let a = answer {
            VStack(alignment: .leading, spacing: 0) {                                                     // .answer-box
                FlowLayout(spacing: 10, between: true) {
                    Tag(text: S(a.label), tone: .yellow)
                    Button(L("複製回答")) { copy(a.answer, L("回答已複製")) }.buttonStyle(.fomo(.white, small: true))
                }
                Text(a.answer).css(15, lh: 1.7).textSelection(.enabled).mt(8)
                if a.truncated { urgent(L("回答太長，後面被截斷了。可以把問題問得更具體再問一次。")).mt(8) }
                SubSmall(L("這段回答沒有保存，離開這一頁就不見了；需要的話先複製起來。AI 不會更動你的任何資料。")).mt(8)
            }
            .box(fill: Fomo.paper, border: Fomo.line, width: Fomo.thin, radius: 15, padding: EdgeInsets(v: 14, h: 16))
            .mt(8)                                                                                        // .answer-box 自己的 margin-top 8，加上 .way 每一塊之間的 8
        }
    }

    // MARK: 方式二：自己複製去貼

    @ViewBuilder private var wayTwo: some View {
        H4(L("方式二：自己複製去貼"))
        SubSmall(L("由系統從你的資料組出完整的 Prompt（含分數與修課成績，只有你自己看得到），預覽、刪改後貼到你自己選的 AI。平台不會替你送出。"))
        if !fallback.isEmpty { urgent(fallback) }
        Button(L("產生 Prompt")) { Task { await gen() } }.buttonStyle(.fomo(.white, small: true)).disabled(busy || !ready)
        if !prompt.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                urgent(notice)                                                                            // .way p { margin: 0 }：下面直接接 label
                Text(L("Prompt（可以直接改）")).css(13, 800).mb(5)
                TextArea(text: $prompt, rows: 14, mono: true, size: 12.5)
                FlowLayout(spacing: 10) {
                    Button(L("複製到剪貼簿")) { copy(prompt, L("已複製，貼到你選的 AI 就可以")) }.buttonStyle(.fomo(.primary, small: true))
                    SubSmall(L("貼到："))
                    ForEach(AdviceTargets.all, id: \.name) { t in
                        if let url = URL(string: t.url) { Link(t.name, destination: url).buttonStyle(.fomoTiny()) }
                    }
                }
                .mt(10)
            }
            .mt(14)                                                                                       // 這一塊自己的 margin-top 14，加上 .way 每一塊之間的 8
        }
    }

    // MARK: 每一次送出前的確認：列出這一次會送出的內容，同意才送

    private func confirmBody(_ p: AdvicePreview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text(L("按「同意並送出」之後，下面這段內容會傳到") + (I18n.isEn ? "" : " ")) + Text(S(p.recipient)).font(.px(15, 700)) + Text(F("，由模型 {0} 回答。這是這一次要送出的全部內容。", p.model ?? ""))).css(15).mb(10)
            // 上下相鄰的兩個間距，網頁取大的那一個（margin 合併）：段落下面的 10 和清單上面的 4 → 10；標題下面的 5 和 pre 上面的 13 → 13；pre 下面的 13 和 details 上面的 8 → 13
            BulletList(items: p.bullets, size: 13, color: Fomo.muted)
            Text(L("這一次會送出的內容")).css(13, 800).mt(12).mb(13)
            mono(p.text)
            DisclosureRow(title: L("另外固定附上的指示（不含你的資料）")) { mono(p.system).mt(6).mb(1) }.mt(13)       // 打開時：pre 下面的 13 和下一段上面的 12 合併成 13（多補 1）
            SubSmall(L("不同意就按「取消」：什麼都不會送出，你還是可以用方式二自己複製去貼。")).mt(12).mb(10)
        }
    }
    /// pre.prompt：等寬字 13px、行高 1.55、米白底
    private func mono(_ text: String) -> some View {
        Text(verbatim: text).modifier(CSSText(size: 13, lh: 1.55, mono: true)).textSelection(.enabled)
            .padding(14).block().background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 動作

    private func loadStatus(first: Bool) async {
        guard let s = try? await app.api.get("/me/growth-advice/status", as: GrowthAdviceStatus.self) else { return }
        status = s
        if first { picked = Set(s.sections.map { $0.key }) }
    }
    /// 第一步：只向後端要「這一次會送出的內容」，還沒有任何東西送到外部
    private func ask() async {
        busy = true; defer { busy = false }
        fallback = ""
        do { confirm = try await app.api.post("/me/growth-advice/preview", request, as: AdvicePreview.self) }
        catch {
            app.fail(error)
            if ["LLM_DISABLED", "NO_CONSENT"].contains((error as? APIClient.RequestError)?.code ?? "") { await loadStatus(first: false) }
        }
    }
    /// 第二步：本人按了「同意並送出」。帶回預覽時的指紋，後端確認內容沒有變才送
    private func send(_ p: AdvicePreview) async {
        sending = true; defer { sending = false }
        var body = request
        body.digest = p.digest
        do {
            answer = try await app.api.post("/me/growth-advice", body, as: AdviceAnswer.self)
            confirm = nil
            await loadStatus(first: false)
        } catch {
            let code = (error as? APIClient.RequestError)?.code ?? ""
            app.fail(error)
            if code == "CONTENT_CHANGED" {                       // 資料在這中間更新了：換上新的內容，請本人再看一次
                confirm = try? await app.api.post("/me/growth-advice/preview", request, as: AdvicePreview.self)
                return
            }
            confirm = nil
            await loadStatus(first: false)
            if ["LLM_DISABLED", "NO_CONSENT", "LLM_FAILED", "LLM_NO_ANSWER", "DAILY_LIMIT"].contains(code) {      // 退回複製的方式：先把 Prompt 產生好
                fallback = F("{0}已經幫你把 Prompt 產生好了。", error.localizedDescription)
                await gen()
            }
        }
    }
    private func gen() async {
        busy = true; defer { busy = false }
        await app.run {
            let r = try await app.api.post("/me/growth-prompt", PromptBody(goal: goal, question: question), as: PromptResponse.self)
            prompt = r.prompt; notice = r.notice
        }
    }
    private func copy(_ text: String, _ done: String) {
        UIPasteboard.general.string = text
        app.notify(done, .success)
    }
}

/// details／summary：前面一個小三角形，點了展開下面的內容
struct DisclosureRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: { open.toggle() }) {
                HStack(alignment: .center, spacing: 4) {
                    // summary 前面的小三角形：自己畫（「▶」這個字在 iPhone 上會變成彩色的表情符號）
                    Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 7, y: 4.5)); p.addLine(to: CGPoint(x: 0, y: 9)); p.closeSubpath() }
                        .fill(Fomo.ink).frame(width: 7, height: 9).rotationEffect(.degrees(open ? 90 : 0))
                    Text(title).css(13).multilineTextAlignment(.leading)
                }
                .padding(.vertical, 8).contentShape(Rectangle()).padding(.vertical, -8)                    // 看起來和網頁一樣是一行字的高度，可以點的範圍上下各多 8
            }
            .buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
            if open { content() }
        }
        .block()
    }
}
