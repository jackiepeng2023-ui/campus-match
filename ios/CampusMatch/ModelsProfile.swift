import Foundation

// 個人頁（編輯履歷、成長方向）、個人管理中心、互評、投稿比賽用的請求、回應與畫面文字（3.1）。
// 規則和網頁的 Profile.vue、Account.vue、Review.vue、GrowthPrompt.vue、SubmitCompetition.vue 相同。只用 Foundation，契約測試會編譯這個檔案。

// ---------- AI 成長建議：請 AI 回答（每一次送出前都先預覽內容，本人同意才送）----------
struct AdviceBody: Encodable { let goal: String; let question: String; let sections: [String]; var digest: String? = nil }
/// 這一次會送出的內容（POST /me/growth-advice/preview）：還沒有任何東西送到外部
struct AdvicePreview: Codable {
    let system: String; let text: String; let digest: String; let sections: [GrowthAdviceStatus.Section]; let masked: Int
    let recipient: String; let model: String?; let notSent: [String]; let dailyLimit: Int; let usedToday: Int; let left: Int
}
/// AI 的回答（POST /me/growth-advice）：平台不保存
struct AdviceAnswer: Codable { let answer: String; let truncated: Bool; let label: String; let model: String?; let dailyLimit: Int; let usedToday: Int; let left: Int }

extension GrowthAdviceStatus {
    /// 「請 AI 回答」不能用的說明；可以用是 nil
    var offText: String? {
        if reason == "NO_CONSENT" { return L("你還沒開啟「AI 助理使用外部語言模型」的同意，所以這裡不會把資料送到外部的 AI。要用的話先到個人管理中心的「帳號設定」開啟；不開啟也可以用方式二自己複製去貼。") }
        if !available { return F("{0}，請用方式二自己複製去貼。", L(reason == "SWITCH_OFF" ? "管理員把 AI 功能關掉了" : "這個環境沒有接上 AI")) }
        return nil
    }
    var leftText: String { F("今天還能問 {0} 次", left) }
    var usedUpText: String { F("今天的 {0} 次用完了，明天再問；現在可以用方式二。", dailyLimit) }
}
extension AdvicePreview {
    var intro: String { F("按「同意並送出」之後，下面這段內容會傳到 {0}，由模型 {1} 回答。這是這一次要送出的全部內容。", recipient, model ?? "") }
    var bullets: [String] {
        var out = [F("會送：{0}。", (sections.map { S($0.label) } + [L("你寫的成長目標與問題")]).joined(separator: P("、"))),
                   F("不會送：{0}。", notSent.map { S($0) }.joined(separator: P("、")))]
        if masked > 0 { out.append(F("你寫的文字裡有 {0} 處姓名或聯絡方式，已經換成代號。", masked)) }
        out.append(L("平台不保存這段內容與 AI 的回答，只記錄你這一次同意的時間、帶了哪幾段，以及用量。"))
        out.append(F("今天還能問 {0} 次（每天 {1} 次）。", left, dailyLimit))
        return out
    }
}
/// 方式二複製之後可以貼到哪裡
enum AdviceTargets {
    static let all: [(name: String, url: String)] = [("Claude", "https://claude.ai/new"), ("ChatGPT", "https://chatgpt.com/"), ("Gemini", "https://gemini.google.com/"),
                                                     ("Grok", "https://grok.com/"), ("Perplexity", "https://www.perplexity.ai/")]
}

// ---------- 成長方向：想參加的比賽，還缺哪些技能 ----------
extension Competition {
    /// 還缺的技能：完全沒有的在前，階級還不夠的在後
    var lacking: [SkillItem] { (gaps ?? []) + (weaknesses ?? []) }
    var growthDeadline: String { applyDeadline.map { F("報名截止 {0}（{1}）", Fmt.md($0), Fmt.leftText(daysLeft)) } ?? L("報名日期未公告") }
    var growthWarning: String? { guard let b = blockedBy, !b.isEmpty else { return nil }; return F("注意：{0}", b.map { S($0) }.joined(separator: P("；"))) }
}
extension SkillItem {
    /// 簡報設計（目前初階，要中階）
    var lackText: String { S(name) + (mine.map { F("（目前{0}，要{1}）", S($0), S(required)) } ?? "") }
}

// ---------- 個人頁的三個分頁 ----------
enum ProfileTab: String, Hashable { case view, edit, growth }

