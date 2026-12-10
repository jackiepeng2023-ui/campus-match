import SwiftUI

/// 會改變隊伍狀態的動作先問一次（和網頁的 ConfirmButton 相同：按鈕、問句、確定的那顆、先不要）
struct ConfirmButton: View {
    let title: String
    let question: String
    let yes: String
    var danger = false
    var kind: FomoButtonStyle.Kind = .white
    var small = true
    var block = false
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        Button(title) { asking = true }
            .buttonStyle(.fomo(kind, small: small, block: block))
            .confirmationDialog(question, isPresented: $asking, titleVisibility: .visible) {
                Button(yes, role: danger ? .destructive : nil) { action() }
                Button(L("先不要"), role: .cancel) {}
            }
    }
}

/// 一個人的一列：頭像、名字（點了看履歷）、系級，右邊放按鈕
struct PersonRow<Trailing: View>: View {
    @EnvironmentObject var app: AppState
    let userId: Int
    let name: String
    let line: String
    var avatar: String? = nil
    var badge: String? = nil
    var size: CGFloat = 40
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            AvatarView(name: name, avatar: avatar, size: size, ring: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Button(action: { app.push(.resume(userId)) }) { Text(name).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).underline() }.buttonStyle(.plain)
                    if let b = badge { Tag(text: b, tone: .yellow) }
                }
                Text(line).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            trailing()
        }
    }
}

/// 隊伍頁：這支隊伍在找誰、成員、報名追蹤；隊長多了申請與邀請、推薦的隊友、隊伍管理
struct TeamView: View {
    @EnvironmentObject var app: AppState
    let id: Int
    @State private var t: TeamDetail?
    @State private var fit: TeamCard.Fit?
    @State private var rec: [Recommendations.Person]?
    @State private var busy = false
    @State private var note = ""
    @State private var more = false
    @State private var inviting: Recommendations.Person?
    @State private var need = 0
    @State private var hours = 4

    var body: some View {
        PageScroll {
            if let t = t {
                head(t)
                if t.isMember && t.active { RegistrationTrackView(team: t, plain: true) { self.t = $0 } }
                members(t)
                if t.isOwner {
                    if !t.applications.isEmpty { applications(t) }
                    if !t.invites.isEmpty { invites(t) }
                    if t.status == "OPEN" { recommended(t) }
                    if ["OPEN", "FORMED"].contains(t.status) { manage(t) }
                }
            } else { LoadingRow() }
        }
        .navigationTitle(t?.title ?? L("找隊友"))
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
        .sheet(item: $inviting) { p in
            InviteSheet(name: p.name, intro: F("邀請 {0}（{1}）加入「{2}」。送出後會開一個你們兩個人的對話，對方 72 小時內沒回覆會自動失效。", p.name, p.who, t?.title ?? ""),
                        roleId: t?.roles.first?.id ?? 0, userId: p.userId) { await load() }
        }
    }

    // MARK: 最上面：這支隊伍、我可以做什麼

