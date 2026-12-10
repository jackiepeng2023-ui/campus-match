import SwiftUI

/// 學生投稿比賽（SubmitCompetition.vue，開在彈窗裡）：清單裡沒有的比賽可以投稿。
/// 送出後是「等待審核」，管理員核准才上架、才能開隊；退回時這裡看得到原因，可以改好再投。
struct SubmitCompetitionForm: View {
    @EnvironmentObject var app: AppState
    /// 領域的選項（找比賽那一頁現有的領域）
    let categories: [String]
    let close: () -> Void
    @State private var draft = SubmissionDraft()
    @State private var mine: SubmissionList?
    @State private var busy = false
    @FocusState private var naming: Bool

    /// 報名截止日：沒填是 nil
    private var deadline: Binding<Date?> {
        Binding(get: { draft.hasDeadline ? draft.deadline : nil }, set: { if let d = $0 { draft.deadline = d; draft.hasDeadline = true } else { draft.hasDeadline = false } })
    }
    /// 每隊人數：沒填是 nil（表單裡記成 0）
    private func people(_ path: WritableKeyPath<SubmissionDraft, Int>) -> Binding<Int?> {
        Binding(get: { draft[keyPath: path] > 0 ? draft[keyPath: path] : nil }, set: { draft[keyPath: path] = $0 ?? 0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text(L("清單裡沒有的比賽可以投稿。管理員會對照官方公告、補上需要的技能，")) + Text(L("核准之後")).font(.px(13, 700)) + Text(L("才會出現在「找比賽」，也才能用它開隊。只填比賽的公開資訊與官方網址，不要填聯絡人的姓名、電話或 Email。")))
                .css(13, color: Fomo.muted).mb(10)
            VStack(alignment: .leading, spacing: 14) {                                                   // .formgrid：手機上一欄
                LabeledField(label: L("比賽名稱（必填）")) {
                    TextField("", text: $draft.name, prompt: Placeholder(L("照官方公告的全名"))).focused($naming).fieldBox()
                        .onChange(of: draft.name) { _, new in if new.count > 160 { draft.name = String(new.prefix(160)) } }
                }
                LabeledField(label: L("官方網址（必填）"), hint: L("主辦單位公告或報名頁的網址，管理員要用它核對。")) {
                    TextField("", text: $draft.url, prompt: Placeholder("https://…")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
                        .onChange(of: draft.url) { _, new in if new.count > 500 { draft.url = String(new.prefix(500)) } }
                }
                LabeledField(label: L("主辦單位")) {
                    TextField("", text: $draft.organizer).fieldBox()
                        .onChange(of: draft.organizer) { _, new in if new.count > 200 { draft.organizer = String(new.prefix(200)) } }
                }
                LabeledField(label: L("報名截止日")) { DateField(date: deadline, label: L("報名截止日")) }
                LabeledField(label: L("每隊人數下限")) { OptionalNumberField(value: people(\.teamMin), range: 1...50, placeholder: L("公告沒寫就留空")) }
                LabeledField(label: L("每隊人數上限")) { OptionalNumberField(value: people(\.teamMax), range: 1...50, placeholder: L("公告沒寫就留空")) }
                LabeledField(label: L("指導老師")) {
                    SelectBox(options: [("", L("公告沒有註明")), ("yes", L("需要")), ("no", L("不需要"))], selection: $draft.advisor, label: L("指導老師"))
                }
                LabeledField(label: L("領域")) {
                    SelectBox(options: [("", L("不確定，請管理員判斷"))] + categories.map { ($0, S($0)) }, selection: $draft.category, label: L("領域"))
                }
                LabeledField(label: L("簡介（選填）")) { TextArea(text: $draft.description, placeholder: L("這場比賽在比什麼、適合誰參加。"), limit: 600, rows: 3) }
                FlowLayout(spacing: 10) {                                                                // .full.row
                    Button(L("送出投稿")) { Task { await send() } }.buttonStyle(.fomo).disabled(busy || mine?.atLimit == true)
                    if let m = mine { Hint(m.quotaText) }
                }
            }

            H3(L("我投稿的比賽")).mt(22).mb(8)
            if let m = mine {
                if m.items.isEmpty { SubSmall(L("還沒有投稿過。")).mb(10) }
                VStack(alignment: .leading, spacing: 12) { ForEach(m.items) { s in row(s) } }
            } else { SubSmall(L("載入中…")).mb(10) }
        }
        .task { await load() }
    }

    /// .listrow：一筆投稿——名稱與狀態、投稿時間與官方網址，沒通過的寫原因；右邊（放不下就換到下一列）是能做的事
    @ViewBuilder private func row(_ s: SubmissionList.Item) -> some View {
        FlowLayout(spacing: 12, between: true) {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 4) {
                    Text(s.name).css(15, 800)
                    Tag(text: s.stateText, tone: s.status == "PENDING" ? .yellow : s.status == "APPROVED" ? .green : s.status == "REJECTED" ? .red : .grey)
                }
                Group {
                    if let url = s.link { Text(s.line + " · ") + WebLinkText(L("官方網址"), url) } else { Text(s.line) }
                }
                .css(13, color: Fomo.muted)
                if let why = s.rejectText { Text(why).css(13, 800, color: Fomo.orangeDark).mt(4) }
            }
            .frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
            if s.status == "APPROVED" { Button(L("看這場比賽")) { close(); Task { await app.open(link: "/competitions/\(s.id)") } }.buttonStyle(.fomo(.white, small: true)) }
            else if s.status == "PENDING" { ConfirmButton(title: L("收回"), question: L("收回這筆投稿？"), yes: L("收回")) { Task { await withdraw(s) } }.disabled(busy) }
            else if s.status == "REJECTED" { Button(L("改好再投")) { draft.refill(s); naming = true }.buttonStyle(.fomo(.white, small: true)) }
        }
        .listRow()
    }

    private func load() async { await app.run { mine = try await app.api.get("/me/competition-submissions", as: SubmissionList.self) } }

    private func send() async {
        if let why = draft.problem { app.notify(why, .error); return }
        busy = true; defer { busy = false }
        let ok = await app.run { _ = try await app.api.raw("POST", "/me/competition-submissions", body: draft.body) }
        if ok { draft = SubmissionDraft(); await load(); app.notify(L("投稿送出了，管理員審核後會通知你"), .success) }
    }
    private func withdraw(_ s: SubmissionList.Item) async {
        busy = true; defer { busy = false }
        let ok = await app.run { try await app.api.delete("/me/competition-submissions/\(s.id)") }
        if ok { await load(); app.notify(L("已收回投稿"), .success) }
    }
}
