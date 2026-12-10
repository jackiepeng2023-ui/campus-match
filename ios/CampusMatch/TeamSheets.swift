import SwiftUI

/// 隊伍卡片的視窗：還不是成員的人點卡片先看這裡，可以直接申請（從隊伍牆到送出申請兩次點按）。隊長與成員點卡片是進隊伍頁。
struct TeamPeekSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let t: TeamCard
    let changed: () async -> Void
    @State private var members: [TeamMember]?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    FlowLayout(spacing: 6) {
                        if !t.category.isEmpty { Tag(text: S(t.category), tone: .yellow) }
                        Tag(text: t.statusText, tone: statusTone(t.status))
                        if t.competition.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
                    }
                    Text(t.title).font(.title2.weight(.black)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Button(action: { go("/competitions/\(t.competition.id)") }) { Text(S(t.competition.name)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).underline().multilineTextAlignment(.leading) }.buttonStyle(.plain)
                        Text(t.peekLine).font(.footnote).foregroundStyle(t.urgent ? Fomo.orangeDark : Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    if let intro = t.intro, !intro.isEmpty { Text(intro).font(.callout).foregroundStyle(Fomo.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
                    T("想找的人").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                    FlowLayout(spacing: 6) { ForEach(t.skills) { s in Tag(text: s.label, tone: s.mine == true ? .green : .cream, mark: s.required ? L("一定要會") : nil) } }
                    Text(t.membersTitle).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 4)
                    if let list = members {
                        ForEach(list) { m in
                            HStack(spacing: 8) {
                                AvatarView(name: m.name, size: 32, ring: true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.name + (m.isOwner ? L("（隊長）") : "")).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                                    Text(m.who).font(.caption).foregroundStyle(Fomo.muted)
                                }
                            }
                        }
                    } else { Text(t.ownerLine).font(.footnote).foregroundStyle(Fomo.muted) }
                    Rectangle().fill(Fomo.line).frame(height: 1.5).padding(.vertical, 2)
                    actions
                }
                .card()
            }
            .navigationTitle(L("看看這隊")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("關閉")) { dismiss() } } }
        }
        .task { members = (try? await app.api.get("/cases/\(t.id)", as: TeamDetail.self))?.members }     // 成員名單載不到時，仍顯示隊長
        .onChange(of: note) { _, new in if new.count > 300 { note = String(new.prefix(300)) } }
    }

    @ViewBuilder private var actions: some View {
        if let p = t.my.pending {
            Text(L(p.direction == "INVITE" ? "隊長邀請你加入" : "申請送出了，等隊長回覆")).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            Button(L("去聊聊")) { go("/messages?e=\(p.id)") }.buttonStyle(.fomo(.primary, block: true))
            HStack(spacing: 8) {
                if p.direction == "INVITE" {
                    Button(L("接受邀請")) { Task { await respond(p.id, "accept") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(p.id, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                } else {
                    ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請")) { Task { await respond(p.id, "withdraw") } }.disabled(busy)
                }
            }
        } else if t.status == "OPEN", let f = t.fit, f.passed {
            if !f.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } } }
            LabeledField(label: L("想跟隊長說的話（選填）")) {
                TextField(L("例：我做過兩次提案簡報，週末都有空。"), text: $note, axis: .vertical).lineLimit(3...6).padding(.vertical, 10).fieldBox()
            }
            Button(action: { Task { await apply(f) } }) { Text(busy ? L("處理中…") : L("申請加入")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
            Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white, block: true))
            T("送出後會開一個和隊長的對話，可以先聊再決定。隊長 72 小時內沒回覆會自動失效。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
        } else if t.status == "OPEN", let f = t.fit {
            T("目前還不能申請這一隊").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(f.blocked, id: \.self) { b in Text("• " + S(b)).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
            }
            T("技能是從個人頁的修課、證照、作品與得獎整理出來的。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(L("到個人頁補上經驗")) { go("/profile") }.buttonStyle(.fomo(.white, small: true))
                Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white, small: true))
            }
        } else {
            Button(L("開啟隊伍頁")) { go("/teams/\(t.id)") }.buttonStyle(.fomo(.white, block: true))
        }
    }

    /// 關掉視窗再換頁
    private func go(_ link: String) { dismiss(); Task { await app.open(link: link) } }

    private func apply(_ f: TeamCard.Fit) async {
        busy = true; defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await app.run {
            let e = try await app.api.post("/roles/\(f.roleId)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            app.notify(L("申請送出了，可以先和隊長聊聊"), .success)
            await changed()
            go("/messages?e=\(e.id)")
        }
    }
    private func respond(_ engagement: Int, _ what: String) async {
        busy = true; defer { busy = false }
        let ok = await app.run { _ = try await app.api.raw("POST", "/engagements/\(engagement)/\(what)", body: EmptyBody()) }
        await changed()
        guard ok else { return }
        app.notify(what == "accept" ? L("成為隊友了，隊伍群組已經加好") : what == "decline" ? L("已婉拒") : L("已取消"), .success)
        if what == "accept" { go("/teams/\(t.id)") } else { dismiss() }
    }
}