// ---------- 編輯履歷 ----------
/// 編輯履歷的七段。順序照網頁：先是別人最先看到的，選填的佐證放後面
enum EditSection: String, CaseIterable, Identifiable {
    case basic, skills, records, awards, prefs, grades, reviews
    var id: String { rawValue }
    var label: String {
        switch self {
        case .basic: return L("基本資料"); case .skills: return L("專業技能"); case .records: return L("證照與作品集"); case .awards: return L("得獎紀錄")
        case .prefs: return L("合作偏好"); case .grades: return L("修課成績"); case .reviews: return L("合作互評")
        }
    }
}
/// 頭像只能從這幾張選（不開放上傳照片）
enum AvatarChoices { static let keys = ["head", "wink", "phone", "cheer"] }
/// 合作偏好的三題（代碼 → 選項）
enum PrefChoices {
    static let all: [(key: String, label: String, options: [(code: String, text: String)])] = [
        ("prefTeam", "合作形式", [("TEAM", "喜歡團隊合作"), ("SOLO", "偏好獨立作業"), ("BOTH", "兩者都可以")]),
        ("prefComm", "溝通方式", [("TEXT", "偏好文字溝通"), ("VOICE", "偏好語音溝通"), ("BOTH", "兩者都可以")]),
        ("prefPlan", "規劃習慣", [("PLAN", "喜歡先規劃"), ("FLEX", "偏好彈性調整"), ("BOTH", "兩者都可以")]),
    ]
}
/// 可合作時段的快速選取：星期 0–6（一到日）× 時段 0–3（上午、中午、下午、晚上）
enum SlotPreset {
    case weekdayEvenings, weekend, all, clear
    var slots: Set<String> {
        var s: Set<String> = []
        for d in 0..<7 { for t in 0..<4 where self == .all || (self == .weekdayEvenings && d < 5 && t == 3) || (self == .weekend && d >= 5) { s.insert("\(d)-\(t)") } }
        return s
    }
}
extension Me {
    /// 證照與作品集（技能自評另外算）
    var records: [Credential] { credentials.filter { $0.type != "SELF" } }
    /// 技能自評時寫的一句佐證：技能名稱 → 那句話
    var selfNotes: [String: String] {
        var out: [String: String] = [:]
        for c in credentials where c.type == "SELF" { if let n = c.note, !n.isEmpty, let s = c.skills { out[s] = n } }
        return out
    }
    /// 分段按鈕旁邊的小字：幾項、幾筆，或「選填」
    func note(_ s: EditSection, reviews: MyReviews?) -> String {
        switch s {
        case .basic, .prefs: return ""
        case .skills: return skills.isEmpty ? L("還沒填") : F("{0} 項", skills.count)
        case .records: return records.isEmpty ? L("選填") : F("{0} 筆", records.count)
        case .awards: return awards.isEmpty ? L("選填") : F("{0} 筆", awards.count)
        case .grades: return grades.isEmpty ? L("選填") : F("{0} 科", grades.count)
        case .reviews: return (reviews?.overall.n ?? 0) > 0 ? F("{0} 則", reviews?.overall.n ?? 0) : ""
        }
    }
    /// 每週時數會被隊伍佔用：這一格不能低於已經答應的時數
    func hoursNote(_ hours: Int) -> String {
        let used = committedHours ?? 0
        return used > 0 ? F("你的隊伍已經佔用每週 {0} 小時，還能投入 {1} 小時。這一格不能低於 {2}；要調低，先退出其中一支隊伍。", used, max(0, hours - used), used)
                        : L("加入隊伍或自己開隊，會佔用這裡的時數；剩下的時數不夠，就不能再加入新的隊伍。")
    }
    var skillsIntro: String {
        F("只做技能自評就能申請與被推薦。修課成績、證照、作品、得獎是選填的佐證：同一項技能有多筆佐證時取最高的一筆，不會加總。階級：{0}。", Labels.bands(levelBands))
    }
    /// 通知會送到哪裡：站內一定有；Email 與手機推播要看這台伺服器有沒有設定
    func channelsText(_ m: Meta?) -> String {
        guard let m = m else { return L("通知會出現在站內的通知中心。") }
        let mail = m.mailEnabled == true, push = m.pushEnabled == true, mailed = mail && emailNotifications == true
        let extra = joined([mailed ? F("寄到你註冊的信箱（{0}）", email) : nil, push ? L("推播到已登記的手機 App") : nil], P("、"))
        let missing: String
        if !mail && !push { missing = L("這台伺服器還沒有設定寄信與手機推播，目前只有站內通知。") }
        else if !mail { missing = L("這台伺服器還沒有設定寄信，目前不會寄到信箱。") }
        else { missing = (mailed ? "" : F("這個帳號的信箱（{0}）是示範或測試用的，不是真的信箱，通知信不會寄出。", email)) + (push ? "" : L("這台伺服器還沒有設定手機推播。")) }
        return F("通知會出現在站內的通知中心{0}。{1}", extra.isEmpty ? "" : F("，也會{0}", extra), missing)
    }
    var studyLine: String { L(Labels.degree[degree] ?? degree) + " " + Fmt.grade(degree, year) + (entryYear.map { F("（{0} 學年度入學）", $0) } ?? "") }
}
extension Meta {
    /// 新訊息的提醒那一段說明後面接的一句
    var gapNote: String { mailEnabled == true && (mailMessageGapMinutes ?? 0) > 0 ? F("；同一個對話 {0} 分鐘內只寄一封信", mailMessageGapMinutes ?? 0) : "" }
}
extension UserSkill {
    /// 3 筆：課程、證照
    var evidenceLine: String {
        var seen: [String] = []
        for e in evidence ?? [] where !seen.contains(e.typeLabel) { seen.append(e.typeLabel) }
        return F("{0} 筆", evidenceCount) + (seen.isEmpty ? "" : P("：") + seen.map { S($0) }.joined(separator: P("、")))
    }
    var hasSelf: Bool { (evidence ?? []).contains { $0.type == "SELF" } }
}
extension Evidence {
    /// 只有本人看得到的明細：92 分（進階）
    var scoreText: String { F("{0} 分（{1}）", score, S(tier)) }
    var stateText: String { L(verified ? "已驗證" : type == "COURSE" ? "成績自填" : "自述") }
    var detailText: String { joined([detail.map { S($0) }, occurredOn], P("・")) }
}
extension Credential {
    var kind: String { L(Labels.evidence[type] ?? type) }
    var subline: String { joined([So(skills), So(issuer), obtainedOn], P("・")) }
}
extension Award {
    var subline: String { joined([Labels.level[level].map { L($0) }, Labels.rank[rank].map { L($0) }], P("・")) + " · " + awardDate }
}
extension Grade {
    var requirementText: String? { requirement.flatMap { Labels.requirement[$0] }.map { L($0) } }
    var skillsText: String { S(skills ?? "") + (pendingSkills.flatMap { $0.isEmpty ? nil : F("（待核准：{0}）", $0) } ?? "") }
}
extension MyReviews {
    var totalText: String { overall.n > 0 ? F("累計 {0} 則互評。", overall.n) : L("還沒有互評。") }
}
extension MyReviews.Case {
    var line: String { closedAt.map { F("{0} 結束 · {1} 則", Fmt.day($0), n) } ?? F("{0} 則", n) }
}

