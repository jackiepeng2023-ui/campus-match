import Foundation

// 用 App 的 I18n.swift 把同一批中文換成英文，和網頁算出來的結果逐筆比對（見 parity.mjs）。
// 用法（由 ios/Checks/i18n.sh 呼叫）：i18n <案例檔> <en.json> <messages_en.json>
enum Param: Decodable, CustomStringConvertible {
    case int(Int), text(String)
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { self = .int(i) } else { self = .text(try c.decode(String.self)) }
    }
    var description: String { switch self { case .int(let i): return String(i); case .text(let s): return s } }
    var value: CustomStringConvertible { switch self { case .int(let i): return i; case .text(let s): return s } }
}
struct Case: Decodable { let kind: String; let `in`: String; let params: [Param]?; let out: String }

func load<T: Decodable>(_ path: String, _ type: T.Type) -> T {
    do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: URL(fileURLWithPath: path))) }
    catch { print("讀不到 \(path)：\(error)"); exit(2) }
}
let args = CommandLine.arguments
guard args.count == 4 else { print("用法：i18n <案例檔> <en.json> <messages_en.json>"); exit(2) }
let cases = load(args[1], [Case].self)
let ui = load(args[2], [String: String].self), server = load(args[3], [String: String].self)

// 繁體中文：原樣回傳，只把參數填進去
I18n.use(ui: nil, server: nil)
var bad = 0
func expect(_ ok: Bool, _ what: @autoclosure () -> String) { if !ok { bad += 1; if bad <= 40 { print("✗ " + what()) } } }
expect(L("剩 {0} 天") == "剩 {0} 天" && F("剩 {0} 天", 3) == "剩 3 天" && S("已驗證") == "已驗證" && P("、") == "、" && !I18n.isEn, "繁體中文應該原樣回傳")
expect(I18n.monthDay(11, 30) == "11/30", "繁體中文的月日")

I18n.use(ui: ui, server: server)
for c in cases {
    let got = c.kind == "fd" ? I18n.fd(c.in) : I18n.ft(c.in, c.params?.map { $0.value })
    expect(got == c.out, "\(c.kind) \(String(reflecting: c.in))\(c.params.map { " \($0)" } ?? "")\n   網頁：\(String(reflecting: c.out))\n   App ：\(String(reflecting: got))")
}
// 英文的日期寫法，和網頁 store.js 的 monthDay、mdw、grade、fmtTime 相同
expect(I18n.isEn && I18n.monthDay(11, 30) == "Nov 30" && I18n.weekday(1) == "Mon", "英文的月日與星期")
expect(Fmt.md("2026-11-30") == "Nov 30" && Fmt.mdw("2026-11-30") == "Mon, Nov 30" && Fmt.grade("BACHELOR", 3) == "Year 3" && Fmt.grade("MASTER", 1) == "Master's Y1" && Fmt.grade("PHD", 3) == "PhD Y3", "英文的日期與年級：\(Fmt.mdw("2026-11-30"))")
expect(Fmt.leftText(1) == "1 day left" && Fmt.leftText(3) == "3 days left" && Fmt.teamSize(2, 5) == "2–5 people" && Fmt.teamSize(1, 1) == "Individual", "英文的單複數：\(Fmt.leftText(1))、\(Fmt.teamSize(2, 5))")
expect(Labels.slotSummary(["0-3", "1-3", "2-3", "3-3", "4-3", "5-0"]) == "Weekdays (Evening); Sat Morning", "英文的可合作時段：\(Labels.slotSummary(["0-3", "1-3", "2-3", "3-3", "4-3", "5-0"]))")      // 和網頁 slotSummary 的結果相同
// 同意條款：英文介面可以切回中文原文
let en = Terms.aiUnderlined, zh = I18n.withChinese { Terms.aiUnderlined }
expect(!I18n.hasHan(en) && zh == "不含姓名、學號、Email 與原始成績" && Terms.aiUnderlined == en, "同意條款的中文原文切換：\(en)｜\(zh)")
expect(!I18n.hasHan(Terms.required(mail: true, version: "v2.1")) && !I18n.hasHan(Terms.aiBefore + Terms.aiAfter + Terms.openToInvite), "同意條款還有沒翻到的中文")
I18n.use(ui: nil, server: nil)
expect(Fmt.md("2026-11-30") == "11/30" && Fmt.mdw("2026-11-30") == "11/30（一）" && Fmt.grade("MASTER", 1) == "碩一" && Fmt.grade("BACHELOR", 3) == "三年級", "換回繁體中文後的日期與年級：\(Fmt.mdw("2026-11-30"))")
print("App ：\(cases.count) 筆，\(bad) 筆不符")
exit(bad == 0 ? 0 : 1)
