import SwiftUI

/// 找隊友：看哪些隊伍在找人（找隊伍），或找可以邀請的同學（找同學）
struct TeamsView: View {
    @EnvironmentObject var app: AppState
    @State private var opening = false
    @State private var peek: TeamCard?
    @State private var teams: [TeamCard] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var fit = false
    @State private var mine = false
    @State private var category = ""

    private var categories: [String] {
        var seen: [String] = []
        for t in teams where !t.category.isEmpty && !seen.contains(t.category) { seen.append(t.category) }
        return seen
    }
    private var filtered: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || fit || !category.isEmpty }
    /// 「適合我」由後端依排序結果排好；其餘依報名截止日，快截止的排前面
    private var shown: [TeamCard] {
        let list = teams.filter { category.isEmpty || $0.category == category }
        if fit { return list }
        return list.sorted { a, b in
            let x = a.competition.daysLeft ?? 9999, y = b.competition.daysLeft ?? 9999
            return x != y ? x < y : a.id > b.id
        }
    }
    private var summary: String {
        mine ? F("我參加的隊伍 {0} 支", shown.count) : fit ? F("{0} 隊適合你，最適合的排前面", shown.count) : F("{0} 隊正在找人 · 依報名截止日排序 · 標「必」的技能一定要會", shown.count)
    }

    var body: some View {
        PageScroll {
            Image("banner-teammates").resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).stroke(Fomo.ink, lineWidth: 2) }
                .accessibilityLabel(Text(L("Fomo鬆 橫幅：找到跨系夥伴，讓你的創意有人一起完成")))
            PageHeader(title: L("找隊友"), lead: L("看哪些隊伍在找人，或找可以邀請的同學。"))
            Button(action: { opening = true }) { Label(L("我要開隊"), systemImage: "plus") }.buttonStyle(.fomo(.primary, block: true))
            SegmentBar(options: [(false, L("找隊伍")), (true, L("找同學"))], selection: $app.teamsPeople)
            if app.teamsPeople { PeopleView { opening = true } } else { wall }
        }
        .sheet(isPresented: $opening) { OpenTeamSheet() }
        .sheet(item: $peek) { t in TeamPeekSheet(t: t) { await load() } }
        .devOpen("open", $opening)
        .task { await load() }
        .task {
            // 隊伍或申請有變動時（有人加入、成隊、被邀請）重新整理
            for await event in app.events() {
                switch event {
                case .push(let ev) where ev.type == "team.updated" || ev.type == "engagement.updated": await load()
                case .resync: await load()
                default: break
                }
            }
        }
        .refreshable { await load() }
    }

    /// 找隊伍：搜尋、篩選、隊伍卡片
    @ViewBuilder private var wall: some View {
        HStack(spacing: 10) {
            TextField(L("搜尋比賽、隊名、技能…"), text: $query).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).fieldBox()
                .onSubmit { Task { await load() } }
            Button(L("搜尋")) { Task { await load() } }.buttonStyle(.fomo)
        }
        FlowLayout(spacing: 9) {
            FilterPill(text: L("全部"), on: !fit && !mine && category.isEmpty) { reset() }
            FilterPill(text: L("適合我"), on: fit) { fit.toggle(); mine = false; Task { await load() } }
            FilterPill(text: L("我的隊伍"), on: mine) { mine.toggle(); fit = false; Task { await load() } }
            ForEach(categories, id: \.self) { c in FilterPill(text: S(c), on: category == c) { category = category == c ? "" : c } }
        }
        if !loaded { LoadingRow() }
        else if shown.isEmpty {
            EmptyState(title: L(mine ? "你還沒有加入任何隊伍" : filtered ? "沒有符合條件的隊伍" : "目前沒有隊伍在找人"),
                       note: L(mine ? "按「我要開隊」選一場比賽開隊，或在這裡找一隊申請。" : filtered ? "換個關鍵字，或清除篩選看看全部。" : "當第一個開隊的人：開隊只要填隊名和想找的技能。")) {
                if filtered || mine { Button(L("看全部隊伍")) { reset() }.buttonStyle(.fomo(.white, small: true)) }
                Button(L("我要開隊")) { opening = true }.buttonStyle(.fomo(.primary, small: true))
            }
            .softCard()
        } else {
            Text(summary).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            LazyVStack(spacing: 14) { ForEach(shown) { t in TeamCardView(t: t) { open(t) } } }
        }
    }

    /// 隊長與成員點卡片是進隊伍頁；其他人先看視窗，可以直接申請
    private func open(_ t: TeamCard) {
        if t.my.isMember || t.my.isOwner { app.push(.team(t.id)) } else { peek = t }
    }

    private func reset() { query = ""; fit = false; mine = false; category = ""; Task { await load() } }

    private func load() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        await app.run {
            teams = try await app.api.get("/cases/wall" + APIClient.query(["q": q, "fit": fit ? "true" : nil, "mine": mine ? "true" : nil]), as: [TeamCard].self)
        }
        loaded = true
        if !category.isEmpty && !categories.contains(category) { category = "" }
        if let id = DevShots.value("peek") { peek = teams.first { $0.id == id } }
    }
}

/// 隊伍牆的一張卡片
struct TeamCardView: View {
    @EnvironmentObject var app: AppState
    let t: TeamCard
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !t.category.isEmpty { Tag(text: S(t.category), tone: .yellow) }
                Spacer(minLength: 0)
                (Text(t.closeText + " · ") + Text(Fmt.leftText(t.competition.daysLeft)).foregroundStyle(t.urgent ? Fomo.orangeDark : Fomo.muted).fontWeight(t.urgent ? .heavy : .regular))
                    .font(.caption).foregroundStyle(Fomo.muted)
            }
            Text(t.competition.name).font(.title3.weight(.heavy)).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text(t.metaLine).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let intro = t.intro, !intro.isEmpty { Text(intro).font(.subheadline).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
            FlowLayout(spacing: 6) {
                ForEach(t.topSkills) { s in Tag(text: S(s.name), tone: s.required ? .peach : .cream, mark: s.required ? L("必") : nil) }
                if t.competition.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
            }
            let notes = t.notes
            if !notes.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(notes.tags, id: \.self) { g in Tag(text: g, tone: notes.green ? .green : .peach) } } }
            if let why = notes.plain { Text(why).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            HStack(alignment: .center, spacing: 8) {
                if t.status == "OPEN" { Text(t.needText).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
                else { Tag(text: Labels.statusName(t.status), tone: statusTone(t.status)) }
                Spacer(minLength: 0)
                if let p = t.my.pending { Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.primary, small: true)) }
                else { Button(t.openLabel, action: open).buttonStyle(.fomo(.primary, small: true)) }
            }
        }
        .card()
        .contentShape(Rectangle()).onTapGesture(perform: open)
    }
}
