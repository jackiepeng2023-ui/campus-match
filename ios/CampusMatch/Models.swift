import Foundation

// 帳號、個人檔案、參考資料，以及各畫面共用的標籤與格式。與後端 /api/v1 的 JSON 對應，欄位名稱與 Spring 回傳的 camelCase 一致。
// 只用 Foundation：畫面（SwiftUI）只負責排版，字串在這幾個 Models 檔組好；
// ios/Checks/contract.sh 會在 Linux 上編譯它們，用後端的實際回應驗證每個型別都解得開、每段文字都組得出來。

struct AuthResponse: Codable { let token: String; let user: Me }

struct Availability: Codable { var hoursPerWeek: Int; var availableFrom: String; var availableTo: String }
struct Grade: Codable, Identifiable {
    let id: Int; let courseId: Int; let course: String; let score: Int; let semester: String; let skills: String?
    let code: String?; let requirement: String?; let credits: Double?; let gradeYear: Int?; let term: Int?; let department: String?; let pendingSkills: String?
}
/// 履歷上一項技能的一筆證據（D54）：課程、證照、作品集、比賽得獎、合作完成的隊伍、自述
struct Evidence: Codable, Identifiable {
    let id: Int; let type: String; let typeLabel: String; let title: String; let score: Int; let verified: Bool; let tier: String
    let detail: String?; let occurredOn: String?; let proofUrl: String?
}
/// 我的一項技能（D53）：score 0–100 只有本人看得到；level 0–3；tier 初階／中階／進階；trust VERIFIED／COURSE／SELF
struct UserSkill: Codable, Identifiable {
    let skillId: Int; let name: String; let category: String; let score: Int; let level: Int; let tier: String
    let trust: String; let trustLabel: String; let evidenceCount: Int; let source: String; let sourceLabel: String?; let evidence: [Evidence]?
    let selfDeclared: Bool?
    var id: Int { skillId }
}
struct Credential: Codable, Identifiable {
    let id: Int; let type: String; let title: String; let issuer: String?; let obtainedOn: String?; let score: Int; let proofUrl: String?; let verified: Bool; let skills: String?
    let catalogId: Int?; let note: String?
}
struct LevelBand: Codable, Identifiable { let tier: Int; let name: String; let minScore: Int; let degreeGroup: String?; var id: String { (degreeGroup ?? "") + "\(tier)" } }
struct Award: Codable, Identifiable { let id: Int; let competition: String; let level: String; let rank: String; let awardDate: String; let score: Double?; let skills: String?; let proofUrl: String?; let verified: Bool? }
/// 履歷與合作偏好（GET /me 的 profile；PUT /me/profile 修改）
struct Profile: Codable {
    var openToInvite: Bool; var showRecords: Bool; var notifyTeam: Bool; var notifyMessage: Bool
    var intro: String?; var avatar: String?; var prefTeam: String?; var prefComm: String?; var prefPlan: String?; var desiredRoles: String?
    var timeSlots: [String]
}
struct Me: Codable, Identifiable {
    let id: Int; let studentNo: String; let name: String; let email: String; let degree: String; let year: Int; let role: String
    let departmentId: Int; let entryYear: Int?; let department: String; let college: String; let expectedGraduation: String
    let availability: Availability?; let grades: [Grade]; let skills: [UserSkill]; let awards: [Award]
    let credentials: [Credential]; let levelBands: [LevelBand]; let aiConsent: Bool
    let unreadNotifications: Int
    /// 3.1：履歷與合作偏好、每週已經排掉的時數、帳號存的語言（zh-TW／en，沒存過是空的）
    let profile: Profile?; let committedHours: Int?; var locale: String?
    /// 這個帳號的信箱收不收得到通知信（示範與測試帳號的信箱不是真的）
    let emailNotifications: Bool?
    /// FR-01：信箱驗證過沒有（沒驗證前不能申請、邀請、傳訊息）。舊伺服器沒有這一欄時當成已驗證
    let emailVerified: Bool?
    var isAdmin: Bool { role == "ADMIN" }
    var needsVerification: Bool { emailVerified == false }
}

