import SwiftUI

/// 找比賽：先選一場比賽，再開隊或找隊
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

    private func inStatus(_ c: Competition) -> Bool { status == "all" || (status == "closed" ? c.isClosed : !c.isClosed) }
    private var categories: [String] {
        var seen: [String] = []
        for c in all where inStatus(c) && !seen.contains(c.category) { seen.append(c.category) }
        return seen
    }
    /// 還能報名的排前面，快截止的在最上面；已截止的排後面，最近截止的在前
    private var shown: [Competition] {
        all.filter { inStatus($0) && (category.isEmpty || $0.category == category) && $0.matches(query) }.sorted { a, b in
            if a.isClosed != b.isClosed { return !a.isClosed }
            return a.isClosed ? (a.daysLeft ?? -9999) > (b.daysLeft ?? -9999) : (a.daysLeft ?? 9999) < (b.daysLeft ?? 9999)
        }
    }
    private var summary: String {
        let n = shown.count
        let head = status == "open" ? F("{0} 場還能報名的比賽", n) : status == "closed" ? F("{0} 場已截止的比賽", n) : F("{0} 場比賽", n)
        return [head, L(status == "closed" ? "最近截止的排前面" : "依報名截止日排序"), L("點卡片看規則、官方報名連結、正在找人的隊伍")].joined(separator: " · ")
    }

    var body: some View {
        PageScroll {
            PageHeader(title: L("找比賽"), lead: L("先選一場比賽，再開隊或找隊。報名在主辦單位的網站完成，日期與資格以官方公告為準。")) { Squirrel(pose: .cheer, size: 76) }
            TextField(L("搜尋比賽名稱、主辦單位、技能…"), text: $query).autocorrectionDisabled().textInputAutocapitalization(.never).fieldBox()
            Picker(L("報名狀態"), selection: $status) {
                Text(L("報名中")).tag("open"); Text(L("已截止")).tag("closed"); Text(L("全部")).tag("all")
            }
            .pickerStyle(.menu).tint(Fomo.ink).fieldBox()
            FlowLayout(spacing: 9) {
                FilterPill(text: L("全部"), on: category.isEmpty) { category = "" }
                ForEach(categories, id: \.self) { c in FilterPill(text: S(c), on: category == c) { category = category == c ? "" : c } }
            }
            if !loaded { LoadingRow() }
            else if shown.isEmpty {
                EmptyState(title: L("沒有符合條件的比賽"), note: L("換個關鍵字，或把分類改回「全部」。")) {
                    Button(L("看全部報名中的比賽")) { query = ""; category = ""; status = "open" }.buttonStyle(.fomo(.white, small: true))
                }
                .softCard()
            } else {
                Text(summary).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                Button(L("找不到比賽？投稿一場")) { app.showSubmit = true }.buttonStyle(.fomo(.white, small: true))
                LazyVStack(spacing: 14) {
                    ForEach(shown) { c in
                        CompetitionCardView(c: c, myTeam: mine[c.id], teams: counts[c.id] ?? 0, busy: wanting == c.id, want: { Task { await toggleWant(c) } }, open: { opening = OpenTarget(id: c.id) })
                    }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $opening) { o in OpenTeamSheet(competitionId: o.id) }
        .sheet(isPresented: $app.showSubmit) { SubmitCompetitionSheet(categories: categories) }
        .devOpen("submit", $app.showSubmit)
        .onChange(of: status) { _, _ in if !category.isEmpty && !categories.contains(category) { category = "" } }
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

/// 要替哪一場比賽開隊（「我要開隊」的視窗用）
struct OpenTarget: Identifiable { let id: Int }

/// 找比賽的一張卡片
struct CompetitionCardView: View {
    @EnvironmentObject var app: AppState
    let c: Competition
    let myTeam: TeamCard?
    let teams: Int
    let busy: Bool
    let want: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Tag(text: S(c.category), tone: .yellow)
                Spacer(minLength: 0)
                Tag(text: c.stateText, tone: c.isClosed ? .grey : c.applyDeadline != nil ? .green : .cream)
                WantButton(on: c.wanted == true, busy: busy, action: want)
            }
            Text(c.displayName).font(.title3.weight(.heavy)).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 2) {
                if let d = c.applyDeadline {
                    (Text(F("報名截止 {0}", Fmt.md(d)) + " · ") + Text(Fmt.leftText(c.daysLeft)).foregroundStyle(c.urgent ? Fomo.orangeDark : Fomo.muted).fontWeight(c.urgent ? .heavy : .regular))
                } else { T("報名日期未公告") }
                Text(c.sizeText)
            }
            .font(.footnote).foregroundStyle(Fomo.muted)
            FlowLayout(spacing: 6) {
                if c.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
                ForEach(c.skills.prefix(3)) { s in Tag(text: S(s.name)) }
            }
            if let t = myTeam { Tag(text: F("我的隊伍：{0}", t.title), tone: .peach) }
            else if teams > 0 { Text(F("{0} 隊正在找人", teams)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
            else { T(c.isClosed ? "報名已截止" : "還沒有隊伍").font(.caption).foregroundStyle(Fomo.muted) }
            HStack(alignment: .center, spacing: 8) {
                Spacer(minLength: 0)
                Button(L("看這場比賽")) { app.push(.competition(c.id)) }.buttonStyle(.fomo(.white, small: true))
                if let t = myTeam { Button(L("到我的隊伍")) { app.push(.team(t.id), on: .teams) }.buttonStyle(.fomo(.primary, small: true)) }
                else if c.canOpen { Button(L("我要開隊"), action: open).buttonStyle(.fomo(.primary, small: true)) }
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture { app.push(.competition(c.id)) }
    }
}

/// ☆ 想參加／★ 想參加
struct WantButton: View {
    let on: Bool
    let busy: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(on ? L("★ 想參加") : L("☆ 想參加")).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(on ? Fomo.yellow : Fomo.card).clipShape(Capsule())
                .overlay { Capsule().stroke(on ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain).disabled(busy).opacity(busy ? 0.6 : 1)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 比賽頁：規則、需要的能力、官方報名連結、正在找人的隊伍
struct CompetitionDetailView: View {
    @EnvironmentObject var app: AppState
    let id: Int
    @State private var c: Competition?
    @State private var teams: [TeamCard] = []
    @State private var busy = false
    @State private var applying: TeamCard?
    @State private var opening = false

    var body: some View {
        PageScroll {
            if let c = c {
                info(c)
                teamList(c)
                if !c.isClosed { teacherCard(c) }
                side(c)
            } else { LoadingRow() }
        }
        .navigationTitle(c?.displayName ?? L("找比賽")).navigationBarTitleDisplayMode(.inline)
        .task { await load(); if let t = DevShots.value("apply") { applying = teams.first { $0.id == t } } }
        .refreshable { await load() }
        .sheet(item: $applying) { t in ApplySheet(team: t) { await load() } }
        .sheet(isPresented: $opening, onDismiss: { Task { await load() } }) { OpenTeamSheet(competitionId: id) }
        .devOpen("open", $opening)
    }

    @ViewBuilder private func info(_ c: Competition) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 6) { Tag(text: S(c.category), tone: .yellow); Tag(text: L(Labels.level[c.level] ?? c.level)) }
            Text(c.displayName).font(.title.weight(.black)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            if !c.shortName.isEmpty && c.shortName != c.name { Text(c.name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
            if let o = c.organizer, !o.isEmpty { Text(o).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            if let d = c.description, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(Fomo.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
            T("這場比賽需要的能力").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 4)
            FlowLayout(spacing: 6) {
                ForEach(c.skills) { s in Tag(text: (c.have.contains(s.skillId) ? "✓ " : "") + S(s.name), tone: c.have.contains(s.skillId) ? .green : .cream) }
            }
            Text(c.haveText).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let w = c.warningText { Text(w).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Tile(key: L("報名截止"), value: c.applyDeadline.map { Fmt.md($0) } ?? L("未公告"), note: Fmt.leftText(c.daysLeft), urgent: c.urgent)
                Tile(key: L("每隊人數"), value: Fmt.teamSize(c.teamMin, c.teamMax), note: c.sizeNote)
                Tile(key: L("指導老師"), value: c.advisorText, note: c.eventText)
            }
            if let url = c.link {
                Link(destination: url) { Label(L("官方網站與報名"), systemImage: "arrow.up.right.square") }.buttonStyle(.fomo(.white, block: true))
            }
            Button(action: { Task { await toggleWant(c) } }) { Text(c.wanted == true ? L("★ 已加入想參加的比賽（按一下移除）") : L("☆ 想參加這場比賽")) }
                .buttonStyle(.fomo(c.wanted == true ? .white : .primary, block: true)).disabled(busy)
            T("加入之後，個人頁的「成長方向」會先列這場比賽還缺哪些技能。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            Text(c.checkedText).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let a = c.attribution, !a.isEmpty { Text(Fmt.linked(a)).font(.caption).foregroundStyle(Fomo.muted).tint(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
        }
        .card()
    }

    @ViewBuilder private func teamList(_ c: Competition) -> some View {
        HStack(spacing: 10) {
            T("正在找人的隊伍").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
            Tag(text: F("{0} 隊", teams.count))
        }
        if teams.isEmpty {
            EmptyState(title: L("這場比賽還沒有隊伍在找人"), note: c.canOpen && c.myTeam == nil ? L("你可以當第一隊：按下面的「我要開隊」。") : "", pose: nil).softCard()
        }
        ForEach(teams) { t in
            TeamListRow(t: t, hasTeam: c.myTeam != nil) { applying = t }
        }
    }

    @ViewBuilder private func teacherCard(_ c: Competition) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            T(c.advisorRequired == true ? "這場比賽需要指導老師" : "想找老師指導？").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            T("「找老師」會把全部老師依這場比賽需要的能力排好。老師不是平台使用者，要自己從系所網頁聯絡。").font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            Button(L("找專長相符的老師")) { Task { await app.open(link: "/teachers?competition=\(c.id)") } }.buttonStyle(.fomo(.white, small: true))
        }
        .softCard()
    }

    @ViewBuilder private func side(_ c: Competition) -> some View {
        if let mine = c.myTeam {
            VStack(alignment: .leading, spacing: 8) {
                T("你已經有隊了").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                Text(F("同一場比賽只能參加一隊。你在「{0}」（{1}）。", mine.title, Labels.statusName(mine.status))).font(.subheadline).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                Button(L("到我的隊伍")) { app.push(.team(mine.id), on: .teams) }.buttonStyle(.fomo(.primary, block: true))
            }
            .card()
        } else if c.canOpen {
            VStack(alignment: .leading, spacing: 8) {
                T("我要開隊").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                T("填隊名、要找幾個人和需要的技能，隊伍就會出現在「找隊友」，可以開始邀請同學。").font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                Button(action: { opening = true }) { Label(L("我要開隊"), systemImage: "plus") }.buttonStyle(.fomo(.primary, block: true))
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(c.cannotOpen.title).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Text(c.cannotOpen.note).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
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
}

/// 比賽頁裡的一支隊伍：隊名、隊長、人數、想找的技能、可以做的事
struct TeamListRow: View {
    @EnvironmentObject var app: AppState
    let t: TeamCard
    /// 我在這場比賽已經有隊了
    let hasTeam: Bool
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t.title).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            Text(t.ownerLine + " · " + t.countLine).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let intro = t.intro, !intro.isEmpty { Text(intro).font(.subheadline).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
            FlowLayout(spacing: 6) {
                ForEach(t.skills) { s in Tag(text: S(s.name), mark: s.required ? L("必") : nil) }
                if let f = t.fit, f.passed { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } }
            }
            HStack {
                Spacer(minLength: 0)
                if t.my.isOwner || t.my.isMember { Button(L("我的隊伍")) { app.push(.team(t.id), on: .teams) }.buttonStyle(.fomo(.white, small: true)) }
                else if let p = t.my.pending { Button(t.pendingText ?? "") { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.white, small: true)) }
                else if let f = t.fit, f.passed, !hasTeam { Button(L("申請加入"), action: apply).buttonStyle(.fomo(.primary, small: true)) }
                else if hasTeam { T("你已經有隊了").font(.caption).foregroundStyle(Fomo.muted) }
                else if let f = t.fit, let why = f.blocked.first { Text(S(why)).font(.caption).foregroundStyle(Fomo.muted).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .softCard()
    }
}

/// 申請加入一支隊伍：可以附一句話；送出後開一個和隊長的對話
struct ApplySheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let team: TeamCard
    let done: () async -> Void
    @State private var note = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    Text(team.title).font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                    Text(team.ownerLine + " · " + team.countLine).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    LabeledField(label: L("想跟隊長說的話（選填）"), hint: L("送出後會開一個和隊長的對話，可以先聊再決定。")) {
                        TextField(L("例：我做過兩次提案簡報，週末都有空。"), text: $note, axis: .vertical).lineLimit(3...6).padding(.vertical, 10).fieldBox()
                    }
                    if !error.isEmpty { Text(error).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
                    Button(action: { Task { await send() } }) { Text(busy ? L("處理中…") : L("送出申請")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
                }
                .card()
            }
            .navigationTitle(L("申請加入")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("先不要")) { dismiss() } } }
        }
        .onChange(of: note) { _, new in if new.count > 300 { note = String(new.prefix(300)) } }
    }

    private func send() async {
        guard let role = team.fit?.roleId ?? team.roles.first?.id else { return }
        busy = true; defer { busy = false }
        do {
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let e = try await app.api.post("/roles/\(role)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            dismiss()
            app.notify(L("申請送出了，可以先和隊長聊聊"), .success)
            await done()
            await app.open(link: "/messages?e=\(e.id)")
        } catch { if !error.isCancellation { self.error = error.localizedDescription } }
    }
}
