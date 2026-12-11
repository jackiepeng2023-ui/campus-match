import SwiftUI

/// 編輯履歷（Profile.vue 的編輯分頁）：上面選分段，下面只放選到的那一段（基本資料、專業技能、證照與作品集、得獎紀錄、合作偏好、修課成績、合作互評）。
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
        VStack(alignment: .leading, spacing: 22) {                                                        // .hub
            if let me = app.me {
                HubSide {                                                                                 // .hub-side：分段
                    ForEach(EditSection.allCases) { s in HubButton(text: s.label, on: app.profileSection == s, note: me.note(s, reviews: reviews)) { app.profileSection = s } }
                }
                VStack(alignment: .leading, spacing: 22) {                                                // .edit-main
                    switch app.profileSection {
                    case .basic: basic(me)
                    case .skills: skills(me)
                    case .records: records(me)
                    case .awards: awards(me)
                    case .prefs: preferences(me)
                    case .grades: grades(me)
                    case .reviews: reviewsPanel
                    }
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

    /// h2：標題後面可以接一段小字（選填）
    private func title(_ text: String, note: String = "") -> some View {
        (Text(text).font(.px(22, 900)).tracking(-0.3).foregroundColor(Fomo.ink) + Text(note).font(.px(13, 900)).tracking(-0.3).foregroundColor(Fomo.muted)).css(22, 900)      // 小字在 h2 裡面，跟著是粗體
    }
    /// .pill：小標籤（階級、可信狀態、佐證的種類）
    private func pill(_ text: String, _ tone: Tag.Tone = .cream) -> some View { Tag(text: text, tone: tone) }

    // MARK: 基本資料

    @ViewBuilder private func basic(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("開放找隊友")).mb(6)
            SwitchRow(title: L("開放找隊友與 AI 媒合"), note: L("開啟時，你會出現在「找同學」、隊長的推薦名單和 AI 助理的隊友建議，隊長可以邀請你。關閉後不會被列出、也不會收到邀請；你仍然可以自己申請加入隊伍。"),
                      on: me.profile?.openToInvite == true, disabled: busy) { on in
                Task { await save(ProfileBody(openToInvite: on), L(on ? "已開放：隊長可以找到你、邀請你" : "已關閉：不會被列出，也不會收到邀請")) }
            }
            SwitchRow(title: L("公開證照、作品與得獎的名稱"), note: L("預設公開：登入的同學在你的履歷上看得到證照與作品的名稱、發證單位、日期，得獎的比賽、等級、名次、日期，以及相關技能與是否已驗證。關閉後，別人只看得到你的技能階級與「已驗證／修課成績／自述」。不論開或關，證明連結、成績與分數一律不公開。"),
                      on: me.profile?.showRecords == true, disabled: busy) { on in
                Task { await save(ProfileBody(showRecords: on), L(on ? "已公開名稱與日期" : "已改成不公開")) }
            }
            .mt(10)
        }
        .panel()
        VStack(alignment: .leading, spacing: 0) {
            title(L("頭像與自我介紹")).mb(6)
            VStack(alignment: .leading, spacing: 0) {
                Para(L("頭像"), 13, 800).mb(5)
                FlowLayout(spacing: 10) {                                                                 // .avapick
                    avatarChoice(me, "")
                    ForEach(AvatarChoices.keys, id: \.self) { k in avatarChoice(me, k) }
                }
                Hint(L("頭像只能從這幾張選，不開放上傳照片。")).mt(4)
            }
            .mb(14)
            VStack(alignment: .leading, spacing: 0) {
                Para(L("關於我（選填，最多 300 個字）"), 13, 800).mb(5)
                TextArea(text: $intro, placeholder: L("例：想把課堂上學的企劃和財務分析用在真的題目上，正在找會做介面和簡報的隊友。"), limit: 300, rows: 3)
            }
            .mb(14)
            Button(L("儲存")) { Task { await save(ProfileBody(intro: intro, avatar: avatar), L("已儲存")) } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy)
        }
        .panel()
        HintLink(L("AI 助理的同意、畢業與刪除帳號在"), L("個人管理中心的「帳號設定」"), to: "/account?tab=settings", P("。")).mt(-6).mb(10)
    }

    /// .avapick button：64 見方的格子，選到的是黃底深色框
    private func avatarChoice(_ me: Me, _ key: String) -> some View {
        Button(action: { avatar = key }) {
            AvatarView(name: me.name, avatar: key.isEmpty ? nil : key, size: 52)
                .frame(width: 64, height: 64)
                .background(avatar == key ? Fomo.yellow : Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(avatar == key ? Fomo.ink : Fomo.line, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(key.isEmpty ? L("用姓名的第一個字") : F("松鼠頭像 {0}", key)))
        .accessibilityAddTraits(avatar == key ? .isSelected : [])
    }

    // MARK: 專業技能

    @ViewBuilder private func skills(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("專業技能")).mb(6)
            SubSmall(me.skillsIntro).mb(10)
            VStack(alignment: .leading, spacing: 10) {                                                    // form.row：放不下就各自一列
                VStack(alignment: .leading, spacing: 0) {
                    Para(L("技能自評"), 13, 800).mb(5)
                    SkillMenu(selection: $newSkill, placeholder: L("選擇技能…"))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Para(L("我認為達到"), 13, 800).mb(5)
                    TierPicker(level: $newLevel).frame(width: 120)
                }
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Para(L("一句佐證（選填）"), 13, 800).mb(5)
                        InputField($newNote, L("例：做過兩次課堂提案簡報")).fieldBox()
                            .onChange(of: newNote) { _, new in if new.count > 100 { newNote = String(new.prefix(100)) } }
                    }
                    Button(L("加入")) { Task { await addSkill() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || newSkill == 0)
                }
            }
            .mt(2).mb(4)
            if me.skills.isEmpty { Para(L("還沒有技能。先做一項技能自評。"), 15, color: Fomo.muted).block(.center).padding(.vertical, 30) }
            else {
                // 手機寬度的排法（style.css 的 .skilltable）：五欄排不下，一項技能排成一塊——第一行名稱，第二行階級、可信狀態、佐證幾筆、移除自評
                VStack(alignment: .leading, spacing: 0) {
                    FlowLayout(spacing: 12, lineSpacing: 2) {                                              // tr.sk-head：欄名排成一行小字，下面一條線
                        ForEach([L("技能"), L("階級"), L("可信狀態"), L("佐證（只有你看得到明細）")], id: \.self) { name in
                            FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(name, size: 12, weight: 700, color: Fomo.muted) }
                        }
                    }
                    .block().padding(.bottom, 6).ruleBottom(Fomo.line, Fomo.thin)
                    ForEach(me.skills) { s in
                        let last = s.skillId == me.skills.last?.skillId, shown = open.contains(s.skillId)
                        skillRow(s, note: me.selfNotes[s.name]).padding(.top, 10).padding(.bottom, 4).ruleBottom(Fomo.line, last && !shown ? 0 : 1)
                        if shown { evidence(s).ruleBottom(Fomo.line, last ? 0 : 1) }
                    }
                }
                .mt(8)
            }
        }
        .panel()
    }

    /// tr.sk-row：第一行名稱與類別（下面是自評時寫的那一句），第二行階級、可信狀態、佐證幾筆、移除自評；一行放不下再換行
    private func skillRow(_ s: UserSkill, note: String?) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(S(s.name) + " "); InlineText(S(s.category), size: 13, color: Fomo.muted, line: 22.4) }
                if let n = note { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(n, size: 13, color: Fomo.muted) } }
            }
            .fullRow()
            pill(S(s.tier), s.level >= 3 ? .purple : s.level == 2 ? .blue : .cream)
            pill(S(s.trustLabel), trustTone(s.trust))
            Button(action: { if open.contains(s.skillId) { open.remove(s.skillId) } else { open.insert(s.skillId) } }) {
                BtnText(s.evidenceLine + (open.contains(s.skillId) ? " ▴" : " ▾"))
            }
            .buttonStyle(.fomo(.ghost, small: true))
            .accessibilityAddTraits(open.contains(s.skillId) ? .isSelected : [])
            if s.hasSelf { Button(action: { Task { await remove("/me/skills/\(s.skillId)") } }) { BtnText(L("移除自評")) }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy) }
        }
        .block()
    }
    /// tr.sk-detail：打開的那一塊（底色是頁面的米色）：這項技能的每一筆佐證（只有自己看得到明細）
    private func evidence(_ s: UserSkill) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(s.evidence ?? []) { e in
                FlowLayout(spacing: 10) {
                    pill(S(e.typeLabel))
                    Para(S(e.title), 13, 700)
                    Para(e.scoreText, 13)
                    pill(e.stateText, e.verified ? .green : e.type == "COURSE" ? .blue : .yellow)
                    if !e.detailText.isEmpty { Para(e.detailText, 14, color: Fomo.muted) }
                    if let u = e.proofUrl, let url = URL(string: u) { Link(destination: url) { Para(L("證明連結"), 13).underline() } }
                }
                .padding(.vertical, 3)
            }
        }
        .td().block().background(Fomo.bg)
    }

    // MARK: 證照與作品集

    @ViewBuilder private func records(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("證照與作品集"), note: L("選填")).mb(6)
            SubSmall(L("自己填的先標「自述」；附上證明連結，管理員審核後變成「已驗證」。")).mb(10)
            if !me.records.isEmpty {
                TableWrap { _ in
                    CSSTable(columns: [.auto, .auto, .auto, .auto]) {
                        ForEach(me.records) { c in
                            VStack(alignment: .leading, spacing: 0) {                                     // 標籤後面接名稱（同一行，放不下換行）；下面是對應技能・發證單位・日期
                                FlowLayout(spacing: 0, lineSpacing: 0) { pill(c.kind).padding(.trailing, 4); InlineText(S(c.title)) }
                                if !c.subline.isEmpty { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(c.subline, size: 13, color: Fomo.muted) } }
                            }
                            .td()
                            pill(L(c.verified ? "已驗證" : "自述"), c.verified ? .green : .yellow).td()
                            if let u = c.proofUrl, let url = URL(string: u) { Link(destination: url) { Para(L("證明"), 13).underline().nowrap() }.td() } else { TdEmpty() }
                            Button(action: { Task { await remove("/me/credentials/\(c.id)") } }) { BtnText(L("刪除")) }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy).td()
                                .accessibilityLabel(Text(F("刪除 {0}", c.title)))
                            TableRule()
                        }
                    }
                }
                .mt(8)                                                                                    // 上面那段字下面的 10，加上表格自己上面的 8（表格包在可以左右捲的框裡，兩個間距不合併）
            }
            // .segment 的 margin 是 12／10。前面沒有表格時，上面那段字的 10 和它的 12 合併成 12（已經留了 10，再補 2）
            Segment(options: [(value: "CERTIFICATE", label: L("證照")), (value: "PORTFOLIO", label: L("作品集"))], selection: $cred.type).mt(me.records.isEmpty ? 2 : 12).mb(10)
            VStack(alignment: .leading, spacing: 18) {                                                    // form.stack：每一項之間 18（.stack > * + *；標籤上寫的 gap:8px 對它沒有作用）
                if cred.type == "CERTIFICATE" {
                    SelectBox(options: [(value: 0, label: L("不在對照表內（自行填寫）"))] + (app.meta?.certificateCatalog ?? []).map { (value: $0.id, label: S($0.name) + ($0.skills.map { P("｜") + S($0) } ?? "")) },
                              selection: $cred.catalogId, label: L("證照"))
                    if cred.fromCatalog { SubSmall(L("對照表內的證照：對應的技能由對照表決定，不用自己選。")) }
                }
                if !cred.fromCatalog {
                    InputField($cred.title, L(cred.type == "CERTIFICATE" ? "證照名稱" : "作品名稱，例如：社團活動報名前台")).fieldBox()
                    if cred.type == "CERTIFICATE" { InputField($cred.issuer, L("發證單位（選填）")).fieldBox() }
                    HStack(spacing: 10) { SubSmall(L("我認為達到")); TierPicker(level: $cred.tier).frame(width: 120) }
                    SkillPickerView(selection: $cred.skillIds, max: max)
                }
                VStack(alignment: .leading, spacing: 10) {                                                // div.row：日期和證明連結（放不下換到下一列，間距 10）
                    DateField(date: $cred.obtainedOn, label: L("取得日期")).frame(maxWidth: 170)
                    InputField($cred.proofUrl, L("證明連結（選填，https://…）")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
                }
                Button(F("新增{0}", L(cred.type == "CERTIFICATE" ? "證照" : "作品集"))) { Task { await addCredential() } }
                    .buttonStyle(.fomo(.primary, small: true)).disabled(busy || !cred.ready)
            }
        }
        .panel()
    }

    // MARK: 得獎紀錄

    @ViewBuilder private func awards(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("得獎紀錄"), note: L("選填")).mb(6)
            SubSmall(F("同一場比賽不重複計算；每筆對應 1–{0} 個技能，附證明連結可以送審。", max)).mb(10)
            if !me.awards.isEmpty {
                TableWrap { _ in
                    CSSTable(columns: [.auto, .auto, .auto, .auto]) {
                        ForEach(me.awards) { a in
                            VStack(alignment: .leading, spacing: 0) {
                                FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(a.competition) }
                                if let k = a.skills, !k.isEmpty { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(S(k), size: 13, color: Fomo.muted) } }
                            }
                            .td()
                            FlowLayout(spacing: 0, lineSpacing: 0) {                                      // 等級・名次 後面接標籤
                                InlineText(joined([Labels.level[a.level].map { L($0) }, Labels.rank[a.rank].map { L($0) }], P("・")) + " ", size: 13)
                                pill(L(a.verified == true ? "已驗證" : "自述"), a.verified == true ? .green : .yellow)
                            }
                            .td()
                            FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(a.awardDate, size: 13) }.td()
                            Button(action: { Task { await remove("/me/awards/\(a.id)") } }) { BtnText(L("刪除")) }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy).td()
                                .accessibilityLabel(Text(F("刪除 {0}", a.competition)))
                            TableRule()
                        }
                    }
                }
                .mt(8)                                                                                    // 同上：10 ＋ 8
            }
            VStack(alignment: .leading, spacing: 8) {                                                     // form.formgrid（手機一欄）
                InputField($award.competition, L("比賽名稱")).fieldBox()
                DateField(date: $award.date, label: L("得獎日期"), optional: false)
                SelectBox(options: ["CAMPUS", "NATIONAL", "INTERNATIONAL"].map { (value: $0, label: L(Labels.level[$0] ?? $0)) }, selection: $award.level, label: L("層級"))
                SelectBox(options: ["FIRST", "TOP3", "HONORABLE", "FINALIST"].map { (value: $0, label: L(Labels.rank[$0] ?? $0)) }, selection: $award.rank, label: L("名次"))
                InputField($award.proofUrl, L("證明連結（選填，https://…）")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().fieldBox()
                SkillPickerView(selection: $award.skillIds, max: max)
                Button(L("新增得獎")) { Task { await addAward() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy || award.skillIds.isEmpty)
            }
            .mt(me.awards.isEmpty ? 0 : 10)                                                               // 表單上面的 10：前面沒有表格時，和上面那段字的 10 合併
        }
        .panel()
    }

    // MARK: 合作偏好

    @ViewBuilder private func preferences(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("合作偏好")).mb(6)
            SubSmall(L("這些會顯示在履歷上，幫隊長判斷合不合得來；都可以不填。")).mb(10)
            VStack(alignment: .leading, spacing: 14) {                                                    // .formgrid
                ForEach(PrefChoices.all, id: \.key) { def in
                    LabeledField(label: L(def.label)) {
                        SelectBox(options: [(value: "", label: L("未填"))] + def.options.map { (value: $0.code, label: L($0.text)) },
                                  selection: Binding(get: { prefs[def.key] ?? "" }, set: { prefs[def.key] = $0 }), label: L(def.label))
                    }
                }
                LabeledField(label: L("每週可以投入幾小時"), hint: me.hoursNote(hours)) {
                    NumberField(value: $hours, range: Swift.min(80, Swift.max(0, me.committedHours ?? 0))...80)
                }
                LabeledField(label: L("希望擔任的角色（選填）")) {
                    InputField($roles, L("例：企劃、簡報主講")).fieldBox()
                        .onChange(of: roles) { _, new in if new.count > 60 { roles = String(new.prefix(60)) } }
                }
            }
            .mt(2)
            H3(L("可合作時間（選填）")).mt(18).mb(4)
            SubSmall(L("勾可以討論的時段。只會顯示在履歷上，不影響推薦順序。")).mb(10)
            FlowLayout(spacing: 10) {
                Button(L("平日晚上")) { slots = SlotPreset.weekdayEvenings.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("週末整天")) { slots = SlotPreset.weekend.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("全部選取")) { slots = SlotPreset.all.slots }.buttonStyle(.fomo(.white, small: true))
                Button(L("清除")) { slots = [] }.buttonStyle(.fomo(.white, small: true))
            }
            TimeGrid(slots: $slots).padding(.vertical, 12)
            SubSmall(F("目前：{0}", Labels.slotSummary(Array(slots)))).mb(10)
            Button(L("儲存合作偏好")) { Task { await savePrefs() } }.buttonStyle(.fomo(.primary, small: true)).disabled(busy).mt(10)
        }
        .panel()
    }

    // MARK: 修課成績

    @ViewBuilder private func grades(_ me: Me) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 10, between: true) {
                title(L("修課成績"), note: L("選填，只有你看得到"))
                Button(L(picker ? "收起科目清單" : "從科目清單填分數")) { picker.toggle() }.buttonStyle(.fomo(picker ? .white : .primary, small: true))
            }
            SubSmall(F("科目清單來自學校公告的科目表，每門課對到 1–{0} 個技能。別人看不到成績，只看得到由成績換算的技能階級。", max)).mt(8)
            if picker { CoursePickerView(me: me) { changed() }.mt(10) }
            if me.grades.isEmpty { SubSmall(L("還沒有填成績。")).mt(10).mb(10) }
            else {
                TableWrap { _ in
                    CSSTable(columns: [.auto, .auto, .auto, .auto, .auto]) {
                        Th(L("科目")); Th(L("學期")); Th(L("分數")); Th(L("對應技能")); Th("")
                        TableRule(strong: true)
                        ForEach(me.grades) { g in
                            VStack(alignment: .leading, spacing: 0) {                                     // 科目名稱後面接必修／選修的標籤（同一行，放不下換行）
                                FlowLayout(spacing: 0, lineSpacing: 0) {
                                    InlineText(S(g.course) + " ")
                                    if let r = g.requirementText { pill(r, g.requirement == "REQUIRED" ? .blue : g.requirement == "GENERAL" ? .purple : .cream) }
                                }
                                if let d = g.department, d != me.department { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(S(d), size: 13, color: Fomo.muted) } }
                            }
                            .td()
                            FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(g.semester, size: 13) }.td()
                            Text(String(g.score)).css(14, 700).nowrap().td()
                            FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(g.skillsText, size: 13, color: Fomo.muted) }.td()
                            Button(action: { Task { await remove("/me/grades/\(g.id)") } }) { BtnText(L("刪除")) }.buttonStyle(.fomo(.ghost, small: true)).disabled(busy).td()
                                .accessibilityLabel(Text(F("刪除 {0}", S(g.course))))
                            TableRule()
                        }
                    }
                }
                .mt(10)
            }
        }
        .panel()
    }

    // MARK: 合作互評

    @ViewBuilder private var reviewsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("收到的合作互評")).mb(6)
            SubSmall(L("比賽結束後，隊友可以給你最多 3 個標籤；雙方都送出才會計入。另外一題「實際能力和履歷相符嗎」不會公開，只用來調整推薦時對自填資料的採信程度。")).mb(10)
            if let r = reviews {
                if !r.overall.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(r.overall.tags) { t in PeerTag(text: t.text) } } }
                SubSmall(r.totalText).mt(r.overall.tags.isEmpty ? -2 : 8).mb(10)
                ForEach(r.cases) { c in
                    VStack(alignment: .leading, spacing: 0) {
                        (Text(c.title).font(.px(15, 700)).foregroundColor(Fomo.ink) + Text(" " + c.line).font(.px(13)).foregroundColor(Fomo.muted)).css(15)
                        if c.hidden { SubSmall(So(c.note) ?? L("雙方都送出（或期限到了）才會公開。")) }
                        else {
                            FlowLayout(spacing: 6) {
                                ForEach(c.tags) { t in PeerTag(text: t.text) }
                                if c.tags.isEmpty { SubSmall(L("這次沒有收到標籤")) }
                            }
                            .mt(6)
                            ForEach(c.comments, id: \.self) { cm in
                                Para(cm, 13).block().padding(.horizontal, 12).padding(.vertical, 8).background(Fomo.greyBg).clipShape(RoundedRectangle(cornerRadius: 12)).mt(6)
                            }
                        }
                    }
                    .block().padding(.vertical, 10).ruleTop()
                }
            }
        }
        .panel()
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
    var date: Date?
    var skillIds: [Int] = []
    var ready: Bool { !competition.trimmingCharacters(in: .whitespaces).isEmpty && date != nil && !skillIds.isEmpty }
    var body: AwardBody {
        let proof = proofUrl.trimmingCharacters(in: .whitespaces)
        return AwardBody(competition: competition.trimmingCharacters(in: .whitespaces), level: level, rank: rank, awardDate: date.map { Fmt.ymd($0) } ?? "", skillIds: skillIds, proofUrl: proof.isEmpty ? nil : proof)
    }
}

