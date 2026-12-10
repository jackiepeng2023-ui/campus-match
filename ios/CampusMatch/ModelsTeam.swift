import Foundation

// 3.1 主線的資料模型：找比賽、開隊、找隊友（隊伍牆、找同學）、隊伍頁、找老師、履歷、互評。
// 欄位名稱與後端回傳的 JSON 一致；分數類的欄位（fit、score、breakdown…）刻意不解，畫面上不會出現（規格書第 11 節）。
// 只用 Foundation：ios/Checks/contract.sh 會在 Linux 上編譯這個檔案，並用後端的實際回應驗證每個型別都解得開。

// ---------- 找比賽 ----------
struct CompetitionSkill: Codable, Identifiable { let skillId: Int; let name: String; let minLevel: Int; let tier: String; let importance: String; var id: Int { skillId } }
/// 比賽頁的「你會的／還差一點／還缺」：mine 是我的階級，trust 是可信狀態；還缺的技能兩個都是空的
struct SkillItem: Codable, Identifiable { let skillId: Int; let name: String; let core: Bool; let required: String; let mine: String?; let trust: String?; var id: Int { skillId } }
/// 比賽（GET /competitions）；eligible 以下的欄位只有比賽頁（GET /competitions/{id}）才有
struct Competition: Codable, Identifiable {
    struct MyTeam: Codable, Identifiable { let id: Int; let title: String; let status: String }
    struct OpenTeam: Codable, Identifiable { let id: Int; let title: String; let ownerName: String; let seats: Int; let applyDeadline: String? }
    let id: Int; let name: String; let shortName: String; let organizer: String?; let category: String; let level: String
    let url: String?; let description: String?; let eligibilityNote: String?; let scheduleNote: String?; let prize: String?
    let teamMin: Int?; let teamMax: Int?; let advisorRequired: Bool?
    let applyDeadline: String?; let eventDate: String?; let daysLeft: Int?; let status: String
    let sourceUrl: String?; let checkedAt: String?; let attribution: String?; let eligibleDegrees: [String]?
    let skills: [CompetitionSkill]; var wanted: Bool?
    let eligible: Bool?; let blockedBy: [String]?; let reasons: [String]?
    let strengths: [SkillItem]?; let weaknesses: [SkillItem]?; let gaps: [SkillItem]?; let coreMet: Int?; let coreTotal: Int?
    let myCases: [MyTeam]?; let openTeams: [OpenTeam]?
}
/// 想參加的比賽（GET /me/wanted-competitions）
struct WantedList: Codable { let count: Int; let limit: Int; let items: [Competition] }
/// 個人頁成長方向的系統推薦（GET /agents/competitions）：只取清單，不取分數
struct CompetitionRecommendation: Codable { let recommended: [Competition]; let totalEligible: Int? }

// ---------- 隊伍牆（GET /cases/wall）----------
struct TeamCard: Codable, Identifiable {
    struct Comp: Codable { let id: Int; let name: String; let category: String?; let applyDeadline: String?; let daysLeft: Int?; let advisorRequired: Bool? }
    struct Owner: Codable { let id: Int; let name: String; let department: String; let college: String; let degree: String; let year: Int }
    struct Skill: Codable, Identifiable { let skillId: Int; let name: String; let minLevel: Int; let required: Bool; let mine: Bool?; var id: Int { skillId } }
    struct Role: Codable, Identifiable { let id: Int; let need: Int; let hoursPerWeek: Int?; let skills: [Skill] }
    /// 適不適合我：passed 通過硬條件；tags 是白話的理由；blocked 是不能申請的原因
    struct Fit: Codable { let passed: Bool; let roleId: Int; let tags: [String]; let blocked: [String] }
    struct Pending: Codable { let id: Int; let direction: String }
    struct My: Codable { let isOwner: Bool; let isMember: Bool; let pending: Pending? }
    let id: Int; let title: String; let intro: String?; let status: String; let teamSize: Int; let members: Int; let need: Int; let hoursPerWeek: Int?
    let createdAt: String; let competition: Comp; let owner: Owner; let roles: [Role]; let fit: Fit?; let my: My
}

