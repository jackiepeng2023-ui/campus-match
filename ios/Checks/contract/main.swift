import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Fomo鬆 iOS 契約測試（3.1）
// 用 App 自己的 APIClient.swift 與 Models*.swift（原封不動）對「執行中的後端」跑一遍 iOS 會用到的 API：
//   1. 每個請求的 body 由 App 的 Encodable 型別編碼；
//   2. 每個回應都要能解成 App 的 Decodable 型別（少一個必要欄位、型別不符就失敗）；
//   3. 顯示用文字（Models*.swift 的 extension）要組得出來；AI 助理的卡片要能依 type 轉成具名型別；
//   4. 走一次主線七步：選比賽 → 開隊 → 找隊 → 申請／邀請 → 洽談 → 成隊 → 報名追蹤，再加互評、履歷、想參加、投稿。
// 這個程式只用 Foundation，Linux 上就能編譯執行（見 ../contract.sh）。它驗證「資料層」，不驗證 SwiftUI 畫面。
// 需要示範資料（APP_SEED_MODE=demo）；一開始會用管理員帳號重置示範資料，過程中會寫入資料，只能對示範環境執行。

struct Expect: Error, CustomStringConvertible { let description: String; init(_ d: String) { description = d } }
func expect(_ cond: @autoclosure () -> Bool, _ message: @autoclosure () -> String) throws { if !cond() { throw Expect(message()) } }

var passed = 0
var failures: [String] = []
@MainActor func step(_ name: String, _ body: () async throws -> String) async {
    do { let note = try await body(); passed += 1; print("  ok  " + name + (note.isEmpty ? "" : "  →  " + note)) }
    catch { failures.append(name); print("FAIL  " + name + "：\(error)") }
}

let api = APIClient.shared
api.baseURL = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "http://localhost:8080"
api.token = nil
let password = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "demo1234"

