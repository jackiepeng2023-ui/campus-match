import Foundation

// 語言切換（3.1 第 5 批，D112–D114）：繁體中文與英文。規則和網頁的 web/src/i18n.js 相同，兩邊用同一份案例檢查（ios/Checks/i18n.sh）。
//
//   介面文字：程式裡寫的是中文，經過 L()、F()、T()。英文時用中文原文當鍵查 en.json（ios/Checks/i18n_sync.py 產生）；查不到就顯示中文。
//   伺服器的文字：固定選項（技能、階級、比賽類別…）與系統訊息（錯誤、通知、對話裡的系統訊息）經過 S()，
//                 用伺服器那一份字典（GET /meta/i18n/en）顯示成英文。
//   只影響「顯示」：程式拿來判斷、送回伺服器的值都還是原本的中文。
//   使用者自己寫的內容與比賽、科目、老師的資料不在字典裡，維持原文；聊天訊息不經過 S()，一定不翻。
// 只用 Foundation，Linux 上的檢查會編譯這個檔案。
enum I18n {
    static let locales: [(code: String, label: String)] = [("zh-TW", "繁體中文"), ("en", "English")]
    private static let storeKey = "fomo.lang", chosenKey = "fomo.lang.chosen"

    // 字典只在啟動與切換語言時換；查字典可能不在主執行緒，所以用鎖（查的過程會遞迴，用可重入的）
    private static let lock = NSRecursiveLock()
    private static var current = detect()
    private static var ui: [String: String]?
    private static var server: [String: String]?
    private static var patterns: [Pattern]?
    private static var cache: [String: String?] = [:]
    private static var forceZh = 0

    /// 目前的語言："zh-TW" 或 "en"
    static var locale: String { lock.lock(); defer { lock.unlock() }; return current }
    static var isEn: Bool { locale == "en" }
    /// 系統元件（日期選擇器）跟著 App 的語言
    static var systemLocale: Locale { Locale(identifier: isEn ? "en_US" : "zh_TW") }

    private static func known(_ code: String?) -> Bool { locales.contains { $0.code == code } }
    /// 存過就照存的；沒存過看這台裝置的偏好語言，裡面有中文就用中文，其餘用英文
    private static func detect() -> String {
        if let saved = UserDefaults.standard.string(forKey: storeKey), known(saved) { return saved }
        return Locale.preferredLanguages.contains { $0.lowercased().hasPrefix("zh") } ? "zh-TW" : "en"
    }