// ---------- 隊伍頁（GET /cases/{id}）----------
struct TeamRoleSkill: Codable, Identifiable { let skillId: Int; let name: String; let category: String?; let minLevel: Int; let isRequired: Bool; var id: Int { skillId } }
struct TeamRole: Codable, Identifiable {
    let id: Int; let roleName: String; let headcount: Int; let filledCount: Int; let hoursPerWeek: Int?
    let pendingInvites: Int; let pendingApplications: Int; let invitable: Int; let inviteLimit: Int?; let skills: [TeamRoleSkill]
}
struct TeamMember: Codable, Identifiable {
    let userId: Int; let name: String; let department: String; let college: String; let degree: String?; let year: Int?
    let isOwner: Bool; let roleName: String?; let joinedAt: String
    var id: Int { userId }
}
/// 我自己在這支隊伍的申請與邀請
struct MyEngagement: Codable, Identifiable { let id: Int; let roleId: Int; let roleName: String; let direction: String; let status: String; let dueAt: String; let createdAt: String }
/// 隊長才看得到的整份申請與邀請
struct TeamEngagement: Codable, Identifiable {
    let id: Int; let roleId: Int; let roleName: String; let direction: String; let status: String; let message: String?
    let dueAt: String; let createdAt: String; let decidedAt: String?
    let userId: Int; let name: String; let department: String; let college: String; let degree: String; let year: Int
}
struct TeamDetail: Codable, Identifiable {
    let id: Int; let title: String; let type: String; let description: String; let status: String; let teamSize: Int; let need: Int; let hoursPerWeek: Int?
    let applyDeadline: String; let startDate: String; let endDate: String; let createdAt: String; let closedAt: String?; let closeResult: String?
    let ownerId: Int; let ownerName: String; let ownerDepartment: String; let ownerCollege: String; let isOwner: Bool; let isMember: Bool
    let competitionId: Int?; let competitionName: String?; let competitionCategory: String?; let competitionDeadline: String?; let competitionEventDate: String?
    let competitionUrl: String?; let competitionTeamMin: Int?; let competitionTeamMax: Int?; let competitionAdvisorRequired: Bool?; let competitionCheckedAt: String?; let daysLeft: Int?
    /// 每隊人數：比賽有公告就是比賽的；沒有公告由隊長填（sizeByCaptain）。sizeConfirmedAt 是隊長按「人數確認」的時間
    let sizeMin: Int?; let sizeMax: Int?; let sizeByCaptain: Bool?; let sizeConfirmedAt: String?
    /// 報名追蹤：registeredAt 標記已報名的時間；rosterLocked 名單鎖定；advisorFoundAt 隊長勾「已找到指導老師」的時間
    let registeredAt: String?; let rosterLocked: Bool?; let advisorFoundAt: String?
    let roles: [TeamRole]; let members: [TeamMember]; let myEngagements: [MyEngagement]; let engagements: [TeamEngagement]?
    let pendingReviews: Int
}
/// 我參加的隊伍（GET /cases?member=true），含已經結束的
struct MyTeamSummary: Codable, Identifiable {
    let id: Int; let title: String; let type: String; let status: String; let teamSize: Int; let applyDeadline: String; let startDate: String; let endDate: String
    let createdAt: String; let closeResult: String?; let ownerId: Int; let ownerName: String; let ownerDepartment: String; let ownerCollege: String
    let headcount: Int; let filled: Int; let skillNames: String?; let roleNames: String?; let pendingApplications: Int; let pendingReviews: Int?; let isMember: Bool
}
/// 我的申請與邀請（GET /me/engagements）
struct Engagement: Codable, Identifiable {
    let id: Int; let direction: String; let status: String; let message: String?; let dueAt: String; let createdAt: String; let decidedAt: String?
    let roleId: Int; let roleName: String; let caseId: Int; let caseTitle: String; let caseType: String; let caseStatus: String
    let ownerName: String; let ownerDepartment: String
}
/// 送出申請或邀請之後的回應
struct EngagementCreated: Codable { let id: Int; let status: String; let dueAt: String }
/// 隊長看的推薦名單（GET /roles/{id}/recommendations）：只取人與白話的理由
struct Recommendations: Codable {
    struct Person: Codable, Identifiable {
        let userId: Int; let name: String; let college: String; let dept: String; let degree: String; let year: Int
        let hoursPerWeek: Int; let freeHours: Int?; let reasons: [String]; let blockedBy: [String]
        var id: Int { userId }
    }
    struct Role: Codable { let id: Int; let roleName: String; let headcount: Int; let filled: Int; let pendingInvites: Int; let invitable: Int }
    let role: Role; let recommended: [Person]; let blocked: [Person]
}

