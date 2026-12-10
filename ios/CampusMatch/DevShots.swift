import SwiftUI
#if canImport(CoreText)
import CoreText
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// 畫面快照工具：只在「開發版＋模擬器」有作用；正式版只留本檔最後那幾行空的替身。用法見 ios/Checks/README.md。
//   1. 在 ios/Checks/shots/ 放一個名叫 RUN 的檔案（內容留空＝全部都拍；也可以寫步驟名稱的開頭，用逗號隔開）
//   2. 從 Xcode 在模擬器執行 App
//   3. App 不連後端，改讀 ios/Checks/shots/fixtures/ 的示範資料，照 tour.json 一步一步換畫面，把畫面存成 PNG 到 ios/Checks/shots/out/
//   4. 跑完寫出 out/DONE.json 並刪掉 RUN，下一次執行就是一般的 App
#if DEBUG && (targetEnvironment(simulator) || FOMO_TYPECHECK)
import UIKit

/// 示範資料：把 /api/v1 的請求改成讀檔案。URLProtocol 會在背景執行緒被呼叫，所以狀態用鎖保護
enum Fixtures {
    /// ios/Checks/shots（由這個原始檔的位置往回推，所以只有在編譯這份程式的那台電腦的模擬器上找得到）
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Checks/shots")
    static let active = FileManager.default.fileExists(atPath: root.appendingPathComponent("RUN").path)

    struct Index: Decodable { let serverTime: String; let routes: [String: String] }
    private static let lock = NSLock()
    private static var persona = ""
    private static var index: Index?
    private static var missing: [String] = []
    private static var blocked: [String] = []
    private static var approx: [String] = []
    /// 每一步送了哪些請求（查畫面為什麼沒有資料用）
    private static var log: [String] = []
    private static var step = ""
    private static var last = Date.distantPast

    /// 換成另一位示範同學看到的資料（fixtures/<名稱>/）
    static func use(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        persona = name
        index = (try? Data(contentsOf: root.appendingPathComponent("fixtures/\(name)/index.json"))).flatMap { try? JSONDecoder().decode(Index.self, from: $0) }
        return index != nil
    }

    static func report() -> (missing: [String], blocked: [String], approx: [String], log: [String]) {
        lock.lock(); defer { lock.unlock() }
        return (missing, blocked, approx, log)
    }
    static func mark(_ name: String) { lock.lock(); step = name; lock.unlock() }
    /// 排版時記一筆（查某一塊為什麼排成這樣用），寫進 DONE.json 的 notes；同一步最多 12 筆
    private static var notes: [String] = []
    static func note(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        let line = step + "  " + text
        if notes.count < 600, notes.last != line, notes.filter({ $0.hasPrefix(step + "  ") }).count < 12 { notes.append(line) }
    }
    static var allNotes: [String] { lock.lock(); defer { lock.unlock() }; return notes }
    /// 距離最近一次請求過了幾秒（等畫面把資料載完用）
    static var quiet: Double { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(last) }
    /// 到目前為止送了幾個請求
    static var count: Int { lock.lock(); defer { lock.unlock() }; return log.count }

    /// 「GET /cases/wall?mine=true」：查詢參數解碼後依名稱排序，和 capture.py 寫進 index.json 的鍵相同
    static func key(_ method: String, _ url: URL) -> (full: String, bare: String) {
        let path = url.path.hasPrefix("/api/v1") ? String(url.path.dropFirst(7)) : url.path
        let items = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { $0.name + "=" + ($0.value ?? "") }.sorted()
        let bare = method + " " + path
        return (items.isEmpty ? bare : bare + "?" + items.joined(separator: "&"), bare)
    }

