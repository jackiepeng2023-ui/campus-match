import Foundation

// AI 助理的資料模型（3.1）：回覆、每一步、卡片、待確認的開隊草稿。
// 給學生看的內容不含分數（規格書第 11 節）：卡片只有白話的理由、階級與可信狀態。只用 Foundation，Linux 上的契約測試會編譯這個檔案。

struct AssistantStatus: Codable {
    struct Tool: Codable, Identifiable { let name: String; let agent: String; var id: String { name } }
    let llmEnabled: Bool; let aiConsent: Bool; let mode: String; let model: String?; let notice: String?
    let dailyLimit: Int; let usedToday: Int; let maxSteps: Int; let tools: [Tool]?
}
struct AssistantPosted: Codable { let sessionId: Int; let userMessageId: Int; let assistantMessageId: Int; let status: String }
struct AssistantStep: Codable, Identifiable { let seq: Int; let agent: String; let tool: String; let summary: String; let ok: Bool; let durationMs: Int?; var id: Int { seq } }
struct AssistantChecks: Codable { let ok: Bool; let unverified: [String]; let unknownTokens: [String] }
struct AssistantMessage: Codable, Identifiable {
    let id: Int; let role: String; var content: String; let mode: String?; let status: String; let notice: String?; let stop: String?
    let durationMs: Int?; let toolCalls: Int?; let llmCalls: Int?; let steps: [AssistantStep]?; let cards: [JSONValue]?; let checks: AssistantChecks?
    var toolErrors: Int? = nil
    /// 這則回覆有沒有幫助：1 有、-1 沒有、空的是還沒按
    var feedback: Int?; let createdAt: String?
}
struct AssistantSession: Codable, Identifiable { let id: Int; let title: String?; let messages: [AssistantMessage] }
/// 對話紀錄的一列（GET /assistant/sessions）
struct AssistantSessionSummary: Codable, Identifiable { let id: Int; let title: String?; let createdAt: String?; let updatedAt: String?; let messages: Int }
struct MessageBody: Encodable { let sessionId: Int?; let text: String }
struct FeedbackBody: Encodable { let value: Int; var note: String? = nil }