var tokens: [String: String] = [:]
var users: [String: Me] = [:]
/// 登入（同一個帳號只登入一次，之後換憑證就好）
@MainActor @discardableResult func login(_ account: String) async throws -> Me {
    if let t = tokens[account], let u = users[account] { api.token = t; return u }
    api.token = nil
    let auth = try await api.post("/auth/login", LoginBody(account: account, password: password), as: AuthResponse.self)
    api.token = auth.token; tokens[account] = auth.token; users[account] = auth.user
    return auth.user
}
@MainActor @discardableResult func login(_ n: Int) async throws -> Me { try await login(String(format: "student%03d@example.edu", n)) }
func isISODate(_ s: String?) -> Bool { guard let s = s else { return true }; return s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
func strict<T: Decodable>(_ v: JSONValue, _ type: T.Type) throws -> T { try JSONDecoder().decode(type, from: try JSONEncoder().encode(v)) }
/// 畫面上不該出現的東西：分數的小數、系統內部用語
func plain(_ s: String) -> Bool { s.range(of: #"契合度|媒合分數|Skill Profile|閘門|權重|規則模式|^G\d："#, options: .regularExpression) == nil }

func checkMe(_ me: Me) throws {
    try expect(Labels.bands(me.levelBands).contains("初階"), "levelBands 組不出等級說明：\(me.levelBands)")
    guard let p = me.profile else { throw Expect("/me 沒有 profile") }
    try expect(me.committedHours != nil && me.freeHours >= 0 && !me.whoLine.isEmpty && !me.skillsIntro.isEmpty, "每週時數或系所年級組不出來")
    try expect(!Labels.slotSummary(p.timeSlots).isEmpty, "可合作時段摘要是空的")
    for s in me.skills {
        try expect((0...3).contains(s.level) && (0...100).contains(s.score) && Labels.trust[s.trust] != nil, "技能欄位超出範圍：\(s.name) \(s.level) \(s.score) \(s.trust)")
        guard let ev = s.evidence else { throw Expect("本人的技能缺少 evidence：\(s.name)") }
        try expect(ev.count == s.evidenceCount && !ev.isEmpty && !s.evidenceLine.isEmpty, "evidenceCount 與 evidence 筆數不符：\(s.name)")
        for e in ev { try expect(!e.scoreText.isEmpty && !e.typeLabel.isEmpty && !e.trustLabel.isEmpty && isISODate(e.occurredOn), "證據欄位不完整：\(e)") }
    }
    for c in me.credentials { try expect(!c.subtitle.isEmpty && !c.trustLabel.isEmpty && isISODate(c.obtainedOn), "證照／作品欄位不完整：\(c)") }
    for g in me.grades { try expect(!g.subtitle(myDepartment: me.department).isEmpty, "成績欄位不完整：\(g)") }
    for a in me.awards { try expect(!a.subtitle.isEmpty && !a.trustLabel.isEmpty && isISODate(a.awardDate), "得獎欄位不完整：\(a)") }
}
func checkResume(_ r: Resume, mine: Bool) throws {
    try expect(r.isMe == mine, "isMe 不對：\(r.name)")
    try expect(!r.subtitle.isEmpty && !r.inviteText.isEmpty && r.preferences.count == 6 && r.preferences.allSatisfy { !$0.key.isEmpty && !$0.value.isEmpty } && !r.reviewNote.isEmpty, "履歷的文字組不出來：\(r.name)")
    for s in r.skills { try expect(!s.line.isEmpty, "履歷的技能那一行是空的：\(s.name)") }
    for t in r.teams { try expect(!t.line.isEmpty, "參賽紀錄那一行是空的：\(t.title)") }
    for c in r.credentials { try expect(!c.line.isEmpty, "證照那一行是空的：\(c.title)") }
    for a in r.awards { try expect(!a.line.isEmpty, "得獎那一行是空的：\(a.competition)") }
    for t in r.tags { try expect(!t.text.isEmpty, "合作標籤的文字是空的") }
    if mine { try expect(!r.recordsHint.isEmpty && !r.introEmpty.isEmpty && !r.skillsEmpty.isEmpty, "本人的履歷提示是空的") }
    for s in r.skills { try expect(["初階", "中階", "進階"].contains(s.tier) && !s.trustLabel.isEmpty, "履歷的技能沒有階級或可信狀態：\(s.name)") }
    for c in r.credentials { try expect(!c.title.isEmpty && isISODate(c.obtainedOn), "履歷的證照欄位不完整：\(c)") }
    for a in r.awards { try expect(!a.competition.isEmpty && isISODate(a.awardDate) && Labels.level[a.level] != nil && Labels.rank[a.rank] != nil, "履歷的得獎欄位不完整：\(a)") }
    for t in r.tags { try expect(!t.label.isEmpty && t.count > 0, "合作標籤不完整：\(t)") }
    for (k, v) in [("prefTeam", r.prefTeam), ("prefComm", r.prefComm), ("prefPlan", r.prefPlan)] { if let v = v { try expect((k == "prefTeam" ? Labels.prefTeam : k == "prefComm" ? Labels.prefComm : Labels.prefPlan)[v] != nil, "不認得的合作偏好 \(k)=\(v)") } }
}
func checkCompetition(_ c: Competition, detail: Bool) throws {
    try expect(isISODate(c.applyDeadline) && isISODate(c.eventDate) && isISODate(c.checkedAt), "比賽日期不是 ISO 字串：\(c.shortName)")
    try expect(["OPEN", "CLOSED", "UNKNOWN"].contains(c.status), "不認得的比賽狀態 \(c.status)")
    try expect(!c.deadlineText.isEmpty && !c.sizeText.isEmpty && !c.stateText.isEmpty && !c.displayName.isEmpty && c.wanted != nil, "比賽顯示文字不完整：\(c.shortName)")
    if detail {
        try expect(c.eligible != nil && c.blockedBy != nil && c.reasons != nil && c.strengths != nil && c.weaknesses != nil && c.gaps != nil && c.myCases != nil && c.openTeams != nil, "比賽頁的欄位不完整：\(c.shortName)")
        for b in c.blockedBy ?? [] { try expect(plain(b), "不能報名的原因帶了內部用語：\(b)") }
        _ = (c.haveText, c.warningText, c.checkedText, c.sizeNote, c.advisorText, c.eventText, c.myTeam, c.canOpen, c.cannotOpen)
    }
}
func checkCard(_ t: TeamCard) throws {
    try expect(!t.title.isEmpty && t.need >= 0 && t.members >= 1 && !t.countLine.isEmpty && !t.ownerLine.isEmpty && !t.deadlineText.isEmpty && !t.metaLine.isEmpty && !t.closeText.isEmpty && !t.needText.isEmpty && !t.openLabel.isEmpty && !t.topSkills.isEmpty, "隊伍卡片不完整：\(t.title)")
    for r in t.roles { for s in r.skills { try expect(!s.name.isEmpty && (1...3).contains(s.minLevel), "隊伍想找的技能不完整：\(t.title)") } }
    if let f = t.fit { for b in f.blocked { try expect(plain(b), "不適合的原因帶了內部用語：\(b)") }; try expect(f.passed ? !f.tags.isEmpty : !f.blocked.isEmpty, "適不適合沒有理由：\(t.title)") }
    let notes = t.notes
    try expect(!notes.tags.isEmpty || notes.plain != nil || t.fit == nil, "卡片上和我有關的那一行是空的：\(t.title)")
    try expect(!t.statusText.isEmpty && !t.peekLine.isEmpty && !t.membersTitle.isEmpty, "隊伍視窗的文字是空的：\(t.title)")
    for s in t.skills { try expect(!s.label.isEmpty, "想找的技能沒有名稱：\(t.title)") }
}
func checkTeam(_ t: TeamDetail) throws {
    try expect(!t.title.isEmpty && Labels.status[t.status] != nil && !t.roles.isEmpty && !t.members.isEmpty, "隊伍頁不完整：\(t.title) \(t.status)")
    try expect(t.members.filter { $0.isOwner }.count == 1, "隊長不是剛好一位：\(t.title)")
    for m in t.members { try expect(!m.name.isEmpty && !m.department.isEmpty, "成員欄位不完整：\(m)") }
    for e in t.myEngagements { try expect(Labels.eng[e.status] != nil, "不認得的申請狀態 \(e.status)") }
    for e in t.engagements ?? [] { try expect(Labels.eng[e.status] != nil && !Labels.engName(e.status, iAmOwner: true).isEmpty && !e.name.isEmpty, "不認得的申請狀態 \(e.status)") }
    if t.type == "COMPETITION" { try expect(t.competitionId != nil && t.competitionName != nil, "隊伍沒有掛比賽或報名追蹤組不出來：\(t.title)") }
    // 隊伍頁與報名追蹤的文字組得出來，而且彼此一致（和網頁的 Team.vue、RegistrationTrack.vue 同一套規則）
    try expect(!t.statusText.isEmpty && !t.subline.isEmpty && !t.membersTitle.isEmpty && !t.trackHeadline.isEmpty && !t.trackFolded.isEmpty && !t.sizeRule.isEmpty && !t.trackFoot.isEmpty, "隊伍頁的文字是空的：\(t.title)")
    for s in t.skills { try expect(!s.label.isEmpty, "想找的技能沒有名稱：\(t.title)") }
    for r in [t.rowSize, t.rowAdvisor, t.rowRegistered] { try expect(!r.text.isEmpty && !r.label.isEmpty, "報名追蹤有一列是空的：\(t.title)") }
    try expect((t.rowRegistered.state == .done) == (t.registeredAt != nil), "報名那一列和標記不一致：\(t.title)")
    try expect((t.rowAdvisor.state == .done) == (t.advisorFoundAt != nil), "指導老師那一列和勾選不一致：\(t.title)")
    try expect(t.rowSize.state != .done || (t.sizeOk && t.sizeConfirmed), "人數那一列顯示完成，但人數不合或還沒確認：\(t.title)")
    try expect(!(t.canMark && t.canUnmark), "同時可以標記又可以取消標記：\(t.title)")
    if t.registeredAt != nil { try expect(!t.canConfirmSize && !t.canTickAdvisor && t.trackHeadline == L("已報名"), "已報名之後還能改人數或指導老師：\(t.title)") }
    if t.rosterLocked == true { try expect(!t.canChange, "名單鎖定後還顯示可以調整：\(t.title)") }
    if !t.active && t.status != "CLOSING" { try expect(!t.endedText.isEmpty, "結束的隊伍沒有說明：\(t.status)") }
    if t.isOwner { for e in t.applications + t.invites { try expect(!e.applicationLine.isEmpty && !e.inviteLine.isEmpty, "申請或邀請那一列是空的") } }
    if let p = t.pending { try expect(!p.headline.isEmpty && !p.dueText.isEmpty, "我的申請或邀請沒有說明") }
}
func checkConversation(_ c: Conversation, detail: Bool) throws {
    try expect(["TALK", "TEAM"].contains(c.kind) && !c.team.title.isEmpty && !c.title.isEmpty && !c.subtitle.isEmpty, "對話不完整：\(c.id) \(c.kind)")
    if c.kind == "TALK" { try expect(c.peer != nil && c.engagement != nil, "洽談對話沒有對方或申請：\(c.id)") }
    if let e = c.engagement { try expect(Labels.eng[e.status] != nil && ["RESPONDER", "INITIATOR"].contains(e.role) && ["APPLY", "INVITE"].contains(e.direction), "洽談對話的申請欄位不對：\(e)") }
    if let l = c.lastMessage { try expect(["TEXT", "SYSTEM"].contains(l.kind) && !Fmt.shortTime(l.createdAt).isEmpty && !c.preview(myId: nil).isEmpty, "最後一則訊息不完整：\(l)") }
    if detail { try expect(c.members != nil && !(c.members ?? []).isEmpty, "單一對話沒有成員") }
    if c.readOnly || c.engagement?.status == "PENDING" { try expect(!c.noteText.isEmpty, "對話最下面的說明是空的：\(c.id)") }
    if c.awaitingMe { guard let todo = c.todo else { throw Expect("等我回覆的對話沒有待處理") }; try expect(AppLink(todo.link) == .conversation(c.id) && !todo.title.isEmpty && !todo.body.isEmpty, "待處理的內容不對：\(todo)") }
    if let p = c.peer { try expect(!p.whoLine.isEmpty, "對方的系所年級是空的") }
    _ = (c.contextText, c.withdrawText)
}
func checkMessages(_ ms: [ChatMessage]) throws {
    try expect(ms.map { $0.id } == ms.map { $0.id }.sorted(), "訊息不是依編號由小到大")
    for m in ms { try expect(["TEXT", "SYSTEM"].contains(m.kind) && Fmt.date(m.createdAt) != nil && !Fmt.clock(m.createdAt).isEmpty && !Fmt.dayLabel(m.createdAt).isEmpty, "訊息欄位不完整：\(m)") }
}
func checkPeople(_ p: PeoplePage) throws {
    try expect(["TEAM", "DEPARTMENT", "SKILL"].contains(p.basis.type) && p.page >= 1 && p.pages >= 1, "找同學的排序依據不對：\(p.basis)")
    for x in p.items {
        try expect(Labels.relation[x.relation] != nil && !x.name.isEmpty && !Labels.slotSummary(x.timeSlots).isEmpty, "同學卡片不完整：\(x.name) \(x.relation)")
        for s in x.skills { try expect(["初階", "中階", "進階"].contains(s.tier), "同學的技能沒有階級：\(x.name)") }
        for b in x.blocked { try expect(plain(b), "不能邀請的原因帶了內部用語：\(b)") }
        if let m = x.medal { try expect(Labels.medal[m] != nil, "不認得的獎牌 \(m)") }
        try expect(x.recommended || p.basis.type != "TEAM" || !x.blocked.isEmpty, "不能邀請卻沒有原因：\(x.name)")
            try expect(!x.who.isEmpty && !x.hoursLine.isEmpty && !x.slotsLine.isEmpty && (x.rankText != nil) == x.recommended, "同學卡片的文字不對：\(x.name)")
        if x.pending != nil { try expect(x.pendingLabel != nil, "等回覆的同學沒有按鈕文字：\(x.name)") }
    }
    try expect(!p.summary.isEmpty && !p.hint(team: nil).isEmpty && p.myTeams.allSatisfy { !$0.label.isEmpty && !p.hint(team: $0).isEmpty }, "找同學的說明是空的")
}
func checkTeachers(_ r: TeacherRanking) throws {
    try expect(["COMPETITION", "DEPARTMENT"].contains(r.basis.type) && r.pages >= 1 && !r.explain.isEmpty && !r.heading.isEmpty && !r.footnote.isEmpty && (r.items.isEmpty || !r.rangeText.isEmpty) && !r.departments.isEmpty, "找老師的排序依據不對：\(r.basis)")
    for t in r.items { try expect(!t.name.isEmpty && !t.expertiseText.isEmpty && !r.sectionTitle(t.section).isEmpty, "老師卡片不完整：\(t)"); _ = (t.relationLine, t.link) }
}
func checkPayload(_ p: ActionPayload) throws {
    try expect(isISODate(p.applyDeadline) && isISODate(p.startDate) && isISODate(p.endDate) && !p.roles.isEmpty, "開隊草稿不完整：\(p)")
    for r in p.roles { try expect(!r.text.isEmpty && r.conditionText.contains("條件") && r.conditionText.contains("每週"), "草稿的角色文字不完整：\(r.conditionText)") }
    try expect(p.invites == p.roles.filter { $0.inviteUserId != nil }.count && !p.confirmLabel.isEmpty && p.confirmNote.contains("按下確認之後才會"), "草稿的確認說明不對")
    try expect((p.invites > 0) == p.confirmNote.contains("封邀請"), "要不要送邀請，確認說明講得不對")
    try expect(p.summary.contains("\(p.teamSize)") && p.advisorLine.hasPrefix(L("指導老師")), "草稿的摘要不對：\(p.summary)")
}
/// AI 助理卡片上的一場比賽：比對過技能的列已具備／還不夠／還缺，沒比對過的列需要的技能
func checkAssistantCompetition(_ c: CompetitionsCard.Item) throws {
    try expect(!c.displayName.isEmpty && !c.stateText.isEmpty && !c.metaText.isEmpty && !c.deadlineText.isEmpty && !c.teamText.isEmpty, "比賽卡片文字是空的：\(c.name)")
    try expect(c.askTeammates().contains(c.displayName) && c.askTeachers().contains(c.displayName), "接著問的那一句沒有帶比賽名稱")
    if c.status == "OPEN" { try expect(c.applyDeadline != nil && c.daysLeft != nil, "還能報名的比賽沒有截止日：\(c.name)") }
    if c.rated == true {
        for s in c.strengths ?? [] { try expect(s.haveText.contains(s.name) && s.mine != nil, "已具備的技能沒有階級：\(s.name)") }
        for s in c.weaknesses ?? [] { try expect(s.weakText.contains("需要"), "還不夠的技能文字不對") }
        for s in c.gaps ?? [] { try expect(s.gapText.contains("需要"), "還缺的技能文字不對") }
    } else { for s in c.skills ?? [] { try expect(s.needText.contains(s.name), "需要的技能文字不對") } }
    if let lv = c.level { try expect(c.levelText != nil, "不認得的比賽層級 \(lv)") }
}
/// 編輯履歷、個人管理中心畫面上的文字：每一位示範學生都要組得出來
func checkProfileRules(_ me: Me, _ rv: MyReviews, _ meta: Meta?) throws {
    try expect(!me.studyLine.isEmpty && me.skillsIntro.contains("階級") && me.channelsText(meta).contains("通知中心") && !me.hoursNote(me.hoursPerWeek).isEmpty, "個人頁的說明文字是空的")
    try expect(me.records.count + me.credentials.filter { $0.type == "SELF" }.count == me.credentials.count, "證照與作品集的筆數對不上")
    for s in EditSection.allCases { try expect(!s.label.isEmpty, "分段沒有名稱"); _ = me.note(s, reviews: rv) }
    try expect((me.note(.skills, reviews: rv) == L("還沒填")) == me.skills.isEmpty, "專業技能旁邊的小字不對")
    for s in me.skills {
        try expect(s.evidenceLine.hasPrefix("\(s.evidenceCount) "), "佐證筆數的文字不對：\(s.evidenceLine)")
        for e in s.evidence ?? [] { try expect(!e.scoreText.isEmpty && !e.stateText.isEmpty && !e.typeLabel.isEmpty, "佐證明細不完整：\(e)") }
        if s.hasSelf { try expect((s.evidence ?? []).contains { $0.type == "SELF" }, "自評的判斷不對") }
    }
    for c in me.records { try expect(!c.kind.isEmpty && !c.title.isEmpty, "證照或作品集不完整：\(c)") }
    for a in me.awards { try expect(!a.subline.isEmpty && !a.competition.isEmpty, "得獎紀錄不完整：\(a)") }
    for g in me.grades { _ = (g.requirementText, g.skillsText); try expect(!g.course.isEmpty && (0...100).contains(g.score), "修課成績不完整：\(g)") }
    try expect(!rv.totalText.isEmpty, "互評的累計文字是空的")
    for c in rv.cases { try expect(!c.line.isEmpty, "互評的那一列是空的") }
}
/// 對話卡片：依 type 轉成具名型別（與畫面的 switch 相同），回傳卡片類型
func checkCards(_ m: AssistantMessage) throws -> [String] {
    var kinds: [String] = []
    for card in m.cardList {
        let type = card["type"].str ?? "?"
        switch type {
        case "profile":
            let p = try strict(card, ProfileCard.self)
            try expect(!p.top.isEmpty && p.title.contains("\(p.total)") && p.summary.contains("｜") && !p.summary.hasPrefix("｜"), "技能卡片是空的：\(p.summary)")
        case "competitions":
            let r = try strict(card, CompetitionsCard.self)
            try expect(!r.subtitle.isEmpty, "推薦比賽的副標是空的")
            for c in r.recommended { try checkAssistantCompetition(c) }
            if let sk = r.skipped, (sk.closed ?? 0) + (sk.ineligible ?? 0) + (sk.unrelated ?? 0) > 0 { try expect(r.skippedText != nil, "沒列出來的比賽沒有說明") }
        case "competition": let c = try strict(card, CompetitionsCard.Item.self); try checkAssistantCompetition(c); try expect(c.checkedText.contains("官方公告"), "單一比賽卡片沒有查證說明")
        case "competition_list": let l = try strict(card, CompetitionListCard.self); for c in l.items { try checkAssistantCompetition(c) }
        case "teammates":
            let t = try strict(card, TeammatesCard.self)
            for c in t.candidates { try expect(!c.why.isEmpty && !c.who.isEmpty, "隊友候選人沒有理由：\(c.name)") }
            for p in t.suggestedTeam.picks { try expect(!p.text.isEmpty, "建議組合文字是空的") }
            for x in t.coverage ?? [] { try expect(x.text.count > x.name.count && ["MET", "BELOW", "MISSING"].contains(x.status), "需要的技能那一格不對：\(x.status) \(x.text)") }
            try expect(!t.subtitle.isEmpty && !t.remainingText.isEmpty && (t.context?.title == nil || t.contextText?.contains("~") == true), "隊友卡片的文字不完整：\(t.contextText ?? "")")
            if let b = t.blocked, !b.isEmpty { try expect(t.blockedText?.contains(b[0].name) == true, "不能邀請的同學沒有列出來") }
        case "teachers":
            let t = try strict(card, TeachersCard.self)
            for x in t.teachers { try expect(!x.headline.isEmpty && !x.reasons.isEmpty && !x.who.isEmpty, "老師卡片沒有理由：\(x.name)") }
            try expect(!t.subtitle.isEmpty, "老師卡片的副標是空的")
        case "action":
            let a = try strict(card, ActionCard.self); try checkPayload(a.payload)
            try expect(AssistantLabels.action[a.status] != nil && !AssistantLabels.actionState(a.status).isEmpty, "不認得的草稿狀態 \(a.status)")
        default: throw Expect("App 不認得的卡片類型：\(type)")
        }
        kinds.append(type)
    }
    return kinds
}
/// 與 AI 助理畫面相同的輪詢；回傳最後一則
@MainActor func ask(_ text: String, session: Int?) async throws -> (AssistantMessage, Int) {
    let p = try await api.post("/assistant/messages", MessageBody(sessionId: session, text: text), as: AssistantPosted.self)
    for _ in 0..<600 {
        let m = try await api.get("/assistant/messages/\(p.assistantMessageId)", as: AssistantMessage.self)
        _ = (m.stopText, m.stepList.map { $0.title })
        _ = try checkCards(m)
        if !m.running { return (m, p.sessionId) }
        try await Task.sleep(nanoseconds: 150_000_000)
    }
    throw Expect("助理超過 90 秒沒有完成")
}
@MainActor func conversation(ofEngagement id: Int) async throws -> Conversation {
    let list = try await api.get("/conversations", as: [Conversation].self)
    guard let c = list.first(where: { $0.engagement?.id == id }) else { throw Expect("找不到申請 \(id) 的洽談對話") }
    return c
}

I18n.use(ui: nil, server: nil)             // 這份測試用繁體中文跑（預設會照這台機器的語言；英文的規則另外由 ios/Checks/i18n.sh 檢查）
print("Fomo鬆 iOS 契約測試（3.1）  →  " + api.baseURL)

// ---------- 0. 重置示範資料、參考資料 ----------
await step("管理員重置示範資料（POST /admin/reset）") {
    try await login("admin@example.edu")
    _ = try await api.raw("POST", "/admin/reset", body: EmptyBody())
    tokens = [:]; users = [:]
    return ""
}
var meta: Meta!
await step("GET /meta → Meta；回應帶 X-Server-Time") {
    api.token = nil
    meta = try await api.get("/meta", as: Meta.self)
    try expect(meta.skills.count > 30 && meta.departments.count > 10 && meta.termsVersion != nil && meta.demoDate != nil && Fmt.date(meta.now) != nil, "參考資料不完整")
    try expect(Labels.bands(meta.levelBands ?? []).contains("進階"), "等級門檻組不出來")
    for s in meta.skills.prefix(5) { try expect(!s.optionLabel.isEmpty, "技能選項文字是空的") }
    for c in (meta.certificateCatalog ?? []).prefix(5) { try expect(!c.optionLabel.isEmpty, "證照選項文字是空的") }
    // 示範模式的系統日期和這台機器的日期差很多：伺服器時間要讀得到，倒數才會對
    try expect(abs(ServerClock.now.timeIntervalSince(Fmt.date(meta.now)!)) < 30, "伺服器時間沒有同步：差 \(Int(ServerClock.now.timeIntervalSince(Fmt.date(meta.now)!))) 秒")
    return "\(meta.skills.count) 技能、\(meta.departments.count) 系所、條款 \(meta.termsVersion ?? "?")、系統日期 \(meta.demoDate ?? "?")"
}
guard meta != nil else { print("\n後端沒有回應，停止。"); exit(1) }
await step("GET /meta/legal → LegalText（不用登入）：隱私權政策、服務條款、開源授權，中英文的段落一一對得上") {
    api.token = nil
    let l = try await api.get("/meta/legal", as: LegalText.self)
    try expect(l.op.name == "Jack Peng" && l.op.email.contains("@"), "營運者或聯絡 Email 不對")
    for k in ["privacy", "terms", "licenses"] {
        guard let p = l.docs[k] else { throw Expect("少了 \(k)") }
        try expect(!p.zh.title.isEmpty && p.zh.sections.count == p.en.sections.count && p.zh.intro.count == p.en.intro.count, "\(k) 的中英文對不上")
    }
    try expect(l.components.allSatisfy { l.licenseTexts[$0.license] != nil }, "有元件沒有授權全文")
    let n = l.docs.values.reduce(0) { $0 + $1.zh.sections.count }
    return "版本 \(l.version)，三份共 \(n) 節、元件 \(l.components.count) 個"
}
let skillId: [String: Int] = Dictionary(uniqueKeysWithValues: meta.skills.map { ($0.name, $0.id) })

// ---------- 1. 每一位示範學生登入後會載入的資料 ----------
var meA: Me!
await step("50 位示範學生：登入、/me、自己的履歷、收到的回饋、通知、對話、申請與邀請、我的隊伍、想參加、投稿、成長建議狀態") {
    var n = (skills: 0, convs: 0, notes: 0, teams: 0, engs: 0)
    for i in 1...50 {
        let auth = try await login(i)
        try checkMe(auth)
        let me = try await api.get("/me", as: Me.self); try checkMe(me)
        try checkResume(try await api.get("/users/\(me.id)/resume", as: Resume.self), mine: true)
        let rv = try await api.get("/me/reviews", as: MyReviews.self)
        for c in rv.cases { try expect(!c.title.isEmpty, "回饋的隊伍沒有名稱") }
        try checkProfileRules(me, rv, meta)
        let notes = try await api.get("/me/notifications", as: NotificationList.self)
        try expect(notes.unread == me.unreadNotifications, "未讀通知數不一致")
        for x in notes.items { try expect(!x.title.isEmpty && Fmt.date(x.createdAt) != nil && !x.kindText.isEmpty && !Fmt.time(x.createdAt).isEmpty, "通知欄位不完整：\(x)") }
        let convs = try await api.get("/conversations", as: [Conversation].self)
        for c in convs { try checkConversation(c, detail: false) }
        let engs = try await api.get("/me/engagements", as: [Engagement].self)
        for e in engs {
            try expect(Labels.eng[e.status] != nil && !e.caseTitle.isEmpty && e.line.contains(e.ownerName) && !e.chatLabel.isEmpty, "申請與邀請欄位不完整：\(e)")
            try expect(e.isPending == e.line.contains(L("還有")), "還在等回覆的那一筆，剩下的時間講得不對：\(e.line)")
        }
        let teams = try await api.get("/cases?member=true", as: [MyTeamSummary].self)
        for t in teams { try expect(!t.line.isEmpty && !t.periodText.isEmpty && (t.pendingApplications > 0) == (t.waitingText != nil), "我的隊伍那一列不完整：\(t.line)") }
        for t in teams { try expect(Labels.status[t.status] != nil, "不認得的隊伍狀態 \(t.status)"); if (t.pendingReviews ?? 0) > 0 { guard let todo = t.reviewTodo else { throw Expect("等互評的隊伍沒有待處理") }; try expect(AppLink(todo.link) == .review(t.id), "互評的連結不對") } }
        for t in try await api.get("/cases/wall?mine=true", as: [TeamCard].self) { try checkCard(t) }
        let w = try await api.get("/me/wanted-competitions", as: WantedList.self); try expect(w.limit > 0, "想參加的上限是 0")
        let sub = try await api.get("/me/competition-submissions", as: SubmissionList.self); try expect(sub.limit > 0 && !sub.quotaText.isEmpty, "投稿的上限是 0")
        for x in sub.items { try expect(["PENDING", "APPROVED", "REJECTED", "OFF"].contains(x.status) && x.stateText != x.status && !x.name.isEmpty, "投稿的狀態不認得：\(x.status)") }
        let adv = try await api.get("/me/growth-advice/status", as: GrowthAdviceStatus.self); try expect(!adv.sections.isEmpty && adv.maxGoal > 0, "成長建議狀態不完整")
        try expect(adv.available == (adv.offText == nil) && !adv.leftText.isEmpty && !adv.usedUpText.isEmpty, "「請 AI 回答」能不能用，畫面的說明對不上：\(adv.reason ?? "")")
        n.skills += me.skills.count; n.convs += convs.count; n.notes += notes.items.count; n.teams += teams.count; n.engs += engs.count
        if i == 1 { meA = me }
    }
    return "\(n.skills) 項技能、\(n.convs) 個對話、\(n.notes) 則通知、\(n.teams) 支隊伍、\(n.engs) 筆申請與邀請"
}
guard meA != nil else { print("\n示範帳號登入失敗，停止。"); exit(1) }

// ---------- 2. 找比賽 ----------
var openComps: [Competition] = []
await step("找比賽：/competitions、?status=open → [Competition]；比賽頁 /competitions/{id} → Competition") {
    try await login(1)
    let all = try await api.get("/competitions", as: [Competition].self)
    for c in all { try checkCompetition(c, detail: false) }
    openComps = try await api.get("/competitions?status=open", as: [Competition].self)
    try expect(!openComps.isEmpty && openComps.allSatisfy { $0.status == "OPEN" }, "沒有報名中的比賽")
    var blocked = 0
    for c in all { let d = try await api.get("/competitions/\(c.id)", as: Competition.self); try checkCompetition(d, detail: true); if d.eligible == false { blocked += 1 } }
    return "\(all.count) 場，其中 \(openComps.count) 場報名中；比賽頁 \(all.count) 場（\(blocked) 場不能報名，原因都是白話）"
}
await step("想參加的比賽：PUT、DELETE /me/wanted-competitions/{id} → WantedList") {
    try await login(1)
    let c = openComps[0]
    let r = try await api.put("/me/wanted-competitions/\(c.id)", as: WantResult.self)
    try expect(r.wanted && r.count >= 1 && !r.message.isEmpty, "加入想參加的回應不對")
    let w = try await api.get("/me/wanted-competitions", as: WantedList.self)
    try expect(w.items.contains { $0.id == c.id } && w.count == w.items.count, "加了之後不在清單裡")
    for x in w.items { try checkCompetition(x, detail: false) }
    let page = try await api.get("/competitions/\(c.id)", as: Competition.self)
    try expect(page.wanted == true, "比賽頁沒有標成想參加")
    let off = try await api.delete("/me/wanted-competitions/\(c.id)", as: WantResult.self)
    let after = try await api.get("/me/wanted-competitions", as: WantedList.self)
    try expect(!off.wanted && !after.items.contains { $0.id == c.id }, "取消之後還在清單裡")
    return "\(c.shortName)：\(r.message)；取消後 \(after.count) 場"
}
await step("成長方向的系統推薦：/agents/competitions?limit=6 → CompetitionRecommendation") {
    try await login(2)
    let r = try await api.get("/agents/competitions?limit=6", as: CompetitionRecommendation.self)
    for c in r.recommended { try checkCompetition(c, detail: false) }
    return "\(r.recommended.count) 場"
}

// ---------- 3. 找隊友：隊伍牆、找同學、找老師 ----------
var wall: [TeamCard] = []
await step("找隊伍：/cases/wall（全部、適合我、搜尋、依比賽）→ [TeamCard]") {
    try await login(1)
    wall = try await api.get("/cases/wall", as: [TeamCard].self)
    try expect(wall.count >= 6 && wall.allSatisfy { $0.status == "OPEN" }, "隊伍牆只該列招募中的隊伍，至少 6 支")
    for t in wall { try checkCard(t) }
    let fit = try await api.get("/cases/wall?fit=true", as: [TeamCard].self)
    try expect(Set(fit.map { $0.id }) == Set(wall.filter { $0.fit?.passed == true }.map { $0.id }), "「適合我」和卡片上的標示不一致")
    let q = try await api.get("/cases/wall" + APIClient.query(["q": String(wall[0].title.prefix(2))]), as: [TeamCard].self)
    try expect(q.contains { $0.id == wall[0].id }, "用隊名搜尋不到")
    let by = try await api.get("/cases/wall?competitionId=\(wall[0].competition.id)", as: [TeamCard].self)
    try expect(by.allSatisfy { $0.competition.id == wall[0].competition.id }, "依比賽篩選的結果不對")
    return "\(wall.count) 支招募中，適合我的 \(fit.count) 支；例：\(wall[0].title)（\(wall[0].ownerLine)；\(wall[0].countLine)）"
}
await step("隊伍頁：外人、隊長各看一次 /cases/{id} → TeamDetail；隊長的推薦名單 → Recommendations；隊伍群組 → ConversationRef") {
    var owners = 0, recs = 0
    for card in wall {
        try await login(1)
        let d = try await api.get("/cases/\(card.id)", as: TeamDetail.self); try checkTeam(d)
        // 隊長：示範學生的帳號是 student001…050，用編號找到那一位
        var owner: Me?
        for i in 1...50 { let u = try await login(i); if u.id == d.ownerId { owner = u; break } }
        guard owner != nil else { continue }
        let mine = try await api.get("/cases/\(card.id)", as: TeamDetail.self); try checkTeam(mine)
        try expect(mine.isOwner && mine.engagements != nil, "隊長看不到申請與邀請")
        for r in mine.roles {
            let rec = try await api.get("/roles/\(r.id)/recommendations", as: Recommendations.self)
            for p in rec.recommended { try expect(!p.name.isEmpty && !p.reasons.isEmpty, "推薦名單沒有理由：\(p.name)") }
            for p in rec.recommended { try expect(!p.who.isEmpty && !p.plainTags.isEmpty && p.plainTags.allSatisfy { plain($0.text) && $0.text.range(of: #"\d\.\d|%"#, options: .regularExpression) == nil }, "推薦理由帶了分數或內部用語：\(p.plainTags.map { $0.text })") }
            recs += rec.recommended.count
        }
        let ref = try await api.get("/cases/\(card.id)/conversation", as: ConversationRef.self)
        try checkConversation(try await api.get("/conversations/\(ref.conversationId)", as: Conversation.self), detail: true)
        owners += 1
    }
    return "\(wall.count) 支隊伍，\(owners) 位隊長，推薦名單共 \(recs) 人次"
}
await step("找同學：/people（依系所、依技能、搜尋、依我的隊伍）→ PeoplePage") {
    try await login(9)
    let dept = try await api.get("/people?page=1&size=20", as: PeoplePage.self); try checkPeople(dept)
    let sk = skillId["簡報設計"]!
    let bySkill = try await api.get("/people" + APIClient.query(["skillId": String(sk), "size": "50"]), as: PeoplePage.self); try checkPeople(bySkill)
    try expect(bySkill.filtered > 0 && bySkill.items.allSatisfy { $0.skills.first?.skillId == sk }, "依技能找同學的結果不對")
    let byQ = try await api.get("/people" + APIClient.query(["q": dept.items[0].department, "size": "50"]), as: PeoplePage.self); try checkPeople(byQ)
    try expect(byQ.filtered > 0, "用系所名稱搜尋不到")
    var team = 0
    for i in 1...50 {
        try await login(i)
        let mine = try await api.get("/people?page=1&size=20", as: PeoplePage.self); try checkPeople(mine)
        for t in mine.myTeams {
            let p = try await api.get("/people?page=1&size=50&caseId=\(t.caseId)", as: PeoplePage.self); try checkPeople(p)
            try expect(p.basis.type == "TEAM" && p.basis.roleId == t.roleId, "依我的隊伍排序的依據不對")
            team += 1
        }
    }
    return "依系所 \(dept.total) 位、會簡報設計 \(bySkill.filtered) 位、依我的隊伍排序 \(team) 次"
}
await step("找老師：/teachers/ranking（我的系所優先、依比賽、搜尋、系所篩選、換頁）→ TeacherRanking") {
    try await login(2)
    let mine = try await api.get("/teachers/ranking?page=1&size=20", as: TeacherRanking.self); try checkTeachers(mine)
    let comp = try await api.get("/teachers/ranking?page=1&size=20&competitionId=\(openComps[0].id)", as: TeacherRanking.self); try checkTeachers(comp)
    try expect(comp.basis.type == "COMPETITION" && comp.needs?.isEmpty == false, "依比賽排序沒有帶出需要的技能")
    let p2 = try await api.get("/teachers/ranking?page=2&size=20", as: TeacherRanking.self); try checkTeachers(p2)
    let d = mine.departments[0]
    let byDept = try await api.get("/teachers/ranking?page=1&size=20&departmentId=\(d.id)", as: TeacherRanking.self); try checkTeachers(byDept)
    let byQ = try await api.get("/teachers/ranking" + APIClient.query(["page": "1", "size": "20", "q": String(mine.items[0].name.prefix(1))]), as: TeacherRanking.self); try checkTeachers(byQ)
    return "\(mine.total) 位老師；依「\(comp.basis.competitionName ?? "?")」排序：專長相符 \(comp.matchedTotal ?? 0) 位"
}

// ---------- 4. 主線七步 ----------
var team: TeamDetail!
var roleId = 0
var comp: Competition!
await step("開隊：POST /cases TeamBody → TeamDetail；同一場比賽不能再開第二隊（409）") {
    try await login(1)
    guard let c = openComps.first(where: { $0.name.contains("FITI") }) ?? openComps.first(where: { ($0.teamMax ?? 0) >= 4 && ($0.daysLeft ?? 0) > 10 }) else { throw Expect("沒有適合測試的比賽") }
    comp = c
    // 開隊表單的規則（和網頁的 OpenTeamForm.vue 相同）：人數確認前不能送、想找的技能 1 到 6 項、還缺幾人跟著每隊人數收進範圍
    var draft = OpenTeamDraft(c)
    try expect(draft.sizeReady && !draft.editSize && draft.minNeed == max(1, (c.teamMin ?? 1) - 1) && draft.maxNeed == (c.teamMax ?? 2) - 1 && !draft.needHint.isEmpty, "開隊表單帶出的每隊人數不對")
    try expect(draft.problem == L("請填隊名"), "沒填隊名也能送出")
    draft.title = "  契約測試一號 "
    try expect(draft.problem == L("先對照官方公告，按「人數確認」"), "還沒按人數確認也能送出")
    draft.confirmed = true
    try expect(draft.problem == L("至少選 1 項想找的技能"), "沒選技能也能送出")
    let seven = Array(meta.skills.prefix(7)).map { $0.id }
    for (i, id) in seven.enumerated() { let why = draft.toggle(id); try expect((why != nil) == (i == 6), "想找的技能上限不是 6 項") }
    draft.toggleMust(seven[0]); _ = draft.toggle(seven[0])
    try expect(draft.picked.count == 5 && draft.must.isEmpty, "取消一項技能後，「一定要會」沒有跟著拿掉")
    for id in seven { if draft.picked.contains(id) { _ = draft.toggle(id) } }
    _ = draft.toggle(skillId["簡報設計"]!); _ = draft.toggle(skillId["UI/UX 設計"]!)
    draft.setSize(min: 2, max: 2)
    try expect(!draft.confirmed && draft.need == 1, "改了每隊人數之後沒有要求重新確認，或還缺幾人沒有收進範圍")
    draft.setSize(min: c.teamMin, max: c.teamMax); draft.confirmed = true
    draft.need = 3; draft.clampNeed(); draft.hoursPerWeek = 4
    draft.intro = "想做校園二手教科書平台，缺會做簡報和介面的隊友。"
    try expect(draft.problem == nil && draft.need == 3, "開隊表單填好了還不能送出")
    let body = draft.body(competitionId: c.id)
    try expect(body.title == "契約測試一號" && body.sizeMin == nil && body.sizeMax == nil && body.sizeConfirmed && body.skills.count == 2, "開隊表單組出的請求不對")
    team = try await api.post("/cases", body, as: TeamDetail.self); try checkTeam(team)
    roleId = team.roles[0].id
    try expect(team.status == "OPEN" && team.need == 3 && team.competitionId == c.id && team.isOwner && team.sizeConfirmedAt != nil, "開隊後的狀態不對")
    do { _ = try await api.post("/cases", body, as: TeamDetail.self); throw Expect("同一場比賽開了第二隊") }
    catch let e as APIClient.RequestError { try expect(e.status == 409 && e.code == "ALREADY_IN_COMPETITION" && !(e.errorDescription ?? "").isEmpty, "預期 409 ALREADY_IN_COMPETITION，實際 \(e.status) \(e.code)") }
    return "\(c.shortName)：\(team.title)，缺 \(team.need) 人，每隊 \(Fmt.teamSize(team.sizeMin, team.sizeMax))"
}
guard team != nil else { print("\n開隊失敗，後面的步驟不跑。\n\n\(passed) 項通過、\(failures.count) 項失敗"); exit(1) }

// 找 4 位通過條件的同學當測試角色（和主線測試 fomo_e2e.py 同一個做法），每週時數先調到 20，後面才不會被時數上限打斷
var cast: [(n: Int, me: Me)] = []
await step("找隊：其他同學在隊伍牆看到這支隊伍；PUT /me/profile ProfileBody → Me") {
    for i in 10...50 where cast.count < 4 {
        try await login(i)
        let cards = try await api.get("/cases/wall?competitionId=\(comp.id)", as: [TeamCard].self)
        guard let card = cards.first(where: { $0.id == team.id }), card.fit?.passed == true else { continue }
        let me = try await api.put("/me/profile", ProfileBody(hoursPerWeek: 20), as: Me.self)
        try expect(me.hoursPerWeek == 20, "每週時數沒有存進去")
        cast.append((i, me))
    }
    try expect(cast.count == 4, "通過條件的同學不到 4 位")
    return cast.map { $0.me.name }.joined(separator: "、")
}
guard cast.count == 4 else { print("\n找不到測試角色，後面的步驟不跑。\n\n\(passed) 項通過、\(failures.count) 項失敗"); exit(1) }
let (B, C, D, E) = (cast[0], cast[1], cast[2], cast[3])

var talk: Conversation!
var applied: EngagementCreated!
await step("申請與洽談：POST /roles/{id}/engagements EngagementBody(APPLY) → EngagementCreated；兩邊的洽談對話 → Conversation、[ChatMessage]") {
    try await login(B.n)
    let note = "我做過兩次提案簡報，也會用 Figma，可以幫忙。"
    applied = try await api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: note), as: EngagementCreated.self)
    try expect(applied.status == "PENDING" && Fmt.hoursLeft(applied.dueAt) > 0, "申請送出後不是等回覆，或回覆期限已經過了（伺服器時間沒對上？）")
    let mine = try await conversation(ofEngagement: applied.id); try checkConversation(mine, detail: false)
    try expect(mine.engagement?.role == "INITIATOR" && mine.unread == 0 && mine.peer?.name == meA.name, "申請人這一邊的洽談對話不對")
    try await login(1)
    talk = try await conversation(ofEngagement: applied.id); try checkConversation(talk, detail: false)
    try expect(talk.engagement?.role == "RESPONDER" && talk.unread == 2 && talk.peer?.name == B.me.name, "隊長這一邊的洽談對話不對：未讀 \(talk.unread)")
    let ms = try await api.get("/conversations/\(talk.id)/messages?limit=30", as: [ChatMessage].self); try checkMessages(ms)
    try expect(ms.last?.body == note && ms.last?.senderName == B.me.name, "申請時附的話不是洽談對話的最後一則")
    try checkConversation(try await api.get("/conversations/\(talk.id)", as: Conversation.self), detail: true)
    return "\(B.me.name) 申請；隊長看到 \(talk.unread) 則未讀"
}
guard talk != nil else { print("\n申請失敗，後面的步驟不跑。\n\n\(passed) 項通過、\(failures.count) 項失敗"); exit(1) }
await step("訊息：POST /conversations/{id}/messages SendBody → ChatMessage；重送不重複；已讀 ReadBody → ReadResult；補漏 ?after、往上翻 ?before") {
    try await login(1)
    let m1 = try await api.post("/conversations/\(talk.id)/messages", SendBody(body: "可以，你週末有空討論嗎？", clientId: "contract-1"), as: ChatMessage.self)
    let again = try await api.post("/conversations/\(talk.id)/messages", SendBody(body: "可以，你週末有空討論嗎？", clientId: "contract-1"), as: ChatMessage.self)
    try expect(m1.id == again.id && m1.kind == "TEXT" && m1.senderId == meA.id, "同一則訊息重送變成兩則")
    var sent: [Int] = []
    for i in 1...3 { sent.append(try await api.post("/conversations/\(talk.id)/messages", SendBody(body: "補充第 \(i) 點", clientId: "contract-more-\(i)"), as: ChatMessage.self).id) }
    try await login(B.n)
    let conv = try await conversation(ofEngagement: applied.id)
    try expect(conv.unread == 4 && conv.lastMessage?.id == sent.last, "對方的未讀數或最後一則不對：\(conv.unread)")
    let missed = try await api.get("/conversations/\(talk.id)/messages?after=\(m1.id)&limit=200", as: [ChatMessage].self); try checkMessages(missed)
    try expect(missed.map { $0.id } == sent, "用最後一則的編號補漏，結果不對")
    let older = try await api.get("/conversations/\(talk.id)/messages?before=\(sent[0])&limit=2", as: [ChatMessage].self); try checkMessages(older)
    try expect(older.count == 2 && older.last?.id == m1.id, "往上翻舊訊息的結果不對")
    let read = try await api.post("/conversations/\(talk.id)/read", ReadBody(messageId: sent.last!), as: ReadResult.self)
    try expect(read.unreadTotal == 0, "標成已讀後未讀沒有歸零")
    do { _ = try await api.post("/conversations/\(talk.id)/messages", SendBody(body: "   ", clientId: "contract-blank"), as: ChatMessage.self); throw Expect("空白訊息送出去了") }
    catch let e as APIClient.RequestError { try expect(e.status == 400, "空白訊息預期 400，實際 \(e.status)") }
    return "送出 4 則、重送 1 次；對方補漏 \(missed.count) 則、往上翻 \(older.count) 則"
}
await step("接受申請：POST /engagements/{id}/accept → TeamDetail；新成員進隊伍群組") {
    try await login(1)
    team = try await api.post("/engagements/\(applied.id)/accept", as: TeamDetail.self); try checkTeam(team)
    try expect(team.members.count == 2 && team.need == 2 && team.status == "OPEN", "接受後的人數不對")
    try await login(B.n)
    let ref = try await api.get("/cases/\(team.id)/conversation", as: ConversationRef.self)
    let group = try await api.get("/conversations/\(ref.conversationId)", as: Conversation.self); try checkConversation(group, detail: true)
    try expect(group.kind == "TEAM" && group.members?.count == 2 && !group.readOnly, "隊伍群組不對")
    let ms = try await api.get("/conversations/\(ref.conversationId)/messages?limit=30", as: [ChatMessage].self); try checkMessages(ms)
    try expect(ms.count == 1 && ms[0].kind == "SYSTEM", "新成員應該只看得到加入之後的訊息")
    let mine = try await api.get("/cases/\(team.id)", as: TeamDetail.self); try checkTeam(mine)
    try expect(mine.isMember && !mine.isOwner && mine.engagements == nil, "隊友不該看到整份申請與邀請")
    return "\(team.members.count) 位成員，缺 \(team.need) 人；群組第一則：\(ms[0].body)"
}
var inviteD: EngagementCreated!
await step("邀請：EngagementBody(INVITE) → EngagementCreated；婉拒、取消 → TeamDetail；被邀請的人接受 → TeamDetail") {
    try await login(1)
    let inv = try await api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "INVITE", userId: C.me.id, message: "想邀請你一起做提案。"), as: EngagementCreated.self)
    try await login(C.n)
    let cc = try await conversation(ofEngagement: inv.id); try checkConversation(cc, detail: false)
    try expect(cc.engagement?.role == "RESPONDER" && cc.engagement?.direction == "INVITE" && cc.unread == 2, "被邀請的人看到的洽談對話不對")
    let notes = try await api.get("/me/notifications", as: NotificationList.self)
    guard let note = notes.items.first(where: { $0.type == "INVITE" }) else { throw Expect("被邀請的人沒有收到通知") }
    try expect(note.target == .engagement(inv.id) && note.group == .eng, "邀請通知的連結不是洽談對話：\(note.link ?? "")")
    let one = try await api.post("/me/notifications/\(note.id)/read", as: JSONValue.self)
    try expect(one["unread"].int == notes.unread - 1, "單則已讀後的未讀數不對")
    let declined = try await api.post("/engagements/\(inv.id)/decline", as: TeamDetail.self); try checkTeam(declined)
    let after = try await conversation(ofEngagement: inv.id)
    try expect(after.readOnly && after.engagement?.status == "DECLINED", "婉拒後洽談對話沒有變唯讀")
    do { _ = try await api.post("/conversations/\(after.id)/messages", SendBody(body: "還是可以聊嗎", clientId: "contract-ro"), as: ChatMessage.self); throw Expect("唯讀的對話還能送訊息") }
    catch let e as APIClient.RequestError { try expect(e.status == 409 && e.code == "READ_ONLY", "預期 409 READ_ONLY，實際 \(e.status) \(e.code)") }
    try await login(1)
    let inv2 = try await api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "INVITE", userId: D.me.id, message: nil), as: EngagementCreated.self)
    let withdrawn = try await api.post("/engagements/\(inv2.id)/withdraw", as: TeamDetail.self); try checkTeam(withdrawn)
    try expect(withdrawn.engagements?.first(where: { $0.id == inv2.id })?.status == "WITHDRAWN", "取消後的狀態不對")
    inviteD = try await api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "INVITE", userId: D.me.id, message: nil), as: EngagementCreated.self)
    try await login(D.n)
    team = try await api.post("/engagements/\(inviteD.id)/accept", as: TeamDetail.self); try checkTeam(team)
    try expect(team.members.count == 3 && team.need == 1, "被邀請的人接受後的人數不對")
    let engs = try await api.get("/me/engagements", as: [Engagement].self)
    try expect(engs.contains { $0.id == inviteD.id && $0.status == "ACCEPTED" } && engs.contains { $0.id == inv2.id && $0.status == "WITHDRAWN" }, "我的申請與邀請沒有這兩筆")
    return "\(C.me.name) 婉拒、\(D.me.name) 接受；\(team.members.count) 位成員"
}
await step("調整招募與人數確認：PUT /cases/{id}/recruit RecruitBody、POST /cases/{id}/size-confirm SizeBody → TeamDetail") {
    try await login(1)
    let more = try await api.put("/cases/\(team.id)/recruit", RecruitBody(need: 2, hoursPerWeek: 3), as: TeamDetail.self); try checkTeam(more)
    try expect(more.need == 2 && more.hoursPerWeek == 3, "調整招募沒有存進去：\(more.need) \(more.hoursPerWeek ?? -1)")
    // 已經有隊友加入之後，每週時數只能調低（調高會讓已經加入的人超過自己填的時數）
    do { _ = try await api.put("/cases/\(team.id)/recruit", RecruitBody(need: nil, hoursPerWeek: 6), as: TeamDetail.self); throw Expect("有隊友之後還能把每週時數調高") }
    catch let e as APIClient.RequestError { try expect(e.status == 409 && e.code == "HAS_MEMBERS", "預期 409 HAS_MEMBERS，實際 \(e.status) \(e.code)") }
    team = try await api.put("/cases/\(team.id)/recruit", RecruitBody(need: 1, hoursPerWeek: nil), as: TeamDetail.self)
    let sized = try await api.post("/cases/\(team.id)/size-confirm", SizeBody(sizeMin: nil, sizeMax: nil), as: TeamDetail.self); try checkTeam(sized)
    try expect(sized.sizeConfirmedAt != nil, "人數確認的時間不見了")
    return "缺 \(more.need) 人、每週 \(more.hoursPerWeek ?? 0) 小時 → 改回缺 \(team.need) 人；每隊 \(Fmt.teamSize(sized.sizeMin, sized.sizeMax))"
}
await step("提前成隊與報名追蹤：POST /cases/{id}/form、PUT advisor AdvisorBody、POST／DELETE registration → TeamDetail") {
    try await login(E.n)
    let waiting = try await api.post("/roles/\(roleId)/engagements", EngagementBody(direction: "APPLY", userId: nil, message: nil), as: EngagementCreated.self)
    try await login(1)
    team = try await api.post("/cases/\(team.id)/form", as: TeamDetail.self); try checkTeam(team)
    try expect(team.status == "FORMED", "提前成隊後不是已成隊")
    try await login(E.n)
    let closed = try await conversation(ofEngagement: waiting.id)
    try expect(closed.readOnly && closed.engagement?.status == "TEAM_CLOSED" && !Labels.engName("TEAM_CLOSED", iAmOwner: false).isEmpty, "成隊後還在等回覆的申請沒有結束")
    try await login(1)
    let found = try await api.put("/cases/\(team.id)/advisor", AdvisorBody(found: true), as: TeamDetail.self); try checkTeam(found)
    try expect(found.advisorFoundAt != nil, "勾了已找到指導老師，時間沒有記下來")
    try expect(found.rowAdvisor.state == .done && found.canTickAdvisor && found.canMark && found.sizeConfirmed, "報名追蹤：勾了指導老師之後的畫面狀態不對")
    try expect((found.markBlocked == nil) == found.sizeOk, "報名追蹤：能不能標記已報名和人數規定不一致")
    let reg = try await api.post("/cases/\(team.id)/registration", as: TeamDetail.self); try checkTeam(reg)
    try expect(reg.status == "IN_PROGRESS" && reg.rosterLocked == true && reg.registeredAt != nil, "標記已報名後的狀態不對")
    try expect(reg.rowRegistered.state == .done && reg.canUnmark && !reg.canMark && !reg.canChange && reg.trackFolded == L("已報名"), "報名追蹤：標記已報名之後的畫面狀態不對")
    do { _ = try await api.post("/cases/\(team.id)/cancel", as: TeamDetail.self); throw Expect("名單鎖定後還能解散") }
    catch let e as APIClient.RequestError { try expect(e.status == 409, "預期 409，實際 \(e.status) \(e.code)") }
    do { _ = try await api.raw("DELETE", "/cases/\(team.id)/members/\(B.me.id)"); throw Expect("名單鎖定後還能請離") }
    catch let e as APIClient.RequestError { try expect(e.status == 409 && e.code == "ROSTER_LOCKED", "預期 409 ROSTER_LOCKED，實際 \(e.status) \(e.code)") }
    team = try await api.delete("/cases/\(team.id)/registration", as: TeamDetail.self); try checkTeam(team)
    try expect(team.status == "FORMED" && team.rosterLocked != true && team.registeredAt == nil, "取消標記後名單沒有解鎖")
    try expect(team.canMark && !team.canUnmark && team.canChange && team.rowRegistered.state == .todo, "報名追蹤：取消標記之後的畫面狀態不對")
    return "已成隊 → 已找到指導老師 → 已報名（名單鎖定）→ 取消標記（名單解鎖）"
}
await step("退出、請離、解散：POST /cases/{id}/leave → LeaveResult；DELETE members/{userId}、POST cancel → TeamDetail") {
    try await login(D.n)
    let left = try await api.post("/cases/\(team.id)/leave", as: LeaveResult.self)
    try expect(left.left && left.caseId == team.id, "退出的回應不對")
    try await login(1)
    team = try await api.get("/cases/\(team.id)", as: TeamDetail.self); try checkTeam(team)
    try expect(team.status == "OPEN" && team.members.count == 2, "隊友退出後隊伍沒有回到招募中")
    team = try await api.delete("/cases/\(team.id)/members/\(B.me.id)", as: TeamDetail.self); try checkTeam(team)
    try expect(team.members.count == 1, "請離後的人數不對")
    let gone = try await api.post("/cases/\(team.id)/cancel", as: TeamDetail.self); try checkTeam(gone)
    try expect(gone.status == "CANCELLED", "解散後的狀態不對")
    let mine = try await api.get("/cases?member=true", as: [MyTeamSummary].self)
    try expect(mine.contains { $0.id == team.id && $0.status == "CANCELLED" }, "我的隊伍裡沒有這支已解散的隊伍")
    return "\(D.me.name) 退出、\(B.me.name) 被請離、隊長解散：\(Labels.statusName(gone.status))"
}

