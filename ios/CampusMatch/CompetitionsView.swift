import SwiftUI

/// 找比賽（Competitions.vue）：先選一場比賽，再開隊或找隊。框框式一頁 12 場、表列式一頁 20 場
struct CompetitionsView: View {
    @EnvironmentObject var app: AppState
    @State private var all: [Competition] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var status = "open"
    @State private var category = ""
    @State private var counts: [Int: Int] = [:]                 // 比賽 → 正在找人的隊伍數
    @State private var mine: [Int: TeamCard] = [:]              // 比賽 → 我在這場比賽的隊伍
    @State private var wanting: Int? = nil
    @State private var opening: OpenTarget?
    @State private var view = ViewToggle.saved("competitions")
    @State private var page = 1

    private func inStatus(_ c: Competition) -> Bool { status == "all" || (status == "closed" ? c.isClosed : !c.isClosed) }
    private var categories: [String] {
        var seen: [String] = []
        for c in all where inStatus(c) && !seen.contains(c.category) { seen.append(c.category) }
        return seen
    }
    private var allCategories: [String] {
        var seen: [String] = []
        for c in all where !seen.contains(c.category) { seen.append(c.category) }
        return seen
    }
    /// 還能報名的排前面，快截止的在最上面；已截止的排後面，最近截止的在前
    private var shown: [Competition] {
        all.filter { inStatus($0) && (category.isEmpty || $0.category == category) && $0.matches(query) }.sorted { a, b in
            if a.isClosed != b.isClosed { return !a.isClosed }
            return a.isClosed ? (a.daysLeft ?? -9999) > (b.daysLeft ?? -9999) : (a.daysLeft ?? 9999) < (b.daysLeft ?? 9999)
        }
    }
    private var size: Int { ViewToggle.pageSize(view) }
    private var paged: [Competition] { Array(shown.dropFirst((page - 1) * size).prefix(size)) }
    private var summary: String {
        guard loaded else { return "" }
        let n = shown.count
        let head = status == "open" ? F("{0} 場還能報名的比賽", n) : status == "closed" ? F("{0} 場已截止的比賽", n) : F("{0} 場比賽", n)
        return [head, L(status == "closed" ? "最近截止的排前面" : "依報名截止日排序"), L(view == "card" ? "點卡片看規則、官方報名連結、正在找人的隊伍" : "點比賽名稱看規則、官方報名連結、正在找人的隊伍")].joined(separator: " · ")
    }

