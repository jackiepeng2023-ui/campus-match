import SwiftUI

/// 個人管理中心（Account.vue）：頭像進來的整頁。「我的找隊友」看自己的隊伍、申請與邀請；「帳號設定」放基本資料、通知、同意、畢業與刪除、登出。
struct AccountView: View {
    @EnvironmentObject var app: AppState
    @State private var teams: [MyTeamSummary] = []
    @State private var engagements: [Engagement] = []
    @State private var loaded = false
    @State private var busy = false
    /// FR-19：我封鎖的人
    @State private var blocks: [BlockedUser] = []

    private var active: [MyTeamSummary] { teams.filter { $0.isActive } }
    private var ended: [MyTeamSummary] { teams.filter { !$0.isActive && $0.status != "DRAFT" } }
    private var pending: [Engagement] { engagements.filter { $0.isPending } }
    /// 等我處理的：收到的邀請，加上我的隊伍裡等我回覆的申請
    private var waiting: Int { pending.filter { $0.direction == "INVITE" }.count + active.reduce(0) { $0 + $1.pendingApplications } }

    var body: some View {
        PageScroll {
            PageHeader(title: L("個人管理中心"), lead: L("你的隊伍、申請與邀請，還有帳號設定都在這裡。")) { Squirrel(pose: .stand, size: 104) }
            HubSide {                                                                                     // .hub-side
                HubButton(text: L("我的找隊友"), on: !app.accountSettings, badge: waiting) { app.accountSettings = false }
                HubButton(text: L("帳號設定"), on: app.accountSettings) { app.accountSettings = true }
                HubButton(text: L("我的個人履歷 ›")) { Task { await app.open(link: "/profile") } }
                HubButton(text: L("通知中心 ›")) { app.push(.notifications) }
                HubButton(text: L("登出")) { app.logout() }
            }
            .mb(22)
            VStack(alignment: .leading, spacing: 0) { if app.accountSettings { settings } else { mine } }
                .frame(minHeight: 420 - 40, alignment: .top)
                .hubMain()
        }
        .task { await load() }
        .task {
            for await event in app.events() {
                switch event {
                case .push(let ev) where ev.type == "team.updated" || ev.type == "engagement.updated": await load()
                case .resync: await load()
                default: break
                }
            }
        }
        .refreshable { await load(); await app.reloadMe() }
    }

