import SwiftUI

/// 找隊友的「找同學」（PeopleTab.vue）：開放被邀請的同學。我有招募中的隊伍時依隊伍還缺的技能排序，前三名有獎牌；伺服器只回傳順序與獎牌，不回傳分數。
struct PeopleView: View {
    @EnvironmentObject var app: AppState
    /// 換頁之後捲回子分頁的位置
    let top: () -> Void
    /// 還沒有隊伍就按了邀請：請外面打開「我要開隊」
    let openTeam: () -> Void
    @State private var data: PeoplePage?
    @State private var teams: [PeoplePage.MyTeam] = []
    @State private var caseId = 0
    @State private var skillId = 0
    @State private var query = ""
    @State private var page = 1
    @State private var view = ViewToggle.saved("people")
    @State private var ready = false
    @State private var sequence = 0
    @State private var inviting: PeoplePage.Person?
    private var size: Int { ViewToggle.pageSize(view) }

    private var team: PeoplePage.MyTeam? { teams.first { $0.caseId == caseId } }
    private var needs: [PeoplePage.Need] { data?.basis.needs ?? [] }
    /// 查詢條件：變了就回到第 1 頁重新查（打字停 0.3 秒才查）
    private struct Filter: Equatable { let caseId: Int; let skillId: Int; let query: String; let view: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hintbar(text: hint).mb(18)
            VStack(alignment: .leading, spacing: 12) {                                                    // .filterbar：三樣東西，放不下就各自一列
                if !teams.isEmpty {
                    SelectBox(options: teams.map { (value: $0.caseId, label: $0.label) } + [(value: 0, label: L("不依隊伍排序"))], selection: $caseId, label: L("排序依據"), small: true)
                }
                FilterBar {
                    TextField("", text: $query, prompt: Placeholder(L("搜尋姓名、系所、技能…"), search: true)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                        .searchBox().accessibilityLabel(Text(L("搜尋姓名、系所或技能")))
                } trailing: {
                    SelectBox(options: [(value: 0, label: L("全部技能"))], selection: $skillId, groups: SkillGroups.of(app.meta?.skills ?? []).map { g in (name: S(g.category), options: g.items.map { (value: $0.id, label: S($0.name)) }) }, label: L("技能"))
                }
            }
            .mb(16)
            if !needs.isEmpty {
                FlowLayout(spacing: 9) {
                    FilterPill(text: L("全部"), on: skillId == 0) { skillId = 0 }
                    ForEach(needs) { n in FilterPill(text: F("會{0}", S(n.name)), on: skillId == n.skillId) { skillId = skillId == n.skillId ? 0 : n.skillId } }
                }
                .mb(22)
            }
            FlowLayout(spacing: 16, lineSpacing: 10, between: true) {                                     // .listbar
                SubSmall(data?.summary ?? "")
                ViewToggle(mode: $view, page: "people")
            }
            .mb(16)

            if let d = data {
                if d.items.isEmpty {
                    EmptyState(title: L("沒有符合條件的同學"), note: L("換個關鍵字或技能看看。")) {
                        Button(L("清除篩選")) { query = ""; skillId = 0 }.buttonStyle(.fomo(.white, small: true)).mt(14)
                    }
                    .softCard(padding: 0)
                } else if view == "card" {
                    LazyVStack(spacing: 18) { ForEach(d.items) { p in PersonCard(p: p, hasTeam: team != nil) { startInvite(p) } } }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(d.items.enumerated()), id: \.element.id) { i, p in
                            PersonListRow(p: p, hasTeam: team != nil) { startInvite(p) }.ruleBottom(Fomo.line, i == d.items.count - 1 ? 0 : Fomo.thin)
                        }
                    }
                    .listPanel()
                }
                Pager(page: $page, total: d.filtered, size: size)
            } else { LoadingRow() }
        }
        .task { await start() }
        .task(id: Filter(caseId: caseId, skillId: skillId, query: query, view: view)) {
            guard ready else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            if page != 1 { page = 1 } else { await load() }
        }
        .onChange(of: page) { _, _ in if ready { Task { await load() }; top() } }
        .onChange(of: app.peopleSkill) { _, want in if let w = want, ready { skillId = w; app.peopleSkill = nil } }
        .task {
            for await event in app.events() {
                guard ready else { continue }
                switch event {
                case .push(let ev) where ev.type == "team.updated" || ev.type == "engagement.updated": await load()
                case .resync: await load()
                default: break
                }
            }
        }
        .fomoModal(item: $inviting, head: { p in H2(F("邀請 {0}", p.name)) }) { p in
            InviteForm(name: p.name, intro: p.inviteIntro(team: team?.title ?? ""), roleId: data?.basis.roleId ?? team?.roleId ?? 0, userId: p.userId, close: { inviting = nil }) { await load() }
        }
    }

    /// 提示條：這份名單怎麼排的
    private var hint: String {
        if let d = data { return d.hint(team: team) }
        return L(teams.isEmpty ? "只列開放被邀請的同學。你還沒有招募中的隊伍：按「邀請」時，會先請你開隊。" : "只列開放被邀請的同學。選一支你的隊伍，就會依那支隊伍還缺的技能排序。")
    }

    /// 第一次先拿到我當隊長的隊伍；有的話預設依第一支隊伍排序
    private func start() async {
        if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
        if let want = app.peopleSkill { skillId = want; app.peopleSkill = nil }
        await load()
        if let first = teams.first, caseId == 0 { caseId = first.caseId; await load() }
        ready = true
        if DevShots.flag("invite") { inviting = data?.items.first { $0.pending == nil && (team == nil || $0.recommended) } }
    }

    private func load() async {
        sequence += 1
        let n = sequence
        let q = query.trimmingCharacters(in: .whitespaces)
        let path = "/people" + APIClient.query(["page": String(page), "size": String(size), "caseId": caseId > 0 ? String(caseId) : nil, "skillId": skillId > 0 ? String(skillId) : nil, "q": q])
        do {
            let r = try await app.api.get(path, as: PeoplePage.self)
            if n != sequence { return }                         // 只留最後一次查詢的結果
            data = r; teams = r.myTeams
            if r.page != page { page = r.page }
        } catch {
            if n != sequence || error.isCancellation { return }
            if (error as? APIClient.RequestError)?.status == 403, caseId > 0 { caseId = 0; return }      // 隊伍剛成隊或解散：改成不依隊伍排序
            app.fail(error)
        }
    }

    private func startInvite(_ p: PeoplePage.Person) {
        guard team != nil else {
            app.notify(L(teams.isEmpty ? "先開隊，才能邀請同學" : "先在上面選要邀請他加入的隊伍"))
            if teams.isEmpty { openTeam() }
            return
        }
        inviting = p
    }
}

