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
    struct Context: Codable { let title: String?; let hoursPerWeek: Int?; let seats: Int? }
    let context: Context?; let gaps: [SkillItem]; let candidates: [Person]; let blocked: [Blocked]?; let suggestedTeam: Suggested; let totalCandidates: Int?
}
struct TeachersCard: Codable {
    struct Skill: Codable, Identifiable { let skillId: Int; let name: String; let importance: String?; var id: Int { skillId } }
    struct Teacher: Codable, Identifiable {
        let teacherId: Int; let name: String; let title: String?; let department: String?; let college: String?; let expertise: String?
        let matchedSkills: [Skill]?; let missingSkills: [String]?; let reasons: [String]; let toConfirm: [String]; let profileUrl: String?
        var id: Int { teacherId }
    }
    struct Context: Codable { let competitionId: Int?; let title: String?; let advisorRequired: Bool? }
    let context: Context?; let teachers: [Teacher]; let totalMatched: Int?
}
/// 待確認的開隊草稿（D56）：助理只準備草稿，本人按下確認才會開隊、送出邀請
struct ActionPayload: Codable {
    struct Role: Codable { let roleName: String; let headcount: Int; let hoursPerWeek: Int?; let inviteUserId: Int?; let inviteName: String?; let inviteDepartment: String? }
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
    static let action = ["PENDING": "待你確認", "DONE": "已執行", "CANCELLED": "已取消，沒有任何變動", "FAILED": "執行失敗"]
}
extension AssistantStatus {
    var isLLM: Bool { mode == "LLM" }
    /// 沒有接模型時叫「固定流程」
    var label: String { isLLM ? "Claude" : L("固定流程") }
}
extension AssistantMessage {
    var running: Bool { status == "RUNNING" }
    var isUser: Bool { role == "user" }
    var stepList: [AssistantStep] { steps ?? [] }
    var cardList: [JSONValue] { cards ?? [] }
    var stopText: String? { stop.flatMap { AssistantLabels.stop[$0] }.map { L($0) } }
}
extension AssistantStep { var title: String { L(AssistantLabels.agent[agent] ?? "其他") } }
extension ProfileCard { var title: String { F("我的技能：{0} 項", total) } }
extension CompetitionsCard.Item {
    var deadlineText: String { joined([applyDeadline.map { F("報名截止 {0}", Fmt.md($0)) }, Fmt.leftText(daysLeft)], "・") }
    var teamText: String { Fmt.teamSize(teamMin, teamMax) + (advisorRequired == true ? L("・需要指導老師") : "") }
}
extension TeammatesCard.Pick { var text: String { F("{0}（{1}）補 {2}", name, S(department), fills.map { S($0) }.joined(separator: "、")) } }
extension TeachersCard.Teacher { var headline: String { joined([joined([name, So(title)], " "), So(department)], "・") } }
extension ActionPayload {
    var summary: String { F("{0} 人（含你）・招募截止 {1}・期間 {2} ~ {3}", teamSize, applyDeadline, startDate, endDate) }
    var advisorText: String? { advisorName.map { F("指導老師（要你自己聯絡確認）：{0}", $0) } }
}
extension ActionPayload.Role {
    var text: String { "・" + roleName + "：" + (inviteName.map { F("邀請 {0}", $0) + (inviteDepartment.map { "（" + S($0) + "）" } ?? "") } ?? L("公開招募")) }
}
extension ActionResult {
    var invitedText: String? { guard let i = invited, !i.isEmpty else { return nil }; return F("已邀請：{0}", i.compactMap { $0.name }.joined(separator: "、")) }
    var failedText: String? { guard let f = failed, !f.isEmpty else { return nil }; return F("沒有送出：{0}", f.map { joined([$0.name, $0.reason.map { S($0) }], "－") }.joined(separator: "；")) }
}