    /// App 啟動時呼叫一次：英文才載字典。介面字典在 App 裡；伺服器那一份先用上次存的，連上之後再換新的
    static func start() {
        lock.lock(); defer { lock.unlock() }
        if current == "en" { loadBundled() } else { ui = nil; server = nil }
        patterns = nil; cache = [:]
    }
    private static func loadBundled() {
        if let url = Bundle.main.url(forResource: "en", withExtension: "json"), let d = dictionary(try? Data(contentsOf: url)) { ui = d } else { ui = [:] }
        server = dictionary(try? Data(contentsOf: cacheFile)) ?? [:]
    }
    private static func dictionary(_ data: Data?) -> [String: String]? { data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } }
    private static var cacheFile: URL { (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory).appendingPathComponent("fomo-i18n-en.json") }

    /// 換語言。chosen = 這台裝置上本人選的（登入後要存進帳號）
    static func set(_ code: String, chosen: Bool) {
        guard known(code) else { return }
        lock.lock(); defer { lock.unlock() }
        current = code
        UserDefaults.standard.set(code, forKey: storeKey)
        if chosen { UserDefaults.standard.set(true, forKey: chosenKey) }
        if code == "en" { loadBundled() } else { ui = nil; server = nil }
        patterns = nil; cache = [:]
    }
    /// 這台裝置的語言是不是本人剛選的（還沒存進帳號）
    static var chosenHere: Bool { UserDefaults.standard.bool(forKey: chosenKey) }
    static func clearChosen() { UserDefaults.standard.removeObject(forKey: chosenKey) }

    /// 伺服器那一份字典（GET /meta/i18n/en 的回應原文）：換上去，並存起來給下次啟動先用
    /// 回傳內容有沒有變（變了畫面要重畫）
    @discardableResult
    static func useServer(_ data: Data) -> Bool {
        guard let d = dictionary(data) else { return false }
        lock.lock(); defer { lock.unlock() }
        guard current == "en", server != d else { return false }
        server = d; patterns = nil; cache = [:]
        try? data.write(to: cacheFile, options: .atomic)
        return true
    }
    /// 直接換上字典（檢查用）
    static func use(ui u: [String: String]?, server s: [String: String]?) {
        lock.lock(); defer { lock.unlock() }
        current = u == nil ? "zh-TW" : "en"
        ui = u; server = s; patterns = nil; cache = [:]
    }
    /// 這段執行期間一律顯示中文原文（同意條款的「查看中文原文」用）
    static func withChinese<T>(_ body: () -> T) -> T {
        lock.lock(); forceZh += 1
        defer { forceZh -= 1; lock.unlock() }
        return body()
    }

    // MARK: 寫在程式裡的中文

    /// L("中文")、F("還缺 {0} 人", n)：中文原文就是鍵
    static func ft(_ raw: String, _ params: [CustomStringConvertible]? = nil) -> String {
        lock.lock(); defer { lock.unlock() }
        if let ui = ui, forceZh == 0 {
            let e = edge(raw)
            var hit = ui[e.core]
            if hit == nil, !hasHan(e.core) { hit = punct(e.core) }          // 只有全形標點、沒有中文字的片段（「：」「（」）不用進字典，直接換成半形
            if let h = hit { return e.lead + fill(h, params?.map { p in (p as? String).map { fd($0) } ?? p }) + e.trail }      // 帶進句子的值如果是固定選項或系統訊息，一起顯示成英文
        }
        return params == nil ? raw : fill(raw, params)
    }

    /// {0} 換成參數；英文可以寫 {0|team|teams}：參數是 1 用前面的字，否則用後面的
    static func fill(_ tpl: String, _ params: [CustomStringConvertible]?) -> String {
        guard let params = params, tpl.contains("{") else { return tpl }
        let c = Array(tpl)
        var out = "", i = 0
        scan: while i < c.count {
            if c[i] == "{" {
                var j = i + 1
                while j < c.count, c[j].isASCII, c[j].isNumber { j += 1 }
                if j > i + 1, j < c.count, let n = Int(String(c[(i + 1)..<j])) {
                    if c[j] == "}" {                                         // {0}
                        if n < params.count { out += params[n].description; i = j + 1; continue scan }
                    } else if c[j] == "|", let bar = c[(j + 1)...].firstIndex(where: { $0 == "|" || $0 == "}" }), c[bar] == "|", let close = c[(bar + 1)...].firstIndex(of: "}") {      // {0|one|many}
                        if n < params.count { out += String(isOne(params[n]) ? c[(j + 1)..<bar] : c[(bar + 1)..<close]); i = close + 1; continue scan }
                    }
                }
            }
            out.append(c[i]); i += 1
        }
        return out
    }
    private static func isOne(_ p: CustomStringConvertible) -> Bool {
        if let n = p as? Int { return n == 1 }
        return Double(p.description.trimmingCharacters(in: .whitespaces)) == 1
    }

    private static let punctMap: [Character: String] = ["：": ": ", "，": ", ", "、": ", ", "。": ". ", "；": "; ", "（": " (", "）": ")", "／": "/", "！": "! ", "？": "? ", "「": "“", "」": "”",
                                                        "｜": " | ", "　": " ", "～": "–", "＋": "+", "・": " · "]
    /// 全形標點換成半形，連續的空白收成一個
    static func punct(_ s: String) -> String {
        var out = "", space = false
        for ch in s {
            for x in punctMap[ch] ?? String(ch) {
                if x == " " { if !space { out.append(x) }; space = true } else { out.append(x); space = false }
            }
        }
        return out
    }

    // MARK: 伺服器回來的文字

    /// 顯示用的值查一次字典，查不到就原樣顯示
    static func fd(_ v: String) -> String {
        lock.lock(); defer { lock.unlock() }
        guard server != nil, forceZh == 0, hasHan(v), v.utf16.count <= 1200 else { return v }
        if let known = cache[v] { return known ?? v }
        let e = edge(v)
        var hit = line(e.core)
        if hit == nil, e.core.contains("\n") {                              // 好幾行的訊息：一行一行查
            let lines = e.core.components(separatedBy: "\n")
            let out = lines.map { l -> String in let x = edge(l); guard !x.core.isEmpty, hasHan(x.core), let r = line(x.core) else { return l }; return x.lead + r + x.trail }
            if out != lines { hit = out.joined(separator: "\n") }
        }
        let result = hit.map { e.lead + $0 + e.trail }
        if cache.count > 5000 { cache = [:] }
        cache[v] = .some(result)
        return result ?? v
    }

    private struct Pattern { let regex: NSRegularExpression; let en: String; let order: [Int]; let longest: String; let size: Int; let key: String }
    private static let placeholder = try! NSRegularExpression(pattern: "\\{(\\d+)\\}")

    private static func buildPatterns() -> [Pattern] {
        var list: [Pattern] = []
        for (key, en) in server ?? [:] {
            let ns = key as NSString
            let found = placeholder.matches(in: key, range: NSRange(location: 0, length: ns.length))
            if found.isEmpty { continue }
            var parts: [String] = [], order: [Int] = [], at = 0
            for m in found {
                parts.append(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
                order.append(Int(ns.substring(with: m.range(at: 1))) ?? 0)
                at = m.range.location + m.range.length
            }
            parts.append(ns.substring(from: at))
            var longest = ""
            for p in parts where p.utf16.count > longest.utf16.count { longest = p }
            if longest.utf16.count < 2 { continue }                          // 文字太少的句型容易誤判，不用
            let source = "^" + parts.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "([^\\n]*?)") + "$"
            guard let regex = try? NSRegularExpression(pattern: source) else { continue }
            list.append(Pattern(regex: regex, en: en, order: order, longest: longest, size: ns.length - order.count * 3, key: key))
        }
        // 文字多的句型先比，比較不會被籠統的句型搶走；一樣多的照鍵的順序（和網頁讀到的順序相同）
        return list.sorted { $0.size != $1.size ? $0.size > $1.size : $0.key.unicodeScalars.lexicographicallyPrecedes($1.key.unicodeScalars) }
    }

    private static func exact(_ s: String) -> String? { server?[s] ?? ui?[s] }
    private static let openers: Set<Character> = ["（", "「", "("], closers: Set<Character> = ["）", "」", ")"]
    /// 括號、引號要成對：句型對到的值如果括號不成對，表示切錯位置，換下一個句型
    private static func balanced(_ s: String) -> Bool {
        var d = 0
        for c in s { if openers.contains(c) { d += 1 } else if closers.contains(c) { d -= 1; if d < 0 { return false } } }
        return d == 0
    }
    /// 用「、」切開，但括號裡的「、」不切（「甲（補 A、B）、乙（補 C）」是兩項，不是三項）
    private static func splitTop(_ s: String, _ sep: Character) -> [String] {
        var out: [String] = [], d = 0, cur = ""
        for c in s {
            if openers.contains(c) { d += 1 } else if closers.contains(c) { d -= 1 }
            if c == sep && d <= 0 { out.append(cur); cur = "" } else { cur.append(c) }
        }
        out.append(cur)
        return out
    }
    private static let tokenBreaks: Set<Character> = ["（", "）", "・", "："]
    /// 句子裡帶的值：固定選項、另一個句型、用「、」列出的幾項，或「名稱（階級・狀態）」這種用括號與間隔號隔開的小段
    private static func part(_ v: String, _ depth: Int) -> String {
        let m = edge(v), s = m.core
        if s.isEmpty || !hasHan(s) { return v }
        if let hit = exact(s) ?? (depth < 3 ? match(s, depth + 1) : nil) ?? words(s) { return m.lead + hit + m.trail }
        if depth < 4, s.contains("、") {
            let items = splitTop(s, "、")
            if items.count > 1 { return m.lead + items.map { part($0, depth + 1) }.joined(separator: ", ") + m.trail }
        }
        var toks: [String] = [], cur = ""
        for c in s { if tokenBreaks.contains(c) { toks.append(cur); toks.append(String(c)); cur = "" } else { cur.append(c) } }
        toks.append(cur)
        if toks.count > 1 {
            var changed = false
            let out = toks.map { tk -> String in
                let e = edge(tk)
                guard !e.core.isEmpty, hasHan(e.core), let h = exact(e.core) else { return tk }
                changed = true
                return e.lead + h + e.trail
            }
            if changed { return m.lead + punct(out.joined()) + m.trail }
        }
        return v
    }
    private static func match(_ s: String, _ depth: Int) -> String? {
        if patterns == nil { patterns = buildPatterns() }
        let ns = s as NSString, whole = NSRange(location: 0, length: ns.length)
        for p in patterns ?? [] where s.contains(p.longest) {
            guard let m = p.regex.firstMatch(in: s, range: whole) else { continue }
            let groups = (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
            if groups.contains(where: { !balanced($0) }) { continue }
            var args = [String](repeating: "", count: (p.order.max() ?? -1) + 1)
            for (k, idx) in p.order.enumerated() where k < groups.count { args[idx] = part(groups[k], depth) }
            return fill(p.en, args)
        }
        return nil
    }
    private static func one(_ s: String) -> String? { exact(s) ?? match(s, 0) }
    /// 用空白隔開的幾個詞（「中階 1」）：每個有中文的詞字典裡都有，才一起換；有一個查不到就整段不動，免得把資料翻一半
    private static func words(_ s: String) -> String? {
        let w = s.components(separatedBy: " ")
        if w.count < 2 { return nil }
        var out: [String] = []
        for x in w { if hasHan(x) { guard let h = exact(x) else { return nil }; out.append(h) } else { out.append(x) } }
        return out.joined(separator: " ")
    }
    /// 用「、」列出的幾項（「專案管理、英文溝通」）：每一項都查得到，才一起換
    private static func listAll(_ s: String) -> String? {
        if s.utf16.count > 200 || !s.contains("、") { return nil }
        var out: [String] = []
        for x in splitTop(s, "、") {
            let t = trimmed(x)
            if hasHan(t) { guard let h = one(t) ?? words(t) else { return nil }; out.append(h) } else { out.append(t) }
        }
        return out.joined(separator: ", ")
    }
    private static func loose(_ s: String) -> String? { listAll(s) ?? words(s) }
    /// 一行字：整行 → 句型 → 用「 · 」或「｜」隔開的幾段各自查 → 整行是一串固定選項
    private static func line(_ s: String) -> String? {
        if let hit = one(s) { return hit }
        for (sep, join) in [(" · ", " · "), ("｜", " | ")] where s.contains(sep) {
            let segs = s.components(separatedBy: sep)
            let out = segs.map { x -> String in
                let e = edge(x)
                guard !e.core.isEmpty, hasHan(e.core), let r = one(e.core) ?? loose(e.core) else { return x }
                return e.lead + r + e.trail
            }
            if out != segs { return out.joined(separator: join) }
        }
        return loose(s)
    }

    // MARK: 小工具

    /// 有沒有中文字（和網頁用的範圍相同：U+3400–U+9FFF）
    static func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains { $0.value >= 0x3400 && $0.value <= 0x9FFF } }
    private static func isSpace(_ c: Character) -> Bool { c.isWhitespace || c == "\u{FEFF}" }
    private static func trimmed(_ s: String) -> String { edge(s).core }
    /// 前面的空白、中間、後面的空白
    private static func edge(_ s: String) -> (lead: String, core: String, trail: String) {
        guard let first = s.firstIndex(where: { !isSpace($0) }), let last = s.lastIndex(where: { !isSpace($0) }) else { return (s, "", "") }
        return (String(s[..<first]), String(s[first...last]), String(s[s.index(after: last)...]))
    }

    // MARK: 日期（英文不用數字寫月份：11/30 有「月/日」「日/月」兩種讀法）

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    /// 月日。中文 11/30；英文 Nov 30
    /// 網頁上連續的空白會合成一個；這裡照做（原文前面留的空白，加上譯文自己開頭的空白，不要變成兩格）
    static func tidy(_ s: String) -> String { isEn && s.contains("  ") ? s.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression) : s }
    static func monthDay(_ m: Int, _ d: Int) -> String { isEn && (1...12).contains(m) ? "\(months[m - 1]) \(d)" : "\(m)/\(d)" }
    /// weekday 是 0–6（日到六）
    static func weekday(_ w: Int) -> String { weekdays[max(0, min(6, w))] }
}

// ---------- 介面文字 ----------
/// 介面文字都經過這幾個函式：中文原文就是鍵。繁體中文原樣回傳；英文查字典，查不到就顯示中文。
func L(_ zh: String) -> String { I18n.tidy(I18n.ft(zh)) }
/// 帶參數的句子：F("剩 {0} 天", 3)
func F(_ zh: String, _ args: CustomStringConvertible...) -> String { I18n.tidy(I18n.ft(zh, args)) }
/// 接在句子之間的標點（「、」「：」「（」）：英文換成半形
func P(_ mark: String) -> String { I18n.ft(mark) }
/// 伺服器回來的文字（錯誤訊息、通知、系統訊息、固定選項）
func S(_ serverText: String) -> String { I18n.fd(serverText) }
/// 同上，給可能是空的欄位用
func So(_ serverText: String?) -> String? { serverText.map { S($0) } }