    static func respond(_ method: String, _ url: URL) -> (status: Int, body: Data, time: String) {
        let k = key(method, url)
        lock.lock(); defer { lock.unlock() }
        last = Date()
        if log.count < 2000 { log.append(step + "  " + k.full) }
        let time = index?.serverTime ?? ""
        for name in [k.full, k.bare] {
            guard let file = index?.routes[name], let data = try? Data(contentsOf: root.appendingPathComponent("fixtures/\(persona)/\(file)")) else { continue }
            if name != k.full, !approx.contains(k.full) { approx.append(k.full) }      // 沒有完全相同的查詢參數，拿不帶參數的那一筆代替
            return (200, data, time)
        }
        if method == "GET" {
            if !missing.contains(k.full) { missing.append(k.full) }
            return (404, error("NOT_FOUND", "示範資料裡沒有這一筆：\(k.full)"), time)
        }
        if !blocked.contains(k.full) { blocked.append(k.full) }
        return (409, error("SHOTS", "畫面快照模式不會送出資料"), time)
    }

    private static func error(_ code: String, _ message: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["code": code, "message": message])) ?? Data()
    }
}

final class FixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { Fixtures.active && request.url?.path.hasPrefix("/api/v1/") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let r = Fixtures.respond(request.httpMethod ?? "GET", url)
        if let response = HTTPURLResponse(url: url, statusCode: r.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "X-Server-Time": r.time]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: r.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

enum DevShots {
    /// 排版時記一筆（只有在拍畫面快照時才記），見 Fixtures.note
    static func note(_ text: @autoclosure () -> String) { if active { Fixtures.note(text()) } }
    /// 表格這一次怎麼分欄寬（外框多寬、每一欄最窄與不換行的寬度、排出來的結果）
    static func tableNote(available: CGFloat, lo: [CGFloat], hi: [CGFloat], widths: [CGFloat]) {
        note("表格 \(lo.count) 欄 外框 \(available) 最窄 \(lo.map { Int($0.rounded()) }) 不換行 \(hi.map { Int($0.rounded()) }) 排成 \(widths.map { Int($0.rounded()) })")
    }
    static var active: Bool { Fixtures.active }
    /// App 啟動時呼叫（要在第一個請求送出之前）
    static func prepare() { if active { _ = Fixtures.use("a"); _ = URLProtocol.registerClass(FixtureProtocol.self) } }

    /// tour.json 的一步：換成哪一位示範同學、到哪一頁、要不要先打開什麼、拍幾頁
    struct Step: Decodable {
        let name: String
        var persona: String?
        /// 和網頁相同的路徑，例如 /competitions/3、/teams、/messages/12
        var link: String?
        var signedOut: Bool?
        /// 這一步用哪一種語言拍（"en"）；沒寫就是繁體中文
        var lang: String?
        /// 畫面出現後要打開的東西，例如 "register"、"apply=27"；各畫面用 devOpen 或 DevShots.flag 讀。
        /// 另外兩個由這裡處理：list／card（框框式或表列式）、metrics=1…3（量字高的畫面）
        var flags: [String]?
        /// 最少等幾秒再拍（預設 1 秒；之後還會等到資料載完、視窗開好）
        var wait: Double?
        /// 有寫（大於 1）就是內容比一個畫面長：一次往下捲八成，拍到底
        var pages: Int?
    }
    /// 一張圖拍的時候，畫面裡那個可以上下捲的區塊在哪裡（x、y、w、h，以視窗為準）、捲到哪裡、內容總共多高。compare.py 用這些把幾張圖接成一整頁
    struct Shot: Encodable { let file: String; let x: Double, y: Double, w: Double, h: Double, offset: Double, content: Double }
    struct Report: Encodable {
        var shots: [String] = [], missing: [String] = [], blocked: [String] = [], approx: [String] = [], errors: [String] = [], requests: [String] = []
        var geometry: [Shot] = []
        /// 每一步花了多久（秒）：換頁、等畫面靜下來、拍照與往下捲；有沒有等到「載入中」消失
        var timing: [String] = []
        var screen = "", system = "", safeTop = 0.0, safeBottom = 0.0, finishedAt = ""
        /// 字體帶哪些 OpenType 功能（看蘋方有沒有 halt／chws：瀏覽器要有這兩個其中之一才會把相鄰的全形標點擠成半形）
        var fontFeatures: [String: [String]] = [:]
        /// 排版時記下來的數字（DevShots.note）
        var notes: [String] = []
    }
    private static let viewPages = ["competitions", "teams", "people", "teachers"]