// ---------- 5. 互評（標籤式）----------
await step("互評：/cases/{id}/reviews/pending → PendingReviews；POST /cases/{id}/reviews [ReviewBody]；/me/reviews → MyReviews") {
    try await login(1)
    let mine = try await api.get("/cases?member=true", as: [MyTeamSummary].self)
    guard let done = mine.first(where: { $0.status == "CLOSED" && ($0.pendingReviews ?? 0) > 0 }) else { throw Expect("示範帳號沒有等互評的隊伍") }
    let pend = try await api.get("/cases/\(done.id)/reviews/pending", as: PendingReviews.self)
    try expect(pend.items.count == 2 && pend.maxTags == 3 && pend.tagOptions.count == 6 && pend.items.allSatisfy { $0.submittedAt == nil && !$0.missed && Fmt.hoursLeft($0.dueAt) > 0 }, "等互評的名單不對（或期限用錯了時間）")
    let codes = pend.tagOptions.map { $0.code }
    try expect(pend.todo.count == 2 && pend.done.isEmpty && pend.doneText == nil && pend.lead.contains(done.title) && pend.tagsTitle.contains("3"), "互評頁的說明不對")
    // 和畫面一樣：每位隊友一份草稿，點標籤（滿了就不能再加、再點一次取消）、選相符程度、寫一句話
    var drafts = pend.todo.map { ReviewDraft($0) }
    for i in drafts.indices {
        try expect(drafts[i].matchScore == 0 && drafts[i].tags.isEmpty && !drafts[i].item.who.isEmpty && !drafts[i].item.dueText.isEmpty && drafts[i].accuracyText == L("1 是差很多，5 是完全相符。"), "草稿一開始不是空的")
        for c in codes.prefix(4) { drafts[i].toggle(c, max: pend.maxTags) }
        try expect(drafts[i].tags == Array(codes.prefix(3)) && !drafts[i].canPick(codes[3], max: pend.maxTags) && drafts[i].canPick(codes[0], max: pend.maxTags), "標籤滿了還能再加")
        drafts[i].toggle(codes[2], max: pend.maxTags)
        drafts[i].matchScore = 4
        drafts[i].comment = drafts[i].item.isOwner ? "  分工排得很清楚。 " : "   "
        try expect(drafts[i].accuracyText == L("相符"), "相符程度的文字不對")
    }
    let body = drafts.map { $0.body }
    try expect(body.allSatisfy { $0.tags == Array(codes.prefix(2)) && $0.matchScore == 4 } && body.contains { $0.comment == "分工排得很清楚。" } && body.contains { $0.comment == nil }, "草稿組出來的內容不對")
    _ = try await api.raw("POST", "/cases/\(done.id)/reviews", body: body)
    let after = try await api.get("/cases/\(done.id)/reviews/pending", as: PendingReviews.self)
    try expect(after.items.allSatisfy { $0.submittedAt != nil && $0.tags == Array(codes.prefix(2)) } && after.todo.isEmpty && after.done.count == 2 && after.doneText != nil, "送出後還列為待評")
    let got = try await api.get("/me/reviews", as: MyReviews.self)
    try expect(got.cases.contains { $0.caseId == done.id }, "收到的回饋裡沒有這支隊伍")
    let resume = try await api.get("/users/\(meA.id)/resume", as: Resume.self); try checkResume(resume, mine: true)
    return "\(done.title)：送出 \(body.count) 份；履歷上的合作標籤 \(resume.tags.map { "\($0.label)×\($0.count)" }.joined(separator: "、"))"
}

