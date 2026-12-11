import SwiftUI

/// 會改變隊伍狀態的動作先問一次，直接寫在畫面上（ConfirmButton.vue）：按下去原地換成「問句＋確定的那顆＋先不要」
struct ConfirmButton: View {
    let title: String
    let question: String
    let yes: String
    var danger = false
    var kind: FomoButtonStyle.Kind = .white
    var small = true
    /// 佔滿分到的寬度（報名追蹤那一排按鈕）
    var block = false
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        if asking {
            FlowLayout(spacing: 8) {
                Para(question, 13, 800)
                Button(yes) { asking = false; action() }.buttonStyle(.fomo(danger ? .danger : .primary, small: true))
                Button(L("先不要")) { asking = false }.buttonStyle(.fomo(.white, small: true))
            }
        } else {
            Button(title) { asking = true }.buttonStyle(.fomo(kind, small: small, block: block))
        }
    }
}

/// 一個人的一列：圓形頭像、名字（點了看履歷）、系級，右邊放按鈕（放不下就換到下一列）
struct PersonRow<Trailing: View>: View {
    @EnvironmentObject var app: AppState
    let userId: Int
    let name: String
    let line: String
    var badge: String? = nil
    /// .avatar.sm（30）
    var small = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        FlowLayout(spacing: 10, between: true) {
            HStack(alignment: .center, spacing: 10) {
                AvatarDot(name: name, small: small)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Button(action: { app.push(.resume(userId)) }) { Para(name, 15, 800).underline() }.buttonStyle(.plain)
                        if let b = badge { Tag(text: b, tone: .yellow) }
                    }
                    SubSmall(line)
                }
            }
            trailing()
        }
    }
}

/// 隊伍頁（Team.vue）：這支隊伍在找誰、成員、報名追蹤；隊長多了申請與邀請、推薦的隊友、隊伍管理
struct TeamView: View {
    @EnvironmentObject var app: AppState
    let id: Int
    @State private var t: TeamDetail?
    @State private var fit: TeamCard.Fit?
    @State private var rec: [Recommendations.Person]?
    @State private var busy = false
    @State private var note = ""
    @State private var more = false
    /// 正在寫邀請的那一位（表單直接展開在那一列下面）
    @State private var inviting: Int?
    @State private var need = 0
    @State private var hours = 4

    var body: some View {
        PageScroll {
            if let t = t {
                Crumb(parent: L("找隊友"), current: t.title) { app.back() }
                head(t)
                if t.isMember && t.active { RegistrationTrackView(team: t, plain: true) { self.t = $0 }.mt(22) }
                VStack(alignment: .leading, spacing: 18) {                                                // .grid.grid-2（手機一欄）
                    members(t)
                    if t.isOwner {
                        if !t.applications.isEmpty { applications(t) }
                        if !t.invites.isEmpty { invites(t) }
                        if t.status == "OPEN" { recommended(t) }
                        if ["OPEN", "FORMED"].contains(t.status) { manage(t) }
                        // 隊長這一欄（div.stack）在網頁上一定有，裡面沒有東西時還是佔了格線的一格：成員名單下面多 18 的間距
                        if t.applications.isEmpty && t.invites.isEmpty && !["OPEN", "FORMED"].contains(t.status) { Color.clear.frame(height: 0) }
                    }
                }
                .mt(22)
            } else { LoadingRow() }
        }
        .task { await load(first: true) }
        .task {
            // 有人申請、接受、退出時，畫面跟著更新
            for await event in app.events() {
                switch event {
                case .push(let ev) where (ev.type == "team.updated" || ev.type == "engagement.updated") && ev.caseId == id: await load()
                case .resync: await load()
                default: break
                }
            }
        }
        .refreshable { await load() }
    }

    // MARK: 最上面：這支隊伍、我可以做什麼