    @MainActor private static var flags: [String: String] = [:]
    /// 畫面上還有幾個「載入中…」（LoadingRow 出現、消失時加減）：還有的話先不拍
    @MainActor static var loading = 0
    @MainActor static func flag(_ name: String) -> Bool { flags[name] != nil }
    static let sampleGoal = "畢業後成為前端工程師", sampleQuestion = "下學期該補什麼、該參加哪種比賽？", sampleTeam = "太陽能小隊", sampleIntro = "想認真打進決賽，每週固定討論一次。"
    @MainActor static func value(_ name: String) -> Int? { flags[name].flatMap { Int($0) } }

    @MainActor static func run(_ app: AppState) async {
        guard active else { return }
        let fm = FileManager.default
        let out = Fixtures.root.appendingPathComponent("out")
        try? fm.createDirectory(at: out, withIntermediateDirectories: true)
        try? fm.removeItem(at: out.appendingPathComponent("DONE.json"))
        var report = Report()
        let only = ((try? String(contentsOf: Fixtures.root.appendingPathComponent("RUN"), encoding: .utf8)) ?? "")
            .split(whereSeparator: { ", \n\r\t".contains($0) }).map(String.init)
        var steps: [Step] = []
        do { steps = try JSONDecoder().decode([Step].self, from: Data(contentsOf: Fixtures.root.appendingPathComponent("tour.json"))) }
        catch { report.errors.append("tour.json：\(error)") }

        var persona: String?
        for step in steps where only.isEmpty || only.contains(where: { step.name.hasPrefix($0) }) {
            flags = (step.flags ?? []).reduce(into: [:]) { all, f in
                let parts = f.split(separator: "=", maxSplits: 1).map(String.init)
                all[parts[0]] = parts.count > 1 ? parts[1] : ""
            }
            for page in viewPages {                           // 框框式／表列式：每一步都從預設開始，這一步有指定才改
                if let mode = ["list", "card"].first(where: { flags[$0] != nil }) { UserDefaults.standard.set(mode, forKey: "fomo.view." + page) }
                else { UserDefaults.standard.removeObject(forKey: "fomo.view." + page) }
            }
            Fixtures.mark(step.name)
            let began = Date()
            app.toast = nil
            if let root = window?.rootViewController, root.presentedViewController != nil {      // 上一步開著的視窗先關掉（不然會留到下一步）
                root.dismiss(animated: false, completion: nil)
                await pause(0.2)
            }
            app.booting = true                               // 再回到啟動畫面：上一步的畫面整個拆掉，捲到哪裡、還沒回來的請求都不會帶到下一步
            await pause(0.5)
            if I18n.locale != (step.lang ?? "zh-TW") { I18n.set(step.lang ?? "zh-TW", chosen: false); app.lang = I18n.locale; await app.loadServerDictionary(redraw: true) }
            app.paths = [:]; app.tab = .competitions; app.teacherCompetition = nil
            app.showSubmit = false; app.teamsPeople = false; app.peopleSkill = nil; app.profileTab = .view; app.profileSection = .basic; app.accountSettings = false; app.assistantSession = nil
            if step.signedOut == true {
                app.me = nil; persona = nil
            } else {
                let p = step.persona ?? "a"
                if p != persona {
                    persona = nil
                    guard Fixtures.use(p), await enter(app) else { report.errors.append("\(step.name)：示範資料 \(p) 讀不到"); continue }
                    persona = p
                }
                if let link = step.link, !(await app.open(link: link)) { report.errors.append("\(step.name)：認不得的連結 \(link)") }
            }
            let before = Fixtures.count
            app.booting = false
            let ready = Date()
            await settle(atLeast: step.wait ?? 1.0, since: step.link == nil ? nil : before)
            let settled = Date()
            let stuck = loading > 0
            var taken = 0
            for page in 0..<((step.pages ?? 1) > 1 ? 40 : 1) {
                if page > 0 {
                    guard scrollDown() else { break }
                    await settle(atLeast: 0.5)
                }
                let file = step.name + (page == 0 ? "" : "-\(page + 1)") + ".png"
                if snapshot(to: out.appendingPathComponent(file)) {
                    report.shots.append(file); taken += 1
                    if let s = scroller(overflowing: false) {
                        let f = s.convert(s.bounds, to: nil)
                        report.geometry.append(Shot(file: file, x: f.minX, y: f.minY, w: f.width, h: f.height, offset: s.contentOffset.y + s.adjustedContentInset.top,
                                                    content: s.contentSize.height + s.adjustedContentInset.top + s.adjustedContentInset.bottom))
                    }
                } else { report.errors.append("\(file)：存不了") }
            }
            report.timing.append(String(format: "%@  換頁 %.1f  等 %.1f  拍 %d 張 %.1f%@", step.name, ready.timeIntervalSince(began), settled.timeIntervalSince(ready), taken, Date().timeIntervalSince(settled),
                                        stuck ? "  （拍的時候還在載入中）" : ""))
            if stuck { report.errors.append("\(step.name)：等了 12 秒還在載入中") }
        }

        viewPages.forEach { UserDefaults.standard.removeObject(forKey: "fomo.view." + $0) }
        app.booting = false
        let r = Fixtures.report()
        report.missing = r.missing; report.blocked = r.blocked; report.approx = r.approx; report.requests = r.log; report.notes = Fixtures.allNotes
        if let w = window { report.screen = "\(Int(w.bounds.width))×\(Int(w.bounds.height)) pt"; report.safeTop = w.safeAreaInsets.top; report.safeBottom = w.safeAreaInsets.bottom }
        report.system = UIDevice.current.systemName + " " + UIDevice.current.systemVersion
        report.finishedAt = ISO8601DateFormatter().string(from: Date())
        for name in ["PingFangTC-Regular", "PingFangTC-Semibold", "ArialMT"] { report.fontFeatures[name] = features(name) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(report) { try? data.write(to: out.appendingPathComponent("DONE.json")) }
        try? fm.removeItem(at: Fixtures.root.appendingPathComponent("RUN"))
        flags = [:]
        app.notify("畫面快照完成：\(report.shots.count) 張", report.errors.isEmpty ? .success : .error)      // 開發工具的訊息，不翻譯
    }

    /// 這個字體的 OpenType 功能標籤（CoreText 列出來的）
    private static func features(_ name: String) -> [String] {
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.name: name]), size: 13)
        var tags = Set<String>()
        for feature in (CTFontCopyFeatures(font as CTFont) as? [[String: Any]]) ?? [] {
            if let t = feature[kCTFontOpenTypeFeatureTag as String] as? String { tags.insert(t) }
            for selector in (feature[kCTFontFeatureTypeSelectorsKey as String] as? [[String: Any]]) ?? [] {
                if let t = selector[kCTFontOpenTypeFeatureTag as String] as? String { tags.insert(t) }
            }
        }
        return tags.sorted()
    }

    /// 換成這位示範同學：和登入後做的事一樣，只是不連即時通道
    @MainActor private static func enter(_ app: AppState) async -> Bool {
        app.meta = try? await app.api.get("/meta", as: Meta.self)
        guard let me = try? await app.api.get("/me", as: Me.self) else { return false }
        app.me = me; app.unread = me.unreadNotifications
        await app.loadConversations()
        return true
    }

    @MainActor private static func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    /// 等畫面靜下來再拍：最近半秒沒有新的請求、沒有視窗正在滑進滑出、畫面上也沒有「載入中…」。最少等 atLeast 秒，最多等 12 秒。
    /// since 是換頁前的請求數：App 剛啟動時畫面出得慢，這一頁的第一個請求還沒送出就先不算靜下來（最多等 4 秒）
    @MainActor private static func settle(atLeast: Double, since: Int? = nil) async {
        let start = Date()
        while true {
            await pause(0.15)
            let waited = Date().timeIntervalSince(start)
            if waited >= 12 { return }
            if loading > 0 { continue }                      // 資料還沒回來（畫面上寫著載入中）：這時候拍到的不是這一頁
            if let n = since, Fixtures.count == n, waited < 4 { continue }
            if waited < atLeast || Fixtures.quiet < 0.5 || moving { continue }
            await pause(0.25)                                // 資料回來之後，再留一點時間讓畫面排好
            if Fixtures.quiet >= 0.5 && !moving { return }
        }
    }

    /// 有視窗正在開或關
    @MainActor private static var moving: Bool {
        var vc = window?.rootViewController
        while let c = vc {
            if c.isBeingPresented || c.isBeingDismissed { return true }
            vc = c.presentedViewController
        }
        return false
    }

    @MainActor private static var window: UIWindow? {
        let all = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        return all.first { $0.isKeyWindow } ?? all.first
    }

    @MainActor private static func snapshot(to url: URL) -> Bool {
        guard let w = window else { return false }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: w.bounds, format: format).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        guard let data = image.pngData() else { return false }
        return (try? data.write(to: url)) != nil
    }

    /// 最上層畫面裡最大的那個上下捲的區塊。overflowing：只找內容比框高、真的捲得動的
    @MainActor private static func scroller(overflowing: Bool) -> UIScrollView? {
        guard let w = window else { return nil }
        var top = w.rootViewController
        while let next = top?.presentedViewController { top = next }
        let host: UIView = top?.view ?? w
        var found: [UIScrollView] = []
        func walk(_ v: UIView) {
            if let s = v as? UIScrollView, !s.isHidden, s.bounds.height > 120, s.bounds.height <= host.bounds.height + 1, s.contentSize.width <= s.bounds.width + 1,
               !overflowing || s.contentSize.height > s.bounds.height + 1 { found.append(s) }      // 比畫面還高的不是整頁的捲動區（是頁面裡左右捲的表格）
            v.subviews.forEach(walk)
        }
        walk(host)
        func rank(_ s: UIScrollView) -> CGFloat { (s.contentSize.height > s.bounds.height + 1 ? 1_000_000_000 : 0) + s.bounds.width * s.bounds.height }      // 上下捲得動的優先，再比大小
        return found.max(by: { rank($0) < rank($1) })
    }

    /// 那個區塊往下捲八成；已經到底回傳 false
    @MainActor private static func scrollDown() -> Bool {
        guard let s = scroller(overflowing: true) else { return false }
        let bottom = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
        let next = min(bottom, s.contentOffset.y + s.bounds.height * 0.8)
        if next <= s.contentOffset.y + 1 { return false }
        s.setContentOffset(CGPoint(x: s.contentOffset.x, y: next), animated: false)
        return true
    }
}

