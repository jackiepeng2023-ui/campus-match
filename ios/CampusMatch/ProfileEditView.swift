import SwiftUI

/// 編輯履歷：上面選分段，下面只放選到的那一段（基本資料、專業技能、證照與作品集、得獎紀錄、合作偏好、修課成績、合作互評）。
/// 後端每次修改都回傳整份 /me，直接換上去。
struct ProfileEditView: View {
    @EnvironmentObject var app: AppState
    /// 資料改過了：履歷總覽下次要重新載入
    let changed: () -> Void
    @State private var reviews: MyReviews?
    @State private var busy = false
    // 基本資料
    @State private var intro = ""
    @State private var avatar = ""
    // 合作偏好
    @State private var prefs: [String: String] = [:]
    @State private var hours = 8
    @State private var roles = ""
    @State private var slots: Set<String> = []
    // 專業技能
    @State private var newSkill = 0
    @State private var newLevel = 2
    @State private var newNote = ""
    @State private var open: Set<Int> = []
    // 證照與作品集
    @State private var cred = CredentialDraft()
    // 得獎
    @State private var award = AwardDraft()
    // 修課成績
    @State private var picker = false

    private var max: Int { app.meta?.maxSkillsPerEvidence ?? 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let me = app.me {
                FlowLayout(spacing: 8) {
                    ForEach(EditSection.allCases) { s in
                        let note = me.note(s, reviews: reviews)
                        FilterPill(text: s.label + (note.isEmpty ? "" : " · " + note), on: app.profileSection == s) { app.profileSection = s }
                    }
                }
                switch app.profileSection {
                case .basic: basic(me)
                case .skills: skills(me)
                case .records: records(me)
                case .awards: awards(me)
                case .prefs: preferences(me)
                case .grades: grades(me)
                case .reviews: reviewsPanel
                }
            } else { LoadingRow() }
        }
        .task {
            if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
            fill()
            if DevShots.flag("evidence"), let first = app.me?.skills.first { open = [first.skillId] }       // 畫面快照：打開第一項技能的佐證、科目清單
            if DevShots.flag("courses") { picker = true }
            reviews = try? await app.api.get("/me/reviews", as: MyReviews.self)
        }
    }

    /// 一段的外框
    private func panel<Content: View>(_ title: String, note: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.title3.weight(.black)).foregroundStyle(Fomo.ink)
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(Fomo.muted) }
            }
            content()
        }
        .card()
    }
    private func small(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
    private var line: some View { Rectangle().fill(Fomo.line).frame(height: 1) }

    // MARK: 基本資料

    @ViewBuilder private func basic(_ me: Me) -> some View {
        panel(L("開放找隊友")) {
            switchRow(L("開放找隊友與 AI 媒合"), L("開啟時，你會出現在「找同學」、隊長的推薦名單和 AI 助理的隊友建議，隊長可以邀請你。關閉後不會被列出、也不會收到邀請；你仍然可以自己申請加入隊伍。"),
                      on: me.profile?.openToInvite == true) { on in
                Task { await save(ProfileBody(openToInvite: on), L(on ? "已開放：隊長可以找到你、邀請你" : "已關閉：不會被列出，也不會收到邀請")) }
            }
            line
            switchRow(L("公開證照、作品與得獎的名稱"), L("預設公開：登入的同學在你的履歷上看得到證照與作品的名稱、發證單位、日期，得獎的比賽、等級、名次、日期，以及相關技能與是否已驗證。關閉後，別人只看得到你的技能階級與「已驗證／修課成績／自述」。不論開或關，證明連結、成績與分數一律不公開。"),
                      on: me.profile?.showRecords == true) { on in
                Task { await save(ProfileBody(showRecords: on), L(on ? "已公開名稱與日期" : "已改成不公開")) }
            }
        }
        panel(L("頭像與自我介紹")) {
            LabeledField(label: L("頭像"), hint: L("頭像只能從這幾張選，不開放上傳照片。")) {
                HStack(spacing: 10) {
                    avatarChoice(me, "")
                    ForEach(AvatarChoices.keys, id: \.self) { k in avatarChoice(me, k) }
                }
            }
            LabeledField(label: L("關於我（選填，最多 300 個字）")) {
                TextField(L("例：想把課堂上學的企劃和財務分析用在真的題目上，正在找會做介面和簡報的隊友。"), text: $intro, axis: .vertical).lineLimit(3...8).padding(.vertical, 10).fieldBox()
                    .onChange(of: intro) { _, new in if new.count > 300 { intro = String(new.prefix(300)) } }
            }
            Button(L("儲存")) { Task { await save(ProfileBody(intro: intro, avatar: avatar), L("已儲存")) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
        }
        VStack(alignment: .leading, spacing: 6) {
            small(L("AI 助理的同意、畢業與刪除帳號在") + L("個人管理中心的「帳號設定」") + P("。"))
            Button(L("到帳號設定")) { Task { await app.open(link: "/account?tab=settings") } }.buttonStyle(.fomo(.white, small: true))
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

    private func avatarChoice(_ me: Me, _ key: String) -> some View {
        Button(action: { avatar = key }) {
            AvatarView(name: me.name, avatar: key.isEmpty ? nil : key, size: 52)
                .padding(3)
                .overlay { RoundedRectangle(cornerRadius: 20).stroke(avatar == key ? Fomo.orange : Color.clear, lineWidth: 3) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(key.isEmpty ? L("用姓名的第一個字") : F("松鼠頭像 {0}", key)))
        .accessibilityAddTraits(avatar == key ? .isSelected : [])
    }

    // MARK: 專業技能

    @ViewBuilder private func skills(_ me: Me) -> some View {
        panel(L("專業技能")) {
            small(me.skillsIntro)
            LabeledField(label: L("技能自評")) { SkillMenu(selection: $newSkill, placeholder: L("選擇技能…")) }
            LabeledField(label: L("我認為達到")) { TierPicker(level: $newLevel) }
            LabeledField(label: L("一句佐證（選填）")) {
                TextField(L("例：做過兩次課堂提案簡報"), text: $newNote).fieldBox()
                    .onChange(of: newNote) { _, new in if new.count > 100 { newNote = String(new.prefix(100)) } }
            }
            Button(L("加入")) { Task { await addSkill() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || newSkill == 0)
            if me.skills.isEmpty { small(L("還沒有技能。先做一項技能自評。")) }
            ForEach(me.skills) { s in
                line
                skillRow(s, note: me.selfNotes[s.name])
            }
        }
    }

    @ViewBuilder private func skillRow(_ s: UserSkill, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(S(s.name)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Text(S(s.category)).font(.caption).foregroundStyle(Fomo.muted)
                Spacer(minLength: 0)
                Tag(text: S(s.tier), tone: s.level >= 3 ? .purple : s.level == 2 ? .blue : .cream)
                Tag(text: S(s.trustLabel), tone: s.trust == "VERIFIED" ? .green : s.trust == "COURSE" ? .blue : .peach)
            }
            if let n = note { small(n) }
            HStack(spacing: 8) {
                Button(action: { if open.contains(s.skillId) { open.remove(s.skillId) } else { open.insert(s.skillId) } }) {
                    Text(s.evidenceLine + (open.contains(s.skillId) ? " ▴" : " ▾"))
                }
                .buttonStyle(.fomo(.ghost, small: true))
                Spacer(minLength: 0)
                if s.hasSelf { Button(L("移除自評")) { Task { await remove("/me/skills/\(s.skillId)") } }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy) }
            }
            if open.contains(s.skillId) {
                VStack(alignment: .leading, spacing: 8) {
                    T("佐證（只有你看得到明細）").font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
                    ForEach(s.evidence ?? []) { e in
                        VStack(alignment: .leading, spacing: 3) {
                            FlowLayout(spacing: 6) {
                                Tag(text: S(e.typeLabel)); Tag(text: e.stateText, tone: e.verified ? .green : e.type == "COURSE" ? .blue : .peach)
                                Text(e.scoreText).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.vertical, 4)
                            }
                            Text(S(e.title)).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                            if !e.detailText.isEmpty { small(e.detailText) }
                            if let u = e.proofUrl, let url = URL(string: u) { Link(L("證明連結"), destination: url).font(.caption.weight(.heavy)).tint(Fomo.orangeDark) }
                        }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    // MARK: 證照與作品集

    @ViewBuilder private func records(_ me: Me) -> some View {
        panel(L("證照與作品集"), note: L("選填")) {
            small(L("自己填的先標「自述」；附上證明連結，管理員審核後變成「已驗證」。"))
            ForEach(me.records) { c in
                recordRow(kind: c.kind, title: c.title, sub: c.subline, verified: c.verified, proof: c.proofUrl) { Task { await remove("/me/credentials/\(c.id)") } }
                line
            }
            SegmentBar(options: [("CERTIFICATE", L("證照")), ("PORTFOLIO", L("作品集"))], selection: $cred.type)
            if cred.type == "CERTIFICATE" {
                Picker(L("證照"), selection: $cred.catalogId) {
                    Text(L("不在對照表內（自行填寫）")).tag(0)
                    ForEach(app.meta?.certificateCatalog ?? []) { c in Text(S(c.name) + (c.skills.map { P("｜") + S($0) } ?? "")).tag(c.id) }
                }
                .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                if cred.fromCatalog { small(L("對照表內的證照：對應的技能由對照表決定，不用自己選。")) }
            }
            if !cred.fromCatalog {
                TextField(L(cred.type == "CERTIFICATE" ? "證照名稱" : "作品名稱，例如：社團活動報名前台"), text: $cred.title).fieldBox()
                if cred.type == "CERTIFICATE" { TextField(L("發證單位（選填）"), text: $cred.issuer).fieldBox() }
                LabeledField(label: L("我認為達到")) { TierPicker(level: $cred.tier) }
                SkillPickerView(selection: $cred.skillIds, max: max)
            }
            OptionalDateField(label: L("取得日期"), date: $cred.obtainedOn)
            TextField(L("證明連結（選填，https://…）"), text: $cred.proofUrl).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
            Button(F("新增{0}", L(cred.type == "CERTIFICATE" ? "證照" : "作品集"))) { Task { await addCredential() } }
                .buttonStyle(.fomo(.primary, small: true)).disabled(busy || !cred.ready)
        }
    }

    private func recordRow(kind: String, title: String, sub: String, verified: Bool, proof: String?, delete: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            FlowLayout(spacing: 6) {
                if !kind.isEmpty { Tag(text: kind) }
                Tag(text: L(verified ? "已驗證" : "自述"), tone: verified ? .green : .peach)
            }
            Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            if !sub.isEmpty { small(sub) }
            HStack(spacing: 8) {
                if let u = proof, let url = URL(string: u) { Link(L("證明"), destination: url).font(.caption.weight(.heavy)).tint(Fomo.orangeDark) }
                Spacer(minLength: 0)
                Button(L("刪除"), action: delete).buttonStyle(.fomo(.ghost, small: true)).disabled(busy)
            }
        }
    }

    // MARK: 得獎紀錄

    @ViewBuilder private func awards(_ me: Me) -> some View {
        panel(L("得獎紀錄"), note: L("選填")) {
            small(F("同一場比賽不重複計算；每筆對應 1–{0} 個技能，附證明連結可以送審。", max))
            ForEach(me.awards) { a in
                recordRow(kind: "", title: a.competition, sub: joined([a.subline, a.skills], "\n"), verified: a.verified == true, proof: a.proofUrl) { Task { await remove("/me/awards/\(a.id)") } }
                line
            }
            TextField(L("比賽名稱"), text: $award.competition).fieldBox()
            DatePicker(L("得獎日期"), selection: $award.date, displayedComponents: .date).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            HStack(spacing: 10) {
                Picker(L("層級"), selection: $award.level) { ForEach(["CAMPUS", "NATIONAL", "INTERNATIONAL"], id: \.self) { k in Text(L(Labels.level[k] ?? k)).tag(k) } }
                    .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                Picker(L("名次"), selection: $award.rank) { ForEach(["FIRST", "TOP3", "HONORABLE", "FINALIST"], id: \.self) { k in Text(L(Labels.rank[k] ?? k)).tag(k) } }
                    .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            }
            TextField(L("證明連結（選填，https://…）"), text: $award.proofUrl).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
            SkillPickerView(selection: $award.skillIds, max: max)
            Button(L("新增得獎")) { Task { await addAward() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || !award.ready)
        }
    }

    // MARK: 合作偏好

    @ViewBuilder private func preferences(_ me: Me) -> some View {
        panel(L("合作偏好")) {
            small(L("這些會顯示在履歷上，幫隊長判斷合不合得來；都可以不填。"))
            ForEach(PrefChoices.all, id: \.key) { def in
                LabeledField(label: L(def.label)) {
                    Picker(L(def.label), selection: Binding(get: { prefs[def.key] ?? "" }, set: { prefs[def.key] = $0 })) {
                        Text(L("未填")).tag("")
                        ForEach(def.options, id: \.code) { o in Text(L(o.text)).tag(o.code) }
                    }
                    .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                }
            }
            LabeledField(label: L("每週可以投入幾小時"), hint: me.hoursNote(hours)) {
                Stepper(value: $hours, in: Swift.min(80, Swift.max(0, me.committedHours ?? 0))...80) { Text(F("{0} 小時", hours)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink) }
                    .padding(.vertical, 4).fieldBox()
            }
            LabeledField(label: L("希望擔任的角色（選填）")) {
                TextField(L("例：企劃、簡報主講"), text: $roles).fieldBox()
                    .onChange(of: roles) { _, new in if new.count > 60 { roles = String(new.prefix(60)) } }
            }
            T("可合作時間（選填）").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.top, 4)
            small(L("勾可以討論的時段。只會顯示在履歷上，不影響推薦順序。"))
            FlowLayout(spacing: 8) {
                Button(L("平日晚上")) { slots = SlotPreset.weekdayEvenings.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("週末整天")) { slots = SlotPreset.weekend.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("全部選取")) { slots = SlotPreset.all.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("清除")) { slots = [] }.buttonStyle(.fomo(.white, small: true))
            }
            TimeGrid(slots: $slots)
            small(F("目前：{0}", Labels.slotSummary(Array(slots))))
            Button(L("儲存合作偏好")) { Task { await savePrefs() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
        }
    }

    // MARK: 修課成績

    @ViewBuilder private func grades(_ me: Me) -> some View {
        panel(L("修課成績"), note: L("選填，只有你看得到")) {
            small(F("科目清單來自學校公告的科目表，每門課對到 1–{0} 個技能。別人看不到成績，只看得到由成績換算的技能階級。", max))
            Button(L(picker ? "收起科目清單" : "從科目清單填分數")) { picker.toggle() }.buttonStyle(.fomo(picker ? .white : .primary, small: true))
            if picker { CoursePickerView(me: me) { changed() } }
            if me.grades.isEmpty { small(L("還沒有填成績。")) }
            ForEach(me.grades) { g in
                line
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(S(g.course)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                            if let r = g.requirementText { Tag(text: r, tone: g.requirement == "REQUIRED" ? .blue : g.requirement == "GENERAL" ? .purple : .cream) }
                        }
                        small(joined([g.semester, g.department != me.department ? g.department.map { S($0) } : nil], " · "))
                        if !g.skillsText.isEmpty { small(g.skillsText) }
                    }
                    Spacer(minLength: 4)
                    Text(String(g.score)).font(.headline.weight(.black)).foregroundStyle(Fomo.ink)
                    Button(L("刪除")) { Task { await remove("/me/grades/\(g.id)") } }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy)
                }
            }
        }
    }

    // MARK: 合作互評

    @ViewBuilder private var reviewsPanel: some View {
        panel(L("收到的合作互評")) {
            small(L("比賽結束後，隊友可以給你最多 3 個標籤；雙方都送出才會計入。另外一題「實際能力和履歷相符嗎」不會公開，只用來調整推薦時對自填資料的採信程度。"))
            if let r = reviews {
                if !r.overall.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(r.overall.tags) { t in PeerTag(text: t.text) } } }
                small(r.totalText)
                ForEach(r.cases) { c in
                    line
                    VStack(alignment: .leading, spacing: 6) {
                        Text(c.title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                        small(c.line)
                        if c.hidden { small(L("雙方都送出（或期限到了）才會公開。")) }
                        else {
                            if c.tags.isEmpty { small(L("這次沒有收到標籤")) } else { FlowLayout(spacing: 6) { ForEach(c.tags) { t in PeerTag(text: t.text) } } }
                            ForEach(c.comments, id: \.self) { cm in
                                Text(cm).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
            } else { LoadingRow() }
        }
    }

    // MARK: 動作

    private func fill() {
        guard let me = app.me else { return }
        let p = me.profile
        intro = p?.intro ?? ""; avatar = p?.avatar ?? ""
        prefs = ["prefTeam": p?.prefTeam ?? "", "prefComm": p?.prefComm ?? "", "prefPlan": p?.prefPlan ?? ""]
        hours = Swift.max(me.hoursPerWeek, me.committedHours ?? 0); roles = p?.desiredRoles ?? ""; slots = Set(p?.timeSlots ?? [])
    }

    /// 後端每次修改都回傳整份 /me：直接換上去（表單裡還沒儲存的內容不動）
    @discardableResult
    private func mutate(_ done: String, _ work: () async throws -> Me) async -> Bool {
        busy = true; defer { busy = false }
        let ok = await app.run { let me = try await work(); app.me = me; app.unread = me.unreadNotifications }
        if ok { changed(); app.notify(done, .success) }
        return ok
    }
    private func save(_ body: ProfileBody, _ done: String) async { await mutate(done) { try await app.api.put("/me/profile", body, as: Me.self) } }
    private func savePrefs() async {
        let body = ProfileBody(prefTeam: prefs["prefTeam"] ?? "", prefComm: prefs["prefComm"] ?? "", prefPlan: prefs["prefPlan"] ?? "", desiredRoles: roles,
                               timeSlots: Array(slots).sorted(), hoursPerWeek: hours)
        await save(body, L("合作偏好已儲存"))
    }
    private func remove(_ path: String) async { await mutate(L("已更新")) { try await app.api.delete(path, as: Me.self) } }
    private func addSkill() async {
        let note = newNote.trimmingCharacters(in: .whitespaces)
        if await mutate(L("技能已更新"), { try await app.api.put("/me/skills", [SkillBody(skillId: newSkill, level: newLevel, note: note.isEmpty ? nil : note)], as: Me.self) }) { newSkill = 0; newNote = "" }
    }
    private func addCredential() async {
        let type = cred.type
        if await mutate(L("已新增"), { try await app.api.post("/me/credentials", cred.body, as: Me.self) }) { cred = CredentialDraft(type: type) }
    }
    private func addAward() async {
        if await mutate(L("已新增"), { try await app.api.post("/me/awards", award.body, as: Me.self) }) { award = AwardDraft() }
    }
}

/// 新增證照或作品集的表單
struct CredentialDraft {
    var type = "CERTIFICATE"
    /// 0 = 不在對照表內（自行填寫）
    var catalogId = 0
    var title = "", issuer = "", proofUrl = ""
    var tier = 2
    var obtainedOn: Date?
    var skillIds: [Int] = []
    var fromCatalog: Bool { type == "CERTIFICATE" && catalogId > 0 }
    var ready: Bool { fromCatalog || (!title.trimmingCharacters(in: .whitespaces).isEmpty && !skillIds.isEmpty) }
    var body: CredentialBody {
        CredentialBody(type: type, title: fromCatalog ? nil : title.trimmingCharacters(in: .whitespaces), issuer: issuer.trimmingCharacters(in: .whitespaces),
                       obtainedOn: obtainedOn.map { Fmt.ymd($0) }, catalogId: fromCatalog ? catalogId : nil, tier: tier,
                       proofUrl: proofUrl.trimmingCharacters(in: .whitespaces), skillIds: fromCatalog ? [] : skillIds)
    }
}
/// 新增得獎的表單
struct AwardDraft {
    var competition = "", proofUrl = ""
    var level = "CAMPUS", rank = "TOP3"
    var date = Date()
    var skillIds: [Int] = []
    var ready: Bool { !competition.trimmingCharacters(in: .whitespaces).isEmpty && !skillIds.isEmpty }
    var body: AwardBody {
        let proof = proofUrl.trimmingCharacters(in: .whitespaces)
        return AwardBody(competition: competition.trimmingCharacters(in: .whitespaces), level: level, rank: rank, awardDate: Fmt.ymd(date), skillIds: skillIds, proofUrl: proof.isEmpty ? nil : proof)
    }
}

/// 從共用的技能清單選一項（依領域分組）
struct SkillMenu: View {
    @EnvironmentObject var app: AppState
    @Binding var selection: Int
    var placeholder = ""
    var body: some View {
        Picker(placeholder, selection: $selection) {
            Text(placeholder).tag(0)
            ForEach(SkillGroups.of(app.meta?.skills ?? []), id: \.category) { g in
                Section(S(g.category)) { ForEach(g.items) { s in Text(S(s.name)).tag(s.id) } }
            }
        }
        .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
    }
}
enum SkillGroups {
    static func of(_ all: [MetaSkill]) -> [(category: String, items: [MetaSkill])] {
        var order: [String] = [], by: [String: [MetaSkill]] = [:]
        for s in all { if by[s.category] == nil { order.append(s.category) }; by[s.category, default: []].append(s) }
        return order.map { ($0, by[$0] ?? []) }
    }
}

/// 初階／中階／進階
struct TierPicker: View {
    @Binding var level: Int
    var body: some View {
        Picker(L("階級"), selection: $level) { ForEach(1...3, id: \.self) { n in Text(L(Labels.tier[n])).tag(n) } }
            .pickerStyle(.segmented)
    }
}

/// 每筆佐證對應 1 到 max 個技能：從清單加，點 ✕ 拿掉
struct SkillPickerView: View {
    @EnvironmentObject var app: AppState
    @Binding var selection: [Int]
    let max: Int
    @State private var pick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SkillMenu(selection: $pick, placeholder: L("選擇技能…"))
                Button(L("加入")) { if pick > 0, !selection.contains(pick), selection.count < max { selection.append(pick) }; pick = 0 }
                    .buttonStyle(.fomo(.white, small: true)).disabled(pick == 0 || selection.count >= max || selection.contains(pick))
                Text(F("{0}／{1}", selection.count, max)).font(.caption).foregroundStyle(Fomo.muted)
            }
            if !selection.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(selection, id: \.self) { id in
                        Button(action: { selection.removeAll { $0 == id } }) {
                            HStack(spacing: 4) { Text(name(id)); Image(systemName: "xmark").font(.system(size: 10, weight: .black)) }
                                .font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink).padding(.horizontal, 10).padding(.vertical, 6).background(Fomo.cream).clipShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityLabel(Text(F("拿掉 {0}", name(id))))
                    }
                }
            }
        }
    }
    private func name(_ id: Int) -> String { S(app.meta?.skills.first { $0.id == id }?.name ?? String(id)) }
}

/// 可以不填的日期
struct OptionalDateField: View {
    let label: String
    @Binding var date: Date?
    var body: some View {
        HStack(spacing: 8) {
            if let d = date {
                DatePicker(label, selection: Binding(get: { d }, set: { date = $0 }), displayedComponents: .date).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Button(L("不填")) { date = nil }.buttonStyle(.fomo(.ghost, small: true))
            } else {
                Text(label).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                Spacer(minLength: 0)
                Button(L("選日期（選填）")) { date = Date() }.buttonStyle(.fomo(.white, small: true))
            }
        }
    }
}

/// 可合作時段：七天 × 四個時段的格子
struct TimeGrid: View {
    @Binding var slots: Set<String>
    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                T("星期").font(.caption.weight(.heavy)).foregroundStyle(Fomo.muted)
                ForEach(Labels.periods, id: \.self) { p in Text(L(p)).font(.caption.weight(.heavy)).foregroundStyle(Fomo.muted).frame(maxWidth: .infinity) }
            }
            ForEach(0..<7, id: \.self) { d in
                GridRow {
                    Text(L(Labels.days[d])).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
                    ForEach(0..<4, id: \.self) { t in cell("\(d)-\(t)", L(Labels.days[d]) + L(Labels.periods[t])) }
                }
            }
        }
    }
    private func cell(_ key: String, _ label: String) -> some View {
        let on = slots.contains(key)
        return Button(action: { if on { slots.remove(key) } else { slots.insert(key) } }) {
            Text(on ? "✓" : " ").font(.subheadline.weight(.black)).foregroundStyle(Fomo.ink)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Fomo.yellow : Fomo.card).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).stroke(on ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