    /// 小節標題（h3，上面留 26）
    private func heading(_ text: String, bottom: CGFloat = 10) -> some View { H3(text).mt(26).mb(bottom) }
    /// .nitem：白底淡框的一筆；等回覆的是淺橘底
    private func item<Body: View, Acts: View>(unread: Bool = false, @ViewBuilder body: () -> Body, @ViewBuilder acts: () -> Acts) -> some View {
        FlowLayout(spacing: 16, lineSpacing: 12, between: true) {
            VStack(alignment: .leading, spacing: 0) { body() }.frame(minWidth: 280, alignment: .leading)
            FlowLayout(spacing: 7) { acts() }
        }
        .box(fill: unread ? Fomo.cream : Fomo.card, border: unread ? Fomo.lineStrong : Fomo.line, width: Fomo.thin, radius: 16, padding: EdgeInsets(v: 15, h: 17))
    }
    /// 標題後面接標籤：網頁是同一段行內的字和標籤，標題換行之後標籤接在最後一行後面（和通知中心的「未讀」同一種寫法）。
    /// 標題和標籤中間是一個空格，第一個標籤另外有 margin-left 6；兩個標籤中間也只有一個空格（16px 粗體的空格寬 4.45），都寫在呼叫的地方
    private func titled(_ title: String, @ViewBuilder tags: () -> some View) -> some View {
        FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(S(title) + " ", size: 16, weight: 800); tags() }.mb(4)
    }

    // MARK: 我的找隊友

    @ViewBuilder private var mine: some View {
        H2(L("我的找隊友")).mb(4)
        SubSmall(L("你參加的隊伍，和還在等回覆的申請與邀請。")).mb(10)
        if !loaded { LoadingRow() } else {
            FlowLayout(spacing: 10, between: true) {
                H3(F("我的隊伍（{0}）", active.count))
                Button(L("去找隊伍")) { Task { await app.open(link: "/teams") } }.buttonStyle(.fomo(.white, small: true))
            }
            .mt(8)
            if active.isEmpty { EmptyState(title: L("你還沒有隊伍"), note: L("到「找隊友」找一隊申請，或選一場比賽自己開隊。"), pose: nil) }
            else {
                VStack(spacing: 12) {
                    ForEach(active) { t in
                        item {
                            titled(t.title) {
                                Tag(text: Labels.statusName(t.status), tone: statusTone(t.status)).padding(.leading, 6).spaceAfter(4.45)
                                if t.ownerId == app.me?.id { Tag(text: L("我是隊長"), tone: .peach) }
                            }
                            SubSmall(t.line)
                            if let w = t.waitingText { Para(w, 13, 800, color: Fomo.orangeDark).mt(4) }
                        } acts: {
                            Button(L("進隊伍頁")) { Task { await app.open(link: "/teams/\(t.id)") } }.buttonStyle(.fomo(.primary, small: true))
                        }
                    }
                }
                .mt(16)
            }

            heading(F("申請與邀請（{0} 筆等回覆）", pending.count), bottom: 0)
            if engagements.isEmpty { Para(L("還沒有申請或邀請的紀錄。"), 15, color: Fomo.muted).block(.center).padding(.vertical, 30) }
            else {
                VStack(spacing: 12) {
                    ForEach(engagements) { e in
                        item(unread: e.isPending) {
                            titled(e.caseTitle) { Tag(text: Labels.engName(e.status, iAmOwner: false), tone: e.isPending ? .yellow : e.status == "ACCEPTED" ? .green : .grey).padding(.leading, 6) }
                            SubSmall(e.line)
                        } acts: {
                            if e.isPending && e.direction == "INVITE" {
                                Button(L("接受")) { Task { await respond(e, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                                Button(L("婉拒")) { Task { await respond(e, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                            } else if e.isPending {
                                ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請")) { Task { await respond(e, "withdraw") } }.disabled(busy)
                            }
                            Button(e.chatLabel) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                        }
                    }
                }
                .mt(16)
            }

            if !ended.isEmpty {
                heading(F("結束的隊伍（{0}）", ended.count), bottom: 0)
                VStack(spacing: 12) {
                    ForEach(ended) { t in
                        item {
                            titled(t.title) { Tag(text: Labels.statusName(t.status), tone: .grey).padding(.leading, 6) }
                            SubSmall(t.periodText)
                        } acts: {
                            if let n = t.pendingReviews, n > 0 { Button(F("給隊友回饋（{0}）", n)) { Task { await app.open(link: "/cases/\(t.id)/review") } }.buttonStyle(.fomo(.primary, small: true)) }
                            Button(L("看隊伍")) { Task { await app.open(link: "/teams/\(t.id)") } }.buttonStyle(.fomo(.white, small: true))
                        }
                    }
                }
                .mt(16)
            }
        }
    }

    // MARK: 帳號設定

    @ViewBuilder private var settings: some View {
        if let me = app.me {
            H2(L("帳號設定")).mb(4)
            SubSmall(L("基本資料來自註冊時填的內容。")).mb(10)
            VStack(alignment: .leading, spacing: 10) {                                                    // dl.kvlist
                kv(L("姓名"), me.name); kv(L("學號"), me.studentNo); kv("Email", me.email)
                kv(L("系所"), S(me.college) + P("／") + S(me.department)); kv(L("學制與年級"), me.studyLine); kv(L("預計畢業"), me.expectedGraduation)
            }
            .mt(6)

            // FR-01：信箱驗證
            heading(L("信箱驗證"))
            if me.needsVerification {
                Para(F("還沒驗證信箱：請到 {0} 收信，點信裡的連結。驗證之前不能申請加入隊伍、邀請同學與傳訊息。", me.email), 14, 800, color: Fomo.orangeDark)
                FlowLayout(spacing: 10) {
                    Button(L("重新寄驗證信")) { Task { await resend() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy).accessibilityIdentifier("btn-resend-verify")
                    Button(L("我已經驗證了")) { Task { await recheck() } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                }
                .mt(8)
            } else {
                SubSmall(L("你的信箱已經驗證。"))
            }

            heading(L("語言"))
            SubSmall(L("介面、通知和通知信會用這個語言。比賽簡章、科目名稱、老師資料與聊天訊息維持原文。")).mb(10)
            LangSwitch().mt(10)                                                                           // 上面那段 p 下面的 10，加上切換鈕自己上面的 10（行內的方塊，外距不合併）

            heading(L("通知"))
            SubSmall(me.channelsText(app.meta)).mb(10)
            SwitchRow(title: L("隊伍動態"), note: L("你的隊伍有人加入、退出，或隊長請人離開時通知你。關閉後，這幾種事不再出現在通知中心，也不寄信、不推播；隊伍頁和隊伍群組裡仍然看得到。"),
                      on: me.profile?.notifyTeam == true, disabled: busy) { on in
                Task { await setProfile(ProfileBody(notifyTeam: on), L(on ? "已開啟：有人加入、退出隊伍時通知你" : "已關閉：有人加入、退出隊伍時不再通知")) }
            }
            SwitchRow(title: L("新訊息"), note: F("有人傳訊息給你、而你不在線上時，用 Email 與手機推播提醒你。提醒只寫「你有新訊息」，不放訊息內容{0}。關閉後不提醒；「訊息」頁的未讀數照常。", app.meta?.gapNote ?? ""),
                      on: me.profile?.notifyMessage == true, disabled: busy) { on in
                Task { await setProfile(ProfileBody(notifyMessage: on), L(on ? "已開啟：不在線上時提醒新訊息" : "已關閉：不在線上時不再提醒新訊息")) }
            }
            .mt(10)
            Hint(L("固定會通知、不能關的：收到申請或邀請、對方的回覆（接受、婉拒、取消、逾時）、快到期的提醒、成隊、報名截止提醒、隊伍解散、你被請離隊伍、給隊友的回饋等。這些事需要你處理，或直接影響你的隊伍。")).mt(8)

            heading(L("同意與隱私"))
            SwitchRow(title: L("AI 助理使用外部語言模型"),
                      note: L("開啟後，你輸入給 AI 助理的訊息與你的技能階級會傳到外部語言模型服務（Anthropic Claude API，由境外的服務商處理）；不含姓名、學號、Email、原始成績與分數，其他同學一律用代號。關閉時 AI 助理改用固定流程回覆，不傳送任何資料。") + "\n"
                          + L("個人頁「成長方向」的「請 AI 回答」也要先開啟這一項，而且每一次送出前都會再列出要送的內容，你按「同意並送出」才送；關閉時只能自己複製去貼。"),
                      on: me.aiConsent, disabled: busy) { on in Task { await setAi(on) } }
            HintLink(L("「開放找隊友」的開關、技能、合作偏好在"), L("個人頁的「編輯履歷」"), to: "/profile?tab=edit", P("。")).mt(8)

            // FR-19：封鎖名單
            heading(L("封鎖名單"))
            SubSmall(L("封鎖之後，你們不能互相申請、邀請或在洽談對話傳訊息，也不會出現在對方的推薦名單與找同學裡；對方不會收到通知。要封鎖誰，在和他的對話上方按「封鎖」。")).mb(10)
            if blocks.isEmpty { SubSmall(L("你沒有封鎖任何人。")) }
            ForEach(blocks) { b in
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Para(b.name, 15, 800)
                        Para(S(b.college) + P("／") + S(b.department) + " · " + F("封鎖於 {0}", Fmt.day(b.createdAt)), 13, color: Fomo.muted)
                    }
                    .block()
                    Button(L("解除封鎖")) { Task { await unblock(b) } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                }
                .padding(.vertical, 6)
            }

            heading(L("畢業與資料保存"))
            SubSmall(L("畢業 3 個月後去識別化、6 個月後刪除本人資料（含佐證與 AI 助理對話）；去識別化的隊伍與互評紀錄保留供統計。你也可以隨時刪除帳號。")).mb(10)
            FlowLayout(spacing: 10) {
                ConfirmButton(title: L("我已畢業"), question: L("確認已經畢業？之後會依上面的期限處理資料。"), yes: L("我已畢業")) { Task { await graduated() } }.disabled(busy)
                ConfirmButton(title: L("刪除帳號"), question: L("刪除後不能復原，本人資料會立即去識別化並刪除。"), yes: L("刪除帳號"), danger: true) { Task { await deleteMe() } }.disabled(busy)
            }

            heading(L("登出"))
            Button(L("登出這台裝置")) { app.logout() }.buttonStyle(.fomo(.white))

            // 關於：營運者、聯絡方式、隱私權政策、服務條款、開源授權（網頁放在每一頁最下面）
            heading(L("關於"))
            AboutSection()
        }
    }

    /// .kvlist 的一列：左邊 100 寬的淡色標題，右邊粗體的內容
    private func kv(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Para(key, 14, color: Fomo.muted).frame(width: 100, alignment: .leading)
            Para(value, 14, 700).block()
        }
    }

    // MARK: 載入與動作

    private func load() async {
        await app.run {
            async let a = app.api.get("/cases?member=true", as: [MyTeamSummary].self)
            async let b = app.api.get("/me/engagements", as: [Engagement].self)
            let (t, e) = try await (a, b)
            teams = t; engagements = e
        }
        loaded = true
        blocks = (try? await app.api.get("/me/blocks", as: [BlockedUser].self)) ?? blocks
        if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }        // 通知會送到哪裡要看伺服器的設定；拿不到就只說站內通知
    }
    private func guarded(_ done: String?, _ work: () async throws -> Void) async {
        busy = true; defer { busy = false }
        if await app.run(work), let d = done { app.notify(d, .success) }
    }
    private func respond(_ e: Engagement, _ what: String) async {
        await guarded(what == "accept" ? L("成為隊友了，隊伍群組已經加好") : what == "decline" ? L("已婉拒") : L("已取消")) {
            _ = try await app.api.raw("POST", "/engagements/\(e.id)/\(what)", body: EmptyBody())
        }
        await load()
        app.loadConversationsSoon()
    }
    private func setProfile(_ body: ProfileBody, _ done: String) async {
        await guarded(done) { let me = try await app.api.put("/me/profile", body, as: Me.self); app.me = me }
    }
    private func setAi(_ agree: Bool) async {
        await guarded(L(agree ? "已開啟" : "已關閉，AI 助理改用固定流程回覆")) {
            _ = try await app.api.raw("POST", "/me/consents/ai", body: ConsentBody(agree: agree))
            await app.reloadMe()
        }
    }
    private func graduated() async {
        await guarded(L("已記錄")) {
            _ = try await app.api.raw("POST", "/me/graduation", body: GraduationBody(status: "GRADUATED", expectedGraduation: nil, degree: nil))
            await app.reloadMe()
        }
    }
    // FR-01：重新寄驗證信、重新確認
    private func resend() async {
        busy = true; defer { busy = false }
        do {
            let r = try await app.api.post("/me/verify-email", as: ResendResult.self)
            if r.verified { await app.reloadMe(); app.notify(L("你的信箱已經驗證過了"), .success) } else { app.notify(L("驗證信寄出了，請到信箱收信"), .success) }
        } catch { app.fail(error) }
    }
    private func recheck() async {
        await app.reloadMe()
        if app.me?.needsVerification == true { app.notify(L("還沒驗證：請點信裡的連結，或重新寄一封"), .error) } else { app.notify(L("已經驗證了"), .success) }
    }
    // FR-19：解除封鎖
    private func unblock(_ b: BlockedUser) async {
        await guarded(L("已解除封鎖")) { try await app.api.delete("/users/\(b.userId)/block") }
        blocks = (try? await app.api.get("/me/blocks", as: [BlockedUser].self)) ?? blocks
    }
    private func deleteMe() async {
        busy = true; defer { busy = false }
        if await app.run({ try await app.api.delete("/me") }) { app.logout() }
    }
}

// MARK: - 隱私權政策、服務條款、開源授權（Legal.vue）

/// 要看哪一份：privacy、terms、licenses（和網頁的路徑相同）
struct LegalKind: Identifiable {
    let id: String
    var title: String { L(id == "privacy" ? "隱私權政策" : id == "terms" ? "服務條款" : "開源授權與素材來源") }
}
/// 個人管理中心「關於」：營運者與聯絡方式（和 /privacy 同一個來源，從伺服器拿），三顆按鈕打開各一份
struct AboutSection: View {
    @EnvironmentObject var app: AppState
    @State private var legal: LegalText?
    @State private var doc: LegalKind?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let op = legal?.op {
                SubSmall(F("Fomo鬆 由 {0} 個人營運", op.name)).mb(4)
                HStack(spacing: 6) { SubSmall(L("聯絡")); Para(verbatim: op.email, 13, 700).textSelection(.enabled) }.mb(10)
            }
            FlowLayout(spacing: 10) {
                ForEach(["privacy", "terms", "licenses"], id: \.self) { k in Button(LegalKind(id: k).title) { doc = LegalKind(id: k) }.buttonStyle(.fomo(.white, small: true)) }
            }
        }
        .task { legal = try? await app.api.get("/meta/legal", as: LegalText.self) }
        .fomoModal(item: $doc, head: { k in H2(k.title) }) { k in LegalView(kind: k.id) }
    }
}
/// 一份條款的內容。文字從伺服器拿（GET /meta/legal），和網頁同一份；不經過字典（中文與英文兩份都寫好了）。
/// 英文介面：英文是參考用的翻譯，以繁體中文版為準，可以換成中文原文來看
struct LegalView: View {
    @EnvironmentObject var app: AppState
    let kind: String
    @State private var legal: LegalText?
    @State private var failed = false
    @State private var showZh = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let l = legal, let pair = l.docs[kind] {
                let zh = !I18n.isEn || showZh
                let d = zh ? pair.zh : pair.en
                SubSmall(F("最後更新：{0}", l.version)).mb(8)
                if I18n.isEn {
                    FlowLayout(spacing: 4, lineSpacing: 0) {
                        Hint(L("英文版是參考用的翻譯，以繁體中文版為準。"))
                        Button(showZh ? "Show the English translation" : "查看中文原文") { showZh.toggle() }.buttonStyle(LinkButtonStyle(size: 12))      // 兩種寫法都固定，不經過字典
                    }
                    .mb(10)
                }
                ForEach(Array(d.intro.enumerated()), id: \.offset) { _, p in Para(verbatim: p, 15, lh: 1.8).mb(10) }
                ForEach(Array(d.sections.enumerated()), id: \.offset) { _, s in
                    Para(verbatim: s.h, 18, 900).mt(14).mb(6)
                    ForEach(Array(s.body.enumerated()), id: \.offset) { _, b in block(b) }
                }
                if kind == "licenses" { licenses(l, zh: zh) }
                SubSmall(l.op.name + " · " + l.op.email).textSelection(.enabled).mt(18)
            } else if failed {
                Para(L("讀不到這一頁的內容，請稍後再試。"), 15, color: Fomo.muted)
            } else {
                LoadingRow()
            }
        }
        .task {
            do { legal = try await app.api.get("/meta/legal", as: LegalText.self) } catch { failed = true }
        }
    }
    @ViewBuilder private func block(_ b: LegalText.Block) -> some View {
        switch b {
        case .text(let t): Para(verbatim: t, 15, lh: 1.8).mb(8)
        case .list(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, x in
                    HStack(alignment: .top, spacing: 8) { Text("•").css(15); Para(verbatim: x, 15, lh: 1.8).block() }
                }
            }
            .padding(.leading, 4).mb(8)
        case .link(let text, let url):
            if let u = URL(string: url) { Link(destination: u) { Para(verbatim: text, 15, 700).underline() }.mb(8) }
        }
    }
    @ViewBuilder private func licenses(_ l: LegalText, zh: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(l.components, id: \.name) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Para(verbatim: c.name + (c.version.isEmpty ? "" : " " + c.version) + " · " + c.license, 15, 800)
                    Para(verbatim: c.copyright, 13, color: Fomo.muted)
                    Para(verbatim: zh ? c.zh : c.en, 13)
                    if let u = URL(string: c.url) { Link(destination: u) { Para(verbatim: c.url, 13).underline() } }
                }
                .padding(.vertical, 10).ruleTop(Fomo.line, 1)
            }
            Para(L("授權全文"), 18, 900).mt(14).mb(6)
            ForEach(l.licenseTexts.keys.sorted(), id: \.self) { name in
                Para(verbatim: name, 15, 800).mt(8).mb(4)
                Text(verbatim: l.licenseTexts[name] ?? "").font(.system(size: 12, design: .monospaced)).foregroundStyle(Fomo.ink)
                    .padding(12).block().background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12)).textSelection(.enabled)
            }
        }
        .mt(8)
    }
}