// ---------- 卡片（cards[].type）：profile／competitions／competition／competition_list／teammates／teachers／action ----------
struct ProfileCard: Codable {
    struct Top: Codable, Identifiable { let name: String; let tier: String; let trustLabel: String; var id: String { name } }
    let total: Int; let top: [Top]; let byTier: [String: Int]; let byTrust: [String: Int]
}
/// 推薦的比賽：rated 表示這一場是依我的技能評估過的；notes 是白話的理由
struct CompetitionsCard: Codable {
    struct Item: Codable, Identifiable {
        let id: Int; let name: String; let shortName: String; let organizer: String?; let category: String; let applyDeadline: String?; let daysLeft: Int?
        let teamMin: Int?; let teamMax: Int?; let advisorRequired: Bool?; let status: String
        let rated: Bool?; let notes: [String]?; let blockedBy: [String]?
        let strengths: [SkillItem]?; let weaknesses: [SkillItem]?; let gaps: [SkillItem]?
        var level: String? = nil; var url: String? = nil; var sourceUrl: String? = nil; var checkedAt: String? = nil; var skills: [CompetitionSkill]? = nil
    }
    struct Skipped: Codable { let closed: Int?; let ineligible: Int?; let unrelated: Int? }
    let recommended: [Item]; let totalEligible: Int?; let skipped: Skipped?
}
struct CompetitionListCard: Codable { let keyword: String?; let items: [CompetitionsCard.Item] }
struct TeammatesCard: Codable {
    struct Person: Codable, Identifiable {
        let userId: Int; let name: String; let department: String; let college: String?; let degree: String?; let year: Int?; let hoursPerWeek: Int?
        let fills: [SkillItem]?; let partial: [SkillItem]?; let why: [String]
        var id: Int { userId }
    }
    struct Blocked: Codable, Identifiable { let name: String; let reason: String; var id: String { name + reason } }
    struct Pick: Codable, Identifiable { let userId: Int; let name: String; let department: String; let fills: [String]; var id: Int { userId } }
    struct Suggested: Codable { let picks: [Pick]; let remainingGaps: [String]?; let coveredAfter: Int?; let total: Int? }
    struct Context: Codable { let title: String?; let hoursPerWeek: Int?; let seats: Int?; var startDate: String? = nil; var endDate: String? = nil }
    /// 需要的技能現在有沒有人會：MET 有人會、BELOW 有人會但階級不夠、其他是還沒人會
    struct Coverage: Codable, Identifiable { let skillId: Int; let name: String; let importance: String?; let status: String; let by: [String]?; let best: String?; let required: String; var id: Int { skillId } }
    let context: Context?; let gaps: [SkillItem]; let candidates: [Person]; let blocked: [Blocked]?; let suggestedTeam: Suggested; let totalCandidates: Int?
    var coverage: [Coverage]? = nil
}
struct TeachersCard: Codable {
    struct Skill: Codable, Identifiable { let skillId: Int; let name: String; let importance: String?; var id: Int { skillId } }
    struct Teacher: Codable, Identifiable {
        let teacherId: Int; let name: String; let title: String?; let department: String?; let college: String?; let expertise: String?
        let matchedSkills: [Skill]?; let missingSkills: [String]?; let reasons: [String]; let toConfirm: [String]; let profileUrl: String?
        var sourceUrl: String? = nil
        var id: Int { teacherId }
    }
    struct Context: Codable { let competitionId: Int?; let title: String?; let advisorRequired: Bool? }
    let context: Context?; let teachers: [Teacher]; let totalMatched: Int?
}
/// 待確認的開隊草稿（D56）：助理只準備草稿，本人按下確認才會開隊、送出邀請
struct ActionPayload: Codable {
    struct Role: Codable {
        struct Skill: Codable { let name: String; let minLevel: Int; let isRequired: Bool? }
        let roleName: String; let headcount: Int; let hoursPerWeek: Int?; let inviteUserId: Int?; let inviteName: String?; let inviteDepartment: String?
        var skills: [Skill]? = nil
    }
    let title: String; let teamSize: Int; let applyDeadline: String; let startDate: String; let endDate: String
    let description: String?; let competitionId: Int?; let competitionName: String?; let advisorTeacherId: Int?; let advisorName: String?; let roles: [Role]
}
struct ActionResult: Codable {
    struct Row: Codable { let userId: Int?; let name: String?; let role: String?; let reason: String? }
    let caseId: Int?; let title: String?; let invited: [Row]?; let failed: [Row]?; let error: String?
}
struct ActionCard: Codable { let actionId: Int; let title: String; let status: String; let payload: ActionPayload; let result: ActionResult? }
/// 確認或取消之後的回應（POST /assistant/actions/{id}/confirm、cancel）
struct AssistantAction: Codable { let id: Int; let title: String; let status: String; let payload: ActionPayload; let result: ActionResult? }