// ---------- 個人管理中心 ----------
extension MyTeamSummary {
    var isActive: Bool { ["OPEN", "FORMED", "IN_PROGRESS"].contains(status) }
    var line: String {
        F("目前 {0}／{1} 人 · 報名截止 {2}{3}", filled + 1, teamSize, Fmt.md(applyDeadline), skillNames.flatMap { $0.isEmpty ? nil : F(" · 想找：{0}", $0) } ?? "")
    }
    var waitingText: String? { pendingApplications > 0 ? F("有 {0} 筆申請在等你回覆", pendingApplications) : nil }
    var periodText: String { Fmt.day(startDate) + P(" ～ ") + Fmt.day(endDate) }
}
extension Engagement {
    var isPending: Bool { status == "PENDING" }
    var line: String {
        (direction == "INVITE" ? F("隊長 {0}（{1}）邀請你", ownerName, S(ownerDepartment)) : F("你申請加入，隊長 {0}（{1}）", ownerName, S(ownerDepartment)))
            + " · " + Fmt.time(createdAt) + (isPending ? F(" · 還有 {0} 小時", Fmt.hoursLeft(dueAt)) : "")
    }
    var chatLabel: String { L(isPending ? "去聊聊" : "看對話") }
}

// ---------- 互評（標籤式）----------
enum ReviewLabels {
    /// 「實際能力和履歷上寫的相符嗎」的五個選項
    static let accuracy = [1: "差很多", 2: "有落差", 3: "大致相符", 4: "相符", 5: "完全相符"]
}
extension PendingReviews {
    /// 還沒送、也還沒逾時的
    var todo: [Item] { items.filter { $0.submittedAt == nil && !$0.missed } }
    var done: [Item] { items.filter { $0.submittedAt != nil } }
    var lead: String {
        F("「{0}」結束了。幫每位隊友選最多 {1} 個標籤，再回答一題。雙方都送出（或 72 小時到期）才會同時公開；標籤會累計在對方的履歷上，那一題不會公開。", caseTitle, maxTags)
    }
    var tagsTitle: String { F("合作起來的感覺（最多選 {0} 個，可以不選）", maxTags) }
    var doneText: String? { done.isEmpty ? nil : F("已經送出：{0}", done.map { $0.name }.joined(separator: P("、"))) }
}
extension PendingReviews.Item {
    var who: String { S(department) + (isOwner ? L(" · 隊長") : "") }
    var dueText: String { F("期限 {0}；逾時沒填會算成沒有回應。", Fmt.time(dueAt)) }
}
/// 一位隊友的回饋草稿
struct ReviewDraft: Identifiable {
    let item: PendingReviews.Item
    var tags: [String] = []
    var matchScore = 0
    var comment = ""
    var id: Int { item.id }
    init(_ item: PendingReviews.Item) { self.item = item; tags = item.tags ?? []; matchScore = item.matchScore ?? 0; comment = item.comment ?? "" }
    /// 勾或取消一個標籤；滿了就不能再加
    mutating func toggle(_ code: String, max: Int) {
        if let i = tags.firstIndex(of: code) { tags.remove(at: i) } else if tags.count < max { tags.append(code) }
    }
    func canPick(_ code: String, max: Int) -> Bool { tags.contains(code) || tags.count < max }
    var accuracyText: String { ReviewLabels.accuracy[matchScore].map { L($0) } ?? L("1 是差很多，5 是完全相符。") }
    var body: ReviewBody {
        let c = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReviewBody(revieweeId: item.revieweeId, tags: tags, matchScore: matchScore, comment: c.isEmpty ? nil : c)
    }
}

