import SwiftUI

/// 找老師：全部老師依優先順序完整排列（伺服器排好、分頁回傳）。不顯示名次與分數；順序就是結果。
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
    private let size = 12

    var body: some View {
        PageScroll {
            PageHeader(title: L("找老師"), lead: L("列出全部老師，依優先順序排好。資料取自各系所的公開網頁；要聯絡老師，請從系所網頁。")) { Squirrel(pose: .wink, size: 76) }
            Picker(L("排序依據"), selection: $basis) {
                if !myCompetitions.isEmpty {
                    Section(L("我的隊伍的比賽")) { ForEach(myCompetitions) { c in Text(F("排序依據：我的隊伍的比賽（{0}）", c.name)).tag(c.id) } }
                }
                Section(L("還能報名的比賽")) { ForEach(otherCompetitions) { c in Text(F("排序依據：{0}", c.name)).tag(c.id) } }
                Section(L("不看比賽")) { Text(L("排序依據：我的系所優先")).tag(0) }
            }
            .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            TextField(L("搜尋姓名、系所、專長…"), text: $query).autocorrectionDisabled().textInputAutocapitalization(.never).fieldBox()
            Picker(L("系所"), selection: $department) {
                Text(F("全部系所（{0}）", data?.departments.count ?? 0)).tag(0)
                ForEach(data?.departments ?? []) { d in Text(F("{0}（{1}）", S(d.name), d.count)).tag(d.id) }
            }
            .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()

            if let d = data {
                if let needs = d.needs, !needs.isEmpty {
                    FlowLayout(spacing: 6) {
                        T("這場比賽需要").font(.footnote).foregroundStyle(Fomo.muted).padding(.vertical, 4)
                        ForEach(needs) { n in Tag(text: S(n.name), tone: n.core ? .peach : .cream, mark: n.core ? L("核心") : nil) }
                    }
                }
                Hintbar(text: d.explain)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.heading).font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                    if !d.rangeText.isEmpty { Text(d.rangeText).font(.footnote).foregroundStyle(Fomo.muted) }
                }
                if d.items.isEmpty {
                    EmptyState(title: L("沒有符合條件的老師"), note: L("換個關鍵字，或把系所改回「全部系所」。")) {
                        Button(L("清除篩選")) { query = ""; department = 0 }.buttonStyle(.fomo(.white, small: true))
                    }
                    .softCard()
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(d.items.enumerated()), id: \.element.teacherId) { i, t in
                            if i > 0 && t.section != d.items[i - 1].section { Text(d.sectionTitle(t.section)).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 6) }
                            TeacherCardView(t: t)
                        }
                    }
                    PagerBar(page: $page, pages: d.pages)
                }
                Text(d.footnote).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            } else { LoadingRow() }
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
        .onChange(of: page) { _, _ in if ready { Task { await load() } } }
        .onChange(of: app.teacherCompetition) { _, id in if ready, let id = id { adopt(id) } }
        .refreshable { await load() }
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

/// 一位老師：系所、職稱、專長、相符的技能、系所網頁
struct TeacherCardView: View {
    let t: TeacherRanking.Teacher
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let d = t.department, !d.isEmpty { Tag(text: S(d), tone: .yellow) }
                Spacer(minLength: 0)
                if let title = t.title, !title.isEmpty { Text(S(title)).font(.caption).foregroundStyle(Fomo.muted) }
            }
            Text(t.name).font(.title3.weight(.heavy)).foregroundStyle(Fomo.ink)
            Text(t.expertiseText).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let matched = t.matched, !matched.isEmpty {
                FlowLayout(spacing: 6) {
                    T("相符").font(.footnote).foregroundStyle(Fomo.muted).padding(.vertical, 4)
                    ForEach(matched) { m in Tag(text: S(m.name), tone: .blue) }
                }
            }
            if !t.relationLine.isEmpty { Text(t.relationLine).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            HStack(alignment: .center, spacing: 8) {
                T("平台不提供聯絡方式").font(.caption).foregroundStyle(Fomo.muted)
                Spacer(minLength: 0)
                if let url = t.link { Link(destination: url) { Label(L("系所網頁"), systemImage: "arrow.up.right.square") }.buttonStyle(.fomo(.primary, small: true)) }
            }
        }
        .card()
    }
}

/// 分頁列：上一頁、第幾頁、下一頁
struct PagerBar: View {
    @Binding var page: Int
    let pages: Int
    var body: some View {
        if pages > 1 {
            HStack(spacing: 10) {
                Button(L("‹ 上一頁")) { if page > 1 { page -= 1 } }.buttonStyle(.fomo(.white, small: true)).disabled(page <= 1)
                Spacer(minLength: 0)
                Text(F("第 {0}／{1} 頁", page, pages)).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                Button(L("下一頁 ›")) { if page < pages { page += 1 } }.buttonStyle(.fomo(.white, small: true)).disabled(page >= pages)
            }
        }
    }
}