    var body: some View {
        ScrollViewReader { proxy in
            PageScroll {
                Color.clear.frame(height: 0).id("top")
                PageHeader(title: L("找比賽"), lead: L("先選一場比賽，再開隊或找隊。報名在主辦單位的網站完成，日期與資格以官方公告為準。")) { Squirrel(pose: .cheer, size: 76) }
                FilterBar {                                                                           // .filterbar
                    InputField($query, L("搜尋比賽名稱、主辦單位、技能…"), search: true).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                        .searchBox().accessibilityLabel(Text(L("搜尋比賽名稱、主辦單位或技能"))).accessibilityIdentifier("competitions-search")
                } trailing: {
                    SelectBox(options: [(value: "open", label: L("報名中")), (value: "closed", label: L("已截止")), (value: "all", label: L("全部"))], selection: $status, label: L("報名狀態"))
                }
                .mb(16)
                FlowLayout(spacing: 9) {                                                              // .fpills
                    FilterPill(text: L("全部"), on: category.isEmpty) { category = "" }
                    ForEach(categories, id: \.self) { c in FilterPill(text: S(c), on: category == c) { category = category == c ? "" : c } }
                }
                .mb(22)
                FlowLayout(spacing: 16, lineSpacing: 10, between: true) {                             // .listbar
                    SubSmall(summary)
                    FlowLayout(spacing: 10) {
                        Button(L("找不到比賽？投稿一場")) { app.showSubmit = true }.buttonStyle(.fomo(.white, small: true))
                        ViewToggle(mode: $view, page: "competitions")
                    }
                }
                .mb(16)

                if !loaded { LoadingRow() }
                else if shown.isEmpty {
                    EmptyState(title: L("沒有符合條件的比賽"), note: L("換個關鍵字，或把分類改回「全部」。"), size: 132, inCard: true) {
                        Button(L("看全部報名中的比賽")) { query = ""; category = ""; status = "open" }.buttonStyle(.fomo(.white, small: true)).mt(14)
                    }
                    .softCard()
                } else if view == "card" {
                    LazyVStack(spacing: 16) {                                                          // .tiles3（手機一欄）
                        ForEach(paged) { c in
                            CompetitionCardView(c: c, myTeam: mine[c.id], teams: counts[c.id] ?? 0, busy: wanting == c.id, want: { Task { await toggleWant(c) } }, open: { opening = OpenTarget(id: c.id) })
                        }
                    }
                } else {
                    VStack(spacing: 0) {                                                               // .listpanel > .ltable（手機：一筆一塊）
                        ForEach(Array(paged.enumerated()), id: \.element.id) { i, c in
                            CompetitionListRow(c: c, myTeam: mine[c.id], teams: counts[c.id] ?? 0, busy: wanting == c.id, want: { Task { await toggleWant(c) } }, open: { opening = OpenTarget(id: c.id) })
                                .ruleBottom(Fomo.line, i == paged.count - 1 ? 0 : Fomo.thin)
                        }
                    }
                    .listPanel()
                }
                Pager(page: $page, total: shown.count, size: size)
            }
            .onChange(of: page) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        .task { await load() }
        .refreshable { await load() }
        .fomoModal(item: $opening, head: { _ in H2(L("我要開隊")) }) { o in OpenTeamForm(competitionId: o.id) { opening = nil } }
        .fomoModal(isPresented: $app.showSubmit, title: L("投稿比賽")) { SubmitCompetitionForm(categories: allCategories) { app.showSubmit = false } }
        .devOpen("submit", $app.showSubmit)
        .onChange(of: query) { _, _ in page = 1 }
        .onChange(of: category) { _, _ in page = 1 }
        .onChange(of: view) { _, _ in page = 1 }
        .onChange(of: status) { _, _ in page = 1; if !category.isEmpty && !categories.contains(category) { category = "" } }
    }

    private func load() async {
        await app.run {
            async let list = app.api.get("/competitions", as: [Competition].self)
            async let wall = app.api.get("/cases/wall", as: [TeamCard].self)
            async let my = app.api.get("/cases/wall?mine=true", as: [TeamCard].self)
            let (l, w, m) = try await (list, wall, my)
            all = l
            counts = w.reduce(into: [:]) { $0[$1.competition.id, default: 0] += 1 }
            mine = m.reduce(into: [:]) { $0[$1.competition.id] = $1 }
        }
        loaded = true
    }

    /// 想參加的比賽：在這裡按，個人頁的成長方向就會先列這幾場
    private func toggleWant(_ c: Competition) async {
        wanting = c.id; defer { wanting = nil }
        await app.run {
            let r: WantResult
            if c.wanted == true { r = try await app.api.delete("/me/wanted-competitions/\(c.id)", as: WantResult.self) }
            else { r = try await app.api.put("/me/wanted-competitions/\(c.id)", as: WantResult.self) }
            if let i = all.firstIndex(where: { $0.id == c.id }) { all[i].wanted = r.wanted }
            app.notify(r.wanted ? F("已加入想參加的比賽（{0}／{1}），個人頁的成長方向會先列這幾場", r.count, r.limit) : r.message, .success)
        }
    }
}

/// 要替哪一場比賽開隊（「我要開隊」的彈窗用）
struct OpenTarget: Identifiable { let id: Int }

/// 找比賽的一張卡片（.card.tcard）：整張都可以點，進比賽頁
struct CompetitionCardView: View {
    @EnvironmentObject var app: AppState
    let c: Competition
    let myTeam: TeamCard?
    let teams: Int
    let busy: Bool
    let want: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {                                                     // .tcard：每一塊之間 11
            FlowLayout(spacing: 12, lineSpacing: 8, between: true) {                                  // .top-line：左邊領域、右邊報名狀態與「想參加」；領域的名稱太長時右邊那一組換到下一列
                Tag(text: S(c.category), tone: .yellow)
                HStack(alignment: .center, spacing: 8) {
                    Tag(text: c.stateText, tone: c.isClosed ? .grey : c.applyDeadline != nil ? .green : .cream)
                    WantButton(on: c.wanted == true, busy: busy, action: want)
                }
            }
            .frame(minHeight: 32)
            Para(c.displayName, 18, 800).multilineTextAlignment(.leading).mt(11)
            VStack(alignment: .leading, spacing: 0) {                                                 // .meta
                if let d = c.applyDeadline {
                    (Text(F("報名截止 {0}", Fmt.md(d)) + " · ").foregroundColor(Fomo.muted) + Text(Fmt.leftText(c.daysLeft)).font(.px(13, c.urgent ? 800 : 400)).foregroundColor(c.urgent ? Fomo.orangeDark : Fomo.muted)).css(13, color: Fomo.muted)
                } else { Para(L("報名日期未公告"), 13, color: Fomo.muted) }
                Para(c.sizeText, 13, color: Fomo.muted)
            }
            .mt(11)
            FlowLayout(spacing: 8) {                                                                   // .tags
                if c.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
                ForEach(c.skills.prefix(3)) { s in Tag(text: S(s.name)) }
            }
            .mt(11)
            Spacer(minLength: 11)
            FlowLayout(spacing: 8, between: true) {                                                    // .foot：左邊一句、右邊按鈕
                Group {
                    if let t = myTeam { Tag(text: F("我的隊伍：{0}", t.title), tone: .peach) }
                    else if teams > 0 { Para(F("{0} 隊正在找人", teams), 15, 700) }
                    else { Para(L(c.isClosed ? "報名已截止" : "還沒有隊伍"), 12, color: Fomo.muted) }
                }
                HStack(spacing: 8) {
                    Button(L("看這場比賽")) { app.push(.competition(c.id)) }.buttonStyle(.fomo(.white, small: true))
                    if let t = myTeam { Button(L("到我的隊伍")) { app.push(.team(t.id), on: .teams) }.buttonStyle(.fomo(.primary, small: true)) }
                    else if c.canOpen { Button(L("我要開隊"), action: open).buttonStyle(.fomo(.primary, small: true)) }
                }
            }
        }
        .frame(minHeight: 236 - 40, alignment: .topLeading)
        .card()
        .contentShape(Rectangle())
        .onTapGesture { app.push(.competition(c.id)) }
    }
}

