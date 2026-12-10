import SwiftUI

// 找隊友、找比賽共用的三個彈窗（外框見 Theme.swift 的 fomoModal）：看看這隊（TeamPeek.vue）、我要開隊（OpenTeamModal.vue＋OpenTeamForm.vue）、邀請同學（PeopleTab.vue 裡的 Modal）

/// 「看看這隊」彈窗的標題：標籤一排，下面是隊名
struct TeamPeekHead: View {
    let t: TeamCard
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 8) {
                if !t.category.isEmpty { Tag(text: S(t.category), tone: .yellow) }
                Tag(text: t.statusText, tone: statusTone(t.status))
                if t.competition.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
            }
            .mb(8)
            H2(t.title)
        }
    }
}

/// 隊伍卡片的彈窗：還不是成員的人點卡片先看這裡，可以直接申請（從隊伍牆到送出申請兩次點按）。隊長與成員點卡片是進隊伍頁。
struct TeamPeekForm: View {
    @EnvironmentObject var app: AppState
    let t: TeamCard
    let close: () -> Void
    let changed: () async -> Void
    @State private var members: [TeamMember]?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            subline.css(14, color: Fomo.muted).mb(10)
            if let intro = t.intro, !intro.isEmpty { Text(intro).css(16, lh: 1.75).mb(10) }
            H4(L("想找的人")).mt(4).mb(6)
            FlowLayout(spacing: 8) { ForEach(t.skills) { s in Tag(text: s.label, tone: s.mine == true ? .green : .cream, mark: s.required ? L("一定要會") : nil) } }
            H4(t.membersTitle).mt(16).mb(6)
            if let list = members {
                FlowLayout(spacing: 8) {
                    ForEach(list) { m in
                        HStack(alignment: .center, spacing: 8) {
                            AvatarDot(name: m.name, small: true)
                            VStack(alignment: .leading, spacing: 0) {
                                (Text(m.name).font(.px(13, 700)) + Text(m.isOwner ? L("（隊長）") : "")).css(13)
                                SubSmall(m.who)
                            }
                        }
                    }
                }
            } else { SubSmall(t.ownerLine).mb(10) }
            VStack(alignment: .leading, spacing: 0) { actions }
                .block().padding(.top, 16).ruleTop(Fomo.line, Fomo.thin).mt(18)
        }
        .task { members = (try? await app.api.get("/cases/\(t.id)", as: TeamDetail.self))?.members }     // 成員名單載不到時，仍顯示隊長
    }

    /// 比賽名稱（可以點）、報名截止、每週要投入幾小時
    private var subline: Text {
        var out = LinkText(S(t.competition.name), to: "/competitions/\(t.competition.id)", size: 14) + Text(" ")
        if let d = t.competition.applyDeadline {
            out = out + Text(F("· 報名截止 {0}（", Fmt.md(d)).trimmingCharacters(in: .whitespaces))
                + Text(Fmt.leftText(t.competition.daysLeft)).font(.px(14, t.urgent ? 800 : 400)).foregroundColor(t.urgent ? Fomo.orangeDark : Fomo.muted) + Text(L("）"))
        }
        if let h = t.hoursPerWeek { out = out + Text(F(" · 每週需要投入 {0} 小時", h)) }
        return out
    }

    @ViewBuilder private var actions: some View {
        if let p = t.my.pending {
            Text(L(p.direction == "INVITE" ? "隊長邀請你加入" : "申請送出了，等隊長回覆")).css(15, 800).mb(8)
            FlowLayout(spacing: 10) {
                Button(L("去聊聊")) { go("/messages?e=\(p.id)") }.buttonStyle(.fomo)
                if p.direction == "INVITE" {
                    Button(L("接受邀請")) { Task { await respond(p.id, "accept") } }.buttonStyle(.fomo(.white)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(p.id, "decline") } }.buttonStyle(.fomo(.white)).disabled(busy)
                } else {
                    ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請"), small: false) { Task { await respond(p.id, "withdraw") } }.disabled(busy)
                }
            }
        } else if t.status == "OPEN", let f = t.fit, f.passed {
            if !f.tags.isEmpty { FlowLayout(spacing: 8) { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } }.mb(10) }
            Text(L("想跟隊長說的話（選填）")).css(13, 800).mb(5)
            TextArea(text: $note, placeholder: L("例：我做過兩次提案簡報，週末都有空。"), limit: 300)
            FlowLayout(spacing: 10) {
                Button(L("申請加入")) { Task { await apply(f) } }.buttonStyle(.fomo).disabled(busy)
                Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white))
            }
            .mt(10)
            Hint(L("送出後會開一個和隊長的對話，可以先聊再決定。隊長 72 小時內沒回覆會自動失效。")).mt(4).mb(10)
        } else if t.status == "OPEN", let f = t.fit {
            Text(L("目前還不能申請這一隊")).css(15, 800).mb(6)
            BulletList(items: f.blocked.map { S($0) })
            (Text(L("技能是從個人頁的修課、證照、作品與得獎整理出來的。")) + LinkText(L("到個人頁補上經驗"), to: "/profile?tab=edit&sec=skills", size: 12, weight: 400)).css(12, color: Fomo.muted).mt(10)
            Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white)).mt(10)
        } else {
            Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white))
        }
    }

    /// 關掉彈窗再換頁
    private func go(_ link: String) { close(); Task { await app.open(link: link) } }

    private func apply(_ f: TeamCard.Fit) async {
        busy = true; defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await app.run {
            let e = try await app.api.post("/roles/\(f.roleId)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            app.notify(L("申請送出了，可以先和隊長聊聊"), .success)
            go("/messages?e=\(e.id)")
        }
    }
    private func respond(_ engagement: Int, _ what: String) async {
        busy = true; defer { busy = false }
        let ok = await app.run { _ = try await app.api.raw("POST", "/engagements/\(engagement)/\(what)", body: EmptyBody()) }
        guard ok else { return }
        app.notify(what == "accept" ? L("成為隊友了，隊伍群組已經加好") : what == "decline" ? L("已婉拒") : L("已取消"), .success)
        await changed()
        if what == "accept" { go("/teams/\(t.id)") } else { close() }
    }
}