// ---------- 6. 履歷與個人檔案 ----------
await step("履歷：/users/{id}/resume（別人）→ Resume；PUT /me/profile ProfileBody（自我介紹、合作偏好、時段、開關）→ Me") {
    try await login(2)
    for id in 1...30 { try checkResume(try await api.get("/users/\(id)/resume", as: Resume.self), mine: id == users["student002@example.edu"]!.id) }
    let me = try await api.put("/me/profile", ProfileBody(openToInvite: true, intro: "想做資料分析的題目", avatar: "wink", prefTeam: "TEAM", prefComm: "TEXT", prefPlan: "PLAN",
                                                          desiredRoles: "前端", timeSlots: ["5-0", "0-3", "5-1", "5-2", "5-3", "6-0", "6-1", "6-2", "6-3"], showRecords: true, hoursPerWeek: 9,
                                                          notifyTeam: false, notifyMessage: true), as: Me.self)
    guard let p = me.profile else { throw Expect("/me 沒有 profile") }
    try expect(p.intro == "想做資料分析的題目" && p.avatar == "wink" && p.prefTeam == "TEAM" && p.timeSlots.count == 9 && !p.notifyTeam && p.notifyMessage && me.hoursPerWeek == 9, "個人檔案沒有存進去")
    let slots = Labels.slotSummary(p.timeSlots)
    try expect(slots == "週末整天；週一晚上", "可合作時段的摘要不對：\(slots)")
    try await login(3)
    let seen = try await api.get("/users/\(me.id)/resume", as: Resume.self); try checkResume(seen, mine: false)
    try expect(seen.intro == "想做資料分析的題目" && seen.prefTeam == "TEAM" && seen.prefComm == "TEXT" && seen.prefPlan == "PLAN" && Labels.slotSummary(seen.timeSlots) == slots, "別人看到的履歷沒有合作偏好")
    try await login(2)
    _ = try await api.put("/me/profile", ProfileBody(intro: "", avatar: "", prefTeam: "", prefComm: "", prefPlan: "", desiredRoles: "", timeSlots: [], hoursPerWeek: 8, notifyTeam: true), as: Me.self)
    return "\(seen.name)：\(Labels.prefTeam[seen.prefTeam ?? ""] ?? "")；\(slots)"
}
await step("證據：PUT /me/skills [SkillBody]、POST /me/credentials CredentialBody、POST /me/awards AwardBody、科目與成績 → Me") {
    let me0 = try await login(2)
    let have = Set(me0.skills.map { $0.skillId })
    guard let fresh = meta.skills.first(where: { !have.contains($0.id) }) else { throw Expect("示範學生已經有全部技能") }
    var me = try await api.put("/me/skills", [SkillBody(skillId: fresh.id, level: 2)], as: Me.self); try checkMe(me)
    try expect(me.skills.contains { $0.skillId == fresh.id && $0.trust == "SELF" }, "自述的技能沒有加進去")
    me = try await api.delete("/me/skills/\(fresh.id)", as: Me.self)
    try expect(!me.skills.contains { $0.skillId == fresh.id }, "自述的技能沒有刪掉")
    guard let cert = meta.certificateCatalog?.first else { throw Expect("沒有證照對照表") }
    me = try await api.post("/me/credentials", CredentialBody(type: "CERTIFICATE", title: nil, issuer: nil, obtainedOn: "2026-05-01", catalogId: cert.id, tier: nil, proofUrl: nil, skillIds: []), as: Me.self); try checkMe(me)
    me = try await api.post("/me/credentials", CredentialBody(type: "PORTFOLIO", title: "契約測試作品", issuer: nil, obtainedOn: "2026-06-01", catalogId: nil, tier: 2, proofUrl: "https://example.edu/p/1", skillIds: [fresh.id]), as: Me.self); try checkMe(me)
    guard let folio = me.credentials.first(where: { $0.title == "契約測試作品" }) else { throw Expect("作品集沒有加進去") }
    me = try await api.delete("/me/credentials/\(folio.id)", as: Me.self)
    me = try await api.post("/me/awards", AwardBody(competition: "契約測試盃", level: "CAMPUS", rank: "FINALIST", awardDate: "2026-04-01", skillIds: [fresh.id]), as: Me.self); try checkMe(me)
    guard let award = me.awards.first(where: { $0.competition == "契約測試盃" }) else { throw Expect("得獎沒有加進去") }
    me = try await api.delete("/me/awards/\(award.id)", as: Me.self)
    let opt = try await api.get("/courses/options?departmentId=\(me.departmentId)&degree=\(me.degree)", as: CourseOptions.self)
    guard let year = opt.entryYear ?? opt.nearestYear ?? opt.years.first else { throw Expect("沒有可用的入學學年度") }
    var counts: [String] = []
    var pick: Course?
    for req in ["REQUIRED", "ELECTIVE", "GENERAL"] {
        let list = try await api.get("/courses?departmentId=\(me.departmentId)&degree=\(me.degree)&entryYear=\(year)&requirement=\(req)", as: [Course].self)
        counts.append("\(Labels.requirement[req]!) \(list.count)")
        if pick == nil { pick = list.first(where: { $0.myScore == nil }) }
    }
    let found = try await api.get("/courses" + APIClient.query(["q": "程式"]), as: [Course].self)
    guard let course = pick else { throw Expect("沒有還沒填成績的科目") }
    me = try await api.put("/me/grades", [GradeBody(courseId: course.id, score: 88, semester: nil, skillIds: [])], as: Me.self); try checkMe(me)
    guard let g = me.grades.first(where: { $0.courseId == course.id }) else { throw Expect("成績沒有存進去") }
    me = try await api.delete("/me/grades/\(g.id)", as: Me.self)
    return "自述「\(fresh.name)」、證照「\(cert.name)」、作品集、得獎各新增後刪除；\(year) 學年度：\(counts.joined(separator: "、"))、搜尋 \(found.count)；「\(course.name)」88 分"
}
await step("語言、AI 同意、成長建議 Prompt：PUT /me/locale LocaleBody、POST /me/consents/ai ConsentBody、POST /me/growth-prompt PromptBody → PromptResponse") {
    try await login(2)
    _ = try await api.put("/me/locale", LocaleBody(locale: "en"), as: JSONValue.self)
    let fetched1 = try await api.get("/me", as: Me.self)
    try expect(fetched1.locale == "en", "語言沒有存進帳號")
    _ = try await api.put("/me/locale", LocaleBody(locale: "zh-TW"), as: JSONValue.self)
    let p = try await api.post("/me/growth-prompt", PromptBody(goal: "參加資料分析的比賽", question: "我該先補哪些技能？"), as: PromptResponse.self)
    try expect(p.prompt.count > 100 && !p.notice.isEmpty, "成長建議 Prompt 是空的")
    try expect(AdviceTargets.all.allSatisfy { URL(string: $0.url)?.scheme == "https" }, "貼到哪裡的網址不對")
    _ = try await api.raw("POST", "/me/consents/ai", body: ConsentBody(agree: false))
    var me = try await api.get("/me", as: Me.self)
    try expect(!me.aiConsent, "撤回 AI 同意沒有生效")
    _ = try await api.raw("POST", "/me/consents/ai", body: ConsentBody(agree: true))
    me = try await api.get("/me", as: Me.self)
    try expect(me.aiConsent, "重新同意沒有生效")
    // 方式一「請 AI 回答」：先預覽這一次會送出的內容，本人同意才送
    let st = try await api.get("/me/growth-advice/status", as: GrowthAdviceStatus.self)
    var advice = "這台伺服器沒有接模型（\(st.reason ?? "")），畫面顯示：\(st.offText ?? "")"
    if st.available {
        var req = AdviceBody(goal: "參加資料分析的比賽", question: "我該先補哪些技能？", sections: st.sections.map { $0.key })
        let pv = try await api.post("/me/growth-advice/preview", req, as: AdvicePreview.self)
        try expect(!pv.digest.isEmpty && pv.text.contains("參加資料分析的比賽") && !pv.system.isEmpty && !pv.notSent.isEmpty && pv.left == st.left, "預覽的內容不完整")
        try expect(pv.intro.contains(pv.recipient) && pv.bullets.count >= 4 && pv.bullets[0].contains(L("你寫的成長目標與問題")), "預覽的說明不對：\(pv.bullets)")
        try expect(!pv.text.contains(me.name) && !pv.text.contains(me.email) && !pv.text.contains(me.studentNo), "預覽的內容帶了姓名、學號或 Email")
        // 沒有帶預覽的指紋就送：後端要擋下來
        do { _ = try await api.post("/me/growth-advice", req, as: AdviceAnswer.self); throw Expect("沒有預覽就送出，後端沒有擋") }
        catch let e as APIClient.RequestError { try expect(e.status == 400 || e.status == 409, "沒有預覽就送出的回應不對：\(e.status) \(e.code)") }
        req.digest = pv.digest
        let ans = try await api.post("/me/growth-advice", req, as: AdviceAnswer.self)
        try expect(!ans.answer.isEmpty && !ans.label.isEmpty && ans.left == st.left - 1, "AI 的回答不完整，或用量沒有扣")
        let st2 = try await api.get("/me/growth-advice/status", as: GrowthAdviceStatus.self)
        try expect(st2.usedToday == st.usedToday + 1, "用量沒有記下來")
        advice = "請 AI 回答 \(ans.answer.count) 字（\(ans.label)），今天還能問 \(ans.left) 次"
    } else { try expect(st.offText != nil, "不能用的時候畫面沒有說明") }
    return "Prompt \(p.prompt.count) 字；" + advice
}
await step("學生投稿比賽：POST /me/competition-submissions SubmitCompetitionBody、DELETE → SubmissionList") {
    try await login(2)
    var draft = SubmissionDraft()
    try expect(draft.problem == L("請填比賽名稱"), "空白的表單沒有擋")
    draft.name = " 契約測試創意賽 "; draft.url = "example.edu/contest"
    try expect(draft.problem == L("請填官方網址（https://…）"), "不是網址沒有擋")
    draft.url = "https://example.edu/contest"; draft.organizer = "測試單位"; draft.description = "測試用\n"
    draft.teamMin = 4; draft.teamMax = 2
    try expect(draft.problem == L("每隊人數的上限不能小於下限"), "人數上下限顛倒沒有擋")
    draft.teamMin = 2; draft.teamMax = 4; draft.advisor = "no"
    guard let day = Fmt.ymdDate("2027-03-01") else { throw Expect("日期轉不回來") }
    draft.hasDeadline = true; draft.deadline = day
    try expect(draft.problem == nil && Fmt.ymd(day) == "2027-03-01", "填好的表單被擋下來")
    let sent = draft.body
    try expect(sent.name == "契約測試創意賽" && sent.applyDeadline == "2027-03-01" && sent.teamMin == 2 && sent.teamMax == 4 && sent.advisorRequired == false && sent.category == nil && sent.description == "測試用", "表單組出來的內容不對")
    _ = try await api.raw("POST", "/me/competition-submissions", body: sent)
    let list = try await api.get("/me/competition-submissions", as: SubmissionList.self)
    guard let item = list.items.first(where: { $0.name == "契約測試創意賽" }) else { throw Expect("投稿沒有出現在清單裡") }
    try expect(item.status == "PENDING" && list.pending == 1, "投稿的狀態不對：\(item.status)")
    try expect(item.stateText == L("等待審核") && item.link?.host == "example.edu" && item.line.contains(L("投稿")) && item.line.contains("3/1") && item.rejectText == nil && item.organizer == "測試單位" && item.teamMin == 2 && item.teamMax == 4, "清單上那一列不對：\(item.line)")
    try expect(!list.atLimit && list.quotaText.contains("1／\(list.limit)"), "還能不能投的說明不對：\(list.quotaText)")
    var again = SubmissionDraft(); again.refill(item)                    // 退回之後「改好再投」會把原本填的帶回表單
    try expect(again.name == item.name && again.url == "https://example.edu/contest" && again.organizer == "測試單位" && again.teamMin == 2 && again.teamMax == 4 && again.hasDeadline && Fmt.ymd(again.deadline) == "2027-03-01" && again.problem == nil, "帶回表單的內容不對")
    try await api.delete("/me/competition-submissions/\(item.id)")
    let after = try await api.get("/me/competition-submissions", as: SubmissionList.self)
    try expect(after.pending == 0, "撤回後還列為審核中")
    return "\(item.name)：\(item.status)，撤回後 \(after.items.count) 筆"
}

