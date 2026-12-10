import SwiftUI
import UIKit

/// 個人頁的「成長方向」：想參加的比賽還缺哪些技能（固定規則計算，不經過 AI），加上 AI 成長建議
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
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                T("想參加的比賽，還缺哪些技能").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                small(L("拿比賽需要的技能和你的技能階級比對，由固定規則計算，不經過 AI。先列你自己選的比賽；還沒選的時候，列系統推薦的幾場。"))
                if let mine = wanted, gaps != nil {
                    if mine.isEmpty { small(L("你還沒有選想參加的比賽，所以先列系統推薦的。看到想參加的按「想參加」，之後這裡就先列你選的。")) }
                    else {
                        small(F("這 {0} 場是你自己選的（最多 {1} 場），照報名截止日排，近的在前；已經截止的排最後。在「找比賽」或比賽頁按「想參加」可以再加。", mine.count, limit))
                        ForEach(mine) { c in item(c, mine: true) }
                        Button(L(showRec ? "收起系統推薦的比賽" : "看系統推薦的比賽")) { showRec.toggle() }.buttonStyle(.fomo(.white, small: true))
                    }
                    if mine.isEmpty || showRec { recommended(hasMine: !mine.isEmpty) }
                } else { T("整理中…").font(.footnote).foregroundStyle(Fomo.muted).padding(.vertical, 8) }
            }
            .card()
            GrowthPromptView()
        }
        .task { await load() }
    }

    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func recommended(hasMine: Bool) -> some View {
        if hasMine { T("系統推薦的比賽").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 4) }
        small(L("排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。學制不符、報名已截止、和你的技能沒有重疊的比賽不列。"))
        if recs.isEmpty {
            let any = !(gaps ?? []).isEmpty
            EmptyState(title: L(any ? "推薦的幾場你都選了" : "目前沒有可以比對的比賽"), note: L(any ? "到「找比賽」可以看全部的比賽。" : "先到「編輯履歷」做技能自評，或到「找比賽」看看。"), pose: nil).softCard()
        }
        ForEach(recs) { c in item(c, mine: false) }
    }

    /// 一場比賽：已具備、還缺，可以找隊友或看比賽
    @ViewBuilder private func item(_ c: Competition, mine: Bool) -> some View {
        let lacking = c.lacking
        VStack(alignment: .leading, spacing: 9) {
            Text(c.displayName).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            Text(c.growthDeadline).font(.caption).foregroundStyle(c.urgent ? Fomo.orangeDark : Fomo.muted)
            if mine, let w = c.growthWarning { Text(w).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
            FlowLayout(spacing: 6) {
                T("已具備").font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4)
                ForEach(c.strengths ?? []) { s in Tag(text: S(s.name), tone: .green) }
                if (c.strengths ?? []).isEmpty { T("還沒有").font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4) }
            }
            FlowLayout(spacing: 6) {
                T("還缺").font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4)
                ForEach(lacking) { s in Tag(text: s.lackText, tone: .peach) }
                if lacking.isEmpty { T("都具備了").font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4) }
            }
            FlowLayout(spacing: 8) {
                if !mine { Button(L("想參加")) { Task { await setWant(c, true) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy) }
                if let first = lacking.first {
                    Button(F("找會「{0}」的隊友", S(first.name))) { Task { await app.open(link: "/teams?tab=people&skill=\(first.skillId)") } }.buttonStyle(.fomo(mine ? .primary : .white, small: true))
                }
                Button(L("看這場比賽")) { Task { await app.open(link: "/competitions/\(c.id)") } }.buttonStyle(.fomo(.white, small: true))
                if mine { Button(L("不想參加了")) { Task { await setWant(c, false) } }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy) }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(mine ? Fomo.cream : Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(mine ? Fomo.lineStrong : Fomo.line, lineWidth: 1.5) }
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
    /// 確認視窗裡要講的話（視窗開著的時候，底下的提示看不到）
    @State private var sheetNote = ""
    @State private var busy = false

    private var ready: Bool { !goal.trimmingCharacters(in: .whitespaces).isEmpty && !question.trimmingCharacters(in: .whitespaces).isEmpty }
    private var request: AdviceBody { AdviceBody(goal: goal, question: question, sections: (status?.sections ?? []).map { $0.key }.filter { picked.contains($0) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            T("AI 成長建議").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
            small(L("先填成長目標與想問的問題，再選一種方式。兩種方式平台都不保存內容與回答。"))
            LabeledField(label: L("成長目標")) {
                TextField(L("例：畢業後成為前端工程師"), text: $goal, axis: .vertical).lineLimit(1...3).padding(.vertical, 10).fieldBox()
                    .onChange(of: goal) { _, new in let m = status?.maxGoal ?? 200; if new.count > m { goal = String(new.prefix(m)) } }
            }
            LabeledField(label: L("我想問的問題")) {
                TextField(L("例：下學期該補什麼、該參加哪種比賽？"), text: $question, axis: .vertical).lineLimit(1...4).padding(.vertical, 10).fieldBox()
                    .onChange(of: question) { _, new in let m = status?.maxQuestion ?? 500; if new.count > m { question = String(new.prefix(m)) } }
            }
            if !ready { small(L("兩格都填了才能繼續。請不要寫別人的姓名或聯絡方式。")) }
            Rectangle().fill(Fomo.line).frame(height: 1.5)
            wayOne
            Rectangle().fill(Fomo.line).frame(height: 1.5)
            wayTwo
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
        .sheet(item: $confirm) { p in confirmSheet(p) }
    }

    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
    private func urgent(_ text: String) -> some View { Text(text).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }

    // MARK: 方式一：請 AI 回答

    @ViewBuilder private var wayOne: some View {
        HStack(spacing: 8) {
            T("方式一：請 AI 回答").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            Spacer(minLength: 0)
            if let s = status, s.available { Tag(text: s.leftText) }
        }
        if let s = status {
            if let off = s.offText {
                small(off)
                if s.reason == "NO_CONSENT" { Button(L("到帳號設定")) { Task { await app.open(link: "/account?tab=settings") } }.buttonStyle(.fomo(.white, small: true)) }
            } else {
                small(L("系統只送「階級版」的資料：不含姓名、學號、Email、技能分數與修課成績。按下按鈕後會先列出這一次要送出的全部內容，你按「同意並送出」才會送。"))
                T("要帶哪些資料（目標與問題一定會帶）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                FlowLayout(spacing: 8) {
                    ForEach(s.sections) { sec in
                        PickChip(text: S(sec.label), on: picked.contains(sec.key)) { if picked.contains(sec.key) { picked.remove(sec.key) } else { picked.insert(sec.key) } }
                    }
                }
                Button(L("請 AI 回答")) { Task { await ask() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || !ready || s.left <= 0)
                if s.left <= 0 { small(s.usedUpText) }
            }
        } else { small(L("確認中…")) }
        if let a = answer {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Tag(text: S(a.label), tone: .yellow)
                    Spacer(minLength: 0)
                    Button(L("複製回答")) { copy(a.answer, L("回答已複製")) }.buttonStyle(.fomo(.white, small: true))
                }
                Text(a.answer).font(.subheadline).foregroundStyle(Fomo.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if a.truncated { urgent(L("回答太長，後面被截斷了。可以把問題問得更具體再問一次。")) }
                small(L("這段回答沒有保存，離開這一頁就不見了；需要的話先複製起來。AI 不會更動你的任何資料。"))
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).stroke(Fomo.line, lineWidth: 1.5) }
        }
    }

    // MARK: 方式二：自己複製去貼

    @ViewBuilder private var wayTwo: some View {
        T("方式二：自己複製去貼").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
        small(L("由系統從你的資料組出完整的 Prompt（含分數與修課成績，只有你自己看得到），預覽、刪改後貼到你自己選的 AI。平台不會替你送出。"))
        if !fallback.isEmpty { urgent(fallback) }
        Button(L("產生 Prompt")) { Task { await gen() } }.buttonStyle(.fomo(.white, small: true)).disabled(busy || !ready)
        if !prompt.isEmpty {
            urgent(notice)
            T("Prompt（可以直接改）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            TextEditor(text: $prompt).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Fomo.ink).frame(minHeight: 260).scrollContentBackground(.hidden).fieldBox()
            Button(L("複製到剪貼簿")) { copy(prompt, L("已複製，貼到你選的 AI 就可以")) }.buttonStyle(.fomo(.primary, small: true))
            FlowLayout(spacing: 8) {
                T("貼到：").font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 6)
                ForEach(AdviceTargets.all, id: \.name) { t in
                    if let url = URL(string: t.url) { Link(t.name, destination: url).buttonStyle(.fomo(.white, small: true)) }
                }
            }
        }
    }

    // MARK: 每一次送出前的確認：列出這一次會送出的內容，同意才送

    private func confirmSheet(_ p: AdvicePreview) -> some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    if !sheetNote.isEmpty { urgent(sheetNote) }
                    Text(p.intro).font(.subheadline).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(p.bullets, id: \.self) { b in Text("• " + b).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
                    }
                    T("這一次會送出的內容").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                    mono(p.text)
                    DisclosureGroup(L("另外固定附上的指示（不含你的資料）")) { mono(p.system).padding(.top, 6) }.font(.footnote.weight(.heavy)).tint(Fomo.ink)
                    small(L("不同意就按「取消」：什麼都不會送出，你還是可以用方式二自己複製去貼。"))
                }
                .card()
            }
            .navigationTitle(L("送出前請確認")).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    Button(action: { Task { await send(p) } }) { Text(sending ? L("AI 回答中，請稍等…") : L("同意並送出")) }.buttonStyle(.fomo(.primary, block: true)).disabled(sending)
                    Button(L("取消")) { if !sending { confirm = nil } }.buttonStyle(.fomo(.white)).disabled(sending)
                }
                .padding(.horizontal, 16).padding(.vertical, 10).background(Fomo.paper)
                .overlay(alignment: .top) { Rectangle().fill(Fomo.line).frame(height: 1.5) }
            }
        }
        .interactiveDismissDisabled(sending)
    }
    private func mono(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Fomo.line, lineWidth: 1) }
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
        fallback = ""; sheetNote = ""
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
                sheetNote = error.localizedDescription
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
