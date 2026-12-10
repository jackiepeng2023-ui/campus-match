import SwiftUI

/// 給隊友回饋（Review.vue，互評）：對每位隊友選最多幾個標籤，加一題「實際能力和履歷相符嗎」。
/// 標籤累計後公開在履歷上；相符的那一題不公開，只用來調整對自填資料的採信程度。
struct ReviewView: View {
    @EnvironmentObject var app: AppState
    let caseId: Int
    @State private var data: PendingReviews?
    @State private var drafts: [ReviewDraft] = []
    @State private var busy = false

    var body: some View {
        PageScroll {
            if let p = data {
                Crumb(parent: L("‹ 回隊伍頁")) { app.back() }
                H1(L("給隊友回饋")).mb(6)
                Lead(p.lead).mb(18)
                if drafts.isEmpty {
                    EmptyState(title: L("這支隊伍的回饋你都送出了"), note: L("謝謝你。"), pose: .cheer, size: 96, inCard: true) {
                        Button(L("回找隊友")) { Task { await app.open(link: "/teams") } }.buttonStyle(.fomo(.white, small: true)).mt(12)
                    }
                    .softCard()
                } else {
                    VStack(alignment: .leading, spacing: 0) {                                             // form.stack：每一塊之間 18；但 .panel 接 .panel 是 22（.panel + .panel 比較優先）
                        ForEach($drafts) { $d in panel(p, $d).mt(d.id == drafts.first?.id ? 0 : 22) }
                        FlowLayout(spacing: 10, between: true) {
                            SubSmall(drafts.first?.item.dueText ?? "")
                            Button(L("送出回饋")) { Task { await submit() } }.buttonStyle(.fomo).disabled(busy)
                        }
                        .mt(18)
                    }
                }
                if let done = p.doneText { SubSmall(done).mt(16).mb(10) }
            } else { LoadingRow() }
        }
        .task { await load() }
    }

    /// section.panel：一位隊友——標籤（兩欄的格子）、相符嗎（1 到 5 的方塊）、想說的話
    @ViewBuilder private func panel(_ p: PendingReviews, _ d: Binding<ReviewDraft>) -> some View {
        let it = d.wrappedValue
        VStack(alignment: .leading, spacing: 0) {
            (Text(it.item.name).font(.px(22, 900)).tracking(-0.3).foregroundColor(Fomo.ink) + Text(" " + it.item.who).font(.px(13, 900)).tracking(-0.3).foregroundColor(Fomo.muted)).css(22, 900).mb(6)
            Text(p.tagsTitle).css(13, 800)
            Grid(horizontalSpacing: 9, verticalSpacing: 9) {                                              // .choices：手機兩欄
                ForEach(Array(stride(from: 0, to: p.tagOptions.count, by: 2)), id: \.self) { i in
                    GridRow {
                        choice(p, d, p.tagOptions[i])
                        if i + 1 < p.tagOptions.count { choice(p, d, p.tagOptions[i + 1]) } else { Color.clear.frame(height: 1) }
                    }
                }
            }
            .padding(.vertical, 10)
            Text(L("實際能力和履歷上寫的相符嗎？（不會公開）")).css(13, 800).mt(14)
            HStack(spacing: 4) {                                                                          // .stars
                ForEach(1...5, id: \.self) { n in
                    Button(action: { d.wrappedValue.matchScore = n }) {
                        Text(String(n)).font(.px(15, 800)).foregroundStyle(it.matchScore == n ? Fomo.ink : Fomo.muted).frame(width: 44, height: 44)
                            .background(it.matchScore == n ? Fomo.yellow : Fomo.card).clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(it.matchScore == n ? Fomo.ink : Fomo.lineStrong, lineWidth: Fomo.thin) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(n)" + P("，") + L(ReviewLabels.accuracy[n] ?? ""))).accessibilityAddTraits(it.matchScore == n ? .isSelected : [])
                }
            }
            .mt(8)
            SubSmall(it.accuracyText).mt(6)
            VStack(alignment: .leading, spacing: 0) {
                Text(L("想對他說的話（選填，只有對方看得到）")).css(13, 800).mb(5)
                TextField("", text: d.comment, prompt: Placeholder(L("例：簡報做得很清楚，下次還想一起合作。"))).fieldBox()
                    .onChange(of: it.comment) { _, new in if new.count > 500 { d.wrappedValue.comment = String(new.prefix(500)) } }
            }
            .mt(14)
        }
        .panel()
    }
    private func choice(_ p: PendingReviews, _ d: Binding<ReviewDraft>, _ t: PendingReviews.TagOption) -> some View {
        let it = d.wrappedValue
        return ChoiceBox(text: S(t.label), on: it.tags.contains(t.code), disabled: !it.canPick(t.code, max: p.maxTags)) { d.wrappedValue.toggle(t.code, max: p.maxTags) }
    }

    private func load() async {
        do {
            let r = try await app.api.get("/cases/\(caseId)/reviews/pending", as: PendingReviews.self)
            data = r; drafts = r.todo.map { ReviewDraft($0) }
        } catch {
            if error.isCancellation { return }
            app.fail(error)
            if data == nil { app.popToRoot(.teams) }
        }
    }

    private func submit() async {
        if let missing = drafts.first(where: { $0.matchScore == 0 }) { app.notify(F("還沒回答 {0} 的「相符嗎」那一題", missing.item.name), .error); return }
        busy = true; defer { busy = false }
        let body = drafts.map { $0.body }
        let ok = await app.run { _ = try await app.api.raw("POST", "/cases/\(caseId)/reviews", body: body) }
        if ok { app.notify(L("回饋送出了"), .success); await app.open(link: "/teams/\(caseId)") }
    }
}