struct MetaSkill: Codable, Identifiable { let id: Int; let name: String; let category: String; let description: String? }
struct MetaDepartment: Codable, Identifiable { let id: Int; let name: String; let collegeId: Int; let college: String }
/// 依學院分組的系所（註冊、科目表的選單用）
struct College: Identifiable {
    let id: Int; let name: String; var departments: [MetaDepartment]
    static func group(_ departments: [MetaDepartment]) -> [College] {
        var out: [College] = []
        for d in departments {
            if let i = out.firstIndex(where: { $0.id == d.collegeId }) { out[i].departments.append(d) }
            else { out.append(College(id: d.collegeId, name: d.college, departments: [d])) }
        }
        return out
    }
}
struct CatalogCertificate: Codable, Identifiable { let id: Int; let name: String; let issuer: String?; let score: Int; let skills: String? }
struct Meta: Codable {
    let skills: [MetaSkill]; let departments: [MetaDepartment]; let currentAcademicYear: Int?
    let levelBands: [LevelBand]?; let certificateCatalog: [CatalogCertificate]?; let maxSkillsPerEvidence: Int?; let termsVersion: String?
    /// 3.1：示範模式的系統日期（登入頁會寫出來）；mailEnabled、pushEnabled 是伺服器有沒有設定寄信與推播
    let demo: Bool?; let demoDate: String?; let now: String?; let mailEnabled: Bool?; let pushEnabled: Bool?
    /// 同一個對話幾分鐘內只寄一封新訊息的通知信
    let mailMessageGapMinutes: Int?
}

// 正式科目表（GET /courses）：系所 × 學制 × 入學學年度；requirement = REQUIRED／ELECTIVE／GENERAL
struct Course: Codable, Identifiable {
    let id: Int; let code: String?; let name: String; let requirement: String; let groupCode: String?; let credits: Double?
    let gradeYear: Int?; let term: Int?; let entryYear: Int?; let degree: String?; let departmentId: Int?; let department: String?
    let skills: String?; let pendingSkills: String?; let myScore: Int?; let mySemester: String?
}
struct CourseOptions: Codable { let departmentId: Int; let degree: String; let entryYear: Int?; let years: [Int]; let nearestYear: Int?; let currentAcademicYear: Int }

/// AI 成長建議 Prompt（POST /me/growth-prompt）：自己複製去貼的那一種
struct PromptResponse: Codable { let prompt: String; let notice: String }

struct APIError: Codable { let code: String?; let message: String?; let reasons: [String]? }

// ---------- 請求 body ----------
struct LoginBody: Encodable { let account: String; let password: String }
struct RegisterBody: Encodable {
    let studentNo: String; let name: String; let email: String; let password: String; let degree: String; let year: Int
    let departmentId: Int; let entryYear: Int?; let expectedGraduation: String; let hoursPerWeek: Int; let consent: Bool; let aiConsent: Bool; let openToInvite: Bool
}
struct PromptBody: Encodable { let goal: String; let question: String }
struct SkillBody: Encodable { let skillId: Int; let level: Int; var note: String? = nil }
struct GradeBody: Encodable { let courseId: Int; let score: Int; let semester: String?; let skillIds: [Int] }
struct DeviceTokenBody: Encodable { let token: String }
struct AwardBody: Encodable { let competition: String; let level: String; let rank: String; let awardDate: String; let skillIds: [Int]; var proofUrl: String? = nil }
struct CredentialBody: Encodable { let type: String; let title: String?; let issuer: String?; let obtainedOn: String?; let catalogId: Int?; let tier: Int?; let proofUrl: String?; let skillIds: [Int] }
struct ConsentBody: Encodable { let agree: Bool }
struct LocaleBody: Encodable { let locale: String }
struct GraduationBody: Encodable { let status: String; let expectedGraduation: String?; let degree: String? }