    @ViewBuilder private func head(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 8) {
                    if let c = t.competitionCategory, !c.isEmpty { Tag(text: S(c), tone: .yellow) }
                    Tag(text: t.statusText, tone: statusTone(t.status))
                    if t.rosterLocked == true { Tag(text: L("名單鎖定"), tone: .grey) }
                    if t.isOwner { Tag(text: L("我是隊長"), tone: .peach) } else if t.isMember { Tag(text: L("我的隊伍"), tone: .peach) }
                }
                H1(t.title).mt(12).mb(6)
                subline(t).css(14, color: Fomo.muted).mb(10)
                if !t.description.isEmpty { Para(t.description, 16, lh: 1.75).mb(10) }
                H4(L("想找的人")).mt(4).mb(6)
                FlowLayout(spacing: 8) { ForEach(t.skills) { s in Tag(text: s.label, mark: s.isRequired ? L("一定要會") : nil) } }
            }
            VStack(alignment: .leading, spacing: 0) { actions(t) }
                .frame(maxWidth: 330, alignment: .leading)                                                // 網頁這一欄寫的是 flex: 0 1 330px：最寬 330，手機上比卡片裡面窄 4
        }
        .card()
    }
    /// 標題下面那一行：比賽名稱（可以點）、隊長、人數、每週時數、報名截止
    private func subline(_ t: TeamDetail) -> Text {
        var out = Text("")
        if let name = t.competitionName, let link = t.competitionLink { out = out + LinkText(S(name), to: link, size: 14) + Text(" ") }
        out = out + Text(F("· 隊長 {0}（{1}）· 目前 {2}／{3} 人", t.ownerName, S(t.ownerDepartment), t.members.count, t.teamSize).trimmingCharacters(in: .whitespaces))
        if let h = t.hoursPerWeek { out = out + Text(F(" · 每週 {0} 小時", h)) }
        if let d = t.competitionDeadline {
            out = out + Text(F(" · 報名截止 {0}（", Fmt.md(d))) + Text(Fmt.leftText(t.daysLeft)).font(.px(14, t.urgent ? 800 : 400)).foregroundColor(t.urgent ? Fomo.orangeDark : Fomo.muted) + Text(L("）"))
        }
        return out
    }

    @ViewBuilder private func actions(_ t: TeamDetail) -> some View {
        if t.isMember {
            if t.active {
                Button(action: { Task { await openGroup() } }) { HStack(spacing: 6) { Ico(name: "chat").inline(); T("進入隊伍群組") } }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
            }
            if t.pendingReviews > 0 { Button(F("給隊友回饋（{0} 位）", t.pendingReviews)) { app.push(.review(t.id)) }.buttonStyle(.fomo(.primary, block: true)).mt(t.active ? 12 : 0) }
            if !t.active { SubSmall(t.endedText).mt(10).mb(10) }
        } else if let p = t.pending {
            Para(p.headline, 15, 800).mb(8)
            SubSmall(p.dueText).mb(10)
            Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.primary, block: true))
            FlowLayout(spacing: 10) {
                if p.direction == "INVITE" {
                    Button(L("接受邀請")) { Task { await respond(p.id, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(p.id, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                } else {
                    ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請")) { Task { await respond(p.id, "withdraw") } }.disabled(busy)
                }
            }
            .mt(12)
        } else if t.status == "OPEN" {
            if let f = fit, f.passed {
                if !f.tags.isEmpty { FlowLayout(spacing: 8) { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } }.mb(10) }
                Para(L("想跟隊長說的話（選填）"), 13, 800).mb(5)
                TextArea(text: $note, placeholder: L("例：我做過兩次提案簡報，週末都有空。"), limit: 300).accessibilityIdentifier("apply-note")
                Button(L("申請加入")) { Task { await apply(f) } }.buttonStyle(.fomo(.primary, block: true)).disabled(busy).mt(10)
                Hint(L("送出後會開一個和隊長的對話，可以先聊再決定。隊長 72 小時內沒回覆會自動失效。")).mt(4).mb(10)
            } else if let f = fit {
                Para(L("目前還不能申請這一隊"), 15, 800).mb(6)
                BulletList(items: f.blocked.map { S($0) })
                HintLink(L("技能是從個人頁的修課、證照、作品與得獎整理出來的。"), L("到個人頁補上經驗"), to: "/profile?tab=edit&sec=skills").mt(10).mb(10)
            }
        } else {
            SubSmall(t.endedText.isEmpty ? L("這支隊伍已經不在招募。") : t.endedText).mb(10)
        }
    }

    // MARK: 成員

    @ViewBuilder private func members(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                H3(t.membersTitle)
                if t.isMember && !t.isOwner && t.canChange {
                    ConfirmButton(title: L("退出隊伍"), question: L("確定要退出這支隊伍嗎？"), yes: L("退出隊伍"), danger: true) { Task { await leave() } }.disabled(busy)
                }
            }
            ForEach(t.members) { m in
                PersonRow(userId: m.userId, name: m.name, line: m.who, badge: m.isOwner ? L("隊長") : nil) {
                    if t.isOwner && !m.isOwner && t.canChange {
                        ConfirmButton(title: L("請離"), question: F("要請 {0} 離開隊伍嗎？", m.name), yes: L("請離"), danger: true) { Task { await remove(m) } }.disabled(busy)
                    }
                }
                .block().padding(.vertical, 10).ruleTop().mt(10)
            }
            if t.rosterLocked == true { Hint(L("已經報名，名單鎖定。")).mt(10).mb(10) }
        }
        .softCard()
    }

    // MARK: 隊長：申請、邀請、推薦、管理

    @ViewBuilder private func applications(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            H3(F("等你回覆的申請（{0}）", t.applications.count)).mb(8)
            ForEach(t.applications) { e in
                VStack(alignment: .leading, spacing: 0) {
                    PersonRow(userId: e.userId, name: e.name, line: e.applicationLine, small: true) {
                        FlowLayout(spacing: 10) {
                            Button(L("接受")) { Task { await respond(e.id, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                            Button(L("婉拒")) { Task { await respond(e.id, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                            Button(L("聊聊")) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                        }
                    }
                    if let m = e.message, !m.isEmpty {
                        Para(m, 13).block().padding(.horizontal, 12).padding(.vertical, 8).background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 12)).mt(8)
                    }
                }
                .block().padding(.vertical, 10).ruleTop()
            }
        }
        .softCard()
    }

    @ViewBuilder private func invites(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            H3(F("邀請中，等對方回覆（{0}）", t.invites.count)).mb(8)
            ForEach(t.invites) { e in
                PersonRow(userId: e.userId, name: e.name, line: e.inviteLine, small: true) {
                    FlowLayout(spacing: 10) {
                        Button(L("聊聊")) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                        ConfirmButton(title: L("取消邀請"), question: L("要取消這筆邀請嗎？"), yes: L("取消邀請")) { Task { await respond(e.id, "withdraw") } }.disabled(busy)
                    }
                }
                .block().padding(.vertical, 10).ruleTop()
            }
        }
        .softCard()
    }

    @ViewBuilder private func recommended(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                H3(L("推薦的隊友"))
                SubSmall(F("還能邀請 {0} 人", t.invitable))
            }
            SubSmall(L("符合「一定要會」的技能、每週時數還夠的同學，最適合的排前面。")).mt(6)
            SubSmall(t.inviteHint).mt(4)
            if let list = rec {
                if list.isEmpty { Para(L("目前沒有符合條件的同學。可以把「一定要會」的技能放寬，或等同學來申請。"), 15, color: Fomo.muted).multilineTextAlignment(.center).block(.center).padding(.vertical, 30).padding(.horizontal, 12) }
                ForEach(list.prefix(more ? 20 : 6)) { p in
                    VStack(alignment: .leading, spacing: 0) {
                        PersonRow(userId: p.userId, name: p.name, line: p.who, small: true) {
                            if inviting != p.userId { Button(L("邀請")) { inviting = p.userId; note = "" }.buttonStyle(.fomo(.white, small: true)).disabled(busy || t.invitable <= 0) }
                        }
                        FlowLayout(spacing: 8) { ForEach(p.plainTags, id: \.text) { g in Tag(text: g.text, tone: g.green ? .green : .cream) } }.mt(8)
                        if inviting == p.userId {
                            VStack(alignment: .leading, spacing: 0) {
                                Para(F("想跟 {0} 說的話（選填）", p.name), 13, 800).mb(5)
                                TextArea(text: $note, placeholder: L("例：看到你會資料分析，想邀請你一起打這場比賽。"), limit: 300).accessibilityIdentifier("invite-note")
                                FlowLayout(spacing: 10) {
                                    Button(L("送出邀請")) { Task { await invite(p, team: t) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                                    Button(L("先不要")) { inviting = nil }.buttonStyle(.fomo(.white, small: true))
                                }
                                .mt(8)
                            }
                            .mt(10)
                        }
                    }
                    .block().padding(.vertical, 10).ruleTop().mt(10)
                }
                if list.count > 6 && !more { Button(F("看更多（還有 {0} 位）", list.count - 6)) { more = true }.buttonStyle(.fomo(.white, small: true, block: true)).mt(12) }
            } else { Para(L("整理中…"), 15, color: Fomo.muted).block(.center).padding(.vertical, 30) }
            Button(L("到「找同學」看全部、用技能篩選")) { Task { await app.open(link: "/teams?tab=people") } }.buttonStyle(.fomo(.white, small: true, block: true)).mt(12)
        }
        .softCard()
    }

    @ViewBuilder private func manage(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            H3(L("隊伍管理")).mb(8)
            FlowLayout(spacing: 10) {
                if t.status == "OPEN" {
                    ConfirmButton(title: L("人夠了，提前成隊"), question: L("用目前的名單成隊？還在等回覆的申請與邀請會一併結束。"), yes: L("確認成隊")) {
                        Task { await act("form", L("成隊了，下一步是到比賽官網報名")) }
                    }.disabled(busy)
                }
                ConfirmButton(title: L("解散隊伍"), question: L("解散後不能復原，隊友會收到通知。"), yes: L("解散隊伍"), danger: true) { Task { await act("cancel", L("隊伍已解散")) } }.disabled(busy)
            }
            Hint(t.manageHint).mt(10)
            if t.canChange {
                FlowLayout(spacing: 10, bottom: true) {                                                 // #recruit-form：兩欄加一顆按鈕，對齊下緣；放不下就換列（欄位的寬度跟著標題，標題不換行）
                    VStack(alignment: .leading, spacing: 0) { Text(L("還缺幾人")).css(13, 800).nowrap().mb(5); NumberField(value: $need, range: 0...max(0, t.needMax)).frame(width: 96) }
                    VStack(alignment: .leading, spacing: 0) { Text(L("每週需要幾小時")).css(13, 800).nowrap().mb(5); NumberField(value: $hours, range: 1...40).frame(width: 96) }
                    Button(L("儲存調整")) { Task { await saveRecruit(t) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || (need == t.need && hours == (t.hoursPerWeek ?? hours)))
                }
                .mt(14)
                Hint(t.recruitHint).mt(8)
            }
            Color.clear.frame(height: 10)
        }
        .softCard()
    }

    // MARK: 載入與動作

    private func load(first: Bool = false) async {
        do {
            let team = try await app.api.get("/cases/\(id)", as: TeamDetail.self)
            t = team; need = team.need; hours = team.hoursPerWeek ?? 4
            if !team.isMember && team.status == "OPEN", let c = team.competitionId {
                fit = (try? await app.api.get("/cases/wall?competitionId=\(c)", as: [TeamCard].self))?.first { $0.id == id }?.fit
            } else { fit = nil }
            if team.isOwner && team.status == "OPEN", let role = team.roles.first {
                rec = (try? await app.api.get("/roles/\(role.id)/recommendations", as: Recommendations.self))?.recommended ?? []
            }
        } catch {
            if error.isCancellation { return }
            app.fail(error)
            if first && t == nil { app.popToRoot(.teams) }
        }
    }

    /// 統一處理會改變隊伍的動作：成功跳一行訊息，失敗跳錯誤；不管成功失敗都重新載入
    /// （同意時對方可能已經不能加入：名額滿了、加入了同場的別隊、每週時數排滿，那一筆會自動結束）
    private func guarded(_ done: String?, reload: Bool = true, _ work: () async throws -> Void) async {
        busy = true; defer { busy = false }
        let ok = await app.run(work)
        if ok, let d = done { app.notify(d, .success) }
        if reload { await load() }
    }

    private func respond(_ engagement: Int, _ what: String) async {
        let done = what == "accept" ? L("成為隊友了") : what == "decline" ? L("已婉拒") : L("已取消")
        await guarded(done) { _ = try await app.api.raw("POST", "/engagements/\(engagement)/\(what)", body: EmptyBody()) }
    }
    private func act(_ what: String, _ done: String) async {
        await guarded(done) { t = try await app.api.post("/cases/\(id)/\(what)", as: TeamDetail.self) }
    }
    private func saveRecruit(_ team: TeamDetail) async {
        let body = RecruitBody(need: need != team.need ? need : nil, hoursPerWeek: hours != team.hoursPerWeek ? hours : nil)
        await guarded(L("招募已調整")) { t = try await app.api.put("/cases/\(id)/recruit", body, as: TeamDetail.self) }
    }
    private func remove(_ m: TeamMember) async {
        await guarded(F("{0} 已離開隊伍", m.name)) { t = try await app.api.delete("/cases/\(id)/members/\(m.userId)", as: TeamDetail.self) }
    }
    private func leave() async {
        busy = true; defer { busy = false }
        let ok = await app.run { _ = try await app.api.post("/cases/\(id)/leave", as: LeaveResult.self) }
        if ok { app.notify(L("已退出隊伍"), .success); app.popToRoot(.teams) }
    }
    private func apply(_ f: TeamCard.Fit) async {
        busy = true; defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await app.run {
            let e = try await app.api.post("/roles/\(f.roleId)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            app.notify(L("申請送出了，可以先和隊長聊聊"), .success)
            await app.open(link: "/messages?e=\(e.id)")
        }
    }
    private func invite(_ p: Recommendations.Person, team: TeamDetail) async {
        guard let role = team.roles.first else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await guarded(L("邀請送出了")) {
            _ = try await app.api.post("/roles/\(role.id)/engagements", EngagementBody(direction: "INVITE", userId: p.userId, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            inviting = nil
        }
    }
    private func openGroup() async {
        busy = true; defer { busy = false }
        await app.run {
            let ref = try await app.api.get("/cases/\(id)/conversation", as: ConversationRef.self)
            await app.open(link: "/messages/\(ref.conversationId)")
        }
    }
}

/// ul.tight：前面有圓點的清單（不能申請的原因）
struct BulletList: View {
    let items: [String]
    var size: CGFloat = 14
    var color: Color = Fomo.ink
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, b in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("•").font(.px(size)).foregroundStyle(color).frame(width: 18, alignment: .center)
                    Text(b).css(size, color: color)                                                           // 這裡要和前面的圓點對齊基線，留著 Text
                }
            }
        }
        .block()
    }
}