/// 「＋ 我要開隊」的彈窗：先選比賽，再填開隊的欄位。從找比賽的卡片、比賽頁進來時已經帶好比賽。
struct OpenTeamForm: View {
    @EnvironmentObject var app: AppState
    var competitionId: Int? = nil
    let close: () -> Void
    @State private var options: [(c: Competition, mine: String?)] = []
    @State private var loaded = false
    @State private var picked = 0
    @State private var comp: Competition?
    @State private var draft: OpenTeamDraft?
    @State private var loading = false
    @State private var busy = false
    /// 每週時數與已經排掉的時數：打開彈窗時重新拿一次
    @State private var me: Me?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {                                                     // .field
                Text(L("先選一場比賽")).css(13, 800).mb(5)
                SelectBox(options: [(value: 0, label: L(!loaded ? "載入中…" : options.isEmpty ? "目前沒有可以開隊的比賽" : "選一場還能報名的比賽…"))] + options.map { (value: $0.c.id, label: $0.c.openOption(mine: $0.mine)) },
                          selection: $picked, label: L("先選一場比賽"), disabled: !loaded, off: Set(options.filter { $0.mine != nil }.map { $0.c.id }))
                    .onChange(of: picked) { _, id in Task { await pick(id) } }
                (Text(L("只列報名還沒截止、可以組隊的比賽。同一場比賽只能參加一隊。")) + LinkText(L("看全部比賽"), to: "/competitions", size: 12, weight: 400)).css(12, color: Fomo.muted).mt(4)
            }
            .mb(14)
            if loading { LoadingRow() }
            else if let c = comp, draft != nil {
                FlowLayout(spacing: 8) {
                    Tag(text: S(c.category), tone: .yellow); Tag(text: c.sizeTag, tone: .line)
                    if c.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
                    Tag(text: Fmt.leftText(c.daysLeft))
                }
                .mb(14)
                form(c)
            }
        }
        .task { await start() }
    }

    @ViewBuilder private func form(_ c: Competition) -> some View {
        let d = Binding(get: { draft ?? OpenTeamDraft(c) }, set: { draft = $0 })
        field(L("隊名")) {
            TextField("", text: d.title, prompt: Placeholder(L("例：太陽能小隊"))).fieldBox()
                .onChange(of: d.wrappedValue.title) { _, new in if new.count > 40 { draft?.title = String(new.prefix(40)) } }
        }
        sizeBox(c, d).mb(14)
        field(L("還缺幾人")) {
            FlowLayout(spacing: 10) {
                NumberField(value: d.need, range: d.wrappedValue.minNeed...max(d.wrappedValue.minNeed, d.wrappedValue.maxNeed), disabled: !d.wrappedValue.sizeReady).frame(width: 96)
                Hint(d.wrappedValue.needHint)
            }
        }
        field(L("每週需要投入幾小時")) {
            FlowLayout(spacing: 10) {
                NumberField(value: d.hoursPerWeek, range: 1...40).frame(width: 96)
                Hint(F("隊友每週要有這麼多時間才能加入。{0}", d.wrappedValue.hoursMine(me ?? app.me)))
            }
            let short = d.wrappedValue.hoursShort(me ?? app.me)
            if !short.isEmpty { Text(short).css(12, color: Fomo.red).mt(4).mb(10) }
        }
        skills(c, d)
        field(L("一句話介紹（選填）")) { TextArea(text: d.intro, placeholder: L("例：想認真打進決賽，每週固定討論一次。"), limit: 200) }
        Button(L("開隊")) { Task { await submit(c) } }.buttonStyle(.fomo(.primary, block: true)).disabled(busy || !d.wrappedValue.confirmed)
        Hint(F("報名截止日（{0}）會自動帶入。開隊後就會出現在「找隊友」，也會幫你開好隊伍群組。", Fmt.md(c.applyDeadline))).mt(10).mb(10)
    }

    /// .field：標題在上、內容在下，下面留 14
    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).css(13, 800).mb(5)
            content()
        }
        .block().mb(14)
    }

    /// fieldset.rule-box：每隊人數（以官方報名公告為準）。比賽資料有就帶出來；隊長對照公告後按「人數確認」才能開隊
    @ViewBuilder private func sizeBox(_ c: Competition, _ d: Binding<OpenTeamDraft>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !d.wrappedValue.editSize {
                FlowLayout(spacing: 10) {
                    Text(Fmt.teamSize(d.wrappedValue.sizeMin, d.wrappedValue.sizeMax)).css(15, 700)
                    official(c)
                    Button(L("和公告不一樣，我來改")) { draft?.editSize = true }.buttonStyle(.fomoTiny())
                }
            } else {
                if c.teamMin == nil || c.teamMax == nil {
                    Hint(L("這場比賽還沒有每隊人數的資料。請打開官方公告，把上下限填進來；系統會通知管理員補資料。")).mb(8)
                }
                FlowLayout(spacing: 10) {
                    Text(L("至少")).css(13, 800).mb(5)
                    OptionalNumberField(value: Binding(get: { d.wrappedValue.sizeMin }, set: { draft?.setSize(min: $0, max: draft?.sizeMax) }), range: 1...50).frame(width: 84)
                    Text(L("最多")).css(13, 800).mb(5)
                    OptionalNumberField(value: Binding(get: { d.wrappedValue.sizeMax }, set: { draft?.setSize(min: draft?.sizeMin, max: $0) }), range: 1...50).frame(width: 84)
                    Text(L("人")).css(13)
                    official(c)
                }
            }
            FlowLayout(spacing: 10) {
                Button(L(d.wrappedValue.confirmed ? "✓ 人數已確認" : "人數確認")) { draft?.confirmed.toggle() }
                    .buttonStyle(.fomo(d.wrappedValue.confirmed ? .white : .primary, small: true)).disabled(!d.wrappedValue.sizeReady)
                    .accessibilityAddTraits(d.wrappedValue.confirmed ? .isSelected : [])
                Hint(d.wrappedValue.sizeHint)
            }
            .mt(10)
        }
        .block()
        .padding(.horizontal, 14 + 2).padding(.bottom, 12 + 2).padding(.top, 12 + 12)
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Fomo.lineStrong, lineWidth: 2) }
        .overlay(alignment: .topLeading) {                                                                // legend：壓在框線上
            Text(L("每隊人數（以官方報名公告為準）")).css(15, 700).lineLimit(1).padding(.horizontal, 6).background(Fomo.card).offset(x: 14 + 2, y: -12)
        }
        .padding(.top, 12)
    }
    @ViewBuilder private func official(_ c: Competition) -> some View {
        if let url = c.link { Link(destination: url) { HStack(spacing: 6) { T("看官方公告"); Ico(name: "out", size: 14).inline() } }.buttonStyle(.fomoTiny()) }
    }

    /// 想找什麼樣的人：比賽需要的技能加上自己另外加的；再勾哪些一定要會
    @ViewBuilder private func skills(_ c: Competition, _ d: Binding<OpenTeamDraft>) -> some View {
        let all = app.meta?.skills ?? []
        let names = Dictionary(all.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }).merging(c.skills.map { ($0.skillId, $0.name) }, uniquingKeysWith: { _, b in b })
        let ids = c.skills.map { $0.skillId } + d.wrappedValue.extras
        field(L("想找什麼樣的人（至少選 1 項）")) {
            FlowLayout(spacing: 8) {
                ForEach(ids, id: \.self) { id in
                    PickChip(text: S(names[id] ?? String(id)), on: d.wrappedValue.picked.contains(id)) {
                        if let why = draft?.toggle(id) { app.notify(why, .error) }
                    }
                }
            }
            SelectBox(options: [(value: 0, label: L("＋ 其他技能…"))], selection: Binding(get: { 0 }, set: { addExtra($0) }),
                      groups: SkillGroups.of(all).map { g in (name: S(g.category), options: g.items.map { (value: $0.id, label: S($0.name)) }) }, label: L("加其他技能"), off: Set(ids))
                .mt(10)
        }
        if !d.wrappedValue.picked.isEmpty {
            field(L("哪些是一定要會的？（可不選）")) {
                FlowLayout(spacing: 8) {
                    ForEach(d.wrappedValue.picked, id: \.self) { id in
                        PickChip(text: S(names[id] ?? String(id)), on: d.wrappedValue.must.contains(id)) { draft?.toggleMust(id) }
                    }
                }
                Hint(L("勾了「一定要會」的技能，不會的同學就不能申請；沒勾的只影響推薦順序。")).mt(4)
            }
        }
    }

    private func addExtra(_ id: Int) {
        guard id > 0, var d = draft, !d.extras.contains(id), !(comp?.skills.contains { $0.skillId == id } ?? false) else { return }
        d.extras.append(id)
        if let why = d.toggle(id) { app.notify(why, .error) }
        draft = d
    }

    // MARK: 載入與送出

    private func start() async {
        if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
        me = try? await app.api.get("/me", as: Me.self)          // 每週時數與已經排掉的時數要用最新的；拿不到就用登入時的
        await app.run {
            async let list = app.api.get("/competitions?status=open", as: [Competition].self)
            async let mine = app.api.get("/cases/wall?mine=true", as: [TeamCard].self)
            let (all, my) = try await (list, mine)
            let titles = Dictionary(my.map { ($0.competition.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            options = all.filter { $0.canOpen }.sorted { ($0.daysLeft ?? 9999) < ($1.daysLeft ?? 9999) }.map { (c: $0, mine: titles[$0.id]) }
        }
        loaded = true
        if let id = competitionId ?? DevShots.value("open") {
            if picked == id { await pick(id) } else { picked = id }
        }
    }

    private func pick(_ id: Int) async {
        comp = nil; draft = nil
        guard id > 0 else { return }
        loading = true; defer { loading = false }
        await app.run {
            let c = try await app.api.get("/competitions/\(id)", as: Competition.self)
            if picked != id { return }
            var d = OpenTeamDraft(c)
            if DevShots.flag("filled") {                        // 畫面快照用：先填好一份，才看得到表單下半段
                d.title = DevShots.sampleTeam; d.confirmed = d.sizeReady; d.intro = DevShots.sampleIntro
                for s in c.skills.prefix(3) { _ = d.toggle(s.skillId) }
                if let first = d.picked.first { d.toggleMust(first) }
            }
            comp = c; draft = d
        }
    }

    private func submit(_ c: Competition) async {
        guard let d = draft else { return }
        if let why = d.problem { app.notify(why, .error); return }
        busy = true; defer { busy = false }
        await app.run {
            let team = try await app.api.post("/cases", d.body(competitionId: c.id), as: TeamDetail.self)
            app.notify(L("開隊成功，已經出現在「找隊友」"), .success)
            close()
            await app.open(link: "/teams/\(team.id)")
        }
    }
}

/// 邀請一位同學的彈窗：可以附一句話；送出後開一個兩個人的對話
struct InviteForm: View {
    @EnvironmentObject var app: AppState
    let name: String
    let intro: String
    let roleId: Int
    let userId: Int
    let close: () -> Void
    let done: () async -> Void
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Sub(intro).mb(10)
            Text(F("想跟 {0} 說的話（選填）", name)).css(13, 800).mb(5)
            TextArea(text: $note, placeholder: L("例：看到你會資料分析，想邀請你一起打這場比賽。"), limit: 300)
            FlowLayout(spacing: 10) {
                Button(L("送出邀請")) { Task { await send() } }.buttonStyle(.fomo).disabled(busy)
                Button(L("先不要"), action: close).buttonStyle(.fomo(.white))
            }
            .mt(12)
        }
    }

    private func send() async {
        busy = true; defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await app.run {
            _ = try await app.api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "INVITE", userId: userId, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            app.notify(F("邀請送出了，等 {0} 回覆", name), .success)
            close()
            await done()
        }
    }
}