/// 找同學的一張卡片（.card.tcard.pcard）：推薦名次、系級、技能、每週時間、合作互評
struct PersonCard: View {
    @EnvironmentObject var app: AppState
    let p: PeoplePage.Person
    /// 有選隊伍時，只有被推薦的人可以邀請
    let hasTeam: Bool
    let invite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            FlowLayout(spacing: 12, lineSpacing: 8, between: true) {                                      // .top-line
                if let r = p.rankText { RankBadge(text: r, medal: p.medal ?? 0) } else { Color.clear.frame(width: 0, height: 0) }
                Text(L("開放被邀請")).css(12, color: Fomo.muted)
            }
            HStack(alignment: .center, spacing: 12) {                                                     // .person
                AvatarView(name: p.name, avatar: p.avatar, size: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.name).css(17, 800).mb(3)
                    SubSmall(p.who)
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(p.skills) { s in Tag(text: S(s.name) + " " + S(s.tier), tone: s.wanted == true ? .yellow : .cream) }
                if let more = p.moreSkills, more > 0 { Text(F("＋{0} 項", more)).css(12, color: Fomo.muted) }
            }
            VStack(alignment: .leading, spacing: 0) {                                                     // .meta
                Text(p.hoursLine).css(13, color: Fomo.muted)
                Text(p.slotsLine).css(13, color: Fomo.muted)
            }
            if !p.reasons.isEmpty || !p.blocked.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(p.reasons, id: \.self) { g in Tag(text: S(g), tone: .green) }
                    if let why = p.blocked.first { Text(S(why)).css(12, color: Fomo.muted) }
                }
            }
            VStack(alignment: .leading, spacing: 0) {                                                     // .peer
                Text(L("合作互評")).css(12, 900).mb(6)
                if p.tags.isEmpty { Text(L("還沒有互評")).css(12, color: Fomo.muted) }
                else { FlowLayout(spacing: 6) { ForEach(p.tags) { t in PeerTag(text: t.text) } } }
            }
            .box(fill: Fomo.paper, border: Fomo.line, width: 1, radius: 12, padding: EdgeInsets(v: 10, h: 12))
            FlowLayout(spacing: 8, between: true) {                                                       // .foot
                Button(L("看履歷")) { app.push(.resume(p.userId)) }.buttonStyle(.fomo(.white, small: true))
                if let pending = p.pending, let label = p.pendingLabel {
                    Button(label) { Task { await app.open(link: "/messages?e=\(pending.id)") } }.buttonStyle(.fomo(.white, small: true))
                } else {
                    Button(L("邀請"), action: invite).buttonStyle(.fomo(.primary, small: true)).disabled(hasTeam && !p.recommended)
                }
            }
        }
        .card()
    }
}