/// 卡片與動作的內容是巢狀 JSON：用通用型別讀取，畫面只取需要的欄位
indirect enum JSONValue: Codable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s); case .bool(let b): try c.encode(b)
        case .number(let n): if n == n.rounded(), abs(n) < 1e15 { try c.encode(Int(n)) } else { try c.encode(n) }   // 整數值寫成整數，轉成具名型別時 Int 欄位才解得開
        case .object(let o): try c.encode(o); case .array(let a): try c.encode(a); case .null: try c.encodeNil()
        }
    }
    /// 卡片是巢狀 JSON：依 type 轉成具名型別（與 REST 回應共用同一組 struct）；欄位不符時回傳 nil，畫面略過該卡片而不是整頁失敗
    func decode<T: Decodable>(_ type: T.Type) -> T? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    subscript(key: String) -> JSONValue { if case .object(let o) = self { return o[key] ?? .null }; return .null }
    var list: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var str: String? { switch self { case .string(let s): return s; case .number(let n): return n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n); default: return nil } }
    var int: Int? { if case .number(let n) = self { return Int(n) }; return nil }
    var strings: [String] { list.compactMap { $0.str } }
}

// ---------- 伺服器時間 ----------
/// 每個 API 回應都帶 X-Server-Time。示範模式的系統日期是固定的、Demo 時還會快轉，
/// 所以畫面上的倒數（還有幾小時）與「今天、昨天」要用伺服器的時間算，不能用這台裝置的時間。
enum ServerClock {
    /// 伺服器時間 − 裝置時間（秒）
    static var skew: TimeInterval = 0
    static var now: Date { Date().addingTimeInterval(skew) }
    static func sync(header: String?) { if let d = Fmt.date(header) { skew = d.timeIntervalSinceNow } }
}

enum Labels {
    static let status = ["DRAFT": "草稿", "OPEN": "招募中", "FORMED": "已成隊", "IN_PROGRESS": "已報名", "CLOSING": "結束確認中", "CLOSED": "已結束", "CANCELLED": "已解散", "EXPIRED": "截止未成隊"]
    static let eng = ["PENDING": "等回覆", "ACCEPTED": "已成為隊友", "DECLINED": "已婉拒", "WITHDRAWN": "已取消", "EXPIRED": "回覆截止時間已到，自動結束", "FULL": "名額已滿，自動結束",
                      "JOINED_OTHER": "已加入其他隊伍，自動結束", "HOURS_FULL": "每週時數已排滿，自動結束", "TEAM_CLOSED": "隊伍已停止招募，自動結束"]
    static let degree = ["BACHELOR": "學士", "MASTER": "碩士", "PHD": "博士"]
    static let requirement = ["REQUIRED": "必修", "ELECTIVE": "選修", "GENERAL": "通識"]
    static let level = ["CAMPUS": "校內", "NATIONAL": "全國", "INTERNATIONAL": "國際"]
    static let rank = ["FIRST": "第一名", "TOP3": "前三名", "HONORABLE": "佳作", "FINALIST": "入圍"]
    static let tier = ["未達初階", "初階", "中階", "進階"]                                   // D53 三階等級（門檻見 /meta 的 levelBands）
    static let trust = ["VERIFIED": "已驗證", "COURSE": "修課成績", "SELF": "自述"]          // D54 可信狀態
    static let evidence = ["COURSE": "課程", "CERTIFICATE": "證照", "PORTFOLIO": "作品集", "COMPETITION": "競賽", "CASE": "結案", "SELF": "自評"]
    static let importance = ["CORE": "核心", "SUPPORT": "輔助"]
    /// 系所遠近的白話
    static let relation = ["CROSS_COLLEGE": "跨學院", "CROSS_DEPT": "同學院不同系", "SAME_DEPT": "與你同系", "SAME_COLLEGE": "與你同學院", "OTHER": "跨學院"]
    static let medal = [1: "金牌推薦", 2: "銀牌推薦", 3: "銅牌推薦"]
    static let prefTeam = ["TEAM": "喜歡團隊合作", "SOLO": "偏好獨立作業", "BOTH": "兩者都可以"]
    static let prefComm = ["TEXT": "偏好文字溝通", "VOICE": "偏好語音溝通", "BOTH": "兩者都可以"]
    static let prefPlan = ["PLAN": "喜歡先規劃", "FLEX": "偏好彈性調整", "BOTH": "兩者都可以"]
    static let days = ["週一", "週二", "週三", "週四", "週五", "週六", "週日"]
    static let periods = ["上午", "中午", "下午", "晚上"]
    static let avatars = ["head", "wink", "phone", "cheer", "stand"]