/// 從共用的技能清單選一項（依領域分組）：select
struct SkillMenu: View {
    @EnvironmentObject var app: AppState
    @Binding var selection: Int
    var placeholder = ""
    /// 已經選過、不能再選的
    var off: Set<Int> = []
    var body: some View {
        SelectBox(options: [(value: 0, label: placeholder)], selection: $selection,
                  groups: SkillGroups.of(app.meta?.skills ?? []).map { g in (name: S(g.category), options: g.items.map { (value: $0.id, label: S($0.name)) }) }, label: placeholder, off: off)
    }
}
enum SkillGroups {
    static func of(_ all: [MetaSkill]) -> [(category: String, items: [MetaSkill])] {
        var order: [String] = [], by: [String: [MetaSkill]] = [:]
        for s in all { if by[s.category] == nil { order.append(s.category) }; by[s.category, default: []].append(s) }
        return order.map { ($0, by[$0] ?? []) }
    }
}

/// 初階／中階／進階：select
struct TierPicker: View {
    @Binding var level: Int
    var body: some View {
        SelectBox(options: (1...3).map { (value: $0, label: L(Labels.tier[$0])) }, selection: $level, label: L("階級"))
    }
}

/// SkillPicker.vue：每筆佐證對應 1 到 max 個技能——從下拉選、按「加入」，下面列出選了哪些，點 ✕ 拿掉
struct SkillPickerView: View {
    @EnvironmentObject var app: AppState
    @Binding var selection: [Int]
    let max: Int
    @State private var pick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 10) {
                SkillMenu(selection: $pick, placeholder: L("選擇技能…"), off: Set(selection)).frame(width: 260)
                Button(L("加入")) { if pick > 0, !selection.contains(pick), selection.count < max { selection.append(pick) }; pick = 0 }
                    .buttonStyle(.fomo(.white, small: true)).disabled(pick == 0 || selection.count >= max)
                SubSmall(F("{0}／{1}", selection.count, max))
            }
            if !selection.isEmpty {
                FlowLayout(spacing: 10) {
                    ForEach(selection, id: \.self) { id in
                        Chip {
                            ChipText(name(id))
                            Button(action: { selection.removeAll { $0 == id } }) { ChipText("✕").underline() }.buttonStyle(.plain).accessibilityLabel(Text(F("拿掉 {0}", name(id))))
                        }
                    }
                }
            }
        }
    }
    private func name(_ id: Int) -> String { S(app.meta?.skills.first { $0.id == id }?.name ?? String(id)) }
}