// ---------- 7. AI 助理 ----------
var sessionId = 0
await step("AI 助理：/assistant/status → AssistantStatus；POST /assistant/messages → 輪詢 → AssistantMessage（五張卡片逐張轉成具名型別）") {
    try await login(3)
    let st = try await api.get("/assistant/status", as: AssistantStatus.self)
    try expect(!st.label.isEmpty && st.dailyLimit > 0, "助理狀態不完整")
    try expect(st.abilities == ["整理技能", "找比賽", "找隊友", "找老師", "擬開隊草稿"].map { L($0) } && !st.modeText.isEmpty && st.usageText.contains("\(st.dailyLimit)") && (st.isLLM || !st.explain.isEmpty), "助理狀態卡片的文字不對：\(st.abilities)")
    try expect(AssistantStarters.all.count == 5 && AssistantMessage.pending(7).running && AssistantMessage.mine(6, "嗨").isUser, "一開始放上去的訊息不對")
    let (m, sid) = try await ask(AssistantStarters.all[0], session: nil)
    sessionId = sid
    let kinds = try checkCards(m)
    try expect(m.status == "DONE" && kinds == ["profile", "competitions", "teammates", "teachers", "action"], "一句話任務的卡片不對：\(kinds)")
    try expect(m.headline == L(m.mode == "LLM" ? "AI 模型回覆" : "固定流程回覆") && m.costText.contains(L("查了")) && m.stepsTitle.contains("\(m.stepList.count)") && m.lastCard("competitions") == 1 && m.lastCard("nothing") == nil, "回覆上方的文字不對：\(m.costText)")
    try expect(m.stopNote == nil || !["END_TURN", "RULE"].contains(m.stop ?? ""), "正常結束卻多了一個提示")
    if m.mode != "LLM" { try expect(m.checkNote == nil || m.checkNote?.ok == false, "固定流程的回覆不用標「已核對」") }
    try expect(plain(m.content) && m.stepList.allSatisfy { plain($0.summary) && !$0.title.isEmpty }, "回覆或步驟摘要帶了內部用語")
    return "\(st.label)；\(m.stepList.count) 步：\(m.stepList.map { $0.title }.joined(separator: " → "))"
}
await step("AI 助理：對話紀錄 [AssistantSessionSummary]、單一對話 AssistantSession、回饋 FeedbackBody、草稿取消 → AssistantAction") {
    try await login(3)
    let list = try await api.get("/assistant/sessions", as: [AssistantSessionSummary].self)
    try expect(list.contains { $0.id == sessionId && $0.messages == 2 }, "對話紀錄裡沒有剛才那一則")
    for x in list { try expect(!x.name.isEmpty && x.line.contains("\(x.messages)") && x.deleteQuestion.contains(x.title ?? L("未命名")), "對話紀錄那一列不完整：\(x.line)") }
    // 這次對話的完整紀錄（App 存成檔案再分享）：是合法的 JSON，排版後還是同一份
    let trace = try await api.raw("GET", "/assistant/sessions/\(sessionId)/trace")
    let pretty = TraceFile.pretty(trace)
    guard let t1 = try JSONSerialization.jsonObject(with: trace) as? NSDictionary, let t2 = try JSONSerialization.jsonObject(with: pretty) as? NSDictionary else { throw Expect("完整紀錄不是 JSON 物件") }
    try expect(t1 == t2 && pretty.count > trace.count / 2 && (t1["messages"] as? [Any])?.count == 2, "完整紀錄排版後內容變了")
    let s = try await api.get("/assistant/sessions/\(sessionId)", as: AssistantSession.self)
    guard let last = s.messages.last, let card = last.cardList.last, let action = card.decode(ActionCard.self) else { throw Expect("最後一則沒有開隊草稿") }
    for m in s.messages { _ = try checkCards(m) }
    _ = try await api.raw("POST", "/assistant/messages/\(last.id)/feedback", body: FeedbackBody(value: 1))
    let rated = try await api.get("/assistant/messages/\(last.id)", as: AssistantMessage.self)
    try expect(rated.feedback == 1, "回饋沒有存進去")
    let cancelled = try await api.post("/assistant/actions/\(action.actionId)/cancel", as: AssistantAction.self)
    try expect(cancelled.status == "CANCELLED" && AssistantLabels.action[cancelled.status] != nil, "取消草稿後的狀態不對")
    try expect(action.payload.doneText(cancelled.status, error: nil) == L("已取消，沒有任何變動"), "取消之後的提示不對")
    try await api.delete("/assistant/sessions/\(sessionId)")
    let fetched2 = try await api.get("/assistant/sessions", as: [AssistantSessionSummary].self)
    try expect(!fetched2.contains { $0.id == sessionId }, "刪掉的對話還在紀錄裡")
    return "\(action.title) → \(AssistantLabels.actionState(cancelled.status))"
}
await step("AI 助理：接著問（找隊友、找老師、單一比賽、搜尋）；草稿按確認 → AssistantAction（真的開隊、送出邀請）") {
    try await login(3)
    let (plan, sid) = try await ask(AssistantStarters.all[0], session: nil)
    guard let comps = plan.cardList.compactMap({ $0.decode(CompetitionsCard.self) }).first, let first = comps.recommended.first else { throw Expect("沒有推薦的比賽可以接著問") }
    var seen: [String] = []
    for q in [first.askTeammates(), first.askTeachers(), "「" + first.displayName + "」適合我嗎？", "搜尋 創意 的比賽", AssistantStarters.all[1]] {
        let (m, _) = try await ask(q, session: sid)
        try expect(m.status == "DONE" && plain(m.content), "接著問沒有完成：\(q) → \(m.status)")
        seen += try checkCards(m)
    }
    try expect(seen.contains("teammates") && seen.contains("teachers"), "接著問沒有拿到隊友與老師的卡片：\(seen)")
    guard let card = plan.cardList.last, let action = card.decode(ActionCard.self), action.status == "PENDING" else { throw Expect("沒有待確認的開隊草稿") }
    let done = try await api.post("/assistant/actions/\(action.actionId)/confirm", as: AssistantAction.self)
    try expect(done.status == "DONE" || done.status == "FAILED", "確認之後的狀態不對：\(done.status)")
    let note = action.payload.doneText(done.status, error: done.result?.error)
    try expect(!note.isEmpty && !AssistantLabels.actionState(done.status).isEmpty, "確認之後的提示是空的")
    if done.status == "DONE" {
        guard let r = done.result, let caseId = r.caseId else { throw Expect("開隊成功卻沒有隊伍編號") }
        try checkTeam(try await api.get("/cases/\(caseId)", as: TeamDetail.self))
        try expect((r.invited?.count ?? 0) + (r.failed?.count ?? 0) == action.payload.invites && (r.invited?.isEmpty != false || r.invitedText != nil) && (r.failed?.isEmpty != false || r.failedText != nil), "邀請的結果對不上草稿：\(r)")
        try expect(AppLink("/teams/\(caseId)") == .team(caseId), "開好的隊伍連不過去")
    }
    // 重新打開這個對話：卡片上的草稿已經不是「等你確認」
    let again = try await api.get("/assistant/sessions/\(sid)", as: AssistantSession.self)
    guard let stored = again.messages.compactMap({ $0.cardList.last?.decode(ActionCard.self) }).first(where: { $0.actionId == action.actionId }) else { throw Expect("重新打開對話找不到那張草稿") }
    try expect(stored.status == done.status, "重新打開對話，草稿的狀態沒有跟著變：\(stored.status)")
    return "\(seen.joined(separator: "、"))；\(action.title) → \(note)"
}