// ---------- 找同學（GET /people）----------
struct ReviewTag: Codable, Identifiable { let code: String; let label: String; let count: Int; var id: String { code } }
struct PeoplePage: Codable {
    struct Need: Codable, Identifiable { let skillId: Int; let name: String; let required: Bool; var id: Int { skillId } }
    /// 排序依據：TEAM 依我的隊伍還缺的技能；DEPARTMENT 依系所遠近；SKILL 依指定的技能
    struct Basis: Codable { let type: String; let caseId: Int?; let roleId: Int?; let teamTitle: String?; let invitable: Int?; let needs: [Need]?; let skillId: Int?; let skillName: String? }
    struct Skill: Codable, Identifiable { let skillId: Int; let name: String; let tier: String; let wanted: Bool?; var id: Int { skillId } }
    struct Pending: Codable { let id: Int; let direction: String }
    struct Person: Codable, Identifiable {
        let userId: Int; let name: String; let department: String; let college: String; let degree: String; let year: Int
        let avatar: String?; let intro: String?; let hoursPerWeek: Int?; let freeHours: Int?; let relation: String
        let skills: [Skill]; let moreSkills: Int?; let tags: [ReviewTag]; let timeSlots: [String]
        let reasons: [String]; let blocked: [String]; let recommended: Bool; let medal: Int?; let pending: Pending?
        var id: Int { userId }
    }
    struct MyTeam: Codable, Identifiable { let caseId: Int; let roleId: Int; let title: String; let competition: String?; var id: Int { caseId } }
    let basis: Basis; let items: [Person]; let myTeams: [MyTeam]
    let page: Int; let pages: Int; let size: Int; let total: Int; let filtered: Int; let recommendedTotal: Int?
}

// ---------- 找老師（GET /teachers/ranking）----------
struct TeacherRanking: Codable {
    struct Need: Codable, Identifiable { let skillId: Int; let name: String; let core: Bool; var id: Int { skillId } }
    /// 排序依據：COMPETITION 依比賽需要的技能；DEPARTMENT 我的系所優先
    struct Basis: Codable { let type: String; let competitionId: Int?; let competitionName: String?; let department: String?; let college: String? }
    struct Department: Codable, Identifiable { let id: Int; let name: String; let count: Int }
    struct Teacher: Codable, Identifiable {
        let teacherId: Int; let name: String; let title: String?; let department: String?; let departmentId: Int?; let college: String?
        let expertise: String?; let coaching: String?; let coachingHit: String?; let matched: [Need]?; let profileUrl: String?
        let relation: String?; let section: String?
        var id: Int { teacherId }
    }
    let basis: Basis; let items: [Teacher]; let needs: [Need]?; let departments: [Department]
    let page: Int; let pages: Int; let size: Int; let total: Int; let filtered: Int; let from: Int?; let to: Int?
    let matchedTotal: Int?; let matchedFiltered: Int?; let crawledAt: String?
}

// ---------- 履歷（GET /users/{id}/resume）：別人看到的樣子，沒有分數、成績、學號、Email ----------
struct Resume: Codable, Identifiable {
    struct Skill: Codable, Identifiable { let skillId: Int; let name: String; let category: String; let tier: String; let trustLabel: String; let evidenceTypes: [String]?; let note: String?; var id: Int { skillId } }
    struct Record: Codable, Identifiable { let id: Int; let type: String; let title: String; let issuer: String?; let obtainedOn: String?; let skills: String?; let verified: Bool }
    struct AwardItem: Codable, Identifiable { let id: Int; let competition: String; let level: String; let rank: String; let awardDate: String; let skills: String?; let verified: Bool? }
    struct Team: Codable, Identifiable { let id: Int; let title: String; let competition: String?; let isOwner: Bool; let closedAt: String? }
    let id: Int; let name: String; let degree: String; let year: Int; let department: String; let college: String; let isMe: Bool
    let avatar: String?; let intro: String?; let openToInvite: Bool; let showRecords: Bool; let hoursPerWeek: Int?
    let prefTeam: String?; let prefComm: String?; let prefPlan: String?; let desiredRoles: String?; let timeSlots: [String]
    let skills: [Skill]; let credentials: [Record]; let awards: [AwardItem]; let tags: [ReviewTag]; let teams: [Team]; let reviewCount: Int
}