    static func tierName(_ level: Int) -> String { L(tier[max(0, min(3, level))]) }
    static func statusName(_ s: String) -> String { status[s].map { L($0) } ?? s }
    /// 申請或邀請的狀態文字。自動結束裡有兩種原因出在加入的那個人身上，要講清楚是誰：隊長看到「對方…」，本人看到「你…」
    static func engName(_ s: String, iAmOwner: Bool) -> String {
        if s == "JOINED_OTHER" { return L(iAmOwner ? "對方已加入其他隊伍，自動結束" : "你已加入其他隊伍，自動結束") }
        if s == "HOURS_FULL" { return L(iAmOwner ? "對方的每週時數已排滿，自動結束" : "你的每週時數已排滿，自動結束") }
        return eng[s].map { L($0) } ?? s
    }
    static func bands(_ b: [LevelBand]) -> String {
        let l = b.filter { $0.degreeGroup == nil || $0.degreeGroup == "BACHELOR" }.sorted { $0.tier < $1.tier }
        return l.enumerated().map { i, x in "\(S(x.name)) \(x.minScore)–\(i + 1 < l.count ? l[i + 1].minScore - 1 : 100)" }.joined(separator: P("、"))
    }
    /// 可合作時段的一句話摘要。slots 是「星期-時段」的清單（星期 0–6 一到日、時段 0–3 上午到晚上）
    static func slotSummary(_ slots: [String]) -> String {
        var has = Set(slots)
        if has.isEmpty { return L("尚未設定") }
        func take(_ keys: [String]) -> Bool { if keys.allSatisfy({ has.contains($0) }) { keys.forEach { has.remove($0) }; return true }; return false }
        var parts: [String] = []
        if take([5, 6].flatMap { d in (0..<4).map { "\(d)-\($0)" } }) { parts.append(L("週末整天")) }
        for (t, name) in periods.enumerated() where take((0..<5).map { "\($0)-\(t)" }) { parts.append(F("平日{0}", name)) }
        for (t, name) in periods.enumerated() where take([5, 6].map { "\($0)-\(t)" }) { parts.append(F("週末{0}", name)) }
        for (d, day) in days.enumerated() {
            let ps = periods.enumerated().filter { has.contains("\(d)-\($0.offset)") }.map { L($0.element) }
            if !ps.isEmpty { parts.append(I18n.isEn ? L(day) + " " + ps.joined(separator: ", ") : day + ps.joined(separator: "、")) }
        }
        return parts.count > 4 ? F("{0} 等 {1} 個時段", parts.prefix(4).joined(separator: P("；")), slots.count) : parts.joined(separator: P("；"))
    }
}