// ---------- 8. 註冊 ----------
await step("註冊：POST /auth/register RegisterBody → AuthResponse；刪除帳號 DELETE /me") {
    api.token = nil
    let d = meta.departments[0]
    let stamp = Int(Date().timeIntervalSince1970) % 1_000_000
    let auth = try await api.post("/auth/register", RegisterBody(studentNo: "T\(stamp)", name: "契約測試生", email: "contract\(stamp)@example.edu", password: "Contract-\(stamp)", degree: "BACHELOR", year: 2,
                                                                  departmentId: d.id, entryYear: nil, expectedGraduation: "2029-06-30", hoursPerWeek: 6, consent: true, aiConsent: false, openToInvite: true), as: AuthResponse.self)
    api.token = auth.token
    try expect(auth.user.name == "契約測試生" && auth.user.profile?.openToInvite == true && !auth.user.aiConsent && auth.user.hoursPerWeek == 6, "註冊後的資料不對")
    let me = try await api.get("/me", as: Me.self); try checkMe(me)
    try await api.delete("/me")
    // 刪除是去識別化：原本的信箱不能再登入。App 這一邊在刪除後直接登出
    api.token = nil
    do { _ = try await api.post("/auth/login", LoginBody(account: "contract\(stamp)@example.edu", password: "Contract-\(stamp)"), as: AuthResponse.self); throw Expect("刪除帳號後還能用原本的信箱登入") }
    catch let e as APIClient.RequestError { try expect(e.status == 401, "預期 401，實際 \(e.status) \(e.code)") }
    return "\(auth.user.name)（\(auth.user.whoLine)）註冊後刪除，原本的信箱不能再登入"
}