// ---------- 互評（標籤式）----------
struct PendingReviews: Codable {
    struct TagOption: Codable, Identifiable { let code: String; let label: String; var id: String { code } }
    struct Item: Codable, Identifiable {
        let id: Int; let revieweeId: Int; let name: String; let department: String; let dueAt: String; let submittedAt: String?; let missed: Bool; let isOwner: Bool
        let tags: [String]?; let matchScore: Int?; let comment: String?
    }
    let caseId: Int; let caseTitle: String; let caseType: String; let maxTags: Int; let tagOptions: [TagOption]; let items: [Item]
}
/// 我收到的回饋（GET /me/reviews）：只有本人看得到留言
struct MyReviews: Codable {
    struct Overall: Codable { let n: Int; let tags: [ReviewTag] }
    struct Case: Codable, Identifiable { let caseId: Int; let title: String; let closedAt: String?; let n: Int; let hidden: Bool; let tags: [ReviewTag]; let comments: [String]; var id: Int { caseId } }
    let overall: Overall; let cases: [Case]
}

// ---------- 學生投稿比賽（GET /me/competition-submissions）----------
struct SubmissionList: Codable {
    struct Item: Codable, Identifiable { let id: Int; let name: String; let status: String; let url: String?; let applyDeadline: String?; let note: String?; let createdAt: String? }
    let items: [Item]; let limit: Int; let pending: Int
}

// ---------- AI 成長建議（GET /me/growth-advice/status）----------
struct GrowthAdviceStatus: Codable {
    struct Section: Codable, Identifiable { let key: String; let label: String; var id: String { key } }
    let available: Bool; let reason: String?; let aiConsent: Bool; let model: String?; let recipient: String?
    let dailyLimit: Int; let usedToday: Int; let left: Int; let maxGoal: Int; let maxQuestion: Int; let sections: [Section]
}

// ---------- 請求 body ----------
struct TeamSkillBody: Encodable { let skillId: Int; let required: Bool; let minLevel: Int }
/// 開隊（POST /cases）：sizeConfirmed 必填；比賽沒有公告每隊人數時要帶 sizeMin、sizeMax
struct TeamBody: Encodable {
    let competitionId: Int; let title: String; let need: Int; let skills: [TeamSkillBody]; let intro: String
    let hoursPerWeek: Int?; let sizeMin: Int?; let sizeMax: Int?; let sizeConfirmed: Bool
}
struct SizeBody: Encodable { let sizeMin: Int?; let sizeMax: Int? }
struct RecruitBody: Encodable { let need: Int?; let hoursPerWeek: Int? }
struct AdvisorBody: Encodable { let found: Bool }
struct EngagementBody: Encodable { let direction: String; let userId: Int?; let message: String? }
struct ReviewBody: Encodable { let revieweeId: Int; let tags: [String]; let matchScore: Int; let comment: String? }
/// 履歷與合作偏好（PUT /me/profile）：沒帶的欄位不變；空字串清掉
struct ProfileBody: Encodable {
    var openToInvite: Bool? = nil; var intro: String? = nil; var avatar: String? = nil
    var prefTeam: String? = nil; var prefComm: String? = nil; var prefPlan: String? = nil; var desiredRoles: String? = nil
    var timeSlots: [String]? = nil; var showRecords: Bool? = nil; var hoursPerWeek: Int? = nil; var notifyTeam: Bool? = nil; var notifyMessage: Bool? = nil
}
struct SubmitCompetitionBody: Encodable {
    let name: String; let organizer: String?; let url: String; let applyDeadline: String?; let teamMin: Int?; let teamMax: Int?; let advisorRequired: Bool?
    let category: String?; let description: String?
}