    @ViewBuilder private func head(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 6) {
                if let c = t.competitionCategory, !c.isEmpty { Tag(text: S(c), tone: .yellow) }
                Tag(text: t.statusText, tone: statusTone(t.status))
                if t.rosterLocked == true { Tag(text: L("名單鎖定"), tone: .grey) }
                if t.isOwner { Tag(text: L("我是隊長"), tone: .peach) } else if t.isMember { Tag(text: L("我的隊伍"), tone: .peach) }
            }
            Text(t.title).font(.title.weight(.black)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                if let name = t.competitionName, let link = t.competitionLink {
                    Button(action: { Task { await app.open(link: link) } }) { Text(S(name)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).underline().multilineTextAlignment(.leading) }.buttonStyle(.plain)
                }
                Text(t.subline).font(.footnote).foregroundStyle(t.urgent ? Fomo.orangeDark : Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            if !t.description.isEmpty { Text(t.description).font(.callout).foregroundStyle(Fomo.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
            T("想找的人").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 2)
            FlowLayout(spacing: 6) { ForEach(t.skills) { s in Tag(text: s.label, mark: s.isRequired ? L("一定要會") : nil) } }
            Rectangle().fill(Fomo.line).frame(height: 1.5).padding(.vertical, 2)
            actions(t)
        }
        .card()
    }

    @ViewBuilder private func actions(_ t: TeamDetail) -> some View {
        if t.isMember {
            if t.active { Button(action: { Task { await openGroup() } }) { Label(L("進入隊伍群組"), systemImage: "bubble.left.and.bubble.right") }.buttonStyle(.fomo(.primary, block: true)).disabled(busy) }
            if t.pendingReviews > 0 { Button(F("給隊友回饋（{0} 位）", t.pendingReviews)) { app.push(.review(t.id)) }.buttonStyle(.fomo(.primary, block: true)) }
            if !t.active { Text(t.endedText).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
        } else if let p = t.pending {
            Text(p.headline).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            Text(p.dueText).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            Button(L("去聊聊")) { Task { await app.open(link: "/messages?e=\(p.id)") } }.buttonStyle(.fomo(.primary, block: true))
            HStack(spacing: 8) {
                if p.direction == "INVITE" {
                    Button(L("接受邀請")) { Task { await respond(p.id, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(p.id, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                } else {
                    ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請")) { Task { await respond(p.id, "withdraw") } }.disabled(busy)
                }
            }
        } else if t.status == "OPEN" {
            if let f = fit, f.passed {
                if !f.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(f.tags, id: \.self) { g in Tag(text: S(g), tone: .green) } } }
                LabeledField(label: L("想跟隊長說的話（選填）")) {
                    TextField(L("例：我做過兩次提案簡報，週末都有空。"), text: $note, axis: .vertical).lineLimit(3...6).padding(.vertical, 10).fieldBox()
                }
                .onChange(of: note) { _, new in if new.count > 300 { note = String(new.prefix(300)) } }
                Button(action: { Task { await apply(f) } }) { Text(busy ? L("處理中…") : L("申請加入")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
                T("送出後會開一個和隊長的對話，可以先聊再決定。隊長 72 小時內沒回覆會自動失效。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            } else if let f = fit {
                T("目前還不能申請這一隊").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(f.blocked, id: \.self) { b in Text("• " + S(b)).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true) }
                }
                T("技能是從個人頁的修課、證照、作品與得獎整理出來的。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                Button(L("到個人頁補上經驗")) { Task { await app.open(link: "/profile") } }.buttonStyle(.fomo(.white, small: true))
            }
        } else {
            Text(t.endedText.isEmpty ? L("這支隊伍已經不在招募。") : t.endedText).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 成員

    @ViewBuilder private func members(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t.membersTitle).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                if t.isMember && !t.isOwner && t.canChange {
                    ConfirmButton(title: L("退出隊伍"), question: L("確定要退出這支隊伍嗎？"), yes: L("退出隊伍"), danger: true) { Task { await leave() } }.disabled(busy)
                }
            }
            ForEach(t.members) { m in
                Rectangle().fill(Fomo.line).frame(height: 1)
                PersonRow(userId: m.userId, name: m.name, line: m.who, badge: m.isOwner ? L("隊長") : nil) {
                    if t.isOwner && !m.isOwner && t.canChange {
                        ConfirmButton(title: L("請離"), question: F("要請 {0} 離開隊伍嗎？", m.name), yes: L("請離"), danger: true) { Task { await remove(m) } }.disabled(busy)
                    }
                }
            }
            if t.rosterLocked == true { T("已經報名，名單鎖定。").font(.caption).foregroundStyle(Fomo.muted) }
        }
        .softCard()
    }

    // MARK: 隊長：申請、邀請、推薦、管理

    @ViewBuilder private func applications(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(F("等你回覆的申請（{0}）", t.applications.count)).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            ForEach(t.applications) { e in
                Rectangle().fill(Fomo.line).frame(height: 1)
                PersonRow(userId: e.userId, name: e.name, line: e.applicationLine, size: 34) { EmptyView() }
                if let m = e.message, !m.isEmpty {
                    Text(m).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                HStack(spacing: 8) {
                    Button(L("接受")) { Task { await respond(e.id, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                    Button(L("婉拒")) { Task { await respond(e.id, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                    Button(L("聊聊")) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                }
            }
        }
        .softCard()
    }

    @ViewBuilder private func invites(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(F("邀請中，等對方回覆（{0}）", t.invites.count)).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            ForEach(t.invites) { e in
                Rectangle().fill(Fomo.line).frame(height: 1)
                PersonRow(userId: e.userId, name: e.name, line: e.inviteLine, size: 34) { EmptyView() }
                HStack(spacing: 8) {
                    Button(L("聊聊")) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                    ConfirmButton(title: L("取消邀請"), question: L("要取消這筆邀請嗎？"), yes: L("取消邀請")) { Task { await respond(e.id, "withdraw") } }.disabled(busy)
                }
            }
        }
        .softCard()
    }

    @ViewBuilder private func recommended(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                T("推薦的隊友").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                Text(F("還能邀請 {0} 人", t.invitable)).font(.caption).foregroundStyle(Fomo.muted)
            }
            T("符合「一定要會」的技能、每週時數還夠的同學，最適合的排前面。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            Text(t.inviteHint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let list = rec {
                if list.isEmpty { T("目前沒有符合條件的同學。可以把「一定要會」的技能放寬，或等同學來申請。").font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8) }
                ForEach(list.prefix(more ? 20 : 6)) { p in
                    Rectangle().fill(Fomo.line).frame(height: 1)
                    PersonRow(userId: p.userId, name: p.name, line: p.who, size: 34) {
                        Button(L("邀請")) { inviting = p }.buttonStyle(.fomo(.white, small: true)).disabled(busy || t.invitable <= 0)
                    }
                    FlowLayout(spacing: 6) { ForEach(p.plainTags, id: \.text) { g in Tag(text: g.text, tone: g.green ? .green : .cream) } }
                }
                if list.count > 6 && !more { Button(F("看更多（還有 {0} 位）", list.count - 6)) { more = true }.buttonStyle(.fomo(.white, small: true, block: true)) }
            } else { T("整理中…").font(.footnote).foregroundStyle(Fomo.muted).padding(.vertical, 8) }
            Button(L("到「找同學」看全部、用技能篩選")) { Task { await app.open(link: "/teams?tab=people") } }.buttonStyle(.fomo(.white, small: true, block: true))
        }
        .softCard()
    }

    @ViewBuilder private func manage(_ t: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            T("隊伍管理").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
            FlowLayout(spacing: 8) {
                if t.status == "OPEN" {
                    ConfirmButton(title: L("人夠了，提前成隊"), question: L("用目前的名單成隊？還在等回覆的申請與邀請會一併結束。"), yes: L("確認成隊")) {
                        Task { await act("form", L("成隊了，下一步是到比賽官網報名")) }
                    }.disabled(busy)
                }
                ConfirmButton(title: L("解散隊伍"), question: L("解散後不能復原，隊友會收到通知。"), yes: L("解散隊伍"), danger: true) { Task { await act("cancel", L("隊伍已解散")) } }.disabled(busy)
            }
            Text(t.manageHint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if t.canChange {
                Stepper(value: $need, in: 0...max(0, t.needMax)) { Text(L("還缺幾人") + P("：") + "\(need)").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
                Stepper(value: $hours, in: 1...40) { Text(L("每週需要幾小時") + P("：") + "\(hours)").font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
                Button(L("儲存調整")) { Task { await saveRecruit(t) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || (need == t.need && hours == (t.hoursPerWeek ?? hours)))
                Text(t.recruitHint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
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
    private func openGroup() async {
        busy = true; defer { busy = false }
        await app.run {
            let ref = try await app.api.get("/cases/\(id)/conversation", as: ConversationRef.self)
            await app.open(link: "/messages/\(ref.conversationId)")
        }
    }
}

/// 報名追蹤：隊伍頁與隊伍群組共用。報名本身在主辦單位網站完成，這裡只記錄隊長說「報好了」。
/// 隊伍群組裡先收成一行，留位置給訊息；隊伍頁（plain）一律展開。
struct RegistrationTrackView: View {
    @EnvironmentObject var app: AppState
    let team: TeamDetail
    var plain = false
    let changed: (TeamDetail) -> Void
    @State private var open = false
    @State private var busy = false
    @State private var sizing = false
    @State private var lo = 1
    @State private var hi = 2

    var body: some View {
        Group {
            if plain || open { full } else { folded }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Fomo.cream)
        .clipShape(RoundedRectangle(cornerRadius: plain ? 16 : 0))
        .overlay { if plain { RoundedRectangle(cornerRadius: 16).stroke(Fomo.line, lineWidth: 1.5) } }
        .overlay(alignment: .bottom) { if !plain { Rectangle().fill(Fomo.line).frame(height: 1.5) } }
        .devOpen("track", $open)
    }

    private var folded: some View {
        HStack(spacing: 8) {
            T("報名追蹤").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            Text(team.trackFolded).font(.footnote.weight(team.trackUrgent ? .heavy : .regular)).foregroundStyle(team.trackUrgent ? Fomo.orangeDark : Fomo.ink).lineLimit(1)
            Spacer(minLength: 4)
            Button(L("展開")) { open = true }.buttonStyle(.fomo(.white, small: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if team.registeredAt != nil { Squirrel(pose: .cheer, size: 64) }
                VStack(alignment: .leading, spacing: 1) {
                    T("報名追蹤").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
                    Text(team.trackHeadline).font(.system(size: 26, weight: .black)).foregroundStyle(Fomo.ink)
                    Text(team.trackDeadline).font(.caption).foregroundStyle(Fomo.muted)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                row(team.rowSize) { EmptyView() }
                row(team.rowAdvisor) {
                    if team.showFindTeacher || team.canTickAdvisor {
                        FlowLayout(spacing: 8) {
                            if team.showFindTeacher, let c = team.competitionId {
                                Button(L("去找老師")) { Task { await app.open(link: "/teachers?competition=\(c)") } }.buttonStyle(.fomo(.white, small: true))
                            }
                            if team.canTickAdvisor {
                                Button(action: { Task { await setAdvisor(team.advisorFoundAt == nil) } }) {
                                    Label(L("已找到指導老師"), systemImage: team.advisorFoundAt == nil ? "square" : "checkmark.square.fill")
                                }
                                .buttonStyle(.fomo(.white, small: true)).disabled(busy)
                            }
                        }
                    }
                }
                row(team.rowRegistered) { EmptyView() }
            }
            FlowLayout(spacing: 8) {
                if let url = team.officialLink { Link(destination: url) { Label(L("到官方網站報名"), systemImage: "arrow.up.right.square") }.buttonStyle(.fomo(.white, small: true)) }
                if team.isOwner {
                    if team.canConfirmSize && !sizing {
                        Button(L(team.sizeConfirmed ? "更正每隊人數" : "人數確認")) { lo = team.sizeMin ?? 1; hi = max(team.sizeMax ?? 2, lo); sizing = true }
                            .buttonStyle(.fomo(team.sizeConfirmed ? .white : .primary, small: true)).disabled(busy)
                    }
                    if team.canMark {
                        ConfirmButton(title: L("標記已報名"), question: L("已經在官方網站報好了？標記後名單會鎖定。"), yes: L("標記已報名"), kind: .primary) { Task { await mark() } }
                            .disabled(busy || team.markBlocked != nil)
                    } else if team.canUnmark {
                        ConfirmButton(title: L("按錯了，取消標記"), question: L("取消標記後名單可以再調整。"), yes: L("取消標記")) { Task { await unmark() } }.disabled(busy)
                    }
                }
            }
            if team.canMark, let why = team.markBlocked { Text(why).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
            if sizing { sizeForm }
            Text(team.trackFoot).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if !plain { Button(L("收起來")) { open = false }.buttonStyle(.fomo(.white, small: true)) }
        }
        .padding(plain ? 16 : 14)
    }

    /// 一列：圓形記號、文字（可以再接按鈕）、狀態標籤
    private func row<Extra: View>(_ r: TrackRow, @ViewBuilder extra: () -> Extra) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(r.mark).font(.system(size: 12, weight: .black)).foregroundStyle(r.state == .done ? Color.white : Fomo.muted)
                .frame(width: 20, height: 20)
                .background(r.state == .done ? Fomo.green : Color.clear).clipShape(Circle())
                .overlay { Circle().stroke(r.state == .done ? Fomo.green : r.state == .todo ? Fomo.ink : Fomo.lineStrong, lineWidth: 2) }
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 6) {
                (Text(r.text).fontWeight(r.state == .todo ? .heavy : .regular).foregroundStyle(Fomo.ink) + Text(r.note).font(.caption).foregroundStyle(Fomo.muted))
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
                extra()
            }
            Spacer(minLength: 4)
            Tag(text: r.label, tone: r.state == .done ? .green : r.state == .todo ? .yellow : .grey)
        }
    }

    private var sizeForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            T("對照官方公告，每隊").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            Stepper(value: $lo, in: 1...50) { Text(F("至少 {0} 人", lo)).font(.subheadline).foregroundStyle(Fomo.ink) }
            Stepper(value: $hi, in: 1...50) { Text(F("最多 {0} 人", hi)).font(.subheadline).foregroundStyle(Fomo.ink) }
            HStack(spacing: 8) {
                Button(L("確認")) { Task { await confirmSize() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || hi < lo)
                Button(L("先不要")) { sizing = false }.buttonStyle(.fomo(.white, small: true))
            }
            T("和比賽資料不一樣也照公告填，系統會通知管理員核對。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Fomo.lineStrong, lineWidth: 2) }
    }

    private func run(_ done: String, _ work: () async throws -> TeamDetail) async {
        busy = true; defer { busy = false }
        await app.run { changed(try await work()); app.notify(done, .success) }
    }
    private func setAdvisor(_ found: Bool) async {
        await run(L(found ? "已勾選：找到指導老師" : "已取消勾選")) { try await app.api.put("/cases/\(team.id)/advisor", AdvisorBody(found: found), as: TeamDetail.self) }
    }
    private func confirmSize() async {
        await run(L("每隊人數已確認")) { try await app.api.post("/cases/\(team.id)/size-confirm", SizeBody(sizeMin: lo, sizeMax: hi), as: TeamDetail.self) }
        sizing = false
    }
    private func mark() async { await run(L("已標記報名，名單鎖定")) { try await app.api.post("/cases/\(team.id)/registration", as: TeamDetail.self) } }
    private func unmark() async { await run(L("已取消標記")) { try await app.api.delete("/cases/\(team.id)/registration", as: TeamDetail.self) } }
}

/// 邀請一位同學：可以附一句話；送出後開一個兩個人的對話
struct InviteSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let name: String
    let intro: String
    let roleId: Int
    let userId: Int
    let done: () async -> Void
    @State private var note = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    Text(intro).font(.subheadline).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    LabeledField(label: F("想跟 {0} 說的話（選填）", name)) {
                        TextField(L("例：看到你會資料分析，想邀請你一起打這場比賽。"), text: $note, axis: .vertical).lineLimit(3...6).padding(.vertical, 10).fieldBox()
                    }
                    if !error.isEmpty { Text(error).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
                    Button(action: { Task { await send() } }) { Text(busy ? L("處理中…") : L("送出邀請")) }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
                }
                .card()
            }
            .navigationTitle(F("邀請 {0}", name)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("先不要")) { dismiss() } } }
        }
        .onChange(of: note) { _, new in if new.count > 300 { note = String(new.prefix(300)) } }
    }

    private func send() async {
        busy = true; defer { busy = false }
        do {
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try await app.api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "INVITE", userId: userId, message: text.isEmpty ? nil : text), as: EngagementCreated.self)
            dismiss()
            app.notify(F("邀請送出了，等 {0} 回覆", name), .success)
            await done()
        } catch { if !error.isCancellation { self.error = error.localizedDescription } }
    }
}