/// 表列式的一位同學
struct PersonListRow: View {
    @EnvironmentObject var app: AppState
    let p: PeoplePage.Person
    let hasTeam: Bool
    let invite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasTeam {
                Group {
                    if let r = p.rankText { RankBadge(text: r, medal: p.medal ?? 0) }
                    else if let why = p.blocked.first { Text(S(why)).css(12, color: Fomo.muted) }
                }
                .padding(.vertical, 3)
            }
            HStack(alignment: .center, spacing: 12) {
                AvatarView(name: p.name, avatar: p.avatar, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.name).css(15.5, 800)
                    SubSmall(p.who)
                }
            }
            .padding(.vertical, 3)
            ListCell(label: L("技能")) {
                FlowLayout(spacing: 4) {
                    ForEach(p.skills) { s in Tag(text: S(s.name) + " " + S(s.tier), tone: s.wanted == true ? .yellow : .cream) }
                    if let more = p.moreSkills, more > 0 { Text(F("＋{0} 項", more)).css(12, color: Fomo.muted) }
                }
            }
            ListCell(label: L("每週時間")) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.hoursShort).css(14.5)
                    SubSmall(Labels.slotSummary(p.timeSlots))
                }
            }
            ListCell(label: L("合作互評")) {
                if p.tags.isEmpty { Sub(L("還沒有互評")) }
                else { FlowLayout(spacing: 6) { ForEach(p.tags) { t in PeerTag(text: t.text) } } }
            }
            FlowLayout(spacing: 6) {                                                                      // td.acts
                Button(L("看履歷")) { app.push(.resume(p.userId)) }.buttonStyle(.fomo(.white, small: true))
                if let pending = p.pending {
                    Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(pending.id)") } }.buttonStyle(.fomo(.white, small: true))
                } else {
                    Button(L("邀請"), action: invite).buttonStyle(.fomo(.primary, small: true)).disabled(hasTeam && !p.recommended)
                }
            }
            .padding(.top, 8).padding(.bottom, 3)
        }
        .block().padding(.vertical, 12)
    }
}

/// .rank：推薦名次。金牌黃底、銀牌灰底、銅牌棕底，其餘淡橘
struct RankBadge: View {
    let text: String
    let medal: Int
    var body: some View {
        Text(text).css(12, 900).nowrap()
            .padding(.horizontal, 11 + 2).padding(.vertical, 4 + 2)
            .background(medal == 1 ? Fomo.yellow : medal == 2 ? Color(hex: 0xE5E9ED) : medal == 3 ? Color(hex: 0xE9BC91) : Fomo.peach)
            .clipShape(Capsule()).overlay { Capsule().strokeBorder(Fomo.ink, lineWidth: 2) }
    }
}
/// .peer-tag：合作互評的標籤（準時可靠 ×2）
struct PeerTag: View {
    let text: String
    var body: some View {
        Text(text).css(12, 800, color: Color(hex: 0x5C3B17)).nowrap()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color(hex: 0xFFEDC8)).clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