/// 報名追蹤（RegistrationTrack.vue）：隊伍頁與隊伍群組共用。報名本身在主辦單位網站完成，這裡只記錄隊長說「報好了」。
/// 隊伍群組裡先收成一行，留位置給訊息；隊伍頁（plain）一律展開。
struct RegistrationTrackView: View {
    @EnvironmentObject var app: AppState
    let team: TeamDetail
    var plain = false
    let changed: (TeamDetail) -> Void
    @State private var open = false
    @State private var busy = false
    @State private var sizing = false
    @State private var lo: Int?
    @State private var hi: Int?

    var body: some View {
        Group {
            if plain || open { full.padding(12 + (plain ? Fomo.thin : 0)) } else { folded.padding(.vertical, 8).padding(.horizontal, 18) }
        }
        .block()
        .background(Fomo.cream)
        .clipShape(RoundedRectangle(cornerRadius: plain ? 16 : 0))
        .overlay { if plain { RoundedRectangle(cornerRadius: 16).strokeBorder(Fomo.line, lineWidth: Fomo.thin) } }
        .ruleBottom(Fomo.line, plain ? 0 : Fomo.thin)
        .devOpen("track", $open)
    }

    private var folded: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(L("報名追蹤")).css(13, 800).nowrap()
            Para(team.trackFolded, 13, team.trackUrgent ? 800 : 400, color: team.trackUrgent ? Fomo.orangeDark : Fomo.ink)
            Spacer(minLength: 0)
            Button(L("展開")) { open = true }.buttonStyle(.fomoTiny())
        }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 第一列：.with-art，右上角是「收起來」（隊伍群組才有）。展開之後這一區可能比畫面高、要在區內捲動，按鈕放最上面才隨時按得到，位置也和收起時的「展開」相同
            FlowLayout(spacing: 26, lineSpacing: 14, centered: false, pushLast: !plain) {
                HStack(alignment: .center, spacing: 16) {                                                 // .with-art
                    if team.registeredAt != nil { Squirrel(pose: .cheer, size: 68) }
                    VStack(alignment: .leading, spacing: 0) {
                        Para(L("報名追蹤"), 13, 800)
                        Text(team.trackHeadline).css(26, 900, lh: 1.2, tracking: -1)
                        SubSmall(team.trackDeadline)
                    }
                }
                if !plain { Button(L("收起來")) { open = false }.buttonStyle(.fomoTiny()) }
            }
            VStack(alignment: .leading, spacing: 6) {                                                     // ul.checks
                row(team.rowSize) { EmptyView() }
                row(team.rowAdvisor, link: team.showFindTeacher ? (L("去找老師"), "/teachers?competition=\(team.competitionId ?? 0)") : nil, below: team.canTickAdvisor ? 5 : 0) {
                    if team.canTickAdvisor {
                        Button(action: { Task { await setAdvisor(team.advisorFoundAt == nil) } }) {
                            HStack(spacing: 8) { CheckMark(on: team.advisorFoundAt != nil, accent: Fomo.green); Para(L("已找到指導老師"), 13, 700) }       // 這一顆是 <label>：字級 13（label 的），不是這一列的 14
                                .padding(.horizontal, 12 + Fomo.thin).frame(minHeight: 44)
                                .background(Fomo.card).clipShape(Capsule()).overlay { Capsule().strokeBorder(Fomo.ink, lineWidth: Fomo.thin) }
                        }
                        .buttonStyle(.plain).disabled(busy).padding(.leading, 8)
                        .accessibilityAddTraits(team.advisorFoundAt != nil ? .isSelected : [])
                    }
                }
                row(team.rowRegistered) { EmptyView() }
            }
            // .acts：每顆按鈕平分一列，同一列的按鈕一樣高（英文介面有的按鈕字換成好幾行，旁邊的要跟著拉高）
            FlowLayout(spacing: 10, stretch: true, fill: true) {
                if let url = team.officialLink { Link(destination: url) { HStack(spacing: 6) { T("到官方網站報名"); Ico(name: "out", size: 15).inline() } }.buttonStyle(.fomo(.white, small: true, block: true)) }
                if team.isOwner {
                    if team.canConfirmSize && !sizing {
                        Button(L(team.sizeConfirmed ? "更正每隊人數" : "人數確認")) { lo = team.sizeMin; hi = team.sizeMax; sizing = true }
                            .buttonStyle(.fomo(team.sizeConfirmed ? .white : .primary, small: true, block: true)).disabled(busy)
                    }
                    if team.canMark {
                        ConfirmButton(title: L("標記已報名"), question: L("已經在官方網站報好了？標記後名單會鎖定。"), yes: L("標記已報名"), kind: .primary, block: true) { Task { await mark() } }
                            .disabled(busy || team.markBlocked != nil)
                    } else if team.canUnmark {
                        ConfirmButton(title: L("按錯了，取消標記"), question: L("取消標記後名單可以再調整。"), yes: L("取消標記"), block: true) { Task { await unmark() } }.disabled(busy)
                    }
                }
            }
            .environment(\.stretchY, true)
            if sizing { sizeForm }
            FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(team.trackFoot, size: 12, color: Fomo.muted) }       // .foot
        }
    }

    /// 一列：圓形記號、文字（後面可以接別的）、狀態標籤。待辦的那一列整列粗體
    /// below：文字那一格下面多留多少（打勾的那一顆是 <label>，label 的 margin-bottom 5 會把它所在的那一行往下撐 5）
    private func row<Extra: View>(_ r: TrackRow, link: (label: String, to: String)? = nil, below: CGFloat = 0, @ViewBuilder extra: () -> Extra) -> some View {
        let weight = r.state == .todo ? 800 : 400
        return HStack(alignment: .center, spacing: 8) {
            Text(r.mark).font(.px(12, 900)).foregroundStyle(r.state == .done ? Color.white : Fomo.muted)
                .frame(width: 20, height: 20)
                .background(r.state == .done ? Fomo.green : Color.clear).clipShape(Circle())
                .overlay { Circle().strokeBorder(r.state == .done ? Fomo.green : r.state == .todo ? Fomo.ink : Fomo.lineStrong, lineWidth: 2) }
                .padding(.top, 2)
            FlowLayout(spacing: 0, lineSpacing: 0, hug: true) {                                           // 文字那一格只到內容那麼寬，狀態標籤緊接在後面（字多到換行時才會被推到右邊）
                InlineText(r.text + " ", size: 14, weight: weight)                                        // 文字、括號裡的小字、連結、打勾的那一顆是同一段行內的內容：一小段一小段排，放不下才換行
                if !r.note.isEmpty { InlineText(r.note + " ", size: 13, weight: weight, color: Fomo.muted, line: 22.4) }
                if let link { InlineLink(link.label + " ", to: link.to, size: 14, weight: 800) }       // 連結也是一個詞一個詞排：英文的「Find a teacher」可以從中間換行
                extra()
            }
            .padding(.bottom, below)
            Tag(text: r.label, tone: r.state == .done ? .green : r.state == .todo ? .yellow : .grey).fixedSize().padding(.leading, 4)      // .state 是 flex: 0 0 auto，不會被擠窄
        }
        .block()
    }

    /// 對照官方公告改每隊人數
    private var sizeForm: some View {
        FlowLayout(spacing: 10, lineSpacing: 8) {
            Para(L("對照官方公告，每隊"), 13, 800)
            Para(L("至少"), 13, 800)
            OptionalNumberField(value: $lo, range: 1...50).frame(width: 84)
            Para(L("最多"), 13, 800)
            OptionalNumberField(value: $hi, range: 1...50).frame(width: 84)
            Para(L("人"), 13)
            Button(L("確認")) { Task { await confirmSize() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || lo == nil || hi == nil)
            Button(L("先不要")) { sizing = false }.buttonStyle(.fomo(.white, small: true))
            Hint(L("和比賽資料不一樣也照公告填，系統會通知管理員核對。")).fullRow()
        }
        .box(fill: Fomo.paper, border: Fomo.lineStrong, width: 2, radius: 14, padding: EdgeInsets(v: 12, h: 14))
    }

    private func run(_ done: String, _ work: () async throws -> TeamDetail) async {
        busy = true; defer { busy = false }
        await app.run { changed(try await work()); app.notify(done, .success) }
    }
    private func setAdvisor(_ found: Bool) async {
        await run(L(found ? "已勾選：找到指導老師" : "已取消勾選")) { try await app.api.put("/cases/\(team.id)/advisor", AdvisorBody(found: found), as: TeamDetail.self) }
    }
    private func confirmSize() async {
        guard let a = lo, let b = hi else { return }
        await run(L("每隊人數已確認")) { try await app.api.post("/cases/\(team.id)/size-confirm", SizeBody(sizeMin: a, sizeMax: b), as: TeamDetail.self) }
        sizing = false
    }
    private func mark() async { await run(L("已標記報名，名單鎖定")) { try await app.api.post("/cases/\(team.id)/registration", as: TeamDetail.self) } }
    private func unmark() async { await run(L("已取消標記")) { try await app.api.delete("/cases/\(team.id)/registration", as: TeamDetail.self) } }
}
