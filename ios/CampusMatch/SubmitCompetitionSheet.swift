import SwiftUI

/// 學生投稿比賽：清單裡沒有的比賽可以投稿。送出後是「等待審核」，管理員核准才上架、才能開隊；退回時這裡看得到原因，可以改好再投。
struct SubmitCompetitionSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    /// 領域的選項（找比賽那一頁現有的領域）
    let categories: [String]
    @State private var draft = SubmissionDraft()
    @State private var mine: SubmissionList?
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    (Text(L("清單裡沒有的比賽可以投稿。管理員會對照官方公告、補上需要的技能，")) + Text(L("核准之後")).fontWeight(.heavy) + Text(L("才會出現在「找比賽」，也才能用它開隊。只填比賽的公開資訊與官方網址，不要填聯絡人的姓名、電話或 Email。")))
                        .font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    LabeledField(label: L("比賽名稱（必填）")) { TextField(L("照官方公告的全名"), text: $draft.name).fieldBox() }
                    LabeledField(label: L("官方網址（必填）"), hint: L("主辦單位公告或報名頁的網址，管理員要用它核對。")) {
                        TextField("https://…", text: $draft.url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
                    }
                    LabeledField(label: L("主辦單位")) { TextField("", text: $draft.organizer).fieldBox() }
                    Toggle(isOn: $draft.hasDeadline) { T("公告有寫報名截止日").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink) }.tint(Fomo.green)
                    if draft.hasDeadline { DatePicker(L("報名截止日"), selection: $draft.deadline, displayedComponents: .date).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink) }
                    Stepper(value: $draft.teamMin, in: 0...50) { Text(L("每隊人數下限") + P("：") + (draft.teamMin > 0 ? "\(draft.teamMin)" : L("公告沒寫"))).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink) }
                    Stepper(value: $draft.teamMax, in: 0...50) { Text(L("每隊人數上限") + P("：") + (draft.teamMax > 0 ? "\(draft.teamMax)" : L("公告沒寫"))).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink) }
                    LabeledField(label: L("指導老師")) {
                        Picker(L("指導老師"), selection: $draft.advisor) { Text(L("公告沒有註明")).tag(""); Text(L("需要")).tag("yes"); Text(L("不需要")).tag("no") }
                            .pickerStyle(.segmented)
                    }
                    LabeledField(label: L("領域")) {
                        Picker(L("領域"), selection: $draft.category) {
                            Text(L("不確定，請管理員判斷")).tag("")
                            ForEach(categories, id: \.self) { c in Text(S(c)).tag(c) }
                        }
                        .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                    }
                    LabeledField(label: L("簡介（選填）")) {
                        TextField(L("這場比賽在比什麼、適合誰參加。"), text: $draft.description, axis: .vertical).lineLimit(3...6).padding(.vertical, 10).fieldBox()
                            .onChange(of: draft.description) { _, new in if new.count > 600 { draft.description = String(new.prefix(600)) } }
                    }
                    if !error.isEmpty { Text(error).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
                    Button(action: { Task { await send() } }) { Text(busy ? L("處理中…") : L("送出投稿")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy || mine?.atLimit == true)
                    if let m = mine { Text(m.quotaText).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    T("我投稿的比賽").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
                    if let m = mine {
                        if m.items.isEmpty { T("還沒有投稿過。").font(.caption).foregroundStyle(Fomo.muted) }
                        ForEach(m.items) { s in
                            Rectangle().fill(Fomo.line).frame(height: 1)
                            row(s)
                        }
                    } else { LoadingRow() }
                }
                .softCard()
            }
            .navigationTitle(L("投稿比賽")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("關閉")) { dismiss() } } }
        }
        .task { await load() }
    }

    @ViewBuilder private func row(_ s: SubmissionList.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            Tag(text: s.stateText, tone: s.status == "PENDING" ? .yellow : s.status == "APPROVED" ? .green : s.status == "REJECTED" ? .red : .grey)
            if !s.line.isEmpty { Text(s.line).font(.caption).foregroundStyle(Fomo.muted) }
            if let why = s.rejectText { Text(why).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
            FlowLayout(spacing: 8) {
                if let url = s.link { Link(L("官方網址"), destination: url).buttonStyle(.fomo(.ghost, small: true)) }
                if s.status == "APPROVED" { Button(L("看這場比賽")) { dismiss(); Task { await app.open(link: "/competitions/\(s.id)") } }.buttonStyle(.fomo(.white, small: true)) }
                else if s.status == "PENDING" { ConfirmButton(title: L("收回"), question: L("收回這筆投稿？"), yes: L("收回")) { Task { await withdraw(s) } }.disabled(busy) }
                else if s.status == "REJECTED" { Button(L("改好再投")) { draft.refill(s) }.buttonStyle(.fomo(.white, small: true)) }
            }
        }
    }

    private func load() async { await app.run { mine = try await app.api.get("/me/competition-submissions", as: SubmissionList.self) } }

    private func send() async {
        if let why = draft.problem { error = why; return }
        error = ""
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