// ---------- 9. 不用連線的部分：連結、訊息清單、系所分組 ----------
await step("通知連結 → 畫面（AppLink）；訊息清單的去重與排序（ChatLog）；系所依學院分組；文字裡的網址") {
    let links: [(String?, AppLink)] = [
        ("/messages?e=33", .engagement(33)), ("/messages/12", .conversation(12)), ("/messages", .messages),
        ("/cases/7", .team(7)), ("/teams/7", .team(7)), ("/cases/27/review", .review(27)), ("/teams", .teams), ("/teams?tab=people", .people(nil)), ("/teams?tab=people&skill=12", .people(12)),
        ("/competitions/5", .competition(5)), ("/competitions", .competitions), ("/competitions?submit=1", .submissions), ("/", .competitions),
        ("/teachers?competition=9", .teachers(9)), ("/teachers", .teachers(nil)), ("/users/3", .resume(3)),
        ("/profile", .profile), ("/profile?tab=edit", .profileEdit(nil)), ("/profile?tab=edit&sec=skills", .profileEdit("skills")), ("/profile?tab=growth", .growth), ("/growth", .growth),
        ("/account", .account), ("/account?tab=settings", .accountSettings), ("/notifications", .notifications), ("/assistant", .assistant),
        ("/admin", .unknown), ("https://example.edu/x", .unknown), ("", .unknown), (nil, .unknown),
    ]
    for (text, want) in links { try expect(AppLink(text) == want, "連結 \(text ?? "nil") 應該是 \(want)，實際 \(AppLink(text))") }

    func msg(_ id: Int, _ body: String, client: String? = nil, at: String = "2026-12-08T10:00:00.000+08:00") -> ChatMessage {
        ChatMessage(id: id, conversationId: 1, kind: "TEXT", body: body, senderId: 1, senderName: "甲", createdAt: at, deleted: nil, clientId: client)
    }
    var log = ChatLog()
    log.reset([msg(3, "c"), msg(5, "e")])
    try expect(log.lastId == 5 && log.firstId == 3, "最後一則與第一則的編號不對")
    try expect(log.add(msg(4, "d")) && !log.add(msg(4, "d")), "同一則訊息加了兩次")
    let pending = ChatRow(pending: "f", clientId: "abc", conversationId: 1, senderId: 1, senderName: "甲", createdAt: "2026-12-08T10:01:00Z")
    log.addPending(pending)
    try expect(log.rows.map { $0.id } == ["m3", "m4", "m5", "tabc"] && log.lastId == 5, "還在送的那一則應該排最後、不算進最後一則的編號")
    log.mark(pending.id, .failed, error: "x")
    try expect(log.rows.last?.state == .failed && log.rows.last?.error == "x", "失敗的狀態沒有記下來")
    try expect(log.add(msg(6, "f", client: "abc")), "伺服器存好的那一則沒有加進去")
    try expect(log.rows.map { $0.id } == ["m3", "m4", "m5", "m6"], "送出成功後，暫時的那一則應該被換掉：\(log.rows.map { $0.id })")
    log.prepend([msg(1, "a", at: "2026-12-07T09:00:00.000+08:00"), msg(3, "c")])
    try expect(log.rows.map { $0.id } == ["m1", "m3", "m4", "m5", "m6"], "往上翻的舊訊息沒有去重")
    let days = log.display.filter { if case .day = $0 { return true }; return false }
    try expect(days.count == 2 && Set(log.display.map { $0.id }).count == log.display.count, "日期分隔線應該有兩條，而且每一列的識別值不重複")
    log.drop("m1")
    try expect(log.firstId == 3, "刪掉之後第一則不對")

    let colleges = College.group(meta.departments)
    try expect(colleges.reduce(0) { $0 + $1.departments.count } == meta.departments.count && Set(colleges.map { $0.id }).count == colleges.count, "系所分組後數量不對")
    let linked = Fmt.linked("資料來源：教育部（https://www.edu.tw/a?b=1），授權條款 https://data.gov.tw/license。")
    try expect(linked.runs.filter { $0.link != nil }.count == 2 && String(linked.characters) == "資料來源：教育部（https://www.edu.tw/a?b=1），授權條款 https://data.gov.tw/license。", "文字裡的網址沒有變成連結")
    try expect(Fmt.taipeiDate("2026-12-07T16:30:00Z") == "2026/12/08" && Fmt.dayLabel("2026-12-08T10:00:00.000+08:00").contains("月"), "日期的寫法不對")
    return "\(links.count) 種連結；訊息清單 \(log.rows.count) 則；\(colleges.count) 個學院 \(meta.departments.count) 個系所"
}

