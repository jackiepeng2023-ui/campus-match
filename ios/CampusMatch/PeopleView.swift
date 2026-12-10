import SwiftUI

/// 找隊友的「找同學」：開放被邀請的同學。我有招募中的隊伍時依隊伍還缺的技能排序，前三名有獎牌；伺服器只回傳順序與獎牌，不回傳分數。
struct PeopleView: View {
    @EnvironmentObject var app: AppState
    /// 還沒有隊伍就按了邀請：請外面打開「我要開隊」
    let openTeam: () -> Void
    @State private var data: PeoplePage?
    @State private var teams: [PeoplePage.MyTeam] = []
    @State private var caseId = 0
    @State private var skillId = 0
    @State private var query = ""
    @State private var page = 1
    @State private var ready = false
    @State private var sequence = 0
    @State private var inviting: PeoplePage.Person?
    private let size = 20

    private var team: PeoplePage.MyTeam? { teams.first { $0.caseId == caseId } }
    private var needs: [PeoplePage.Need] { data?.basis.needs ?? [] }
    /// 查詢條件：變了就回到第 1 頁重新查（打字停 0.3 秒才查）
    private struct Filter: Equatable { let caseId: Int; let skillId: Int; let query: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let d = data { Hintbar(text: d.hint(team: team)) }
            if !teams.isEmpty {
                Picker(L("排序依據"), selection: $caseId) {
                    ForEach(teams) { t in Text(t.label).tag(t.caseId) }
                    Text(L("不依隊伍排序")).tag(0)
                }
                .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            }
            TextField(L("搜尋姓名、系所、技能…"), text: $query).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).fieldBox()
            Picker(L("技能"), selection: $skillId) {
                Text(L("全部技能")).tag(0)
                ForEach(groups, id: \.category) { g in Section(S(g.category)) { ForEach(g.items) { s in Text(S(s.name)).tag(s.id) } } }
            }
            .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            if !needs.isEmpty {
                FlowLayout(spacing: 9) {
                    FilterPill(text: L("全部"), on: skillId == 0) { skillId = 0 }
                    ForEach(needs) { n in FilterPill(text: F("會{0}", S(n.name)), on: skillId == n.skillId) { skillId = skillId == n.skillId ? 0 : n.skillId } }
                }
            }
            if let d = data {
                Text(d.summary).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                if d.items.isEmpty {
                    EmptyState(title: L("沒有符合條件的同學"), note: L("換個關鍵字或技能看看。")) {
                        Button(L("清除篩選")) { query = ""; skillId = 0 }.buttonStyle(.fomo(.white, small: true))
                    }
                    .softCard()
                } else {
                    LazyVStack(spacing: 14) { ForEach(d.items) { p in PersonCard(p: p, hasTeam: team != nil) { startInvite(p) } } }
                    PagerBar(page: $page, pages: d.pages)
                }
            } else { LoadingRow() }
        }
        .task { await start() }
        .task(id: Filter(caseId: caseId, skillId: skillId, query: query)) {
            guard ready else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            if page != 1 { page = 1 } else { await load() }
        }
        .onChange(of: page) { _, _ in if ready { Task { await load() } } }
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
        .sheet(item: $inviting) { p in
            InviteSheet(name: p.name, intro: p.inviteIntro(team: team?.title ?? ""), roleId: data?.basis.roleId ?? team?.roleId ?? 0, userId: p.userId) { await load() }
        }
    }

    private var groups: [(category: String, items: [MetaSkill])] {
        var order: [String] = [], by: [String: [MetaSkill]] = [:]
        for s in app.meta?.skills ?? [] { if by[s.category] == nil { order.append(s.category) }; by[s.category, default: []].append(s) }
        return order.map { ($0, by[$0] ?? []) }
    }

    /// 第一次先拿到我當隊長的隊伍；有的話預設依第一支隊伍排序
    private func start() async {
        if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
        if let want = app.peopleSkill { skillId = want; app.peopleSkill = nil }
        await load()
        if let first = teams.first, caseId == 0 { caseId = first.caseId; await load() }
        ready = true
        if DevShots.flag("invite") { inviting = data?.items.first { $0.recommended && $0.pending == nil } }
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

/// 找同學的一張卡片：推薦名次、系級、技能、每週時間、合作互評
struct PersonCard: View {
    @EnvironmentObject var app: AppState
    let p: PeoplePage.Person
    /// 有選隊伍時，只有被推薦的人可以邀請
    let hasTeam: Bool
    let invite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if let r = p.rankText { RankBadge(text: r, medal: p.medal ?? 0) }
                Spacer(minLength: 0)
                T("開放被邀請").font(.caption).foregroundStyle(Fomo.muted)
            }
            HStack(spacing: 12) {
                AvatarView(name: p.name, avatar: p.avatar, size: 52, ring: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.title3.weight(.heavy)).foregroundStyle(Fomo.ink)
                    Text(p.who).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            FlowLayout(spacing: 6) {
                ForEach(p.skills) { s in Tag(text: S(s.name) + " " + S(s.tier), tone: s.wanted == true ? .yellow : .cream) }
                if let more = p.moreSkills, more > 0 { Text(F("＋{0} 項", more)).font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(p.hoursLine); Text(p.slotsLine)
            }
            .font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if !p.reasons.isEmpty || !p.blocked.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(p.reasons, id: \.self) { g in Tag(text: S(g), tone: .green) }
                    if let why = p.blocked.first { Text(S(why)).font(.caption).foregroundStyle(Fomo.muted).padding(.vertical, 4) }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                T("合作互評").font(.caption.weight(.black)).foregroundStyle(Fomo.ink)
                if p.tags.isEmpty { T("還沒有互評").font(.caption).foregroundStyle(Fomo.muted) }
                else { FlowLayout(spacing: 6) { ForEach(p.tags) { t in PeerTag(text: t.text) } } }
            }
            .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).stroke(Fomo.line, lineWidth: 1) }
            HStack(spacing: 8) {
                Button(L("看履歷")) { app.push(.resume(p.userId)) }.buttonStyle(.fomo(.white, small: true))
                Spacer(minLength: 0)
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

/// 推薦名次：金牌黃底、銀牌灰底、銅牌棕底，其餘淡橘
struct RankBadge: View {
    let text: String
    let medal: Int
    var body: some View {
        Text(text).font(.caption.weight(.black)).foregroundStyle(Fomo.ink)
            .padding(.horizontal, 11).padding(.vertical, 4)
            .background(medal == 1 ? Fomo.yellow : medal == 2 ? Color(hex: 0xE5E9ED) : medal == 3 ? Color(hex: 0xE9BC91) : Fomo.peach)
            .clipShape(Capsule()).overlay { Capsule().stroke(Fomo.ink, lineWidth: 2) }
    }
}