/// 還沒登入時的畫面：平常是登入頁；量字高的那幾步（flags 寫 metrics=1…6）換成 MetricsView
struct SignedOutRoot: View {
    var body: some View {
        if let page = DevShots.value("metrics") { MetricsView(page: page) } else { LoginView() }
    }
}

/// 量字的高度：每一段字排兩格——上面是字體原本的高度，下面是照網頁的行高排的（css()）。每一格是黃底的文字框、左邊一條藍色標出框的上下緣。
/// ios/Checks/shots/compare.py metrics 從截圖量出每個框多高、字畫在框裡的哪裡：下面那一格應該是「字級 × 行高倍數 × 行數」那麼高（見 ios/Checks/README.md）
struct MetricsView: View {
    let page: Int
    static let zh = "中文字測試", en = "Email 12/23", mix = "FITI 創新創業", monoLine = "3. 建議修習的課程類型、可以參加的競賽或專案類型"
    static let orphanA = "勾可以討論的時段。只會顯示在履歷上，不影響推薦順序。", orphanB = "我做過兩次提案簡報，也會用 Figma，可以幫忙。"
    static let zhLong = "說出你的目標，我來拆步驟。我會先整理你的技能，再找適合的比賽、互補的隊友和專長相符的老師，每一步都看得到。"
    static let enLong = "Tell me your goal and I will break it into steps. I first review your skills, then look for competitions and teammates."
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if page == 1 { pair(MetricsView.zh, 15, 1.6); pair(MetricsView.en, 15, 1.6); pair(MetricsView.mix, 15, 1.6); pair(MetricsView.zh, 28, 1.2, 900); pair(MetricsView.en, 28, 1.2, 900) }
            else if page == 2 { pair(MetricsView.mix, 13, 1.6, 800); pair(MetricsView.mix, 12, 1.6, 800); pair(MetricsView.zh, 18, 1.6, 800); pair(MetricsView.zh, 22, 1.6, 900); pair(MetricsView.zh, 15, 1.75); pair(MetricsView.en, 11.5, 1.6, 900) }
            else if page == 3 { pair(MetricsView.zhLong, 15, 1.6); pair(MetricsView.enLong, 15, 1.6); pair(MetricsView.zhLong, 13, 1.6); pair(MetricsView.zhLong, 15, 1.75) }
            // 第 5 頁：帶小數的字級。下面那一格應該是 14.5×1.6＝23.2、15.5×1.6＝24.8、12.5×1.6＝20、13.5×1.6＝21.6；變成 24、25.6、20.8、22.4 就是字級被進位成整數了
            else if page == 5 {
                pair(MetricsView.zh, 14.5, 1.6); pair(MetricsView.zh, 15.5, 1.6, 800); pair(MetricsView.mix, 12.5, 1.6, 800); pair(MetricsView.zh, 13.5, 1.6); pair(MetricsView.en, 14.5, 1.6)
                // 最後兩格：等寬字（pre 用的）。黃底多寬就是這一句多寬：3 個英數（各 0.6 字寬）＋22 個中文字，13px 應該是 309.5 左右；上面一格是 App 用的字體，下面一格是系統的等寬字（對照用）
                Text(verbatim: MetricsView.monoLine).font(Font(WebFont.mono(13) as CTFont)).foregroundStyle(Color.black).fixedSize()
                    .background(Color(red: 1, green: 1, blue: 0)).overlay(alignment: .leading) { Color(red: 0, green: 0, blue: 1).frame(width: 12).offset(x: -18) }
                Text(verbatim: MetricsView.monoLine).font(.system(size: 13, design: .monospaced)).foregroundStyle(Color.black).fixedSize()
                    .background(Color(red: 1, green: 1, blue: 0)).overlay(alignment: .leading) { Color(red: 0, green: 0, blue: 1).frame(width: 12).offset(x: -18) }
            }
            // 第 6 頁：最後一行只剩一兩個字時，系統會把前一行的最後一個詞也拉下來（SwiftUI 的 Text 預設這樣排，沒有公開的開關；網頁不會）。
            // 同一句排七次，看哪一種寫法不會被拉：原樣、後面加兩個空白、兩個不換行空白、兩個零寬空白、一個 word joiner、接一段看不到的小字、最後是一個字一個字自己排（網頁的斷法）
            else if page == 6 {
                ForEach([(MetricsView.orphanA, CGFloat(13), CGFloat(334)), (MetricsView.orphanB, CGFloat(15), CGFloat(290))], id: \.0) { s, size, width in
                    ForEach(["", "  ", "\u{00A0}\u{00A0}", "\u{200B}\u{200B}", "\u{2060}"], id: \.self) { tail in
                        box(Text(verbatim: s + tail).modifier(CSSText(size: size, color: .black)), width)
                    }
                    box((Text(verbatim: s) + Text(verbatim: "\u{00A0}x").font(.system(size: 0.5)).foregroundColor(.clear)).modifier(CSSText(size: size, color: .black)), width)
                    box(FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(s, size: size, color: .black) }, width)
                }
            }
            else { ForEach(MetricsView.punct, id: \.self) { s in hug(s, nil); hug(s, "chws"); hug(s, "halt") } }
        }
        .padding(.leading, 30).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.white)
    }
    @ViewBuilder private func pair(_ s: String, _ size: CGFloat, _ lh: CGFloat, _ weight: Int = 400) -> some View {
        box(Text(s).font(.px(size, weight)).foregroundStyle(Color.black))
        box(Text(s).modifier(CSSText(size: size, weight: weight, lh: lh, color: .black)))
    }
    /// 第 4 頁：全形標點的間距。同一句排三次：原本的、打開 chws（相鄰的全形標點收成半形；Chromium 的 text-spacing-trim 照這個排）、打開 halt（全形標點全部收成半形）。
    /// 黃底多寬就是這一句多寬：三條一樣寬，表示 PingFang 沒有這個功能（那麼在 Mac、iPhone 上的瀏覽器也不會收），App 維持原樣；不一樣寬再決定要不要跟
    static let punct = ["（創意設計學系）· 目前 2／4 人", "徵選」（報名截止 2026-12-30，以官方公告為準）。", "商業企劃［核心］（進階・修課成績，需要中階）、管理"]
    private func hug(_ s: String, _ feature: String?) -> some View {
        var han = UIFontDescriptor(fontAttributes: [.name: "PingFangTC-Regular"])
        if let feature {
            let on: [[String: Any]] = [[kCTFontOpenTypeFeatureTag as String: feature, kCTFontOpenTypeFeatureValue as String: 1]]
            han = han.addingAttributes([.featureSettings: on])
        }
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.name: "ArialMT", .cascadeList: [han]]), size: 13)
        return Text(verbatim: s).font(Font(font as CTFont)).foregroundStyle(Color.black).fixedSize()
            .background(Color(red: 1, green: 1, blue: 0))
            .overlay(alignment: .leading) { Color(red: 0, green: 0, blue: 1).frame(width: 12).offset(x: -18) }
    }
    private func box<V: View>(_ text: V, _ width: CGFloat = 300) -> some View {
        text.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .background(Color(red: 1, green: 1, blue: 0))
            .overlay(alignment: .leading) { Color(red: 0, green: 0, blue: 1).frame(width: 12).offset(x: -18) }
    }
}
#else
struct SignedOutRoot: View { var body: some View { LoginView() } }
enum DevShots {
    static func note(_ text: @autoclosure () -> String) {}
    static func tableNote(available: CGFloat, lo: [CGFloat], hi: [CGFloat], widths: [CGFloat]) {}
    static let active = false
    static func prepare() {}
    @MainActor static func run(_ app: AppState) async {}
    @MainActor static func flag(_ name: String) -> Bool { false }
    @MainActor static var loading = 0
    static let sampleGoal = "", sampleQuestion = "", sampleTeam = "", sampleIntro = ""
    @MainActor static func value(_ name: String) -> Int? { nil }
}
#endif

extension View {
    /// 畫面快照工具這一步指定了這個名稱時，畫面出現後把開關打開（例如先打開某個視窗再拍）。平常沒有作用
    func devOpen(_ name: String, _ isOn: Binding<Bool>) -> some View {
        onAppear { if DevShots.flag(name) { isOn.wrappedValue = true } }
    }
}