// ---------- 其他回應 ----------
/// 加入或移除想參加的比賽之後的回應
struct WantResult: Codable { let wanted: Bool; let count: Int; let limit: Int }
/// 退出隊伍之後的回應
struct LeaveResult: Codable { let left: Bool; let caseId: Int }

// ---------- 顯示用文字：找比賽 ----------
extension Competition {
    var displayName: String { shortName.isEmpty ? name : shortName }
    var isClosed: Bool { status == "CLOSED" }
    /// 卡片右上角的狀態
    var stateText: String { L(isClosed ? "已截止" : applyDeadline != nil ? "報名中" : "日期未公告") }
    var deadlineText: String {
        guard let d = applyDeadline else { return L("報名日期未公告") }
        return joined([F("報名截止 {0}", Fmt.md(d)), Fmt.leftText(daysLeft)], " · ")
    }
    /// 快截止（7 天內）要標出來
    var urgent: Bool { if let d = daysLeft { return d >= 0 && d <= 7 }; return false }
    var sizeText: String { F("每隊 {0}", Fmt.teamSize(teamMin, teamMax)) }
    var sizeNote: String { L(teamMin == 1 && (teamMax ?? 0) > 1 ? "一個人也能報" : "含隊長") }
    var advisorText: String { L(advisorRequired == true ? "需要" : advisorRequired == false ? "不需要" : "未註明") }
    var eventText: String { eventDate.map { F("比賽 {0}", Fmt.md($0)) } ?? L("比賽日未公告") }
    var checkedText: String { L("報名在主辦單位的網站完成。日期與資格以官方公告為準") + (checkedAt.map { F("（資料查證日 {0}）", $0) } ?? "") + "。" }
    var link: URL? { (url ?? sourceUrl).flatMap { URL(string: $0) } }
    /// 我已經會的技能（比賽頁才有）
    var have: Set<Int> { Set((strengths ?? []).map { $0.skillId }) }
    var haveText: String { have.isEmpty ? L("這些你還沒有紀錄也沒關係：可以找會的隊友，或到個人頁補上你的經驗。") : F("打勾的 {0} 項你已經會，其餘可以找隊友補。", have.count) }
    var warningText: String? { guard eligible == false, let b = blockedBy, !b.isEmpty else { return nil }; return F("注意：{0}", b.map { S($0) }.joined(separator: "；")) }
    /// 我在這場比賽還沒結束的隊伍（同一場比賽只能參加一隊）
    var myTeam: MyTeam? { (myCases ?? []).first { ["OPEN", "FORMED", "IN_PROGRESS"].contains($0.status) } }
    /// 可以開隊：還能報名、報名日期已公告、不是個人賽
    var canOpen: Bool { status == "OPEN" && applyDeadline != nil && teamMax != 1 }
    /// 不能開隊的原因（標題、說明）
    var cannotOpen: (title: String, note: String) {
        if isClosed { return (L("報名已經截止"), L("這場比賽不能再開隊或申請。")) }
        if applyDeadline == nil { return (L("報名日期還沒公告"), L("公告之後就能開隊。")) }
        return (L("這是個人賽"), L("個人賽不需要隊友，直接到官方網站報名。"))
    }
    /// 搜尋用：名稱、簡稱、主辦單位、技能
    func matches(_ keyword: String) -> Bool {
        let kw = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        return kw.isEmpty || (name + shortName + (organizer ?? "") + skills.map { $0.name }.joined(separator: " ")).lowercased().contains(kw)
    }
}
extension WantResult { var message: String { wanted ? F("已加入想參加的比賽（{0}／{1}）", count, limit) : L("已從想參加的比賽移除") } }

