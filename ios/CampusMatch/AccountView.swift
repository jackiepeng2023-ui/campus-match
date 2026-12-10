import SwiftUI

/// 個人管理中心：頭像進來的整頁。「我的找隊友」看自己的隊伍、申請與邀請；「帳號設定」放基本資料、通知、同意、畢業與刪除、登出。
struct AccountView: View {
    @EnvironmentObject var app: AppState
    @State private var teams: [MyTeamSummary] = []
    @State private var engagements: [Engagement] = []
    @State private var loaded = false
    @State private var busy = false

    private var active: [MyTeamSummary] { teams.filter { $0.isActive } }
    private var ended: [MyTeamSummary] { teams.filter { !$0.isActive && $0.status != "DRAFT" } }
    private var pending: [Engagement] { engagements.filter { $0.isPending } }
    /// 等我處理的：收到的邀請，加上我的隊伍裡等我回覆的申請
    private var waiting: Int { pending.filter { $0.direction == "INVITE" }.count + active.reduce(0) { $0 + $1.pendingApplications } }

    var body: some View {
        PageScroll {
            PageHeader(title: L("個人管理中心"), lead: L("你的隊伍、申請與邀請，還有帳號設定都在這裡。")) { Squirrel(pose: .stand, size: 76) }
            SegmentBar(options: [(false, L("我的找隊友") + (waiting > 0 ? F("（{0}）", waiting) : "")), (true, L("帳號設定"))], selection: $app.accountSettings)
            if app.accountSettings { settings } else { mine }
            HStack(spacing: 8) {
                Button(L("我的個人履歷 ›")) { Task { await app.open(link: "/profile") } }.buttonStyle(.fomo(.white, small: true))
                Button(L("通知中心 ›")) { app.push(.notifications) }.buttonStyle(.fomo(.white, small: true))
            }
        }
        .navigationTitle(L("個人管理中心"))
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

    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
    private func heading(_ text: String) -> some View { Text(text).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 6) }
    private var line: some View { Rectangle().fill(Fomo.line).frame(height: 1) }

    // MARK: 我的找隊友

    @ViewBuilder private var mine: some View {
        VStack(alignment: .leading, spacing: 12) {
            T("我的找隊友").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
            small(L("你參加的隊伍，和還在等回覆的申請與邀請。"))
            if !loaded { LoadingRow() } else {
                HStack {
                    heading(F("我的隊伍（{0}）", active.count))
                    Spacer(minLength: 0)
                    Button(L("去找隊伍")) { Task { await app.open(link: "/teams") } }.buttonStyle(.fomo(.white, small: true))
                }
                if active.isEmpty { EmptyState(title: L("你還沒有隊伍"), note: L("到「找隊友」找一隊申請，或選一場比賽自己開隊。"), pose: nil).softCard() }
                ForEach(active) { t in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t.title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                        FlowLayout(spacing: 6) {
                            Tag(text: Labels.statusName(t.status), tone: statusTone(t.status))
                            if t.ownerId == app.me?.id { Tag(text: L("我是隊長"), tone: .peach) }
                        }
                        small(t.line)
                        if let w = t.waitingText { Text(w).font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark) }
                        Button(L("進隊伍頁")) { Task { await app.open(link: "/teams/\(t.id)") } }.buttonStyle(.fomo(.primary, small: true))
                    }
                    .softCard()
                }

                heading(F("申請與邀請（{0} 筆等回覆）", pending.count))
                if engagements.isEmpty { small(L("還沒有申請或邀請的紀錄。")) }
                ForEach(engagements) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(e.caseTitle).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                        Tag(text: Labels.engName(e.status, iAmOwner: false), tone: e.isPending ? .yellow : e.status == "ACCEPTED" ? .green : .grey)
                        small(e.line)
                        FlowLayout(spacing: 8) {
                            if e.isPending && e.direction == "INVITE" {
                                Button(L("接受")) { Task { await respond(e, "accept") } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
                                Button(L("婉拒")) { Task { await respond(e, "decline") } }.buttonStyle(.fomo(.white, small: true)).disabled(busy)
                            } else if e.isPending {
                                ConfirmButton(title: L("取消申請"), question: L("要取消這筆申請嗎？"), yes: L("取消申請")) { Task { await respond(e, "withdraw") } }.disabled(busy)
                            }
                            Button(e.chatLabel) { Task { await app.open(link: "/messages?e=\(e.id)") } }.buttonStyle(.fomo(.white, small: true))
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(e.isPending ? Fomo.cream : Fomo.card).clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).stroke(Fomo.line, lineWidth: 1.5) }
                }