// ---------- 10. 即時連線的訊框 ----------
// 這台 Linux 的 libcurl 沒有 WebSocket，連線本身測不到；這裡只驗證伺服器送的每一種訊框 App 都解得開（格式取自後端 PushGateway、ChatEventHandler）
await step("即時連線：伺服器推送的訊框 → RealtimeEvent；重連的等待秒數") {
    try await login(1)
    let convs = try await api.get("/conversations", as: [Conversation].self)
    guard let conv = convs.first else { throw Expect("示範帳號沒有對話") }
    let ms = try await api.get("/conversations/\(conv.id)/messages?limit=1", as: [ChatMessage].self)
    let message = String(decoding: try JSONEncoder().encode(ms[0]), as: UTF8.self)
    let frames: [(String, (RealtimeEvent) -> Bool)] = [
        (#"{"type":"ready","userId":1}"#, { $0.userId == 1 }),
        (#"{"type":"pong"}"#, { $0.type == "pong" }),
        (#"{"type":"error","code":"UNAUTHORIZED","message":"登入已失效，請重新登入"}"#, { $0.code == "UNAUTHORIZED" && $0.errorText == "登入已失效，請重新登入" && $0.message == nil }),
        (#"{"type":"message.new","conversationId":\#(conv.id),"message":\#(message)}"#, { $0.conversationId == conv.id && $0.message == ms[0] }),
        (#"{"type":"notification.new","unread":3,"notification":{"type":"INVITE","title":"收到組隊邀請","body":"「創業一號」邀請你加入","link":"/messages?e=33"}}"#, { $0.unread == 3 && $0.notification?.title == "收到組隊邀請" && $0.notification?.link == "/messages?e=33" }),
        (#"{"type":"engagement.updated","engagementId":33,"caseId":7,"conversationId":9,"status":"ACCEPTED"}"#, { $0.engagementId == 33 && $0.caseId == 7 && $0.status == "ACCEPTED" }),
        (#"{"type":"team.updated","caseId":7,"conversationId":8,"status":"FORMED"}"#, { $0.caseId == 7 && $0.status == "FORMED" }),
        (#"{"type":"team.updated","caseId":7,"conversationId":8}"#, { $0.caseId == 7 && $0.status == nil }),
        (#"{"type":"conversation.updated","conversationId":9,"readOnly":true}"#, { $0.readOnly == true }),
        (#"{"type":"conversation.updated","conversationId":8,"left":true}"#, { $0.left == true }),
    ]
    for (text, check) in frames {
        guard let ev = Realtime.decode(text) else { throw Expect("訊框解不開：\(text)") }
        try expect(check(ev), "訊框的欄位不對：\(text)")
    }
    try expect(Realtime.decode("not json") == nil && Realtime.decode(#"{"no":"type"}"#) == nil, "格式不對的訊框應該略過")
    let waits = (0..<8).map { Int(Realtime.backoff($0)) }
    try expect(waits == [1, 2, 4, 8, 16, 30, 30, 30], "重連的等待秒數不對：\(waits)")
    try expect(api.socketURL?.absoluteString == api.baseURL.replacingOccurrences(of: "http://", with: "ws://") + "/ws", "WebSocket 網址不對：\(api.socketURL?.absoluteString ?? "")")
    return "\(frames.count) 種訊框；重連等待 \(waits.map { String($0) }.joined(separator: "、")) 秒；\(api.socketURL?.absoluteString ?? "")"
}

// ---------- 10b. 信箱驗證、封鎖與檢舉（FR-01、FR-19、FR-24） ----------
await step("信箱驗證、封鎖、檢舉：/me 的 emailVerified、封鎖名單、對話的 blockedByMe／canMessage、被移除的訊息、停權的訊框") {
    try await login(1)
    let me = try await api.get("/me", as: Me.self)
    try expect(me.emailVerified == true && !me.needsVerification, "示範帳號應該是已驗證")
    let again = try await api.post("/me/verify-email", as: ResendResult.self)
    try expect(again.verified && !again.sent, "已驗證的帳號不應該再寄驗證信")
    let convs = try await api.get("/conversations", as: [Conversation].self)
    guard let talk = convs.first(where: { !$0.isTeam && $0.peer != nil && !$0.readOnly }), let peer = talk.peer else { throw Expect("student001 沒有進行中的洽談對話") }
    try expect(talk.canMessage != nil && talk.blockedByMe == false, "洽談對話缺少 canMessage／blockedByMe")
    // 對方先傳一則（用管理員的搜尋找到他的帳號），再由 student001 檢舉
    try await login("admin@example.edu")
    struct Found: Decodable { let id: Int; let email: String }
    guard let acct = try await api.get("/admin/users?q=" + (peer.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""), as: [Found].self).first(where: { $0.id == peer.id }) else { throw Expect("管理員找不到對方的帳號") }
    try await login(acct.email)
    let sent = try await api.post("/conversations/\(talk.id)/messages", SendBody(body: "契約測試：要被檢舉的訊息", clientId: UUID().uuidString), as: ChatMessage.self)
    try await login(1)
    let ms = try await api.get("/conversations/\(talk.id)/messages", as: [ChatMessage].self)
    var reported = "沒有對方的訊息可以檢舉"
    if let m = ms.first(where: { $0.id == sent.id && $0.kind == "TEXT" && $0.senderId == peer.id }) {
        let r = try await api.post("/messages/\(m.id)/report", ReportBody(reason: ReportReason.spam.rawValue, note: "契約測試", block: false), as: ReportResult.self)
        try expect(r.status == "OPEN" && !r.blocked, "檢舉的回應不對")
        do { _ = try await api.post("/messages/\(m.id)/report", ReportBody(reason: "SPAM", note: "", block: false), as: ReportResult.self); throw Expect("同一則檢舉兩次應該被擋") }
        catch let e as APIClient.RequestError { try expect(e.code == "ALREADY_REPORTED", "重複檢舉的錯誤碼不對：\(e.code)") }
        try await login("admin@example.edu")
        struct Report: Decodable { let id: Int; let messageId: Int? }
        guard let rep = try await api.get("/admin/reports", as: [Report].self).first(where: { $0.messageId == m.id }) else { throw Expect("管理員看不到這筆檢舉") }
        _ = try await api.raw("POST", "/admin/reports/\(rep.id)/resolve", body: ["action": "REMOVE", "note": "契約測試"])
        try await login(1)
        let after = try await api.get("/conversations/\(talk.id)/messages", as: [ChatMessage].self).first { $0.id == m.id }
        try expect(after?.removed == true && after?.body == "", "被管理員移除的訊息應該是 removed、內容是空的")
        let last = try await api.get("/conversations", as: [Conversation].self).first { $0.id == talk.id }?.lastMessage
        if last?.id == m.id { try expect(last?.removed == true, "對話列表的最後一則也要標 removed") }
        reported = "檢舉、重複檢舉被擋、移除後 removed"
    }
    let b = try await api.post("/users/\(peer.id)/block", as: BlockResult.self)
    try expect(b.blocked, "封鎖沒有成功")
    let d = try await api.get("/conversations/\(talk.id)", as: Conversation.self)
    try expect(d.blockedByMe == true && d.canMessage == false && !d.noteText.isEmpty, "封鎖之後對話的狀態不對")
    let blocked = try await api.get("/me/blocks", as: [BlockedUser].self)
    try expect(blocked.contains { $0.userId == peer.id }, "封鎖名單沒有他")
    try await api.delete("/users/\(peer.id)/block")
    let none = try await api.get("/me/blocks", as: [BlockedUser].self)
    try expect(none.isEmpty, "解除之後封鎖名單應該是空的")
    let frame = #"{"type":"error","code":"ACCOUNT_SUSPENDED","message":"這個帳號已經停權，暫時不能使用","reasons":["原因：契約測試","如有疑問，請寫信到 ops@example.org"]}"#
    guard let ev = Realtime.decode(frame) else { throw Expect("停權的訊框解不開") }
    try expect(ev.code == "ACCOUNT_SUSPENDED" && ev.reasons?.count == 2 && APIClient.suspendedText(ev.errorText, ev.reasons ?? []).contains("契約測試"), "停權訊框的欄位不對")
    return reported + "；封鎖（\(b.closedEngagements ?? 0) 筆等回覆的一起取消）、封鎖名單、解除封鎖；停權訊框"
}

// ---------- 11. 收尾 ----------
await step("通知：POST /me/notifications/read-all；每一種通知連結都認得") {
    var kinds: [String: Int] = [:]
    for i in [1] + cast.map({ $0.n }) {
        try await login(i)
        let list = try await api.get("/me/notifications", as: NotificationList.self)
        for x in list.items { kinds[x.type, default: 0] += 1; if let l = x.link, !l.isEmpty { try expect(x.target != .unknown, "不認得的通知連結：\(l)（\(x.type)）") } }
        _ = try await api.raw("POST", "/me/notifications/read-all", body: EmptyBody())
        let fetched3 = try await api.get("/me/notifications", as: NotificationList.self)
        try expect(fetched3.unread == 0, "全部已讀後還有未讀")
    }
    return kinds.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: "、")
}

print("")
if failures.isEmpty { print("\(passed) 項全部通過") }
else { print("\(passed) 項通過、\(failures.count) 項失敗："); failures.forEach { print("  - " + $0) }; exit(1) }