/// .time-grid：可合作時段——七天 × 四個時段的格子，第一欄是星期
struct TimeGrid: View {
    @Binding var slots: Set<String>
    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow {
                head(L("星期")).frame(width: 44)
                ForEach(Labels.periods, id: \.self) { p in head(L(p)).frame(maxWidth: .infinity) }
            }
            ForEach(0..<7, id: \.self) { d in
                GridRow(alignment: .top) {                                                                // 星期那一格的字靠上（網頁的格子是拉滿整列高、字從上面排），不是放在這一列的正中間
                    head(L(Labels.days[d])).frame(width: 44)
                    ForEach(0..<4, id: \.self) { t in cell("\(d)-\(t)", L(Labels.days[d]) + L(Labels.periods[t])) }
                }
            }
        }
        .frame(maxWidth: 560)
    }
    private func head(_ text: String) -> some View { Para(text, 12, 800).multilineTextAlignment(.center).padding(.horizontal, 3).padding(.vertical, 9) }
    private func cell(_ key: String, _ label: String) -> some View {
        let on = slots.contains(key)
        return Button(action: { if on { slots.remove(key) } else { slots.insert(key) } }) {
            Text(on ? "✓" : " ").font(.px(11, 700)).foregroundStyle(Fomo.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color(hex: 0xFFDD9B) : Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Fomo.ink : Color(hex: 0xE8D5BF), lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