// ---------- 顯示用文字：隊伍 ----------
extension TeamCard {
    var ownerLine: String { F("隊長 {0}（{1} {2}）", owner.name, S(owner.department), Fmt.grade(owner.degree, owner.year)) }
    var countLine: String { F("目前 {0}／{1} 人 · 缺 {2} 人", members, teamSize, need) + (hoursPerWeek.map { F(" · 每週 {0} 小時", $0) } ?? "") }
    var skills: [Skill] { roles.flatMap { $0.skills } }
    var deadlineText: String { joined([competition.applyDeadline.map { F("報名截止 {0}", Fmt.md($0)) }, Fmt.leftText(competition.daysLeft)], " · ") }
    /// 我和這支隊伍之間還在等回覆的申請或邀請
    var pendingText: String? { my.pending.map { L($0.direction == "INVITE" ? "隊長邀請了你" : "等回覆中") } }
}
extension TeamCard {
    /// 隊伍牆卡片右上角：12/23 截止
    var closeText: String { competition.applyDeadline.map { F("{0} 截止", Fmt.md($0)) } ?? "" }
    var urgent: Bool { if let d = competition.daysLeft { return d <= 7 }; return false }
    /// 隊伍牆卡片的一行：隊名、隊長、人數、每週時數
    var metaLine: String {
        F("{0} · 隊長 {1}（{2}）· 目前 {3}／{4} 人", title, owner.name, S(owner.department), members, teamSize) + (hoursPerWeek.map { F(" · 每週 {0} 小時", $0) } ?? "")
    }
    var needText: String { F("缺 {0} 人", need) }
    /// 卡片上最多列 4 項技能
    var topSkills: [Skill] { Array(skills.prefix(4)) }
    /// 卡片上和我有關的一行：我是隊長、我的隊伍、等回覆，或白話的適合理由。plain 是不能申請的原因（不是標籤）
    var notes: (tags: [String], green: Bool, plain: String?) {
        if my.isOwner { return ([L("我是隊長")], false, nil) }
        if my.isMember { return ([L("我的隊伍")], false, nil) }
        if let p = my.pending { return ([L(p.direction == "INVITE" ? "隊長邀請了你" : "已申請，等回覆")], false, nil) }
        if let f = fit, f.passed { return (f.tags.map { S($0) }, true, nil) }
        if let f = fit, let first = f.blocked.first { return ([], false, S(first)) }
        return ([], false, nil)
    }
    var openLabel: String { L(my.isMember || my.isOwner ? "進隊伍頁" : "看看這隊") }
    /// 搜尋後的類別（隊伍牆的篩選鈕）
    var category: String { competition.category ?? "" }
}
extension MyTeamSummary {
    /// 比賽結束、還沒給隊友回饋
    var reviewTodo: TodoItem? {
        guard let n = pendingReviews, n > 0 else { return nil }
        return TodoItem(id: "r\(id)", engagementId: nil, link: "/cases/\(id)/review", go: L("給回饋"), title: F("「{0}」結束了，給隊友一點回饋", title), body: F("還有 {0} 位隊友沒評。雙方都送出後才會公開。", n))
    }
}

// ---------- 顯示用文字：找老師 ----------
extension TeacherRanking {
    var byCompetition: Bool { basis.type == "COMPETITION" }
    /// 提示條：這份名單怎麼排的
    var explain: String {
        if byCompetition {
            return F("共 {0} 位老師，全部依優先順序排列：先排專長相符的 {1} 位，再排其他 {2} 位。順序代表和「{3}」需要的技能相符的程度，不是對老師的評價。",
                     total, matchedTotal ?? 0, total - (matchedTotal ?? 0), basis.competitionName ?? "")
        }
        return F("共 {0} 位老師，全部依優先順序排列：先排和你同系（{1}）的老師，再排同學院、其他學院；同一層裡有競賽指導經歷的排前面。選一場比賽，就會改依那場比賽需要的技能排。", total, S(basis.department ?? ""))
    }
    func sectionTitle(_ section: String?) -> String {
        section == "MATCHED" ? F("專長相符（{0} 位）", matchedFiltered ?? 0) : F("其他老師（{0} 位）", filtered - (matchedFiltered ?? 0))
    }
    var heading: String {
        guard let first = items.first else { return L("老師") }
        return byCompetition ? sectionTitle(first.section) : F("全部老師（{0} 位）", filtered)
    }
    var rangeText: String {
        guard filtered > 0, let a = from, let b = to else { return "" }
        return F("第 {0}–{1} 位 · 每頁 {2} 位", a, b, size)
    }
    var footnote: String {
        L("藍色標籤是系統依系所網頁的專長文字整理出的技能，沒有逐筆審核，以系所網頁為準。") + (crawledAt.map { F("資料擷取日 {0}。", $0) } ?? "")
            + L("平台沒有老師的聯絡方式，也不會替你聯絡老師。老師若不希望被列出，可以請平台管理員下架。")
    }
}
extension TeacherRanking.Teacher {
    var expertiseText: String { F("專長：{0}", expertise.flatMap { $0.isEmpty ? nil : $0 } ?? L("系所網頁沒有列出")) }
    /// 系所遠近，加上有沒有同類競賽的指導經歷
    var relationLine: String { joined([relation.flatMap { Labels.relation[$0] }.map { L($0) }, So(coachingHit)], " · ") }
    var link: URL? { profileUrl.flatMap { URL(string: $0) } }
}