/// 「＋ 我要開隊」的視窗：先選比賽，再填開隊的欄位。從比賽頁進來時已經帶好比賽。
struct OpenTeamSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var competitionId: Int? = nil
    @State private var options: [(c: Competition, mine: String?)] = []
    @State private var loaded = false
    @State private var picked = 0
    @State private var comp: Competition?
    @State private var draft: OpenTeamDraft?
    @State private var loading = false
    @State private var busy = false
    @State private var error = ""
    /// 每週時數與已經排掉的時數：打開視窗時重新拿一次
    @State private var me: Me?

    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if competitionId == nil { picker }
                    if loading { LoadingRow() }
                    if let c = comp, draft != nil {
                        FlowLayout(spacing: 6) {
                            Tag(text: S(c.category), tone: .yellow); Tag(text: c.sizeTag, tone: .line)
                            if c.advisorRequired == true { Tag(text: L("需指導老師"), tone: .blue) }
                            if !Fmt.leftText(c.daysLeft).isEmpty { Tag(text: Fmt.leftText(c.daysLeft)) }
                        }
                        if competitionId != nil { Text(c.displayName).font(.title3.weight(.black)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
                        form(c)
                    }
                }
                .card()
            }
            .navigationTitle(L("我要開隊")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("先不要")) { dismiss() } } }
        }
        .task { await start() }
    }

    private var picker: some View {
        LabeledField(label: L("先選一場比賽"), hint: L("只列報名還沒截止、可以組隊的比賽。同一場比賽只能參加一隊。")) {
            Picker(L("先選一場比賽"), selection: $picked) {
                Text(L(!loaded ? "載入中…" : options.isEmpty ? "目前沒有可以開隊的比賽" : "選一場還能報名的比賽…")).tag(0)
                ForEach(options, id: \.c.id) { o in Text(o.c.openOption(mine: o.mine)).tag(o.c.id) }
            }
            .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            .disabled(!loaded)
            .onChange(of: picked) { _, id in Task { await pick(id) } }
        }
    }

    @ViewBuilder private func form(_ c: Competition) -> some View {
        let d = Binding(get: { draft ?? OpenTeamDraft(c) }, set: { draft = $0 })
        LabeledField(label: L("隊名")) {
            TextField(L("例：太陽能小隊"), text: d.title).fieldBox()
                .onChange(of: d.wrappedValue.title) { _, new in if new.count > 40 { draft?.title = String(new.prefix(40)) } }
        }
        sizeBox(c, d)
        LabeledField(label: L("還缺幾人"), hint: d.wrappedValue.needHint) {
            Stepper(value: d.need, in: d.wrappedValue.minNeed...max(d.wrappedValue.minNeed, d.wrappedValue.maxNeed)) {
                Text(F("{0} 人", d.wrappedValue.need)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            }
            .disabled(!d.wrappedValue.sizeReady).padding(.vertical, 4).fieldBox()
        }
        LabeledField(label: L("每週需要投入幾小時"), hint: F("隊友每週要有這麼多時間才能加入。{0}", d.wrappedValue.hoursMine(me ?? app.me))) {
            Stepper(value: d.hoursPerWeek, in: 1...40) { Text(F("{0} 小時", d.wrappedValue.hoursPerWeek)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
                .padding(.vertical, 4).fieldBox()
        }
        let short = d.wrappedValue.hoursShort(me ?? app.me)
        if !short.isEmpty { Text(short).font(.caption.weight(.heavy)).foregroundStyle(Fomo.red).fixedSize(horizontal: false, vertical: true) }
        skills(c, d)
        LabeledField(label: L("一句話介紹（選填）")) {
            TextField(L("例：想認真打進決賽，每週固定討論一次。"), text: d.intro, axis: .vertical).lineLimit(2...5).padding(.vertical, 10).fieldBox()
                .onChange(of: d.wrappedValue.intro) { _, new in if new.count > 200 { draft?.intro = String(new.prefix(200)) } }
        }
        if !error.isEmpty { Text(error).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
        Button(action: { Task { await submit(c) } }) { Text(busy ? L("處理中…") : L("開隊")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy || !d.wrappedValue.confirmed)
        Text(F("報名截止日（{0}）會自動帶入。開隊後就會出現在「找隊友」，也會幫你開好隊伍群組。", Fmt.md(c.applyDeadline))).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
    }

    /// 每隊人數（以官方報名公告為準）：比賽資料有就帶出來；隊長對照公告後按「人數確認」才能開隊
    @ViewBuilder private func sizeBox(_ c: Competition, _ d: Binding<OpenTeamDraft>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            T("每隊人數（以官方報名公告為準）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            if !d.wrappedValue.editSize {
                Text(Fmt.teamSize(d.wrappedValue.sizeMin, d.wrappedValue.sizeMax)).font(.headline.weight(.black)).foregroundStyle(Fomo.ink)
                FlowLayout(spacing: 8) {
                    if let url = c.link { Link(destination: url) { Label(L("看官方公告"), systemImage: "arrow.up.right.square") }.buttonStyle(.fomo(.white, small: true)) }
                    Button(L("和公告不一樣，我來改")) { draft?.editSize = true }.buttonStyle(.fomo(.white, small: true))
                }
            } else {
                if c.teamMin == nil || c.teamMax == nil {
                    T("這場比賽還沒有每隊人數的資料。請打開官方公告，把上下限填進來；系統會通知管理員補資料。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                }
                Stepper(value: Binding(get: { d.wrappedValue.sizeMin ?? 1 }, set: { draft?.setSize(min: $0, max: draft?.sizeMax) }), in: 1...50) {
                    Text(d.wrappedValue.sizeMin.map { F("至少 {0} 人", $0) } ?? L("至少") + P("：") + L("還沒填")).font(.subheadline).foregroundStyle(Fomo.ink)
                }
                Stepper(value: Binding(get: { d.wrappedValue.sizeMax ?? 1 }, set: { draft?.setSize(min: draft?.sizeMin, max: $0) }), in: 1...50) {
                    Text(d.wrappedValue.sizeMax.map { F("最多 {0} 人", $0) } ?? L("最多") + P("：") + L("還沒填")).font(.subheadline).foregroundStyle(Fomo.ink)
                }
                if let url = c.link { Link(destination: url) { Label(L("看官方公告"), systemImage: "arrow.up.right.square") }.buttonStyle(.fomo(.white, small: true)) }
            }
            Button(L(d.wrappedValue.confirmed ? "✓ 人數已確認" : "人數確認")) { draft?.confirmed.toggle() }
                .buttonStyle(.fomo(d.wrappedValue.confirmed ? .white : .primary, small: true)).disabled(!d.wrappedValue.sizeReady)
                .accessibilityAddTraits(d.wrappedValue.confirmed ? .isSelected : [])
            Text(d.wrappedValue.sizeHint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Fomo.lineStrong, lineWidth: 2) }
    }

    /// 想找什麼樣的人：比賽需要的技能加上自己另外加的；再勾哪些一定要會
    @ViewBuilder private func skills(_ c: Competition, _ d: Binding<OpenTeamDraft>) -> some View {
        let all = app.meta?.skills ?? []
        let names = Dictionary(all.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }).merging(c.skills.map { ($0.skillId, $0.name) }, uniquingKeysWith: { _, b in b })
        let ids = c.skills.map { $0.skillId } + d.wrappedValue.extras
        LabeledField(label: L("想找什麼樣的人（至少選 1 項）")) {
            FlowLayout(spacing: 8) {
                ForEach(ids, id: \.self) { id in
                    PickChip(text: S(names[id] ?? String(id)), on: d.wrappedValue.picked.contains(id)) {
                        if let why = draft?.toggle(id) { app.notify(why, .error) }
                    }
                }
            }
            Menu {
                ForEach(groups(all), id: \.category) { g in
                    Section(S(g.category)) {
                        ForEach(g.items) { s in Button(S(s.name)) { addExtra(s.id) }.disabled(ids.contains(s.id)) }
                    }
                }
            } label: { Label(L("其他技能…"), systemImage: "plus").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.horizontal, 14).frame(minHeight: 44).fieldBox() }
        }
        if !d.wrappedValue.picked.isEmpty {
            LabeledField(label: L("哪些是一定要會的？（可不選）"), hint: L("勾了「一定要會」的技能，不會的同學就不能申請；沒勾的只影響推薦順序。")) {
                FlowLayout(spacing: 8) {
                    ForEach(d.wrappedValue.picked, id: \.self) { id in
                        PickChip(text: S(names[id] ?? String(id)), on: d.wrappedValue.must.contains(id)) { draft?.toggleMust(id) }
                    }
                }
            }
        }
    }

    private func groups(_ all: [MetaSkill]) -> [(category: String, items: [MetaSkill])] {
        var order: [String] = [], by: [String: [MetaSkill]] = [:]
        for s in all { if by[s.category] == nil { order.append(s.category) }; by[s.category, default: []].append(s) }
        return order.map { ($0, by[$0] ?? []) }
    }
    private func addExtra(_ id: Int) {
        guard var d = draft, !d.extras.contains(id) else { return }
        d.extras.append(id)
        if let why = d.toggle(id) { app.notify(why, .error) }
        draft = d
    }

    // MARK: 載入與送出

    private func start() async {
        if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
        me = try? await app.api.get("/me", as: Me.self)          // 每週時數與已經排掉的時數要用最新的；拿不到就用登入時的
        if let id = competitionId { loaded = true; await pick(id); return }
        await app.run {
            async let list = app.api.get("/competitions?status=open", as: [Competition].self)
            async let mine = app.api.get("/cases/wall?mine=true", as: [TeamCard].self)
            let (all, my) = try await (list, mine)
            let titles = Dictionary(my.map { ($0.competition.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            options = all.filter { $0.canOpen }.sorted { ($0.daysLeft ?? 9999) < ($1.daysLeft ?? 9999) }.map { (c: $0, mine: titles[$0.id]) }
        }
        loaded = true
        if let want = DevShots.value("open") { picked = want }
    }

    private func pick(_ id: Int) async {
        comp = nil; draft = nil; error = ""
        guard id > 0 else { return }
        if let o = options.first(where: { $0.c.id == id }), let title = o.mine { error = F("你已經在「{0}」，同一場比賽只能參加一隊。", title); return }
        loading = true; defer { loading = false }
        await app.run {
            let c = try await app.api.get("/competitions/\(id)", as: Competition.self)
            if competitionId == nil && picked != id { return }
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
        if let why = d.problem { error = why; return }
        busy = true; defer { busy = false }
        do {
            let team = try await app.api.post("/cases", d.body(competitionId: c.id), as: TeamDetail.self)
            dismiss()
            app.notify(L("開隊成功，已經出現在「找隊友」"), .success)
            await app.open(link: "/teams/\(team.id)")
        } catch { if !error.isCancellation { self.error = error.localizedDescription } }
    }
}

/// 可以勾選的技能（開隊表單）：選了變黃底深框
struct PickChip: View {
    let text: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 14, weight: .bold))
                Text(text).font(.footnote.weight(.heavy))
            }
            .foregroundStyle(Fomo.ink).padding(.horizontal, 14).frame(minHeight: 44)
            .background(on ? Fomo.yellow : Fomo.card).clipShape(Capsule())
            .overlay { Capsule().stroke(on ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