enum Fmt {
    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let isoNoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static let numbers = ["", "一", "二", "三", "四", "五", "六", "七"]
    private static let week = ["日", "一", "二", "三", "四", "五", "六"]
    /// 伺服器的時間字串 → Date。小數秒的位數不固定（.000、.830、.257356852），先整理成三位再解
    static func date(_ s: String?) -> Date? {
        guard var s = s, !s.isEmpty else { return nil }
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            let frac = s[s.index(after: dot)..<end]
            let three = String((frac + "000").prefix(3))
            s = String(s[..<dot]) + "." + three + String(s[end...])
        }
        return iso.date(from: s) ?? isoNoFrac.date(from: s)
    }
    private static func formatter(_ format: String) -> DateFormatter { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = format; return f }
    /// "12/08 14:30"；英文 "Dec 8, 14:30"（兩種語言都是 24 小時制）
    static func time(_ s: String?) -> String { guard let d = date(s) else { return String((s ?? "").prefix(10)) }; return formatter(I18n.isEn ? "MMM d, HH:mm" : "MM/dd HH:mm").string(from: d) }
    /// "14:30"（24 小時制）
    static func clock(_ s: String?) -> String { guard let d = date(s) else { return "" }; return formatter("HH:mm").string(from: d) }
    static func day(_ s: String?) -> String { String((s ?? "").prefix(10)) }
    /// 2026-11-30 → 11/30；英文 Nov 30
    static func md(_ s: String?) -> String {
        let p = String((s ?? "").prefix(10)).split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]) else { return "" }
        return I18n.monthDay(m, d)
    }
    /// 2026-11-30 → 11/30（一）；英文 Mon, Nov 30
    static func mdw(_ s: String?) -> String {
        let p = String((s ?? "").prefix(10)).split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return "" }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return I18n.monthDay(m, d) }
        let w = cal.component(.weekday, from: date) - 1
        return I18n.isEn ? "\(I18n.weekday(w)), \(I18n.monthDay(m, d))" : "\(m)/\(d)（\(week[w])）"
    }
    /// 還有幾小時（用伺服器時間算）
    static func hoursLeft(_ s: String?) -> Int { guard let d = date(s) else { return 0 }; return max(0, Int((d.timeIntervalSince(ServerClock.now) / 3600).rounded())) }
    static func leftText(_ daysLeft: Int?) -> String {
        guard let d = daysLeft else { return "" }
        return d < 0 ? L("已截止") : d == 0 ? L("今天截止") : F("剩 {0} 天", d)
    }
    /// 學士三年級 → 三年級；碩士一年級 → 碩一；博士三年級 → 博三。英文：Year 3、Master's Y1、PhD Y3
    static func grade(_ degree: String?, _ year: Int?) -> String {
        guard let y = year else { return "" }
        if I18n.isEn { return degree == "MASTER" ? "Master's Y\(y)" : degree == "PHD" ? "PhD Y\(y)" : "Year \(y)" }
        let n = y >= 0 && y < numbers.count && !numbers[y].isEmpty ? numbers[y] : String(y)
        return degree == "MASTER" ? "碩" + n : degree == "PHD" ? "博" + n : n + "年級"
    }
    static func teamSize(_ min: Int?, _ max: Int?) -> String {
        if max == 1 { return L("個人賽") }
        if let lo = min, let hi = max { return lo == hi ? F("{0} 人", hi) : F("{0}–{1} 人", lo, hi) }
        if let hi = max { return F("最多 {0} 人", hi) }
        if let lo = min { return F("至少 {0} 人", lo) }
        return L("未公告")
    }
    /// 訊息列表右邊的時間：今天顯示時分，昨天顯示「昨天」，更早顯示月日
    static func shortTime(_ s: String?) -> String {
        guard let d = date(s) else { return "" }
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: ServerClock.now)).day ?? 0
        if diff == 0 { return clock(s) }
        if diff == 1 { return L("昨天") }
        let c = cal.dateComponents([.month, .day], from: d)
        return I18n.monthDay(c.month ?? 0, c.day ?? 0)
    }
    /// 對話裡的日期分隔線：12 月 8 日
    static func dayLabel(_ s: String?) -> String {
        guard let d = date(s) else { return "" }
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return I18n.isEn ? I18n.monthDay(c.month ?? 0, c.day ?? 0) : "\(c.month ?? 0) 月 \(c.day ?? 0) 日"
    }
    /// 伺服器的時間 → 台北的日期 2026/12/08（登入頁寫示範模式的系統日期用）
    static func taipeiDate(_ s: String?) -> String? {
        guard let d = date(s) else { return nil }
        let f = formatter("yyyy/MM/dd"); f.timeZone = TimeZone(identifier: "Asia/Taipei")
        return f.string(from: d)
    }
    /// 日期選擇器選的那一天 → 2026-12-08（用這台裝置的日曆：選到哪一天就是哪一天）
    static func ymd(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// 2026-12-08 → 日期選擇器用的 Date
    static func ymdDate(_ s: String?) -> Date? {
        let p = String((s ?? "").prefix(10)).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    /// 文字裡的網址做成可以點的連結（比賽的資料來源標示會帶授權條款的網址），其餘照原文顯示
    static func linked(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s，。；、）)]+") else { return out }
        for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text), let url = URL(string: String(text[r])),
                  let lo = AttributedString.Index(r.lowerBound, within: out), let hi = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lo..<hi].link = url
        }
        return out
    }
    static func initial(_ name: String?) -> String { String((name ?? "?").trimmingCharacters(in: .whitespaces).prefix(1)) }
}

