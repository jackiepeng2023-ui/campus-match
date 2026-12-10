import SwiftUI

/// 找隊友（Teams.vue）：看哪些隊伍在找人（找隊伍），或找可以邀請的同學（找同學）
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
    @State private var view = ViewToggle.saved("teams")
    @State private var page = 1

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
    private var size: Int { ViewToggle.pageSize(view) }
    private var paged: [TeamCard] { Array(shown.dropFirst((page - 1) * size).prefix(size)) }
    private var summary: String {
        guard loaded else { return "" }
        return mine ? F("我參加的隊伍 {0} 支", shown.count) : fit ? F("{0} 隊適合你，最適合的排前面", shown.count) : F("{0} 隊正在找人 · 依報名截止日排序 · 標「必」的技能一定要會", shown.count)
    }

    var body: some View {
        ScrollViewReader { proxy in
            PageScroll {
                Image("banner-teammates").resizable().aspectRatio(2048.0 / 682.0, contentMode: .fit)                 // .banner
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .box(fill: Fomo.cream, radius: 14, padding: EdgeInsets(0), shadow: CGSize(width: 3, height: 4))
                    .accessibilityLabel(Text(L("Fomo鬆 橫幅：找到跨系夥伴，讓你的創意有人一起完成")))
                    .mb(20)
                VStack(alignment: .leading, spacing: 0) {                                                             // .head
                    HStack(alignment: .center, spacing: 12) {                                                         // .title-row
                        H1(L("找隊友")).block()
                        Button(L("＋ 我要開隊")) { opening = true }.buttonStyle(.fomo)
                    }
                    .mb(6)
                    Lead(L("看哪些隊伍在找人，或找可以邀請的同學。"))
                }
                .mb(22)
                SubTabs(options: [(value: false, label: L("找隊伍")), (value: true, label: L("找同學"))], selection: $app.teamsPeople).mb(22).id("tabs")
                if app.teamsPeople { PeopleView(top: { proxy.scrollTo("tabs", anchor: .top) }) { opening = true } } else { wall }
            }
            .onChange(of: page) { _, _ in proxy.scrollTo("tabs", anchor: .top) }
        }
        .fomoModal(isPresented: $opening, title: L("我要開隊")) { OpenTeamForm { opening = false } }
        .fomoModal(item: $peek, head: { t in TeamPeekHead(t: t) }) { t in TeamPeekForm(t: t, close: { peek = nil }) { await load() } }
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
        .onChange(of: category) { _, _ in page = 1 }
        .onChange(of: view) { _, _ in page = 1 }
        .onChange(of: fit) { _, _ in page = 1 }
        .onChange(of: mine) { _, _ in page = 1 }
    }

    /// 找隊伍：搜尋、篩選、隊伍卡片或表列
    @ViewBuilder private var wall: some View {
        FilterBar {                                                                                                   // form.filterbar
            TextField("", text: $query, prompt: Placeholder(L("搜尋比賽、隊名、技能…"), search: true)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                .searchBox().onSubmit { Task { await load() } }
                .accessibilityLabel(Text(L("搜尋比賽、隊名或技能")))
        } trailing: {
            Button(L("搜尋")) { Task { await load() } }.buttonStyle(.fomo)
        }
        .mb(16)
        FlowLayout(spacing: 9) {                                                                                      // .fpills
            FilterPill(text: L("全部"), on: !fit && !mine && category.isEmpty) { reset() }
            FilterPill(text: L("適合我"), on: fit) { fit.toggle(); mine = false; Task { await load() } }
            FilterPill(text: L("我的隊伍"), on: mine) { mine.toggle(); fit = false; Task { await load() } }
            ForEach(categories, id: \.self) { c in FilterPill(text: S(c), on: category == c) { category = category == c ? "" : c } }
        }
        .mb(22)
        FlowLayout(spacing: 16, lineSpacing: 10, between: true) {                                                     // .listbar
            SubSmall(summary)
            ViewToggle(mode: $view, page: "teams")
        }
        .mb(16)

        if !loaded { LoadingRow() }
        else if shown.isEmpty {
            EmptyState(title: L(mine ? "你還沒有加入任何隊伍" : filtered ? "沒有符合條件的隊伍" : "目前沒有隊伍在找人"),
                       note: L(mine ? "按「＋ 我要開隊」選一場比賽開隊，或在這裡找一隊申請。" : filtered ? "換個關鍵字，或清除篩選看看全部。" : "當第一個開隊的人：開隊只要填隊名和想找的技能。"), size: 132) {
                FlowLayout(spacing: 10, alignment: .center) {
                    if filtered || mine { Button(L("看全部隊伍")) { reset() }.buttonStyle(.fomo(.white, small: true)) }
                    Button(L("我要開隊")) { opening = true }.buttonStyle(.fomo(.primary, small: true))
                }
                .mt(14)
            }
            .softCard(padding: 0)
        } else if view == "card" {
            LazyVStack(spacing: 18) { ForEach(paged) { t in TeamCardView(t: t) { open(t) } } }                       // .tiles4（手機一欄）
        } else {
            VStack(spacing: 0) {
                ForEach(Array(paged.enumerated()), id: \.element.id) { i, t in
                    TeamListRow(t: t) { open(t) }.ruleBottom(Fomo.line, i == paged.count - 1 ? 0 : Fomo.thin)
                }
            }
            .listPanel()
        }
        Pager(page: $page, total: shown.count, size: size)
    }

    /// 隊長與成員點卡片是進隊伍頁；其他人先看彈窗，可以直接申請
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
        if let p = peek { peek = teams.first { $0.id == p.id } }
        if let id = DevShots.value("peek") { peek = teams.first { $0.id == id } }
    }
}