// ---------- 顯示用文字 ----------
enum AssistantLabels {
    /// 每一步在做什麼
    static let agent = ["PROFILE": "整理技能", "COMPETITION": "找比賽", "STUDENT": "找隊友", "TEACHER": "找老師", "ACTION": "擬開隊草稿", "TOOL": "其他"]
    static let stop = ["END_TURN": "完成", "RULE": "完成", "FALLBACK": "AI 模型連不上，改用固定流程", "MAX_STEPS": "步驟太多，先停在這裡", "MAX_TOKENS": "回覆太長，後面被截掉", "REFUSAL": "這個要求幫不上忙", "ERROR": "發生錯誤"]
    static let action = ["PENDING": "等你確認", "DONE": "已經做了", "CANCELLED": "已取消", "FAILED": "沒有成功"]
    static func actionState(_ status: String) -> String { L(action[status] ?? status) }
}
extension AssistantStatus {
    var isLLM: Bool { mode == "LLM" }
    /// 沒有接模型時叫「固定流程」
    var label: String { isLLM ? "Claude" : L("固定流程") }
}
extension AssistantStatus {
    /// 我能做的事：整理技能、找比賽、找隊友、找老師、擬開隊草稿
    var abilities: [String] {
        var seen: [String] = []
        for t in tools ?? [] { let name = S(t.agent); if !seen.contains(name) { seen.append(name) } }               // 後端給的就是名稱：整理技能、找比賽…
        return seen
    }
    var modeText: String { L(isLLM ? "AI 模型" : "固定流程") }
    var explain: String { isLLM ? L("由 AI 模型（Claude）決定要做哪些步驟、怎麼回答。") : (So(notice) ?? "") }
    var usageText: String { F("今天已經問了 {0} 則，上限 {1} 則", usedToday, dailyLimit) }
    /// 還沒同意、但這台伺服器有接模型：可以到帳號設定同意
    var canEnable: Bool { !aiConsent && llmEnabled }
}
/// AI 助理一開始給的幾個問法
enum AssistantStarters { static let all = ["我想參加比賽，幫我規劃", "我的技能強弱項是什麼？", "推薦我可以參加的比賽", "幫我找互補的隊友", "誰可以指導？"] }
extension AssistantMessage {
    /// 送出後先放上去的兩則：我問的那一句，和「處理中」的回覆
    static func mine(_ id: Int, _ text: String) -> AssistantMessage {
        AssistantMessage(id: id, role: "user", content: text, mode: nil, status: "DONE", notice: nil, stop: nil, durationMs: nil, toolCalls: nil, llmCalls: nil, steps: nil, cards: nil, checks: nil, feedback: nil, createdAt: nil)
    }
    static func pending(_ id: Int) -> AssistantMessage {
        AssistantMessage(id: id, role: "assistant", content: "", mode: nil, status: "RUNNING", notice: nil, stop: nil, durationMs: nil, toolCalls: nil, llmCalls: nil, steps: [], cards: [], checks: nil, feedback: nil, createdAt: nil)
    }
    var headline: String { L(running ? "處理中" : mode == "LLM" ? "AI 模型回覆" : "固定流程回覆") }
    /// 不是正常結束時要講的那一句
    var stopNote: String? { guard !running, let s = stop, !["END_TURN", "RULE"].contains(s) else { return nil }; return stopText }
    /// 回覆裡提到的日期和同學，都要在查到的資料裡找得到
    var checkNote: (text: String, ok: Bool)? {
        guard !running, let c = checks, mode == "LLM" || !c.ok else { return nil }
        return c.ok ? (L("日期與人名已核對"), true) : (F("這幾處對不上查到的資料：{0}", (c.unverified + c.unknownTokens).joined(separator: P("、"))), false)
    }
    var costText: String {
        F("花了 {0} 秒{1}{2}", max(1, Int((Double(durationMs ?? 0) / 1000).rounded())), (toolCalls ?? 0) > 0 ? F(" · 查了 {0} 次資料", toolCalls ?? 0) : "", (toolErrors ?? 0) > 0 ? F("（{0} 次沒成功）", toolErrors ?? 0) : "")
    }
    var stepsTitle: String { running ? L("正在處理") : F("我做了 {0} 個步驟", stepList.count) }
    var thinkingText: String { L(stepList.isEmpty ? "了解你的目標，安排步驟…" : "看上一步的結果，決定下一步…") }
    /// 最後一張指定種類的卡片在第幾張（只有最後一張推薦比賽的卡片底下放「找這場比賽的隊友」）
    func lastCard(_ type: String) -> Int? { cardList.lastIndex { $0["type"].str == type } }
}
extension AssistantSessionSummary {
    var name: String { (title ?? "").isEmpty ? L("（未命名）") : (title ?? "") }
    var line: String { joined([Fmt.time(updatedAt), F("{0} 則訊息", messages)], " · ") }
    var deleteQuestion: String { F("刪除對話「{0}」？裡面的訊息會一併刪除，無法復原。", (title ?? "").isEmpty ? L("未命名") : (title ?? "")) }
}
extension ProfileCard {
    var summary: String {
        joined([byTier.sorted { $0.key < $1.key }.map { S($0.key) + " \($0.value)" }.joined(separator: P("、")), byTrust.sorted { $0.key < $1.key }.map { S($0.key) + " \($0.value)" }.joined(separator: P("、"))], P("｜"))
    }
}
extension CompetitionsCard {
    var subtitle: String { F("還能報名 {0} 場，越前面越適合你", totalEligible ?? recommended.count) }
    var skippedText: String? {
        guard let s = skipped, (s.closed ?? 0) + (s.ineligible ?? 0) + (s.unrelated ?? 0) > 0 else { return nil }
        return F("沒列出來的：報名已截止 {0} 場、學制不符 {1} 場、和你的技能沒有重疊 {2} 場。", s.closed ?? 0, s.ineligible ?? 0, s.unrelated ?? 0)
    }
}
extension CompetitionsCard.Item {
    var displayName: String { shortName.isEmpty ? name : shortName }
    var stateText: String {
        status == "OPEN" ? F("報名截止 {0}（剩 {1} 天）", applyDeadline ?? "", daysLeft ?? 0) : status == "CLOSED" ? F("報名已截止 {0}", applyDeadline ?? "") : L("報名日期未公告")
    }
    var metaText: String { joined([organizer.map { S($0) }, teamMax == 1 ? L("個人賽") : F("每隊 {0}", Fmt.teamSize(teamMin, teamMax)), advisorRequired == true ? L("需要指導老師") : nil], " · ") }
    func askTeammates() -> String { F("幫我找「{0}」的隊友", displayName) }
    func askTeachers() -> String { F("「{0}」誰可以指導？", displayName) }
    var levelText: String? { level.flatMap { Labels.level[$0] }.map { L($0) } }
    var officialLink: URL? { (url ?? sourceUrl).flatMap { URL(string: $0) } }
    var checkedText: String { checkedAt.map { F("資料查證日 {0}，日期與資格以官方公告為準。", $0) } ?? L("日期與資格以官方公告為準。") }
}
extension CompetitionSkill {
    /// 還沒比對過我的技能的比賽：只列需要的技能與階級
    var needText: String { S(name) + " " + S(tier) + (Labels.importance[importance].map { P("・") + L($0) } ?? "") }
}
extension SkillItem {
    /// 助理卡片上的技能：已具備（階級）、還不夠（目前…，需要…）、還缺（需要…）
    var haveText: String { S(name) + (core ? L("（核心）") : "") + (mine.map { " " + S($0) } ?? "") + (trust.map { P("・") + S($0) } ?? "") }
    var weakText: String { S(name) + (core ? L("（核心）") : "") + " " + F("目前{0}，需要{1}", S(mine ?? ""), S(required)) }
    var gapText: String { S(name) + (core ? L("（核心）") : "") + " " + F("需要{0}", S(required)) }
}
extension TeammatesCard {
    var subtitle: String { F("隊伍還缺 {0} 項技能 · {1} 位同學補得上", gaps.count, totalCandidates ?? candidates.count) }
    var contextText: String? {
        guard let c = context, let t = c.title else { return nil }
        if let h = c.hoursPerWeek, let a = c.startDate, let b = c.endDate, let n = c.seats { return F("「{0}」的隊友 · 每週 {1} 小時 · {2} ~ {3} · 還可以找 {4} 人", t, h, a, b, n) }
        return F("「{0}」的隊友", t)
    }
    var remainingText: String {
        let rest = suggestedTeam.remainingGaps ?? []
        return rest.isEmpty ? L("這樣需要的技能就都有人會了") : F("補上之後還缺 {0}", rest.map { S($0) }.joined(separator: P("、")))
    }
    var blockedText: String? {
        guard let b = blocked, !b.isEmpty else { return nil }
        return F("技能符合，但現在不能邀請：{0}", b.map { $0.name + ($0.reason.isEmpty ? "" : P("——") + S($0.reason)) }.joined(separator: P("；")))
    }
}
extension TeammatesCard.Coverage {
    var met: Bool { status == "MET" }
    /// 技能名稱後面那一句：誰會、只到哪一階，或還沒人會
    var stateText: String { met ? F("{0} 會", (by ?? []).joined(separator: P("、"))) : status == "BELOW" ? F("只到{0}，需要{1}", S(best ?? ""), S(required)) : F("還沒人會，需要{0}", S(required)) }
    var text: String {
        S(name) + (importance == "CORE" ? L("（核心）") : "") + " "
            + (met ? F("{0} 會", (by ?? []).joined(separator: P("、"))) : status == "BELOW" ? F("只到{0}，需要{1}", S(best ?? ""), S(required)) : F("還沒人會，需要{0}", S(required)))
    }
}
extension TeammatesCard.Person {
    /// 學院 系所 · 學士4年級（和 TeammatesCard.vue 同一句；英文是 Bachelor's, Year 4）
    var who: String { F("{0} {1} · {2}{3}年級", college ?? "", department, Labels.degree[degree ?? ""] ?? "", year.map { String($0) } ?? "").trimmingCharacters(in: .whitespaces) }
    var hoursText: String? { hoursPerWeek.map { F("每週還能投入 {0} 小時", $0) } }
}
extension TeachersCard {
    var subtitle: String { F("專長相符 {0} 位", totalMatched ?? teachers.count) }
}
extension TeachersCard.Teacher {
    var who: String { joined([So(title), joined([So(college), So(department)], " ")], " · ") }
    var link: URL? { (profileUrl ?? sourceUrl).flatMap { URL(string: $0) } }
}
extension ActionPayload {
    /// 草稿裡要直接邀請幾位
    var invites: Int { roles.filter { $0.inviteUserId != nil }.count }
    var confirmNote: String {
        F("按下確認之後才會：① 開隊並開始招募{0}。指導老師不會收到通知，要自己聯絡。不按就不會有任何變動。", invites > 0 ? F("　② 送出 {0} 封邀請（對方 72 小時內回覆，逾時自動視為放棄）", invites) : "")
    }
    var confirmLabel: String { L(invites > 0 ? "確認，開隊並送出邀請" : "確認，開隊並公開招募") }
    func doneText(_ status: String, error: String?) -> String {
        status == "DONE" ? L(invites > 0 ? "已經開隊，邀請也送出了" : "已經開隊，開始招募") : status == "CANCELLED" ? L("已取消，沒有任何變動") : F("沒有成功：{0}", So(error) ?? "")
    }
}
extension AssistantMessage {
    var running: Bool { status == "RUNNING" }
    var isUser: Bool { role == "user" }
    var stepList: [AssistantStep] { steps ?? [] }
    var cardList: [JSONValue] { cards ?? [] }
    var stopText: String? { stop.flatMap { AssistantLabels.stop[$0] }.map { L($0) } }
}
extension AssistantStep { var title: String { L(AssistantLabels.agent[agent] ?? "其他") } }
extension ProfileCard { var title: String { F("你的技能：{0} 項", total) } }
extension CompetitionsCard.Item {
    var deadlineText: String { joined([applyDeadline.map { F("報名截止 {0}", Fmt.md($0)) }, Fmt.leftText(daysLeft)], P("・")) }
    var teamText: String { Fmt.teamSize(teamMin, teamMax) + (advisorRequired == true ? P("・") + L("需要指導老師") : "") }
}
extension TeammatesCard.Pick {
    var text: String { F("{0}（{1}）補 {2}", name, S(department), fills.map { S($0) }.joined(separator: P("、"))) }
    /// 名字後面那一段：（系所）補 哪幾項
    var tail: String { String(text.dropFirst(name.count)) }
}
extension TeachersCard.Teacher { var headline: String { joined([joined([name, So(title)], " "), So(department)], P("・")) } }
extension ActionPayload {
    var summary: String { F("{0} 人（含你）· 招募截止 {1} · 期間 {2} ~ {3}", teamSize, applyDeadline, startDate, endDate) }
    /// 指導老師：王老師；還沒決定時說明可以之後在隊伍頁補上
    var advisorLine: String { L("指導老師") + P("：") + (advisorName ?? L("尚未決定（確認後可在隊伍頁補上）")) }
}
extension ActionPayload.Role {
    /// 條件 簡報設計 中階、專案管理 初階（加分） · 每週 4 小時
    var conditionText: String {
        let list = (skills ?? []).map { S($0.name) + " " + Labels.tierName($0.minLevel) + ($0.isRequired == false ? L("（加分）") : "") }.joined(separator: P("、"))
        if !list.isEmpty, let h = hoursPerWeek { return F("條件 {0} · 每週 {1} 小時", list, h) }
        return list.isEmpty ? (hoursPerWeek.map { F("每週 {0} 小時", $0) } ?? "") : F("條件 {0}", list)
    }
    var text: String { "• " + roleName + P("：") + inviteText }
    /// 邀請 王小明（資工系），或公開招募
    var inviteText: String { inviteName.map { F("邀請 {0}", $0) + (inviteDepartment.map { F("（{0}）", S($0)) } ?? "") } ?? L("公開招募") }
}
extension ActionResult {
    var invitedText: String? { guard let i = invited, !i.isEmpty else { return nil }; return F("已邀請：{0}", i.map { ($0.name ?? "") + ($0.role.map { F("（{0}）", S($0)) } ?? "") }.joined(separator: P("、"))) }
    var failedText: String? { guard let f = failed, !f.isEmpty else { return nil }; return F("未送出：{0}", f.map { joined([$0.name, $0.reason.map { S($0) }], "—") }.joined(separator: P("；"))) }
}

/// 對話紀錄檔：把伺服器回的 JSON 排成好讀的樣子再存
enum TraceFile {
    static func pretty(_ data: Data) -> Data {
        guard let obj = try? JSONSerialization.jsonObject(with: data), let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return data }
        return out
    }
}