/// 表列式的一筆（手機寬度時，表格的每一列變成一塊：欄位名稱在前面，後面是內容）
struct CompetitionListRow: View {
    @EnvironmentObject var app: AppState
    let c: Competition
    let myTeam: TeamCard?
    let teams: Int
    let busy: Bool
    let want: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {                                                  // 第一格：名稱、主辦單位
                Button(action: { app.push(.competition(c.id)) }) { Para(c.displayName, 15.5, 800).multilineTextAlignment(.leading) }.buttonStyle(.plain)
                if let o = c.organizer, !o.isEmpty { SubSmall(S(o)) }
            }
            .padding(.vertical, 3)
            ListCell(label: L("領域")) { Tag(text: S(c.category), tone: .yellow).listTag() }
            ListCell(label: L("報名截止")) {
                if let d = c.applyDeadline { ListWord(Fmt.md(d)); ListSmall("　" + Fmt.leftText(c.daysLeft), urgent: c.urgent) } else { ListSub(L("未公告")) }
            }
            ListCell(label: L("每隊人數")) { ListWord(Fmt.teamSize(c.teamMin, c.teamMax)) }
            ListCell(label: L("指導老師")) {
                if c.advisorRequired == true { Tag(text: L("需要"), tone: .blue).listTag() } else { ListSub(L(c.advisorRequired == false ? "不用" : "未註明")) }
            }
            if !c.skills.isEmpty { ListCell(label: L("需要的技能")) { ForEach(c.skills.prefix(3)) { s in Tag(text: S(s.name)).listTag() } } }
            ListCell(label: L("找人的隊伍")) {
                if myTeam != nil { Tag(text: L("我的隊伍"), tone: .peach).listTag() }
                else if teams > 0 { ListWord(F("{0} 隊", teams)) }
                else { ListSub(L("還沒有")) }
            }
            FlowLayout(spacing: 0) {                                                                   // td.acts：「想參加」和後面那顆之間沒有空隙，按鈕和按鈕之間才有 6（.btn + .btn）
                WantButton(on: c.wanted == true, busy: busy, action: want)
                Button(L("看這場比賽")) { app.push(.competition(c.id)) }.buttonStyle(.fomo(.white, small: true))
                Group {
                    if let t = myTeam { Button(L("到我的隊伍")) { app.push(.team(t.id), on: .teams) }.buttonStyle(.fomo(.primary, small: true)) }
                    else if c.canOpen { Button(L("我要開隊"), action: open).buttonStyle(.fomo(.primary, small: true)) }
                }
                .padding(.leading, 6)
            }
            .padding(.top, 8).padding(.bottom, 3)
        }
        .block().padding(.vertical, 12)
    }
}
/// 表列式裡的一格（手機寬度的 .ltable td：display: block、上下各留 3、字 14.5px）。
/// 欄位名稱是 td::before：接在內容前面的行內文字（12px 粗體、次要色，後面一個全形空白）；內容接著排，一行放不下換到下一行時回到最左邊，不是對齊欄位名稱後面。
/// content 是行內的東西：字用 InlineText（一小段一小段排）、標籤加 listTag()。below 是接在下面的另一塊（小字的那一行、合作互評的標籤）。
/// 不把欄位名稱和內容接成同一段字（Text + Text）：不同字級接在一起，量出來每一行會多將近 1 點
struct ListCell<Content: View, Below: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let below: () -> Below
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 0, lineSpacing: 0) {
                Text(label + "　").css(12, 800, color: Fomo.muted).nowrap().frame(minHeight: 23.2)        // 這一行至少是 14.5px 字的行高
                content()
            }
            below()
        }
        .block().padding(.vertical, 3)
    }
}
extension ListCell where Below == EmptyView {
    init(label: String, @ViewBuilder content: @escaping () -> Content) { self.init(label: label, content: content, below: { EmptyView() }) }
}
/// 表列式裡的字（14.5px）
func ListWord(_ text: String) -> InlineText { InlineText(text, size: 14.5) }
/// 表列式裡次要色的字（span.sub：14px）
func ListSub(_ text: String) -> InlineText { InlineText(text, size: 14, color: Fomo.muted, line: 23.2) }
/// 表列式裡跟在後面的小字（.sub.small：13px；前面空一個全形空白）。urgent 是快截止的橘色粗體
func ListSmall(_ text: String, urgent: Bool = false, line: CGFloat = 23.2) -> InlineText {
    InlineText(text, size: 13, weight: urgent ? 800 : 400, color: urgent ? Fomo.orangeDark : Fomo.muted, line: line)
}
extension View {
    /// 表列式裡的標籤：上下各 2、右邊 4（.ltable td .tag 的 margin）
    func listTag() -> some View { padding(.vertical, 2).padding(.trailing, 4) }
}

