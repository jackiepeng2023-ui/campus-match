import SwiftUI

/// 找老師（Teachers.vue）：全部老師依優先順序完整排列（伺服器排好、分頁回傳）。不顯示名次與分數；順序就是結果。
struct TeachersView: View {
    @EnvironmentObject var app: AppState
    private struct Option: Identifiable, Hashable { let id: Int; let name: String }
    @State private var data: TeacherRanking?
    @State private var basis = 0                                 // 0 是「我的系所優先」，其餘是比賽編號
    @State private var query = ""
    @State private var department = 0                            // 0 是全部系所
    @State private var page = 1
    @State private var myCompetitions: [Option] = []
    @State private var otherCompetitions: [Option] = []
    @State private var ready = false
    @State private var sequence = 0
    @State private var view = ViewToggle.saved("teachers", "list")          // 找老師預設是表列式
    private var size: Int { ViewToggle.pageSize(view) }

    var body: some View {
        ScrollViewReader { proxy in
            PageScroll {
                Color.clear.frame(height: 0).id("top")
                PageHeader(title: L("找老師"), lead: L("列出全部老師，依優先順序排好。資料取自各系所的公開網頁；要聯絡老師，請從系所網頁。")) { Squirrel(pose: .wink, size: 100) }
                VStack(alignment: .leading, spacing: 12) {                                                // .filterbar
                    SelectBox(options: [], selection: $basis, groups: basisGroups, label: L("排序依據"), small: true).fitWidth(min: 330)
                    FilterBar {
                        TextField("", text: $query, prompt: Placeholder(L("搜尋姓名、系所、專長…"), search: true)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                            .searchBox().accessibilityLabel(Text(L("搜尋姓名、系所或專長")))
                    } trailing: {
                        SelectBox(options: [(value: 0, label: F("全部系所（{0}）", data?.departments.count ?? 0))] + (data?.departments ?? []).map { (value: $0.id, label: F("{0}（{1}）", S($0.name), $0.count)) },
                                  selection: $department, label: L("系所")).fitWidth()
                    }
                }
                .mb(16)

                if let d = data {
                    if let needs = d.needs, !needs.isEmpty {
                        FlowLayout(spacing: 8) {
                            SubSmall(L("這場比賽需要"))
                            ForEach(needs) { n in Tag(text: S(n.name), tone: n.core ? .peach : .cream, mark: n.core ? L("核心") : nil) }
                        }
                        .mb(14)
                    }
                    Hintbar(text: d.explain).mb(18)
                    FlowLayout(spacing: 16, lineSpacing: 10, between: true) {                             // .listbar
                        FlowLayout(spacing: 14, lineSpacing: 6) { H2(heading(d)); SubSmall(d.rangeText) }
                        ViewToggle(mode: $view, page: "teachers")
                    }
                    .mb(16)

                    if d.items.isEmpty {
                        EmptyState(title: L("沒有符合條件的老師"), note: L("換個關鍵字，或把系所改回「全部系所」。"), inCard: true) {
                            Button(L("清除篩選")) { query = ""; department = 0 }.buttonStyle(.fomo(.white, small: true)).mt(14)
                        }
                        .softCard()
                    } else if view == "card" {
                        LazyVStack(alignment: .leading, spacing: 16) {                                    // .tiles3
                            ForEach(Array(d.items.enumerated()), id: \.element.teacherId) { i, t in
                                if i > 0 && t.section != d.items[i - 1].section { H3(d.sectionTitle(t.section)).mt(10) }
                                TeacherCardView(t: t)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {                                         // .listpanel
                            ForEach(Array(d.items.enumerated()), id: \.element.teacherId) { i, t in
                                if t.section != "ALL" && (i == 0 || t.section != d.items[i - 1].section) {
                                    Text(d.sectionTitle(t.section)).css(14.5, 800).block().padding(.horizontal, 10).padding(.vertical, 8)
                                        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 10)).mt(8)
                                        .ruleBottom(Fomo.line, Fomo.thin)                                // tr.sec 也是 tr，下面一樣有一條線
                                }
                                TeacherListRow(t: t, showNone: !(d.needs ?? []).isEmpty).ruleBottom(Fomo.line, i == d.items.count - 1 ? 0 : Fomo.thin)
                            }
                        }
                        .listPanel()
                    }
                    Pager(page: $page, total: d.filtered, size: size)
                    SubSmall(d.footnote).mt(22).mb(10)
                } else { LoadingRow() }
            }
            .onChange(of: page) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        .task { await start() }
        .task(id: query) {
            // 打字停 0.3 秒才查
            guard ready else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { await changed() }
        }
        .onChange(of: basis) { _, _ in if ready { Task { await changed() } } }
        .onChange(of: department) { _, _ in if ready { Task { await changed() } } }
        .onChange(of: view) { _, _ in if ready { Task { await changed() } } }
        .onChange(of: page) { _, _ in if ready { Task { await load() } } }
        .onChange(of: app.teacherCompetition) { _, id in if ready, let id = id { adopt(id) } }
        .refreshable { await load() }
    }

    /// 排序依據的下拉：我的隊伍的比賽、還能報名的比賽、不看比賽
    private var basisGroups: [(name: String, options: [(value: Int, label: String)])] {
        var out: [(name: String, options: [(value: Int, label: String)])] = []
        if !myCompetitions.isEmpty { out.append((name: L("我的隊伍的比賽"), options: myCompetitions.map { (value: $0.id, label: F("排序依據：我的隊伍的比賽（{0}）", $0.name)) })) }
        out.append((name: L("還能報名的比賽"), options: otherCompetitions.map { (value: $0.id, label: F("排序依據：{0}", $0.name)) }))
        out.append((name: L("不看比賽"), options: [(value: 0, label: L("排序依據：我的系所優先"))]))
        return out
    }
    /// 標題：依比賽排、而且是框框式的時候，先寫第一段的名稱（專長相符／其他老師）
    private func heading(_ d: TeacherRanking) -> String {
        guard let first = d.items.first else { return L("老師") }
        return d.byCompetition && view == "card" ? d.sectionTitle(first.section) : F("全部老師（{0} 位）", d.filtered)
    }

    /// 排序依據或篩選換了：回到第一頁
    private func changed() async { if page != 1 { page = 1 } else { await load() } }

    /// 從比賽頁、報名追蹤帶著比賽連過來：把排序依據換成那一場
    private func adopt(_ id: Int) {
        if !(myCompetitions + otherCompetitions).contains(where: { $0.id == id }) { otherCompetitions.insert(Option(id: id, name: L("指定的比賽")), at: 0) }
        app.teacherCompetition = nil
        if basis != id { basis = id }
    }

    private func start() async {
        if ready { return }
        await app.run {
            async let open = app.api.get("/competitions?status=open", as: [Competition].self)
            async let mine = app.api.get("/cases/wall?mine=true", as: [TeamCard].self)
            let (o, m) = try await (open, mine)
            let mineIds = Set(m.map { $0.competition.id })
            myCompetitions = m.map { Option(id: $0.competition.id, name: $0.competition.name) }
            otherCompetitions = o.filter { !mineIds.contains($0.id) }.sorted { ($0.daysLeft ?? 9999) < ($1.daysLeft ?? 9999) }.map { Option(id: $0.id, name: $0.displayName) }
        }
        // 預設的排序依據：指定的比賽 → 我的隊伍的比賽 → 我的系所
        if let want = app.teacherCompetition { adopt(want) } else if let first = myCompetitions.first { basis = first.id }
        ready = true
        await load()
        if let named = data?.basis, let id = named.competitionId, let i = otherCompetitions.firstIndex(where: { $0.id == id && $0.name == L("指定的比賽") }) {
            otherCompetitions[i] = Option(id: id, name: named.competitionName ?? L("指定的比賽"))
        }
    }

    private func load() async {
        sequence += 1
        let n = sequence
        let q = query.trimmingCharacters(in: .whitespaces)
        let path = "/teachers/ranking" + APIClient.query(["page": String(page), "size": String(size), "competitionId": basis > 0 ? String(basis) : nil, "q": q, "departmentId": department > 0 ? String(department) : nil])
        do {
            let r = try await app.api.get(path, as: TeacherRanking.self)
            if n != sequence { return }                         // 只留最後一次查詢的結果
            data = r
            if r.page != page { page = r.page }
        } catch { if n == sequence { app.fail(error) } }
    }
}

/// 框框式的一位老師（.card.tcard）：系所、職稱、專長、相符的技能、系所網頁
struct TeacherCardView: View {
    let t: TeacherRanking.Teacher
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            FlowLayout(spacing: 12, lineSpacing: 8, between: true) {                                      // .top-line
                Tag(text: S(t.department ?? ""), tone: .yellow)
                Text(So(t.title) ?? "").css(12, color: Fomo.muted)
            }
            Text(t.name).css(18, 800)
            Text(t.expertiseText).css(13, color: Fomo.muted)
            if let matched = t.matched, !matched.isEmpty {
                FlowLayout(spacing: 8) {
                    SubSmall(L("相符"))
                    ForEach(matched) { m in Tag(text: S(m.name), tone: .blue) }
                }
            }
            Text(t.relationLine).css(13, color: Fomo.muted)
            FlowLayout(spacing: 8, between: true) {                                                       // .foot
                Text(L("平台不提供聯絡方式")).css(12, color: Fomo.muted)
                if let url = t.link { Link(destination: url) { HStack(spacing: 6) { T("系所網頁"); Ico(name: "out", size: 14).inline() } }.buttonStyle(.fomo(.primary, small: true)) }
            }
        }
        .card()
    }
}