// ---------- 顯示用文字：履歷 ----------
extension Resume {
    /// 學院　／　系所　／　年級
    var subtitle: String { [S(college), S(department), Fmt.grade(degree, year)].joined(separator: "　／　") }
    var inviteText: String { L(openToInvite ? "開放被邀請" : "目前不接受邀請") }
    var hoursText: String? { hoursPerWeek.map { F("每週可投入 {0} 小時", $0) } }
    var introEmpty: String { L(isMe ? "還沒寫自我介紹。到「編輯履歷」寫一段話，讓隊長知道你想做什麼。" : "還沒寫自我介紹。") }
    var skillsEmpty: String { L(isMe ? "還沒有技能。到「編輯履歷」做技能自評，只填這一項就能申請與被推薦。" : "還沒有達到初階的技能。") }
    /// 合作偏好的六列：標題、內容
    var preferences: [(key: String, value: String)] {
        let blank = L("未填")
        return [
            (L("合作形式"), prefTeam.flatMap { Labels.prefTeam[$0] }.map { L($0) } ?? blank),
            (L("溝通方式"), prefComm.flatMap { Labels.prefComm[$0] }.map { L($0) } ?? blank),
            (L("規劃習慣"), prefPlan.flatMap { Labels.prefPlan[$0] }.map { L($0) } ?? blank),
            (L("每週可投入"), hoursPerWeek.map { F("{0} 小時", $0) } ?? blank),
            (L("可合作時間"), Labels.slotSummary(timeSlots)),
            (L("希望角色"), desiredRoles.flatMap { $0.isEmpty ? nil : $0 } ?? blank),
        ]
    }
    var reviewNote: String { reviewCount > 0 ? F("來自 {0} 則隊友的互評。雙方都送出後才會計入。", reviewCount) : L("還沒有互評。比賽結束後，隊友給的標籤會累計在這裡。") }
    /// 本人才看得到的提示：證照、作品與得獎這一區別人看不看得到
    var recordsHint: String {
        L(showRecords ? "這一區登入的同學都看得到：名稱、發證單位或獎項名次、日期、相關技能與是否已驗證；沒有證明連結、成績與分數。不想公開的話，到「編輯履歷」關掉「公開證照、作品與得獎的名稱」。"
                      : "你關掉了公開，這一區目前只有你看得到。到「編輯履歷」打開「公開證照、作品與得獎的名稱」，別人就看得到。")
    }
}
extension Resume.Skill {
    /// 進階 · 修課成績（課程）
    var line: String {
        let types = (evidenceTypes ?? []).map { S($0) }
        return S(tier) + " · " + S(trustLabel) + (types.isEmpty ? "" : "（" + types.joined(separator: "、") + "）")
    }
}
extension ReviewTag { var text: String { "\(S(label)) ×\(count)" } }
extension Resume.Team {
    var line: String { F("隊伍「{0}」", title) + (isOwner ? L(" · 隊長") : "") + (closedAt.map { F(" · {0} 結束", Fmt.day($0)) } ?? "") }
}
extension Resume.Record {
    var line: String { joined([L(type == "CERTIFICATE" ? "證照" : "作品集"), issuer, obtainedOn, L(verified ? "已驗證" : "自述")], " · ") }
    var skillsLine: String? { skills.flatMap { $0.isEmpty ? nil : F("相關技能：{0}", $0) } }
}
extension Resume.AwardItem {
    var line: String { joined([Labels.level[level].map { L($0) } ?? level, Labels.rank[rank].map { L($0) } ?? rank, awardDate, L(verified == true ? "已驗證" : "自述")], " · ") }
    var skillsLine: String? { skills.flatMap { $0.isEmpty ? nil : F("相關技能：{0}", $0) } }
}