/// .wantbtn：☆ 想參加／★ 想參加。看起來是 32 高的小膠囊，可以點的範圍是 44
struct WantButton: View {
    let on: Bool
    let busy: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(on ? L("★ 想參加") : L("☆ 想參加")).font(.px(12.5, 800)).foregroundStyle(Fomo.ink).nowrap()
                .padding(.horizontal, 12 + Fomo.thin).padding(.vertical, 4 + Fomo.thin).frame(minHeight: 32)
                .background(on ? Fomo.yellow : Fomo.card).clipShape(Capsule())
                .overlay { Capsule().strokeBorder(on ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy).compositingGroup().opacity(busy ? 0.6 : 1)
        .padding(.vertical, -6)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 比賽頁（CompetitionDetail.vue）：規則、需要的能力、官方報名連結、正在找人的隊伍、開隊入口
struct CompetitionDetailView: View {
    @EnvironmentObject var app: AppState
    let id: Int
    @State private var c: Competition?
    @State private var teams: [TeamCard] = []
    @State private var busy = false
    /// 正在填申請的那一隊（表單直接展開在那一列裡）
    @State private var applying: Int?
    @State private var note = ""
    @State private var opening = false

    var body: some View {
        PageScroll {
            if let c = c {
                Crumb(parent: L("找比賽"), current: c.displayName) { app.back() }
                info(c)
                VStack(alignment: .leading, spacing: 26) {                                             // .split（手機一欄）
                    teamList(c)
                    side(c)
                }
                .mt(30)
            } else { LoadingRow() }
        }
        .task { await load(); if let t = DevShots.value("apply") { applying = t } }
        .refreshable { await load() }
        .fomoModal(isPresented: $opening, title: L("我要開隊")) { OpenTeamForm(competitionId: id) { opening = false; Task { await load() } } }
        .devOpen("open", $opening)
    }

    @ViewBuilder private func info(_ c: Competition) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 8) { Tag(text: S(c.category), tone: .yellow); Tag(text: L(Labels.level[c.level] ?? c.level)) }
                H1(c.displayName).mt(12).mb(6)                                                   // 下面每一段的 margin 是 0 0 10；相鄰的上下 margin 取大的那個
                if !c.shortName.isEmpty && c.shortName != c.name { Para(c.name, 15, 800).mb(10) }
                SubSmall(So(c.organizer) ?? "").mb(10)
                if let d = c.description, !d.isEmpty { Para(d, 15, lh: 1.75).mb(10) }
                H4(L("這場比賽需要的能力")).mt(6).mb(6)
                FlowLayout(spacing: 8) {
                    ForEach(c.skills) { s in Tag(text: (c.have.contains(s.skillId) ? "✓ " : "") + S(s.name), tone: c.have.contains(s.skillId) ? .green : .cream) }
                }
                SubSmall(c.haveText).mt(8).mb(10)
                if let w = c.warningText { Para(w, 13, 800, color: Fomo.orangeDark).mb(10) }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {                                                                  // .tiles
                    Tile(key: L("報名截止"), value: c.applyDeadline.map { Fmt.md($0) } ?? L("未公告"), note: Fmt.leftText(c.daysLeft), urgent: c.urgent)
                    Tile(key: L("每隊人數"), value: Fmt.teamSize(c.teamMin, c.teamMax), note: c.sizeNote)
                    Tile(key: L("指導老師"), value: c.advisorText, note: c.eventText)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let url = c.link {
                    Link(destination: url) { HStack(spacing: 6) { T("官方網站與報名"); Ico(name: "out", size: 16).inline() } }.buttonStyle(.fomo(.white, block: true)).mt(14)
                }
                Button(action: { Task { await toggleWant(c) } }) { Text(c.wanted == true ? L("★ 已加入想參加的比賽（按一下移除）") : L("☆ 想參加這場比賽")) }
                    .buttonStyle(.fomo(c.wanted == true ? .white : .primary, block: true)).disabled(busy).mt(10)
                SubSmall(L("加入之後，個人頁的「成長方向」會先列這場比賽還缺哪些技能。")).mt(6)
                SubSmall(c.checkedText).mt(10)
                if let a = c.attribution, !a.isEmpty { Text(Fmt.linked(a)).css(13, color: Fomo.muted).tint(Fomo.ink).mt(10) }
                Color.clear.frame(height: 10)
            }
            .frame(maxWidth: 330, alignment: .leading)                                                    // 網頁這一欄寫的是 flex: 0 1 330px：最寬 330，手機上比卡片裡面窄 4
        }
        .card()
    }

    @ViewBuilder private func teamList(_ c: Competition) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) { H2(L("正在找人的隊伍")); Tag(text: F("{0} 隊", teams.count)) }.mb(14)
            if teams.isEmpty {
                EmptyState(title: L("這場比賽還沒有隊伍在找人"), note: c.canOpen && c.myTeam == nil ? L("你可以當第一隊：按右邊的「＋ 我要開隊」。") : "", pose: nil, inCard: true).softCard()
            }
            VStack(spacing: 12) { ForEach(teams) { t in row(t, hasTeam: c.myTeam != nil) } }
            if !c.isClosed {
                VStack(alignment: .leading, spacing: 0) {
                    FlowLayout(spacing: 10, between: true) {
                        H3(L(c.advisorRequired == true ? "這場比賽需要指導老師" : "想找老師指導？"))
                        Button(L("找專長相符的老師")) { Task { await app.open(link: "/teachers?competition=\(c.id)") } }.buttonStyle(.fomo(.white, small: true))
                    }
                    SubSmall(L("「找老師」會把全部老師依這場比賽需要的能力排好。老師不是平台使用者，要自己從系所網頁聯絡。")).mt(8)
                }
                .softCard().mt(22)
            }
        }
    }

    /// .listrow：比賽頁裡的一支隊伍。申請的表單直接展開在這一列裡（不另外開視窗）
    @ViewBuilder private func row(_ t: TeamCard, hasTeam: Bool) -> some View {
        FlowLayout(spacing: 12, between: true) {
            VStack(alignment: .leading, spacing: 0) {
                // 隊名（17px 粗體，這一行高 27.2）後面接小字（13px）。只有小字的那幾行，高度是這一塊本身的字級 15px 的行高（24），不是 13px 的 20.8：
                // 網頁每一行至少有外層那個字級的高度。接成同一段字排的話，量出來兩行少 3 點，所以一小段一小段排
                FlowLayout(spacing: 0, lineSpacing: 0) {
                    InlineText(t.title, size: 17, weight: 800)
                    InlineText("　" + t.detailLine, size: 13, color: Fomo.muted, line: 24)
                }
                .contentShape(Rectangle()).onTapGesture { app.push(.team(t.id), on: .teams) }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
                if let intro = t.intro, !intro.isEmpty { Para(intro, 15).mt(4).mb(8) }
                FlowLayout(spacing: 8) {
                    ForEach(t.skills) { s in Tag(text: S(s.name), mark: s.required ? L("必") : nil) }
                    if let f = t.fit, f.passed { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } }
                }
                if applying == t.id {
                    VStack(alignment: .leading, spacing: 0) {
                        Para(L("想跟隊長說的話（選填）"), 13, 800).mb(5)
                        TextArea(text: $note, placeholder: L("例：我做過兩次提案簡報，週末都有空。"), limit: 300).accessibilityIdentifier("apply-note")
                        FlowLayout(spacing: 10) {
                            Button(L("送出申請")) { Task { await apply(t) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                            Button(L("先不要")) { applying = nil }.buttonStyle(.fomo(.white, small: true))
                            Hint(L("送出後會開一個和隊長的對話，可以先聊再決定。")).mt(4)                             // .hint 的 margin-top 4（在橫排裡照樣算）
                        }
                        .mt(8)
                    }
                    .mt(12)
                }
            }
            .frame(minWidth: 260, alignment: .leading)
            if applying != t.id {
                if t.my.isOwner || t.my.isMember { Button(L("我的隊伍")) { app.push(.team(t.id), on: .teams) }.buttonStyle(.fomo(.white, small: true)) }
                else if let p = t.my.pending { Button(t.pendingText ?? "") { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.white, small: true)) }
                else if let f = t.fit, f.passed, !hasTeam { Button(L("申請加入")) { applying = t.id; note = "" }.buttonStyle(.fomo(.primary, small: true)) }
                else if hasTeam { Para(L("你已經有隊了"), 12, color: Fomo.muted) }
                else if let f = t.fit, let why = f.blocked.first { Para(S(why), 12, color: Fomo.muted).frame(maxWidth: 190, alignment: .leading) }
            }
        }
        .listRow()
    }

    @ViewBuilder private func side(_ c: Competition) -> some View {
        if let mine = c.myTeam {
            VStack(alignment: .leading, spacing: 0) {
                H2(L("你已經有隊了")).mb(12)
                Para(F("同一場比賽只能參加一隊。你在「{0}」（{1}）。", mine.title, Labels.statusName(mine.status)), 15).mb(10)
                Button(L("到我的隊伍")) { app.push(.team(mine.id), on: .teams) }.buttonStyle(.fomo(.primary, block: true))
            }
            .card()
        } else if c.canOpen {
            VStack(alignment: .leading, spacing: 0) {
                H2(L("我要開隊")).mb(12)
                SubSmall(L("填隊名、要找幾個人和需要的技能，隊伍就會出現在「找隊友」，可以開始邀請同學。")).mb(14)
                Button(L("＋ 我要開隊")) { opening = true }.buttonStyle(.fomo(.primary, block: true))
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                H3(c.cannotOpen.title).mb(8)
                SubSmall(c.cannotOpen.note)
            }
            .softCard()
        }
    }

    private func load() async {
        let ok = await app.run {
            async let comp = app.api.get("/competitions/\(id)", as: Competition.self)
            async let wall = app.api.get("/cases/wall?competitionId=\(id)", as: [TeamCard].self)
            let (a, b) = try await (comp, wall)
            c = a; teams = b
        }
        if !ok && c == nil && !Task.isCancelled { app.popToRoot(.competitions) }      // 被取消的那一次不算失敗：畫面剛出現時 SwiftUI 可能先取消再重跑
    }

    private func toggleWant(_ current: Competition) async {
        busy = true; defer { busy = false }
        await app.run {
            let r: WantResult
            if current.wanted == true { r = try await app.api.delete("/me/wanted-competitions/\(id)", as: WantResult.self) }
            else { r = try await app.api.put("/me/wanted-competitions/\(id)", as: WantResult.self) }
            c?.wanted = r.wanted
            app.notify(r.message, .success)
        }
    }

    /// 送出申請：開一個和隊長的對話，直接帶過去
    private func apply(_ t: TeamCard) async {
        guard let role = t.fit?.roleId ?? t.roles.first?.id else { return }
        busy = true; defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await app.run {
            let e = try await app.api.post("/roles/\(role)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            applying = nil
            app.notify(L("申請送出了，可以先和隊長聊聊"), .success)
            await app.open(link: "/messages?e=\(e.id)")
        }
    }
}
