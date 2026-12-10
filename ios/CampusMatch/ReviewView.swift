import SwiftUI

/// 給隊友回饋（互評）：對每位隊友選最多幾個標籤，加一題「實際能力和履歷相符嗎」。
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
                T("給隊友回饋").font(.largeTitle.weight(.black)).foregroundStyle(Fomo.ink)
                Text(p.lead).font(.subheadline).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                if drafts.isEmpty {
                    EmptyState(title: L("這支隊伍的回饋你都送出了"), note: L("謝謝你。"), pose: .cheer) {
                        Button(L("回找隊友")) { Task { await app.open(link: "/teams") } }.buttonStyle(.fomo(.white, small: true))
                    }
                    .softCard()
                } else {
                    ForEach($drafts) { $d in panel(p, $d) }
                    if let first = drafts.first { Text(first.item.dueText).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
                    Button(action: { Task { await submit() } }) { Text(busy ? L("處理中…") : L("送出回饋")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
                }
                if let done = p.doneText { Text(done).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            } else { LoadingRow() }
        }
        .navigationTitle(L("給隊友回饋"))
        .task { await load() }
    }

    @ViewBuilder private func panel(_ p: PendingReviews, _ d: Binding<ReviewDraft>) -> some View {
        let it = d.wrappedValue
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(it.item.name).font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                Text(it.item.who).font(.caption).foregroundStyle(Fomo.muted)
            }
            Text(p.tagsTitle).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            FlowLayout(spacing: 8) {
                ForEach(p.tagOptions) { t in
                    PickChip(text: S(t.label), on: it.tags.contains(t.code)) { d.wrappedValue.toggle(t.code, max: p.maxTags) }
                        .disabled(!it.canPick(t.code, max: p.maxTags)).opacity(it.canPick(t.code, max: p.maxTags) ? 1 : 0.45)
                }
            }
            T("實際能力和履歷上寫的相符嗎？（不會公開）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 2)
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { n in
                    Button(action: { d.wrappedValue.matchScore = n }) {
                        Text(String(n)).font(.headline.weight(.black)).foregroundStyle(Fomo.ink).frame(width: 46, height: 46)
                            .background(it.matchScore == n ? Fomo.yellow : Fomo.card).clipShape(Circle())
                            .overlay { Circle().stroke(it.matchScore == n ? Fomo.ink : Fomo.line, lineWidth: it.matchScore == n ? 2 : 1.5) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(n)" + P("，") + L(ReviewLabels.accuracy[n] ?? ""))).accessibilityAddTraits(it.matchScore == n ? .isSelected : [])
                }
            }
            Text(it.accuracyText).font(.caption).foregroundStyle(Fomo.muted)
            LabeledField(label: L("想對他說的話（選填，只有對方看得到）")) {
                TextField(L("例：簡報做得很清楚，下次還想一起合作。"), text: d.comment, axis: .vertical).lineLimit(1...4).padding(.vertical, 10).fieldBox()
                    .onChange(of: it.comment) { _, new in if new.count > 500 { d.wrappedValue.comment = String(new.prefix(500)) } }
            }
        }
        .card()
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