// ---------- 學生投稿比賽 ----------
extension SubmissionList {
    var atLimit: Bool { pending >= limit }
    var quotaText: String { atLimit ? F("你有 {0} 筆投稿還在等審核（最多 {1} 筆），等管理員處理完再投。", pending, limit) : F("等審核中 {0}／{1} 筆。", pending, limit) }
}
extension SubmissionList.Item {
    var stateText: String { L(["PENDING": "等待審核", "APPROVED": "已上架", "REJECTED": "沒有通過", "OFF": "已下架"][status] ?? status) }
    var line: String { joined([submittedAt.map { F("{0} 投稿", Fmt.time($0)) }, applyDeadline.map { F("報名截止 {0}", Fmt.md($0)) }], " · ") }
    var rejectText: String? { status == "REJECTED" ? note.flatMap { $0.isEmpty ? nil : F("沒有通過的原因：{0}", $0) } : nil }
    var link: URL? { url.flatMap { URL(string: $0) } }
}
/// 投稿表單
struct SubmissionDraft {
    var name = "", url = "", organizer = "", description = "", category = ""
    var hasDeadline = false
    var deadline = Date()
    var teamMin = 0, teamMax = 0            // 0 = 公告沒寫
    /// "" 公告沒有註明、"yes" 需要、"no" 不需要
    var advisor = ""
    var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return L("請填比賽名稱") }
        let u = url.trimmingCharacters(in: .whitespaces).lowercased()
        if !(u.hasPrefix("https://") || u.hasPrefix("http://")) || u.count < 12 { return L("請填官方網址（https://…）") }
        if teamMin > 0 && teamMax > 0 && teamMax < teamMin { return L("每隊人數的上限不能小於下限") }
        return nil
    }
    var body: SubmitCompetitionBody {
        SubmitCompetitionBody(name: name.trimmingCharacters(in: .whitespaces), organizer: organizer.trimmingCharacters(in: .whitespaces), url: url.trimmingCharacters(in: .whitespaces),
                              applyDeadline: hasDeadline ? Fmt.ymd(deadline) : nil, teamMin: teamMin > 0 ? teamMin : nil, teamMax: teamMax > 0 ? teamMax : nil,
                              advisorRequired: advisor == "yes" ? true : advisor == "no" ? false : nil, category: category.isEmpty ? nil : category,
                              description: description.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    /// 退回過的投稿：把原本填的帶回表單，改好再送一次
    mutating func refill(_ s: SubmissionList.Item) {
        self = SubmissionDraft()
        name = s.name; url = s.url ?? ""; organizer = s.organizer ?? ""; teamMin = s.teamMin ?? 0; teamMax = s.teamMax ?? 0
        if let date = Fmt.ymdDate(s.applyDeadline) { hasDeadline = true; deadline = date }
    }
}