/// 隊伍牆的一張卡片（.card.tcard）：整張都可以點
struct TeamCardView: View {
    @EnvironmentObject var app: AppState
    let t: TeamCard
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            FlowLayout(spacing: 12, lineSpacing: 8, between: true) {                                                  // .top-line
                Tag(text: S(t.category), tone: .yellow)
                (Text(t.closeText + " · ").foregroundColor(Fomo.muted) + Text(Fmt.leftText(t.competition.daysLeft)).font(.px(12, t.urgent ? 800 : 400)).foregroundColor(t.urgent ? Fomo.orangeDark : Fomo.muted))
                    .css(12, color: Fomo.muted)
            }
            Text(S(t.competition.name)).css(17, 800).multilineTextAlignment(.leading)
            Text(t.metaLine).css(13, color: Fomo.muted)
            if let intro = t.intro, !intro.isEmpty { Text(intro).css(14, lh: 1.65) }
            FlowLayout(spacing: 8) {
                ForEach(t.topSkills) { s in Tag(text: S(s.name), tone: s.required ? .peach : .cream, mark: s.required ? L("必") : nil) }
                if t.competition.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
            }
            TeamNotes(t: t)
            FlowLayout(spacing: 8, between: true) {                                                                   // .foot
                Group {
                    if t.status == "OPEN" { Text(t.needText).css(15, 700) }
                    else { Tag(text: Labels.statusName(t.status), tone: statusTone(t.status)) }
                }
                if let p = t.my.pending { Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.primary, small: true)) }
                else { Button(t.openLabel, action: open).buttonStyle(.fomo(.primary, small: true)) }
            }
        }
        .card()
        .contentShape(Rectangle()).onTapGesture(perform: open)
    }
}
/// 卡片上和我有關的一行：我是隊長、我的隊伍、等回覆，或白話的適合理由；不能申請時是一句原因
struct TeamNotes: View {
    let t: TeamCard
    /// 在表列式裡：標籤多了上下各 2、右邊 4 的間距（.ltable td .tag）
    var inList = false
    var body: some View {
        let notes = t.notes
        if !notes.tags.isEmpty { FlowLayout(spacing: 8) { ForEach(notes.tags, id: \.self) { g in Tag(text: g, tone: notes.green ? .green : .peach).padding(.vertical, inList ? 2 : 0).padding(.trailing, inList ? 4 : 0) } } }
        else if let why = notes.plain { Text(why).css(12, color: Fomo.muted) }
    }
}

/// 表列式的一筆隊伍（手機寬度時一筆一塊）
struct TeamListRow: View {
    @EnvironmentObject var app: AppState
    let t: TeamCard
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {                                                             // 第一格：比賽名稱、領域
                Text(S(t.competition.name)).css(15.5, 800).multilineTextAlignment(.leading)
                Tag(text: S(t.category), tone: .yellow).listTag()
            }
            .padding(.vertical, 3)
            ListText(label: L("隊伍"), text: Text(t.title).font(.px(15.5, 800)) + Text("　" + F("隊長 {0}", t.owner.name)).font(.px(13)).foregroundColor(Fomo.muted), size: 15.5) {
                TeamNotes(t: t, inList: true).mt(4)
            }
            ListCell(label: L("缺的技能")) {
                ForEach(t.topSkills) { s in Tag(text: S(s.name), tone: s.required ? .peach : .cream, mark: s.required ? L("必") : nil).listTag() }
                if t.competition.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue).listTag() }
            }
            if t.status == "OPEN" {
                ListText(label: L("人數"), text: Text(F("目前 {0}／{1} 人", t.members, t.teamSize)).font(.px(14.5)) + Text("　").font(.px(14.5)) + Text(t.needText).font(.px(15.5, 800))
                         + Text(t.hoursPerWeek.map { "　" + F("每週 {0} 小時", $0) } ?? "").font(.px(13)).foregroundColor(Fomo.muted), size: 15.5)
            } else {
                ListText(label: L("人數"), text: Text(F("目前 {0}／{1} 人", t.members, t.teamSize)))
            }
            ListText(label: L("報名截止"), text: Text(Fmt.md(t.competition.applyDeadline))
                     + Text("　" + Fmt.leftText(t.competition.daysLeft)).font(.px(13, t.urgent ? 800 : 400)).foregroundColor(t.urgent ? Fomo.orangeDark : Fomo.muted))
            Group {                                                                                                   // td.acts
                if let p = t.my.pending { Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.primary, small: true)) }
                else { Button(t.openLabel, action: open).buttonStyle(.fomo(.primary, small: true)) }
            }
            .padding(.top, 8).padding(.bottom, 3)
        }
        .block().padding(.vertical, 12)
        .contentShape(Rectangle()).onTapGesture(perform: open)
    }
}