/// 表列式的一位老師
struct TeacherListRow: View {
    let t: TeacherRanking.Teacher
    /// 有依比賽排的時候，沒有相符的技能要寫「沒有」
    let showNone: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {                                                     // 第一格：姓名、職稱
                Text(t.name).css(15.5, 800)
                if let title = So(t.title), !title.isEmpty { SubSmall(title) }
            }
            .padding(.vertical, 3)
            ListCell(label: L("系所")) { ListWord(S(t.department ?? "")) }
            ListCell(label: L("專長")) { InlineText(S(t.expertise.flatMap { $0.isEmpty ? nil : $0 } ?? L("系所網頁沒有列出")), size: 14.5, color: Fomo.muted) }
            if let matched = t.matched, !matched.isEmpty {
                ListCell(label: L("相符的技能")) { ForEach(matched) { m in Tag(text: S(m.name), tone: .blue).listTag() } }
            } else if showNone { ListCell(label: L("相符的技能")) { ListSub(L("沒有")) } }
            ListCell(label: L("其他依據")) { ListWord(t.relation.flatMap { Labels.relation[$0] }.map { L($0) } ?? "") } below: {
                if let hit = So(t.coachingHit), !hit.isEmpty { SubSmall(hit) }
            }
            if let url = t.link {
                Link(destination: url) { HStack(spacing: 6) { T("系所網頁"); Ico(name: "out", size: 14).inline() } }.buttonStyle(.fomo(.primary, small: true)).padding(.top, 8).padding(.bottom, 3)
            }
        }
        .block().padding(.vertical, 12)
    }
}