                if !ended.isEmpty {
                    heading(F("結束的隊伍（{0}）", ended.count))
                    ForEach(ended) { t in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t.title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                            Tag(text: Labels.statusName(t.status), tone: .grey)
                            small(t.periodText)
                            FlowLayout(spacing: 8) {
                                if let n = t.pendingReviews, n > 0 { Button(F("給隊友回饋（{0}）", n)) { Task { await app.open(link: "/cases/\(t.id)/review") } }.buttonStyle(.fomo(.primary, small: true)) }
                                Button(L("看隊伍")) { Task { await app.open(link: "/teams/\(t.id)") } }.buttonStyle(.fomo(.white, small: true))
                            }
                        }
                        .softCard()
                    }
                }
            }
        }
        .card()
    }

    // MARK: 帳號設定

    @ViewBuilder private var settings: some View {
        if let me = app.me {
            VStack(alignment: .leading, spacing: 12) {
                T("帳號設定").font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                small(L("基本資料來自註冊時填的內容。"))
                VStack(alignment: .leading, spacing: 8) {
                    kv(L("姓名"), me.name); kv(L("學號"), me.studentNo); kv("Email", me.email)
                    kv(L("系所"), S(me.college) + P("／") + S(me.department)); kv(L("學制與年級"), me.studyLine); kv(L("預計畢業"), me.expectedGraduation)
                }

                heading(L("語言"))
                small(L("介面、通知和通知信會用這個語言。比賽簡章、科目名稱、老師資料與聊天訊息維持原文。"))
                LangSwitch()

                heading(L("通知"))
                small(me.channelsText(app.meta))
                switchRow(L("隊伍動態"), L("你的隊伍有人加入、退出，或隊長請人離開時通知你。關閉後，這幾種事不再出現在通知中心，也不寄信、不推播；隊伍頁和隊伍群組裡仍然看得到。"),
                          on: me.profile?.notifyTeam == true) { on in
                    Task { await setProfile(ProfileBody(notifyTeam: on), L(on ? "已開啟：有人加入、退出隊伍時通知你" : "已關閉：有人加入、退出隊伍時不再通知")) }
                }
                line
                switchRow(L("新訊息"), F("有人傳訊息給你、而你不在線上時，用 Email 與手機推播提醒你。提醒只寫「你有新訊息」，不放訊息內容{0}。關閉後不提醒；「訊息」頁的未讀數照常。", app.meta?.gapNote ?? ""),
                          on: me.profile?.notifyMessage == true) { on in
                    Task { await setProfile(ProfileBody(notifyMessage: on), L(on ? "已開啟：不在線上時提醒新訊息" : "已關閉：不在線上時不再提醒新訊息")) }
                }
                small(L("固定會通知、不能關的：收到申請或邀請、對方的回覆（接受、婉拒、取消、逾時）、快到期的提醒、成隊、報名截止提醒、隊伍解散、你被請離隊伍、給隊友的回饋等。這些事需要你處理，或直接影響你的隊伍。"))

                heading(L("同意與隱私"))
                switchRow(L("AI 助理使用外部語言模型"),
                          L("開啟後，你輸入給 AI 助理的訊息與你的技能階級會傳到外部語言模型服務（Anthropic Claude API，由境外的服務商處理）；不含姓名、學號、Email、原始成績與分數，其他同學一律用代號。關閉時 AI 助理改用固定流程回覆，不傳送任何資料。") + "\n"
                              + L("個人頁「成長方向」的「請 AI 回答」也要先開啟這一項，而且每一次送出前都會再列出要送的內容，你按「同意並送出」才送；關閉時只能自己複製去貼。"),
                          on: me.aiConsent) { on in Task { await setAi(on) } }
                small(L("「開放找隊友」的開關、技能、合作偏好在") + L("個人頁的「編輯履歷」") + P("。"))
                Button(L("到編輯履歷")) { Task { await app.open(link: "/profile?tab=edit") } }.buttonStyle(.fomo(.white, small: true))

                heading(L("畢業與資料保存"))
                small(L("畢業 3 個月後去識別化、6 個月後刪除本人資料（含佐證與 AI 助理對話）；去識別化的隊伍與互評紀錄保留供統計。你也可以隨時刪除帳號。"))
                FlowLayout(spacing: 8) {
                    ConfirmButton(title: L("我已畢業"), question: L("確認已經畢業？之後會依上面的期限處理資料。"), yes: L("我已畢業")) { Task { await graduated() } }.disabled(busy)
                    ConfirmButton(title: L("刪除帳號"), question: L("刪除後不能復原，本人資料會立即去識別化並刪除。"), yes: L("刪除帳號"), danger: true) { Task { await deleteMe() } }.disabled(busy)
                }

                heading(L("登出"))
                Button(L("登出這台裝置")) { app.logout() }.buttonStyle(.fomo(.white))
            }
            .card()
        }
    }

    private func kv(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(key).font(.footnote).foregroundStyle(Fomo.muted).frame(width: 92, alignment: .leading)
            Text(value).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
    private func switchRow(_ title: String, _ note: String, on: Bool, change: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { change($0) })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Text(note).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Fomo.green).disabled(busy)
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
    private func deleteMe() async {
        busy = true; defer { busy = false }
        if await app.run({ try await app.api.delete("/me") }) { app.logout() }
    }
}