func joined(_ parts: [String?], _ sep: String) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: sep) }

// ---------- 顯示用文字：帳號與履歷 ----------
extension Me {
    var gradeText: String { Fmt.grade(degree, year) }
    var whoLine: String { joined([S(department), gradeText], P("・")) }
    var hoursPerWeek: Int { availability?.hoursPerWeek ?? 0 }
    /// 每週時數：自己填的、已經排掉的、還剩的
    var freeHours: Int { max(0, hoursPerWeek - (committedHours ?? 0)) }
}
extension Evidence {
    var subline: String { joined([detail, occurredOn], P("・")) }
    var trustLabel: String { L(verified ? "已驗證" : (type == "COURSE" ? "修課成績" : "自述")) }
}
extension Credential {
    var subtitle: String { joined([Labels.evidence[type].map { L($0) } ?? type, skills, obtainedOn], " · ") }
    var trustLabel: String { L(verified ? "已驗證" : "自述") }
}
extension Grade {
    func subtitle(myDepartment: String) -> String {
        var s = semester
        if let k = skills, !k.isEmpty { s += " → " + k }
        if let p = pendingSkills, !p.isEmpty { s += F("（待核准：{0}）", p) }
        if let d = department, d != myDepartment { s += " · " + d }
        return s
    }
}
extension Award {
    var subtitle: String { L(Labels.level[level] ?? level) + P("・") + L(Labels.rank[rank] ?? rank) + " · " + awardDate }
    var trustLabel: String { L(verified == true ? "已驗證" : "自述") }
}
extension CatalogCertificate { var optionLabel: String { joined([S(name), So(skills)], P("｜")) } }
extension MetaSkill { var optionLabel: String { S(category) + P("｜") + S(name) } }

// ---------- 隱私權政策、服務條款、開源授權（GET /meta/legal；網頁的 /privacy、/terms、/licenses 讀同一份）----------
struct LegalText: Decodable {
    struct Operator: Decodable { let name: String; let email: String }
    /// 一段：文字、清單，或一個連結
    enum Block: Decodable {
        case text(String), list([String]), link(text: String, url: String)
        private struct Obj: Decodable { let list: [String]?; let link: Link? }
        private struct Link: Decodable { let text: String; let url: String }
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { self = .text(s); return }
            let o = try c.decode(Obj.self)
            if let l = o.list { self = .list(l) } else if let k = o.link { self = .link(text: k.text, url: k.url) } else { self = .text("") }
        }
    }
    struct Section: Decodable { let h: String; let body: [Block] }
    struct Doc: Decodable { let title: String; let intro: [String]; let sections: [Section] }
    struct Pair: Decodable { let zh: Doc; let en: Doc }
    struct Component: Decodable { let name: String; let version: String; let license: String; let copyright: String; let url: String; let zh: String; let en: String }
    let version: String
    let op: Operator
    let docs: [String: Pair]
    let components: [Component]
    let licenseTexts: [String: String]
    enum CodingKeys: String, CodingKey { case version, op = "operator", docs, components, licenseTexts }
}
