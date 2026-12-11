import SwiftUI
import UIKit
#if canImport(CoreText)
import CoreText
#endif

// Fomo鬆 的樣式：逐項照網頁 web/src/style.css 在手機寬度（760px 以下）的數值——顏色、字體、字級、行高、框線、圓角、陰影、留白都相同。
// 每個元件上面寫著它對應的 CSS 類別（.card、.btn、.fpill…）；網頁改了樣式，照同一個名稱找到這裡一起改。
// 網頁的 1px 在這裡是 1 點。只有淺色一種外觀，和網頁相同。

enum Fomo {
    static let bg = Color(hex: 0xFFF9EF), paper = Color(hex: 0xFFFEFA), card = Color.white
    static let ink = Color(hex: 0x26211E), muted = Color(hex: 0x6F5F52), faint = Color(hex: 0xA89A8D), hint = Color(hex: 0x7A6A5D)
    static let line = Color(hex: 0xE9D9C7), lineStrong = Color(hex: 0xD9C8B6)
    static let orange = Color(hex: 0xFF642D), orangeDark = Color(hex: 0xB8400F), yellow = Color(hex: 0xFFD447)
    static let cream = Color(hex: 0xFFF1DC), peach = Color(hex: 0xFFE3CF)
    static let greenBg = Color(hex: 0xE1F3DC), green = Color(hex: 0x256B2C), blueBg = Color(hex: 0xDCEBFF), blue = Color(hex: 0x1F4F94)
    static let redBg = Color(hex: 0xFFE3DF), red = Color(hex: 0xB3261E), purpleBg = Color(hex: 0xECE6FF), purple = Color(hex: 0x4B3A9B)
    static let greyBg = Color(hex: 0xF3EEE8), greyText = Color(hex: 0x6B5A4E)
    /// 頁面左右的留白（.page 的 padding）
    static let gutter: CGFloat = 14
    /// 網頁的 1.5px 框線。瀏覽器會把框線的寬度捨去到整數個實體像素（iPhone 的三倍螢幕是 4 個像素，1.33 點；兩倍螢幕是 1.5 點），這裡照同樣的算法，排出來的位置才會一樣
    static let thin: CGFloat = {
        let s = UITraitCollection.current.displayScale, scale = s >= 1 ? s : 3
        return max(1, (1.5 * scale).rounded(.down)) / scale
    }()
}
extension Color {
    init(hex: UInt32, alpha: Double = 1) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha) }
}

/// 介面文字一律經過 L()（見 I18n.swift）；T("找比賽") 是 Text(L("找比賽")) 的簡寫
func T(_ zh: String) -> Text { Text(L(zh)) }

// MARK: - 字體

/// 網頁的字體是 Arial, "Noto Sans TC", "PingFang TC"…：在 Apple 的裝置上，英數是 Arial、中文是蘋方繁體。
/// 粗細：Arial 只有一般與粗體、蘋方最粗是 Semibold，所以 CSS 的 700／800／900 看起來是同一個粗細。
enum WebFont {
    private static var cache: [String: UIFont] = [:]
    static func ui(_ size: CGFloat, bold: Bool) -> UIFont {
        let key = "\(size)|\(bold)"
        if let f = cache[key] { return f }
        let latin = UIFontDescriptor(fontAttributes: [.name: bold ? "Arial-BoldMT" : "ArialMT"])
        let han = UIFontDescriptor(fontAttributes: [.name: bold ? "PingFangTC-Semibold" : "PingFangTC-Regular"])
        let f = UIFont(descriptor: latin.addingAttributes([.cascadeList: [han]]), size: size)
        cache[key] = f
        return f
    }
    /// 跟著系統的字級設定放大縮小之後的字體
    static func scaled(_ size: CGFloat, bold: Bool) -> UIFont {
        let category = UITraitCollection.current.preferredContentSizeCategory                 // 每一段字都會來要一次：同一個字級設定下算過的留著用
        let key = "\(size)|\(bold)|\(category.rawValue)"
        if let f = scaledCache[key] { return f }
        // 不用 UIFontMetrics.scaledFont(for:)：它會把字級進位成整數點（14.5 變成 15，量過：字變寬、每一行多 0.8 點），網頁有 11.5、12.5、14.5、15.5 這些字級。
        // 所以只問它「放大幾倍」（用 100 去問，四捨五入的誤差可以不計），自己乘上去
        let times = UIFontMetrics.default.scaledValue(for: 100) / 100
        let f = ui(size * times, bold: bold)
        scaledCache[key] = f
        return f
    }
    private static var scaledCache: [String: UIFont] = [:]
    /// 等寬字（網頁寫的是 ui-monospace, SFMono-Regular, Menlo, monospace）：英數用 Menlo，中文指定蘋方。
    /// 不用系統的等寬字（SF Mono）：它配的中文不是一個字一格的寬度——用 .system(design: .monospaced) 時相鄰的全形標點會擠窄（同一行多排兩個字），
    /// 在它後面接蘋方時每個中文字又寬了 0.3 點（同一行少排兩個字），換行的位置都和網頁不一樣。Menlo 的英數和 SF Mono 一樣是 0.6 個字寬，中文是完整的一個字寬
    static func mono(_ size: CGFloat) -> UIFont {
        let category = UITraitCollection.current.preferredContentSizeCategory
        let key = "mono|\(size)|\(category.rawValue)"
        if let f = scaledCache[key] { return f }
        let points = size * UIFontMetrics.default.scaledValue(for: 100) / 100
        let han = UIFontDescriptor(fontAttributes: [.name: "PingFangTC-Regular"])
        let f = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.name: "Menlo-Regular"]).addingAttributes([.cascadeList: [han]]), size: points)
        scaledCache[key] = f
        return f
    }
}
extension Font {
    /// 網頁的字級（px）與粗細（CSS 的 400、700、800、900）；跟著系統的字級設定放大縮小
    static func px(_ size: CGFloat, _ weight: Int = 400) -> Font { Font(WebFont.scaled(size, bold: weight >= 600) as CTFont) }
}
/// 網頁的一段文字（css() 的內容）：字級、粗細、行高、顏色、字距。
/// CSS 的每一行固定是「字級 × 行高倍數」那麼高，字放在這一行的正中間。SwiftUI 的一行有多高只看排在第一個的字體（Arial，上緣到下緣是字級的 1.117 倍），
/// 有沒有中文都一樣（用畫面量過，見 ios/Checks/README.md）。所以行和行之間補上差額，最上面和最下面各補一半，就和網頁的行高相同
struct CSSText: ViewModifier {
    let size: CGFloat
    var weight = 400
    var lh: CGFloat = 1.6
    var color: Color = Fomo.ink
    var tracking: CGFloat = 0
    /// 等寬字（pre、Prompt 的輸入框）
    var mono = false
    @Environment(\.displayScale) private var scale
    @Environment(\.dynamicTypeSize) private var typeSize               // 使用者改了系統的字級設定時重排（字體是照當時的設定算的）
    func body(content: Content) -> some View {
        let font = mono ? WebFont.mono(size) : WebFont.scaled(size, bold: weight >= 600)
        let line = lh * font.pointSize                                    // 網頁的一行多高
        let natural = font.ascender - font.descender                      // 這個字體原本一行多高
        let shown = (natural * scale).rounded(.up) / scale                // 畫出來會進位到整數像素
        content.font(Font(font as CTFont)).kerning(tracking).foregroundStyle(color)                  // letter-spacing：每個字後面固定加減
            .lineSpacing(max(0, line - natural))
            .padding(.vertical, (line - shown) / 2)
            .frame(minHeight: line)
            .fixedSize(horizontal: false, vertical: true)
    }
}
extension Text {
    /// 顯示變數的值：和網頁範本的 {{ 變數 }} 一樣，先查一次字典再顯示（建置時網頁在每個 {{ }} 外面包了 __fd）。
    /// 值剛好是固定選項（技能、階級、證照名稱…）或伺服器的系統訊息時，英文介面顯示成英文；查不到、或是中文介面，原樣顯示。
    /// 使用者自己寫的聊天訊息不論語言都照原文（網頁的 asIs），要用 Text(verbatim:)。
    init(_ content: String) { self.init(verbatim: I18n.fd(content)) }
}

extension View {
    /// 網頁的一段文字：字級、粗細、行高倍數（預設 1.6，和 body 相同）、顏色、字距
    func css(_ size: CGFloat = 15, _ weight: Int = 400, lh: CGFloat = 1.6, color: Color = Fomo.ink, tracking: CGFloat = 0) -> some View {
        modifier(CSSText(size: size, weight: weight, lh: lh, color: color, tracking: tracking))
    }
    /// white-space: nowrap
    func nowrap() -> some View { lineLimit(1).fixedSize(horizontal: true, vertical: false) }
    /// 按鈕、標籤、篩選鈕上的字：中文介面不換行（white-space: nowrap）；英文的字比較長，網頁在英文介面改成可以換行（html[lang=en] 那幾條），這裡跟著。
    /// 換行之後佔滿給的寬度，alignment 是字在裡面靠哪一邊（按鈕置中，標籤靠左）
    func nowrapZh(_ alignment: Alignment = .leading) -> some View { fitWidth(wraps: I18n.isEn, alignment) }
    /// 寬度照 CSS 的 shrink-to-fit（見 FitWidth）
    func fitWidth(wraps: Bool = true, _ alignment: Alignment = .leading) -> some View { FitWidth(wraps: wraps, alignment: alignment) { lineLimit(wraps ? nil : 1) } }
    /// margin-bottom、margin-top
    func mb(_ n: CGFloat) -> some View { padding(.bottom, n) }
    func mt(_ n: CGFloat) -> some View { padding(.top, n) }
    /// 區塊元素：佔滿整個寬度、內容靠左
    func block(_ alignment: Alignment = .leading) -> some View { frame(maxWidth: .infinity, alignment: alignment) }
    /// width: auto; max-width: 100%：寬度照內容（至少 min），比一整列還寬就佔滿一列。給下拉選單用
    func fitWidth(min: CGFloat = 0) -> some View {
        ViewThatFits(in: .horizontal) { self.fixedSize(horizontal: true, vertical: false).frame(minWidth: min, alignment: .leading); self }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// 在會換行的橫排（FlowLayout）裡自己佔一整列（flex-basis: 100%）
    func fullRow() -> some View { frame(idealWidth: 100_000, maxWidth: .infinity, alignment: .leading) }
}
/// h1（手機 28px）、h2、h3、h4；下面的留白由呼叫的地方用 mb() 給（h1 6、h2 12、h3 8、h4 6）
func H1(_ text: String) -> some View { Text(text).css(28, 900, lh: 1.2, tracking: -1.2) }
func H2(_ text: String) -> some View { Text(text).css(22, 900, tracking: -0.3) }
func H3(_ text: String) -> some View { Para(text, 17, 800) }
func H4(_ text: String) -> some View { Para(text, 15, 800) }
/// .sub（次要文字 14px）、.sub.small（13px）、.hint（12px）、.lead
func Sub(_ text: String) -> some View { Para(text, 14, color: Fomo.muted) }
func SubSmall(_ text: String) -> some View { Para(text, 13, color: Fomo.muted) }
func Hint(_ text: String) -> some View { Para(text, 12, color: Fomo.muted) }
func Lead(_ text: String) -> some View { Para(text, 15, lh: 1.75, color: Fomo.muted) }

// MARK: - 框（.card、.panel、.hub-main、.acard…）

/// 一個有底色、框線、圓角的區塊；CSS 的框線算在寬度裡面，所以內容離外緣是「框線＋padding」。陰影和網頁一樣不佔位置
struct BoxModifier: ViewModifier {
    var fill: Color = Fomo.card
    var border: Color = Fomo.ink
    var width: CGFloat = 2
    var radius: CGFloat = 20
    var padding: EdgeInsets = EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
    var shadow: CGSize? = nil
    var shadowColor: Color = Fomo.yellow
    var full = true
    func body(content: Content) -> some View {
        content
            .padding(EdgeInsets(top: padding.top + width, leading: padding.leading + width, bottom: padding.bottom + width, trailing: padding.trailing + width))
            .frame(maxWidth: full ? .infinity : nil, alignment: .leading)
            .background {
                if let s = shadow { RoundedRectangle(cornerRadius: radius).fill(shadowColor).offset(x: s.width, y: s.height) }
                RoundedRectangle(cornerRadius: radius).fill(fill)
            }
            .overlay { if width > 0 { RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: width) } }
    }
}
extension EdgeInsets {
    init(_ all: CGFloat) { self.init(top: all, leading: all, bottom: all, trailing: all) }
    init(v: CGFloat, h: CGFloat) { self.init(top: v, leading: h, bottom: v, trailing: h) }
}
extension View {
    func box(fill: Color = Fomo.card, border: Color = Fomo.ink, width: CGFloat = 2, radius: CGFloat = 20, padding: EdgeInsets = EdgeInsets(18), shadow: CGSize? = nil, shadowColor: Color = Fomo.yellow, full: Bool = true) -> some View {
        modifier(BoxModifier(fill: fill, border: border, width: width, radius: radius, padding: padding, shadow: shadow, shadowColor: shadowColor, full: full))
    }
    /// .card：白底、深色 2px 框、圓角 20、黃色位移陰影（5, 6），padding 18
    func card(padding: CGFloat = 18) -> some View { box(padding: EdgeInsets(padding), shadow: CGSize(width: 5, height: 6)) }
    /// .card.soft：淡框 1.5px、圓角 16、沒有陰影
    func softCard(padding: CGFloat = 18) -> some View { box(border: Fomo.line, width: Fomo.thin, radius: 16, padding: EdgeInsets(padding)) }
    /// .panel（編輯履歷、互評的區塊）：和 .card 相同
    func panel() -> some View { card(padding: 18) }
    /// .hub-main（通知中心、個人管理中心的內容）：深色框、圓角 18、沒有陰影
    func hubMain() -> some View { box(radius: 18, padding: EdgeInsets(18)) }
    /// .listpanel（表列式的外框）
    func listPanel() -> some View { box(radius: 16, padding: EdgeInsets(v: 2, h: 14), shadow: CGSize(width: 3, height: 4)) }
    /// .acard（AI 助理的卡片）
    func acard() -> some View { box(border: Fomo.line, width: Fomo.thin, radius: 14, padding: EdgeInsets(14)) }
    /// .listrow
    func listRow() -> some View { box(border: Fomo.line, width: Fomo.thin, radius: 16, padding: EdgeInsets(v: 16, h: 18)) }
    /// border-top／border-bottom：一條線。和 CSS 的框線一樣佔自己的厚度（算在高度裡），所以外面的留白不用再加
    func ruleTop(_ color: Color = Fomo.line, _ width: CGFloat = 1) -> some View { padding(.top, width).overlay(alignment: .top) { Rectangle().fill(color).frame(height: width) } }
    func ruleBottom(_ color: Color = Fomo.line, _ width: CGFloat = 1) -> some View { padding(.bottom, width).overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: width) } }
}

// MARK: - 按鈕（.btn）

/// .btn：橘底、深色 2px 框、圓角 13、黃色位移陰影；按下去往陰影的方向移。
/// white（.btn.white／.secondary）、ghost（沒有框、加底線）、danger（白底紅字紅框）；sm、tiny 是小一號與最小的；block 佔滿整列
/// 同一列的按鈕拉成一樣高（flex 的 align-items 預設是 stretch）：外面的 FlowLayout(stretch: true) 會給每一顆這一列的高度，
/// 按鈕要肯長高才有用，所以用這個環境值告訴按鈕樣式。只在那一列裡設，別的地方的按鈕不受影響
private struct StretchYKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var stretchY: Bool { get { self[StretchYKey.self] } set { self[StretchYKey.self] = newValue } } }

struct FomoButtonStyle: ButtonStyle {
    enum Kind { case primary, white, danger, ghost }
    enum Size { case regular, sm, tiny }
    var kind: Kind = .primary
    var size: Size = .regular
    var block = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.stretchY) private var stretch

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        let ghost = kind == .ghost, tiny = size == .tiny
        let border: CGFloat = tiny ? Fomo.thin : 2
        let shadow: CGSize = ghost || tiny ? .zero : size == .sm ? CGSize(width: 2, height: 2) : CGSize(width: 3, height: 4)
        let radius: CGFloat = tiny ? 10 : 13
        let h: CGFloat = tiny ? 10 : size == .sm ? 13 : ghost ? 8 : 17, v: CGFloat = tiny ? 3 : size == .sm ? 6 : 9      // .btn.sm、.btn.tiny 寫在 .btn.ghost 後面，小的 ghost 也是 13、10
        return configuration.label
            .css(size == .regular ? 15 : size == .sm ? 13 : 12, ghost ? 800 : 900, color: kind == .danger ? Fomo.red : Fomo.ink)
            .underline(ghost)
            .multilineTextAlignment(.center).nowrapZh(.center)
            .padding(.horizontal, h + border).padding(.vertical, v + border)
            .frame(maxWidth: block ? .infinity : nil, minHeight: tiny ? 32 : 44, maxHeight: stretch ? .infinity : nil)
            .background {
                if !ghost {
                    if shadow != .zero { RoundedRectangle(cornerRadius: radius).fill(kind == .danger ? Fomo.redBg : Fomo.yellow).offset(x: pressed ? 1 : shadow.width, y: pressed ? 1 : shadow.height) }
                    RoundedRectangle(cornerRadius: radius).fill(kind == .primary ? Fomo.orange : Fomo.card)
                }
            }
            .overlay { if !ghost { RoundedRectangle(cornerRadius: radius).strokeBorder(kind == .danger ? Fomo.red : Fomo.ink, lineWidth: border) } }
            .offset(x: pressed && !ghost ? 2 : 0, y: pressed && !ghost ? 3 : 0)
            .compositingGroup().opacity(enabled ? 1 : 0.45)                  // 先合成一張再變淡（CSS 的 opacity 是整顆一起淡）：不然白底會透出後面黃色的陰影，整顆變成淡黃色
            .contentShape(Rectangle())
    }
}
extension ButtonStyle where Self == FomoButtonStyle {
    /// 橘色主要按鈕（.btn）
    static var fomo: FomoButtonStyle { FomoButtonStyle() }
    static func fomo(_ kind: FomoButtonStyle.Kind, small: Bool = false, block: Bool = false) -> FomoButtonStyle { FomoButtonStyle(kind: kind, size: small ? .sm : .regular, block: block) }
    /// .btn.tiny
    static func fomoTiny(_ kind: FomoButtonStyle.Kind = .white) -> FomoButtonStyle { FomoButtonStyle(kind: kind, size: .tiny) }
}
/// 按鈕上的字，放進表格的按鈕用這個當 label：英文介面按鈕上的字可以在詞和詞之間換行（html[lang=en] .btn { white-space: normal }），
/// 表格分欄寬時這一格「最窄可以多窄」是最長的那個詞。SwiftUI 的 Text 自己回報的最窄只有一個字母，欄會被擠得比網頁窄、或是整段不換行把表格撐寬。
/// 中文介面按鈕不換行，不受影響。text 是已經要顯示的字（翻好的）；size、weight 要和按鈕樣式的一樣（.sm 是 13）
struct BtnText: View {
    let text: String
    var size: CGFloat = 13
    var weight = 800
    init(_ text: String, size: CGFloat = 13, weight: Int = 800) { self.text = text; self.size = size; self.weight = weight }
    var body: some View { Text(verbatim: text).frame(minWidth: I18n.isEn ? InlineText.least(text, size: size, weight: weight) : nil) }
}
/// .linkbtn：加底線的文字按鈕（13px 以外的字級由外面決定）
struct LinkButtonStyle: ButtonStyle {
    var size: CGFloat = 13
    var weight = 800
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.css(size, weight, color: configuration.isPressed ? Fomo.orangeDark : Fomo.ink).underline().frame(minHeight: 28).contentShape(Rectangle())
    }
}

/// 文字裡夾著的連結（網頁的 <a>、router-link）：粗體、底線、深色。點了走 App 裡的路徑（和網頁同一套寫法，例如 /competitions/5），
/// 由最外層接住（AppRoot 的 openURL）；在彈窗裡會先把彈窗關掉
func LinkText(_ text: String, to link: String, size: CGFloat = 15, weight: Int = 800) -> Text {
    var a = AttributedString(text)
    a.swiftUI.font = .px(size, weight); a.swiftUI.underlineStyle = .single; a.swiftUI.foregroundColor = Fomo.ink      // 寫明是 SwiftUI 的屬性：同時引入 UIKit 時，underlineStyle 兩邊都有
    a.link = AppLinks.url(link)
    return Text(a)
}
/// 行內的連結，放在 FlowLayout 裡（和 InlineText 排在同一段）：中文一個字、英文一個詞是一小段，放不下可以從連結中間換行（網頁的 <a> 是行內元素，也是這樣）。
/// 底線自己畫：同一列後面還有下一個詞時，連到下一個詞前面，看起來是一整條
struct InlineLink: View {
    let pieces: [(text: String, space: Bool)]
    let to: String
    var size: CGFloat = 14
    var weight = 800
    /// 黏在連結最後面、不加底線的字（連結後面的句號：不能掉到下一行的開頭）；tailSpace 是它後面有沒有空白
    var tail = ""
    var tailSpace = false
    init(_ text: String, to link: String, size: CGFloat = 14, weight: Int = 800, tail: String = "", tailSpace: Bool = false) {
        pieces = InlineText.split(text); to = link; self.size = size; self.weight = weight; self.tail = tail; self.tailSpace = tailSpace
    }
    var body: some View {
        let font = WebFont.scaled(size, bold: weight >= 600)
        let line = 1.6 * font.pointSize
        let under = (line - (font.ascender - font.descender)) / 2 + font.ascender + 0.07 * font.pointSize      // 底線的位置：基線往下一點（Arial 的底線在基線下 0.106 em、粗 0.073 em）
        ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
            let more = i < pieces.count - 1
            if more || tail.isEmpty {
                word(p.text, font, under, stretch: more)
                    .spaceAfter(p.space || (!more && tailSpace) ? font.pointSize * 0.278 : 0).exactWidth(InlineText.width(p.text, font))
            } else {
                HStack(spacing: 0) { word(p.text, font, under, stretch: false); Text(verbatim: tail).css(size, 400, color: Fomo.muted).nowrap() }
                    .spaceAfter(tailSpace ? font.pointSize * 0.278 : 0)
                    .exactWidth(InlineText.width(p.text, font) + InlineText.width(tail, WebFont.scaled(size, bold: false)))
            }
        }
    }
    private func word(_ text: String, _ font: UIFont, _ under: CGFloat, stretch: Bool) -> some View {
        Text(piece(text)).css(size, weight).nowrap()
            .frame(maxWidth: stretch ? .infinity : nil, alignment: .leading)
            .overlay(alignment: .topLeading) { Rectangle().fill(Fomo.ink).frame(height: max(1, 0.073 * font.pointSize)).offset(y: under).allowsHitTesting(false) }
    }
    private func piece(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        a.swiftUI.foregroundColor = Fomo.ink
        a.link = AppLinks.url(to)
        return a
    }
}
/// 一行小字中間夾一個連結（.hint、.sub 裡的 <a>）：一個字一個字排，換行的地方和網頁相同（接成一個 Text 的話，最後一行太短時系統會多帶一個詞下來）。
/// 連結後面接的標點黏在連結上，不會掉到下一行的開頭
struct HintLink: View {
    let before: String, link: String, to: String, after: String
    var size: CGFloat = 12
    init(_ before: String, _ link: String, to: String, _ after: String = "", size: CGFloat = 12) { self.before = before; self.link = link; self.to = to; self.after = after; self.size = size }
    var body: some View {
        let rest = InlineText.split(after)
        let glue = rest.first.map { InlineText.gluesToPrevious($0.text) } ?? false
        FlowLayout(spacing: 0, lineSpacing: 0) {
            InlineText(before, size: size, color: Fomo.muted)
            InlineLink(link, to: to, size: size, weight: 400, tail: glue ? rest[0].text : "", tailSpace: glue ? rest[0].space : after.hasPrefix(" "))
            if rest.count > (glue ? 1 : 0) { InlineText(pieces: Array(rest.dropFirst(glue ? 1 : 0)), size: size, color: Fomo.muted) }
        }
    }
}
/// 文字裡夾著、連到外面網站的連結（網頁的 <a target="_blank">）：底線、深色；點了用系統的瀏覽器開
func WebLinkText(_ text: String, _ url: URL, size: CGFloat = 13, weight: Int = 400) -> Text {
    var a = AttributedString(text)
    a.swiftUI.font = .px(size, weight); a.swiftUI.underlineStyle = .single; a.swiftUI.foregroundColor = Fomo.ink
    a.link = url
    return Text(a)
}
/// App 裡的路徑和網址互換（fomo://app/teams/3）
enum AppLinks {
    static func url(_ link: String) -> URL? { URL(string: "fomo://app" + (link.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? link)) }
    static func link(_ url: URL) -> String? {
        guard url.scheme == "fomo" else { return nil }
        return url.path + (url.query.map { "?" + ($0.removingPercentEncoding ?? $0) } ?? "")
    }
}

/// 網頁同一套線條圖示（web/src/components/Ico.vue）：bell、team、out、back、down、search、trophy、chat、me、spark、cap、grid、rows、expand、gear
struct Ico: View {
    let name: String
    var size: CGFloat = 20
    var body: some View { Image("ico-" + name).renderingMode(.template).resizable().frame(width: size, height: size).accessibilityHidden(true) }
    /// 放在按鈕的字旁邊用：圖示不佔高度。網頁的按鈕高度只看字的那一行（15px 的字一行 24），20 的圖示放進去不會把按鈕撐高；
    /// 這裡按鈕的字是照「字原本的高度＋上下補差額」排的，圖示比字高的話會多出來（量過：有圖示的按鈕高了 3 點）
    func inline() -> some View { padding(.vertical, -size / 2) }
}

// MARK: - 標籤、篩選鈕、分頁

/// .tag／.pill：圓角膠囊 12px 粗體，底色分幾種；line 是白底淡框
struct Tag: View {
    enum Tone { case cream, yellow, green, blue, red, purple, grey, peach, line }
    let text: String
    var tone: Tone = .cream
    /// 後面那個紅色的小字（「必」「核心」）
    var mark: String? = nil
    /// 字太長時可以換行（white-space: normal）；平常不換行，和網頁一樣
    var wraps = false
    var body: some View {
        let shown = I18n.fd(text)
        HStack(spacing: 4) {
            // 英文介面的標籤可以換行，但只在字和字之間（overflow-wrap: break-word），最窄是最長的那個字；表格分欄寬、橫排縮窄時要這個數字
            Text(verbatim: shown).frame(minWidth: I18n.isEn ? InlineText.least(shown, size: 12, weight: 800) : nil, alignment: .leading)
            if let m = mark { Text(m).font(.px(11, 800)).foregroundStyle(Fomo.red) }
        }
        .css(12, 800, color: tone == .grey ? Fomo.greyText : Fomo.ink)
        .multilineTextAlignment(.leading).fitWidth(wraps: wraps || I18n.isEn)
        .padding(.horizontal, 11 + (tone == .line ? Fomo.thin : 0)).padding(.vertical, 4 + (tone == .line ? Fomo.thin : 0))      // .tag.line 多一圈 1.5px 的框，框算在大小裡
        .background(fill).clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay { if tone == .line { RoundedRectangle(cornerRadius: 20).strokeBorder(Fomo.line, lineWidth: Fomo.thin) } }
    }
    private var fill: Color {
        switch tone {
        case .cream: return Fomo.cream
        case .yellow: return Fomo.yellow
        case .green: return Fomo.greenBg
        case .blue: return Fomo.blueBg
        case .red: return Fomo.redBg
        case .purple: return Fomo.purpleBg
        case .grey: return Fomo.greyBg
        case .peach: return Fomo.peach
        case .line: return Fomo.card
        }
    }
}
/// 隊伍狀態的標籤底色（store.js 的 statusTag）
func statusTone(_ status: String) -> Tag.Tone {
    switch status {
    case "OPEN": return .peach
    case "FORMED", "IN_PROGRESS": return .green
    default: return .grey
    }
}
/// 可信狀態的標籤底色（trustColor）：已驗證綠、修課成績藍、自述橘
func trustTone(_ trust: String?) -> Tag.Tone {
    switch trust {
    case "VERIFIED", "已驗證": return .green
    case "COURSE", "修課成績": return .blue
    case "SELF", "自述": return .yellow
    default: return .cream
    }
}
/// .chip：底色淺橘的小標籤（AI 助理卡片上的技能），裡面橫排幾樣東西、間隔 6；一列放不下就換到下一列（flex-wrap: wrap），列和列之間也是 6。
/// 寬度只到內容那麼寬；換了列就佔滿給它的寬度。裡面的字用 ChipText（13px 粗體）
struct Chip<Content: View>: View {
    var fill: Color = Fomo.cream
    @ViewBuilder let content: () -> Content
    var body: some View {
        FlowLayout(spacing: 6, hug: true) { content() }.padding(.horizontal, 11).padding(.vertical, 4).background(fill).clipShape(RoundedRectangle(cornerRadius: 20))
    }
}
/// .chip 裡的字：13px、粗體（.lv 是 900 橘色、.muted 只換顏色、.tag-req 是 11px 紅色）
/// 一小段一小段排（InlineText）：被擠窄的時候在字和字之間換行，英文不會從一個字中間斷開——最窄就是最長的那個字，和網頁相同
func ChipText(_ text: String, _ weight: Int = 700, size: CGFloat = 13, color: Color = Fomo.ink) -> some View {
    FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(I18n.fd(text), size: size, weight: weight, color: color) }
}
/// display: flex（不換行）的橫排：放不下的時候，每一項照自己原本的寬度按比例縮（flex-shrink），縮到最窄（中文是一個字的寬度）為止；
/// 不肯縮的那一項（flex: none）加 fixedSize。字會在自己那一格裡換行，項目對齊中線。AI 助理隊友卡片的「姓名＋系所」那一列用這個
struct FlexRow: Layout {
    var spacing: CGFloat = 6
    private func widths(_ width: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        let base = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        guard let width, width.isFinite, base.reduce(0, +) + gaps > width + 0.5 else { return base }
        let least = subviews.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width }
        var out = base, frozen = base.map { _ in false }
        for _ in base.indices {                             // 有人縮到底了就固定住，剩下的寬度再照比例分一次
            var fixed: CGFloat = 0, flexible: CGFloat = 0
            for i in base.indices { if frozen[i] { fixed += out[i] } else { flexible += base[i] } }
            guard flexible > 0 else { break }
            let free = max(0, width - gaps - fixed)
            var again = false
            for i in base.indices where !frozen[i] {
                let w = base[i] * free / flexible
                if w < least[i] { out[i] = min(base[i], least[i]); frozen[i] = true; again = true } else { out[i] = w }
            }
            if !again { break }
        }
        return out
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = widths(proposal.width, subviews)
        var height: CGFloat = 0
        for (i, s) in subviews.enumerated() { height = max(height, s.sizeThatFits(ProposedViewSize(width: w[i], height: nil)).height) }
        return CGSize(width: w.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)), height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = widths(bounds.width, subviews)
        var x = bounds.minX
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(ProposedViewSize(width: w[i], height: nil))
            s.place(at: CGPoint(x: x, y: bounds.minY + (bounds.height - size.height) / 2), proposal: ProposedViewSize(width: w[i], height: size.height))
            x += w[i] + spacing
        }
    }
}

/// .fpill：篩選鈕，選到的是黃底深色框。small 是登入頁示範帳號那一排（13px）、tiny 是訊息頁的分類（12px）
struct FilterPill: View {
    let text: String
    let on: Bool
    var badge: Int = 0
    var fontSize: CGFloat = 15
    var padding = EdgeInsets(v: 9, h: 16)
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Para(text, fontSize, 800).multilineTextAlignment(.leading).nowrapZh()
                if badge > 0 { CountBadge(count: badge, ring: .white) }
            }
            .padding(EdgeInsets(top: padding.top + Fomo.thin, leading: padding.leading + Fomo.thin, bottom: padding.bottom + Fomo.thin, trailing: padding.trailing + Fomo.thin))
            .frame(minHeight: 44)
            .background(on ? Fomo.yellow : Fomo.card).clipShape(Capsule())
            .overlay { Capsule().strokeBorder(on ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// .subtabs：頁面裡的子分頁（找隊伍／找同學、履歷總覽／編輯履歷／成長方向）。選到的是橘底，右下有一塊深色的位移陰影
struct SubTabs<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var body: some View {
        FlowLayout(spacing: 8, fill: true, oneRow: true) {                  // 手機寬度：每一格 flex: 1、字不換行、不換列。平分之後字放不下的那一格照字的寬度，其餘的再平分
            ForEach(options, id: \.value) { o in
                Button(action: { selection = o.value }) {
                    Text(o.label).css(15, 800).nowrap()
                        .padding(.horizontal, 8).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selection == o.value {
                                RoundedRectangle(cornerRadius: 12).fill(Fomo.ink).offset(x: 3, y: 3)
                                RoundedRectangle(cornerRadius: 12).fill(Fomo.orange)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o.value ? .isSelected : [])
            }
        }
        .padding(5 + 1)
        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Fomo.line, lineWidth: 1) }
    }
}
/// .segment：小的分段切換（登入／註冊、語言、證照／作品集）。膠囊形，選到的是黃底加一圈深色線
struct Segment<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var minWidth: CGFloat? = nil
    /// 放不下的時候換行（.segment 的 flex-wrap）
    var wraps = false
    var body: some View {
        let layout = wraps ? AnyLayout(FlowLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(options, id: \.value) { o in
                Button(action: { selection = o.value }) {
                    Para(o.label, 13, 800, color: selection == o.value ? Fomo.ink : Fomo.muted).multilineTextAlignment(.center).nowrapZh(.center)
                        .padding(.horizontal, 15).padding(.vertical, 7).frame(minWidth: minWidth, minHeight: 44)
                        .background { if selection == o.value { Capsule().fill(Fomo.yellow) } }
                        .overlay { if selection == o.value { Capsule().strokeBorder(Fomo.ink, lineWidth: Fomo.thin) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o.value ? .isSelected : [])
            }
        }
        .padding(3 + Fomo.thin)
        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 40))
        .overlay { RoundedRectangle(cornerRadius: 40).strokeBorder(Fomo.line, lineWidth: Fomo.thin) }
    }
}
/// 舊名稱：頁面裡的子分頁
typealias SegmentBar = SubTabs

/// .vt：框框式／表列式的切換。選擇記在這台裝置（每一頁各記一個）
struct ViewToggle: View {
    /// "card" 或 "list"
    @Binding var mode: String
    /// 記選擇用的名稱：competitions、teams、people、teachers
    let page: String
    var body: some View {
        HStack(spacing: 6) {
            button("card", "grid", L("框框式"))
            button("list", "rows", L("表列式"))
        }
        .accessibilityElement(children: .contain).accessibilityLabel(Text(L("顯示方式")))
    }
    private func button(_ value: String, _ icon: String, _ label: String) -> some View {
        Button(action: { if mode != value { mode = value; UserDefaults.standard.set(value, forKey: "fomo.view." + page) } }) {
            HStack(spacing: 6) { Ico(name: icon, size: 16); Text(label) }
                .css(13, 800).nowrap()
                .padding(.horizontal, 13 + Fomo.thin).padding(.vertical, 6 + Fomo.thin).frame(minHeight: 44)
                .background(mode == value ? Fomo.yellow : Fomo.card).clipShape(Capsule())
                .overlay { Capsule().strokeBorder(mode == value ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
    /// 上次的選擇；沒有就用 fallback
    static func saved(_ page: String, _ fallback: String = "card") -> String {
        let v = UserDefaults.standard.string(forKey: "fomo.view." + page)
        return v == "card" || v == "list" ? v! : fallback
    }
    /// 每頁筆數：框框式 12、表列式 20
    static func pageSize(_ mode: String) -> Int { mode == "list" ? 20 : 12 }
}

/// .badge：未讀數的小圓點（橘底、外面一圈白或米白）。10px 粗體，一行高 12（line-height: 1.2），上下 2、左右 5，外面一圈 2 的框。
/// 網頁的 min-width: 18px 是連框一起算（box-sizing: border-box），所以裡面橘色那一塊最少是 14；一位數時整顆是 19.6 × 20（網頁量到的）
struct CountBadge: View {
    let count: Int
    var ring: Color = Fomo.paper
    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .css(10, 900, lh: 1.2).nowrap()
            .padding(.horizontal, 5).padding(.vertical, 2).frame(minWidth: 14)
            .background(Fomo.orange).clipShape(Capsule())
            .padding(2).background(ring).clipShape(Capsule())
    }
}

/// .pager：分頁列。第一頁、最後一頁、目前頁的前後各一頁，中間用 … 省略
struct Pager: View {
    @Binding var page: Int
    let total: Int
    let size: Int
    private var pages: Int { max(1, Int((Double(total) / Double(max(1, size))).rounded(.up))) }
    private var shown: [Int] {
        let keep = Set([1, 2, pages - 1, pages, page - 1, page, page + 1].filter { $0 >= 1 && $0 <= pages })
        var out: [Int] = [], prev = 0
        for p in keep.sorted() { if p - prev > 1 { out.append(0) }; out.append(p); prev = p }
        return out
    }
    var body: some View {
        if pages > 1 {
            FlowLayout(spacing: 6, alignment: .center) {
                pg(L("‹ 上一頁"), on: false, disabled: page <= 1) { page -= 1 }
                ForEach(Array(shown.enumerated()), id: \.offset) { _, p in
                    if p == 0 { Para("…", 15, color: Fomo.muted) }
                    else { pg(String(p), on: p == page, disabled: false) { page = p }.accessibilityLabel(Text(F("第 {0} 頁", p))) }
                }
                pg(L("下一頁 ›"), on: false, disabled: page >= pages) { page += 1 }
            }
            .block(.center).mt(24)
        }
    }
    private func pg(_ label: String, on: Bool, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).css(15, 800).nowrap().padding(.horizontal, 14 + Fomo.thin).padding(.vertical, 6 + Fomo.thin).frame(minWidth: 44, minHeight: 44)
                .background(on ? Fomo.yellow : Fomo.card).clipShape(Capsule())
                .overlay { Capsule().strokeBorder(on ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
        }
        .buttonStyle(.plain).disabled(disabled).compositingGroup().opacity(disabled ? 0.45 : 1)
    }
}

// MARK: - 類別選單（.hub-side）

/// .hub-side：通知中心、個人管理中心、編輯履歷上面那一塊類別選單——白底深色框，裡面的鈕會換行
struct HubSide<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        FlowLayout(spacing: 5) { content() }.box(radius: 18, padding: EdgeInsets(8))
    }
}
/// .hub-side button：粗體，選到的是淺橘底；後面可以帶未讀數，或一行淡色的小字（編輯履歷的「3 項」）
struct HubButton: View {
    let text: String
    var on = false
    var badge = 0
    var note: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Para(text, 15, 900)
                if let n = note, !n.isEmpty { Text(n).css(13, color: Fomo.muted).nowrap() }
                if badge > 0 { CountBadge(count: badge, ring: .white) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 44)
            .background(on ? Fomo.peach : Color.clear).clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - 表格（table、.tablewrap）

/// .tablewrap（overflow-x: auto）。裡面的表格（CSSTable）縮到最窄還放得下外框時，照外框的寬度排；放不下就維持最窄的寬度，左右可以捲。
/// 兩種排法各寫一份，讓 ViewThatFits 依「縮到最窄有多寬」挑：不用先量外框的寬度再存起來
/// （原本是量了存在 @State 裡再傳給表格，換頁的過程中外框的寬度會變幾次，有時候表格停在中間那一次的寬度上）。
/// content 的參數：現在是不是可以左右捲的那一種。表格以外、要和外框一樣寬的東西接 wrapWidth()
struct TableWrap<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            content(false)
            ScrollView(.horizontal, showsIndicators: false) { content(true) }.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension View {
    /// 放在 TableWrap 裡、不是表格的東西：寬度和外框一樣（會跟著一起左右捲，但不會被表格撐寬，也不影響放不放得下的判斷）
    @ViewBuilder func wrapWidth(_ scrolls: Bool) -> some View {
        if scrolls { containerRelativeFrame(.horizontal, alignment: .leading) }
        else { frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading) }
    }
}
/// 表格某一欄在表頭上寫的寬度：沒寫（auto）、width、min-width
enum TableColumn { case auto, fixed(CGFloat), atLeast(CGFloat) }
private struct TableSpanKey: LayoutValueKey { static let defaultValue = false }
/// 這一項後面接的空白有多寬（InlineText 的字和字之間的空格）。FlowLayout 只在同一列的下一項前面留這一段；排在列尾就不佔位置，
/// 和網頁一樣（行尾的空白不算寬度，不會因為多一個空白就把最後一個字擠到下一行）
private struct SpaceAfterKey: LayoutValueKey { static let defaultValue: CGFloat = 0 }
/// 這一項實際多寬（不進位）。SwiftUI 量出來的寬度會進位到整數像素；FlowLayout 算一列放不放得下、下一項從哪裡開始時，有這個值就用它
private struct ExactWidthKey: LayoutValueKey { static let defaultValue: CGFloat? = nil }
private struct TableMiddleKey: LayoutValueKey { static let defaultValue = false }
extension View {
    /// 佔一整列的格子（colspan 等於欄數）；列和列之間的線也是這樣放
    func tableSpan() -> some View { layoutValue(key: TableSpanKey.self, value: true) }
    /// 在 FlowLayout 裡：這一項和同一列的下一項之間多留這麼寬（見 SpaceAfterKey）
    func spaceAfter(_ width: CGFloat) -> some View { layoutValue(key: SpaceAfterKey.self, value: width) }
    /// 在 FlowLayout 裡：這一項實際多寬（見 ExactWidthKey）
    func exactWidth(_ width: CGFloat?) -> some View { layoutValue(key: ExactWidthKey.self, value: width) }
    /// 這一格上下置中（th；td 是靠上）
    func tableMiddle() -> some View { layoutValue(key: TableMiddleKey.self, value: true) }
}
/// 網頁的 table（width: 100%、table-layout: auto）：欄寬照瀏覽器的算法分，手機上欄位被擠窄的樣子才會和網頁相同。
/// 裡面的格子一格一格照順序放（每 columns.count 格一列），佔整列的用 tableSpan() 標出來。
///
/// 每一欄先量兩個寬度：最窄（裡面最長的那個不能斷開的東西）和不換行要多寬。然後有三組「猜的寬度」：
///   甲、全部最窄；乙、表頭寫了寬度的欄用寫的寬度，其餘最窄；丙、寫了寬度的用寫的，其餘用不換行的寬度。
/// 外框比甲還窄：用甲，表格比外框寬（外面可以左右捲）。在甲乙之間、乙丙之間：照比例取中間。比丙還寬：多的分給沒寫寬度的欄。
/// （CSS Tables Level 3 的 sizing guess；用網頁在手機寬度量到的欄寬對過。）
struct CSSTable: Layout {
    let columns: [TableColumn]

    struct Row { var cells: [Int]; var span: Bool; var height: CGFloat = 0; var heights: [CGFloat] = [] }
    struct Plan { var widths: [CGFloat] = []; var rows: [Row] = []; var size: CGSize = .zero }
    /// 每一種給的寬度各排一次留著（−1 是沒有給寬度）
    struct Cache { var plans: [CGFloat: Plan] = [:] }
    func makeCache(subviews: Subviews) -> Cache { Cache() }

    /// available：外面給的寬度（表格的 width: 100%）。nil 是沒有限制——放在可以左右捲的框裡，或 ViewThatFits 在問「最窄多寬」：每一欄縮到最窄
    private func plan(_ subviews: Subviews, available: CGFloat?) -> Plan {
        let n = max(1, columns.count)
        var rows: [Row] = [], cur: [Int] = []
        for i in subviews.indices {
            if subviews[i][TableSpanKey.self] {
                if !cur.isEmpty { rows.append(Row(cells: cur, span: false)); cur = [] }
                rows.append(Row(cells: [i], span: true))
            } else {
                cur.append(i)
                if cur.count == n { rows.append(Row(cells: cur, span: false)); cur = [] }
            }
        }
        if !cur.isEmpty { rows.append(Row(cells: cur, span: false)) }
        // 每一欄最窄、不換行各多寬
        var lo = [CGFloat](repeating: 0, count: n), hi = [CGFloat](repeating: 0, count: n)
        for r in rows where !r.span {
            for (c, i) in r.cells.enumerated() {
                let least = subviews[i].sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
                lo[c] = max(lo[c], least)
                hi[c] = max(hi[c], least, subviews[i].sizeThatFits(.unspecified).width)
            }
        }
        let w = CSSTable.widths(columns, lo: lo, hi: hi, available: max(available ?? 0, 1))
        let total = w.reduce(0, +)
        DevShots.tableNote(available: available ?? -1, lo: lo, hi: hi, widths: w)
        var y: CGFloat = 0
        for k in rows.indices {
            if rows[k].span {
                let h = subviews[rows[k].cells[0]].sizeThatFits(ProposedViewSize(width: total, height: nil)).height
                rows[k].height = h; rows[k].heights = [h]
            } else {
                rows[k].heights = rows[k].cells.enumerated().map { c, i in subviews[i].sizeThatFits(ProposedViewSize(width: w[c], height: nil)).height }
                rows[k].height = rows[k].heights.max() ?? 0
            }
            y += rows[k].height
        }
        return Plan(widths: w, rows: rows, size: CGSize(width: total, height: y))
    }
    /// 分欄寬（只有算術，Linux 上可以單獨測：ios/Checks/table.sh）。lo、hi 是每一欄最窄、不換行的寬度
    static func widths(_ columns: [TableColumn], lo: [CGFloat], hi: [CGFloat], available: CGFloat) -> [CGFloat] {
        let n = lo.count
        var g0 = lo, g2 = lo, g3 = hi
        for (c, col) in columns.enumerated() where c < n {
            switch col {
            case .auto: break
            case .fixed(let w): g2[c] = max(w, lo[c]); g3[c] = g2[c]
            case .atLeast(let w): g0[c] = max(w, lo[c]); g2[c] = g0[c]; g3[c] = max(hi[c], g0[c])
            }
        }
        let s0 = g0.reduce(0, +), s2 = g2.reduce(0, +), s3 = g3.reduce(0, +)
        guard available > 0 else { return g3 }
        if available <= s0 { return g0 }
        if available <= s2 { let t = (available - s0) / (s2 - s0); return zip(g0, g2).map { $0 + ($1 - $0) * t } }
        if available <= s3 { let t = s3 > s2 ? (available - s2) / (s3 - s2) : 1; return zip(g2, g3).map { $0 + ($1 - $0) * t } }
        var w = g3, pool: [Int] = []
        for c in 0..<n { if c < columns.count, case .fixed = columns[c] { continue }; if g3[c] > 0 { pool.append(c) } }
        if pool.isEmpty { pool = Array(0..<n) }
        let base = pool.reduce(CGFloat(0)) { $0 + g3[$1] }
        for c in pool { w[c] = g3[c] + (available - s3) * (base > 0 ? g3[c] / base : 1 / CGFloat(pool.count)) }
        return w
    }
    private func plan(width: CGFloat?, _ subviews: Subviews, _ cache: inout Cache) -> Plan {
        let key = width.map { ($0 * 8).rounded() / 8 } ?? -1
        if let p = cache.plans[key] { return p }
        let p = plan(subviews, available: width)
        if cache.plans.count > 8 { cache.plans.removeAll() }
        cache.plans[key] = p
        return p
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        plan(width: proposal.width, subviews, &cache).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        // 放的時候寬度已經定了（bounds）：用排出來剛好這麼寬的那一份；沒有就照這個寬度再排一次
        let p = cache.plans.values.first { abs($0.size.width - bounds.width) < 0.5 } ?? plan(width: bounds.width, subviews, &cache)
        var y = bounds.minY
        for row in p.rows {
            if row.span {
                subviews[row.cells[0]].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: p.size.width, height: row.height))
            } else {
                var x = bounds.minX
                for (c, i) in row.cells.enumerated() {
                    let middle = subviews[i][TableMiddleKey.self]                                    // th 上下置中；td 靠上，高度給到整列（要鋪底色的格子才撐得滿）
                    subviews[i].place(at: CGPoint(x: x, y: y + (middle ? (row.height - row.heights[c]) / 2 : 0)), proposal: ProposedViewSize(width: p.widths[c], height: middle ? row.heights[c] : row.height))
                    x += p.widths[c]
                }
            }
            y += row.height
        }
    }
}
/// 表格列和列之間的線（td 的 border-bottom 1px）；表頭下面那一條粗一點（th 的 1.5px）。放在 CSSTable 裡，佔一整列
struct TableRule: View {
    var strong = false
    var body: some View { Rectangle().fill(Fomo.line).frame(height: strong ? Fomo.thin : 1).frame(maxWidth: .infinity).tableSpan() }
}
/// th：表頭的一格（12px 粗體、次要色、上下置中）。字可以一個字一個字換行；nowrap 是 white-space: nowrap
func Th(_ text: String, nowrap: Bool = false) -> some View {
    FlowLayout(spacing: 0, lineSpacing: 0) {
        if nowrap { Text(text).css(12, 700, color: Fomo.muted).nowrap() } else { InlineText(text, size: 12, weight: 700, color: Fomo.muted) }
    }
    .padding(.horizontal, 8).padding(.vertical, 6).tableMiddle()
}
extension View {
    /// td：表格的一格（padding 9 8、靠上靠左）
    func td() -> some View { padding(.horizontal, 8).padding(.vertical, 9) }
}
/// 空的一格（只有 padding）
func TdEmpty() -> some View { Color.clear.frame(width: 0, height: 0).td() }
extension View {
    /// 整格鋪底色（tr.filled td 這種）：接在 td() 後面。格子會撐到這一列的高度
    func tdFill(_ color: Color) -> some View { frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(color) }      // 不能寫 minWidth: 0：量「最窄可以多窄」的時候會回報 0，欄寬就分錯了
}

/// 一段字切成一小段一小段，排進會換行的橫排（FlowLayout(spacing: 0, lineSpacing: 0)），後面可以接標籤、連結這些行內的方塊：
/// 字和方塊排在同一行，放不下一起換行——網頁上「字後面接一顆標籤」的排法，SwiftUI 的 Text 做不到。
/// 中日韓文字一個字一段（不能放在行首的標點黏在前一段，不能放在行尾的黏在後一段），英數字一個詞一段，空白算在前一段的後面。
/// 這樣量「最窄可以多窄」也和網頁一樣：最長的那一段。字已經是要顯示的樣子（要翻的先翻好再傳進來）。line 是這一行至少多高（外面那一格的行高）
struct InlineText: View {
    let pieces: [(text: String, space: Bool)]
    var size: CGFloat = 14
    var weight = 400
    var color: Color = Fomo.ink
    var line: CGFloat? = nil
    /// 行高倍數（line-height）
    var lh: CGFloat = 1.6
    init(_ text: String, size: CGFloat = 14, weight: Int = 400, color: Color = Fomo.ink, line: CGFloat? = nil, lh: CGFloat = 1.6) {
        pieces = InlineText.split(text); self.size = size; self.weight = weight; self.color = color; self.line = line; self.lh = lh
    }
    init(pieces: [(text: String, space: Bool)], size: CGFloat = 14, weight: Int = 400, color: Color = Fomo.ink) {
        self.pieces = pieces; self.size = size; self.weight = weight; self.color = color
    }
    /// 這一小段的第一個字是不能放在行首的標點（要黏在前面那一段後面）
    static func gluesToPrevious(_ piece: String) -> Bool { piece.first.map { noStart.contains($0) } ?? false }
    var body: some View {
        let font = WebFont.scaled(size, bold: weight >= 600)
        ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in
            Text(verbatim: p.text).css(size, weight, lh: lh, color: color).nowrap().frame(minHeight: line)
                .spaceAfter(p.space ? font.pointSize * 0.278 : 0).exactWidth(InlineText.width(p.text, font))
        }
    }
    /// 一小段字實際多寬（不進位）。SwiftUI 量每一小段的寬度都會進位到整數像素：14.5px 的中文字是 43.5 個像素，進位成 44，一行二十幾個字加起來多出 4 點，
    /// 最後一個字就比網頁早一步被擠到下一行。所以另外用字體量一次沒進位的寬度，交給 FlowLayout 算
    @MainActor private static var widths: [String: CGFloat] = [:]
    @MainActor static func width(_ text: String, _ font: UIFont) -> CGFloat {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)"
        if let w = widths[key] { return w }
        let w = (text as NSString).size(withAttributes: [.font: font]).width
        if widths.count > 20_000 { widths.removeAll() }
        widths[key] = w
        return w
    }
    /// 這段字最窄可以多窄（min-content）：最長的那一段——英數字是一個詞（連字號後面可以斷），中日韓文字是一個字。字已經是要顯示的樣子
    @MainActor static func least(_ text: String, size: CGFloat, weight: Int) -> CGFloat {
        let font = WebFont.scaled(size, bold: weight >= 600)
        var widest: CGFloat = 0
        for p in split(text) {
            var part = ""
            for ch in p.text { part.append(ch); if ch == "-" { widest = max(widest, width(part, font)); part = "" } }
            if !part.isEmpty { widest = max(widest, width(part, font)) }
        }
        return widest
    }
    private static let noStart: Set<Character> = ["、", "。", "，", "．", "：", "；", "！", "？", "）", "」", "』", "】", "〉", "》", "〕", "］", "｝", "・", "…", "”", "’", "％", "～", ")", "]", "}", ",", ".", ":", ";", "!", "?", "%"]
    private static let noEnd: Set<Character> = ["（", "「", "『", "【", "〈", "《", "〔", "［", "｛", "“", "‘", "(", "[", "{"]
    private static func wide(_ ch: Character) -> Bool {
        guard let u = ch.unicodeScalars.first?.value else { return false }
        return (0x2E80...0x9FFF).contains(u) || (0xF900...0xFAFF).contains(u) || (0xFF00...0xFFEF).contains(u) || (0x3000...0x303F).contains(u) || u == 0x00B7
    }
    static func split(_ s: String) -> [(text: String, space: Bool)] {
        var out: [(text: String, space: Bool)] = []
        var joinNext = false                    // 前一段的最後是不能放在行尾的標點：下一個字黏上去
        var latin = false                       // 前一段是英數字，還沒遇到空白或中文
        for at in s.indices {
            let ch = s[at]
            if ch == " " || ch == "\n" || ch == "\t" {
                if !out.isEmpty { out[out.count - 1].space = true }
                latin = false; joinNext = false
                continue
            }
            let w = wide(ch)
            let glue = joinNext || noStart.contains(ch) || (!w && latin)
            if glue, !out.isEmpty, !out[out.count - 1].space { out[out.count - 1].text.append(ch) }
            else { out.append((String(ch), false)) }
            joinNext = noEnd.contains(ch)
            latin = !w
            // 英數字裡的連字號後面可以斷（2027-01-｜29、CIO-｜CEO，量網頁是這樣斷的）；斜線後面接字母也可以（UI/｜UX），接數字不行（12/23）。開頭的負號不算
            if (ch == "-" || ch == "/"), out[out.count - 1].text.count > 1, let next = s[s.index(after: at)...].first, !wide(next), !noStart.contains(next), ch == "-" || next.isLetter { latin = false }
        }
        return out
    }
}

/// 一段字（p、div、span 裡的文字），用法和原本的 Text 加 css() 相同：Para(字, 字級, 粗細, lh:, color:)。排成一行放得下時就是一個 Text。
/// 要換行、而且是中文為主的一段，改成一個字一個字自己排（InlineText）：SwiftUI 的 Text 在最後一行只剩一兩個字時，會把前一行最後一個詞也帶下來
/// （系統避免孤字的排法，沒有公開的開關；00-metrics-6 量過，在字後面加空白或零寬字元也不一定擋得住），網頁不會，最後兩行會斷在不同的地方。
/// 英文的段落、有換行符號的、很長的仍然交給 Text：英文的斷行規則（連字號、斜線之後可以斷）系統和瀏覽器相同，自己排反而不準
struct Para: View {
    let text: String
    var size: CGFloat = 15
    var weight = 400
    var lh: CGFloat = 1.6
    var color: Color = Fomo.ink
    /// 長按可以複製整段（textSelection）。自己排的時候每個字是分開的，所以上面另外疊一份看不到的整段字給系統選
    var selectable = false
    @Environment(\.multilineTextAlignment) private var align
    /// 和 Text(變數) 一樣，先查一次字典再顯示
    init(_ content: String, _ size: CGFloat = 15, _ weight: Int = 400, lh: CGFloat = 1.6, color: Color = Fomo.ink, selectable: Bool = false) {
        self.init(verbatim: I18n.fd(content), size, weight, lh: lh, color: color, selectable: selectable)
    }
    init(verbatim content: String, _ size: CGFloat = 15, _ weight: Int = 400, lh: CGFloat = 1.6, color: Color = Fomo.ink, selectable: Bool = false) {
        text = content; self.size = size; self.weight = weight; self.lh = lh; self.color = color; self.selectable = selectable
    }
    var body: some View {
        if Para.flows(text) {
            ViewThatFits(in: .horizontal) {
                plain(color).nowrap()
                FlowLayout(spacing: 0, lineSpacing: 0, alignment: align == .center ? .center : align == .trailing ? .trailing : .leading) {
                    InlineText(text, size: size, weight: weight, color: color, lh: lh)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: text))
                .overlay(alignment: .topLeading) { if selectable { plain(Fomo.ink.opacity(0.001)).accessibilityHidden(true) } }
            }
        } else {
            plain(color)
        }
    }
    @ViewBuilder private func plain(_ color: Color) -> some View {
        if selectable { Text(verbatim: text).modifier(CSSText(size: size, weight: weight, lh: lh, color: color)).textSelection(.enabled) }
        else { Text(verbatim: text).modifier(CSSText(size: size, weight: weight, lh: lh, color: color)) }
    }
    /// 自己排的條件：有中文字、沒有換行符號、不太長（每個字是一個小畫面），也沒有長到可能一行放不下的英數字串（網址這種，Text 會從中間斷開）
    static func flows(_ s: String) -> Bool {
        guard s.count <= 240, !s.contains("\n"), s.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else { return false }
        return !InlineText.split(s).contains { $0.text.count > 22 }
    }
}

// MARK: - 文字與區塊

/// .head.art：每一頁最上面的大標題與一句說明，右邊放松鼠（手機是 76 的圓形貼圖）
struct PageHeader<Accessory: View>: View {
    let title: String
    let lead: String
    @ViewBuilder let accessory: () -> Accessory
    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                H1(title).mb(6)
                if !lead.isEmpty { Lead(lead) }
            }
            .block()
            accessory()
        }
        .mb(22)
    }
}
extension PageHeader where Accessory == EmptyView {
    init(title: String, lead: String) { self.init(title: title, lead: lead) { EmptyView() } }
}

/// .hintbar：左邊一條橘線、淺橘底
struct Hintbar: View {
    let text: String
    var body: some View {
        Para(text, 13, lh: 1.7)
            .padding(.vertical, 13).padding(.leading, 16 + 4).padding(.trailing, 16)
            .block()
            .background(Fomo.cream)
            .overlay(alignment: .leading) { Rectangle().fill(Fomo.orange).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

/// .empty：沒有資料時的畫面——松鼠、一句粗體、一句說明，下面可以放按鈕。
/// inCard：外面包著淺色框（網頁的 class="card soft empty"）。這時候四邊的留白是框的 18，不是 .empty 的 30／12
/// （.card.soft 是兩個 class，比 .empty 優先），所以自己不留白，外面接 softCard()
struct EmptyState<Actions: View>: View {
    let title: String
    var note: String = ""
    var pose: Squirrel.Pose? = .stand
    var size: CGFloat = 120
    var inCard = false
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(spacing: 0) {
            if let p = pose { Squirrel(pose: p, size: size).mb(14) }
            Para(title, 17, 700).multilineTextAlignment(.center).mb(4)
            if !note.isEmpty { Para(note, 15, color: Fomo.muted).multilineTextAlignment(.center) }
            actions()
        }
        .block(.center)
        .padding(.vertical, inCard ? 0 : 30).padding(.horizontal, inCard ? 0 : 12)
    }
}
extension EmptyState where Actions == EmptyView {
    init(title: String, note: String = "", pose: Squirrel.Pose? = .stand, size: CGFloat = 120, inCard: Bool = false) {
        self.init(title: title, note: note, pose: pose, size: size, inCard: inCard) { EmptyView() }
    }
}

/// 載入中
struct LoadingRow: View {
    var body: some View {
        Para(L("載入中…"), 14, color: Fomo.muted).block(.center).padding(.vertical, 30)
            .onAppear { DevShots.loading += 1 }.onDisappear { DevShots.loading -= 1 }          // 畫面快照工具看這個數字：還在載入就先不拍
    }
}

/// .tile：小方塊的數字（報名截止、每隊人數、指導老師）
struct Tile: View {
    let key: String
    let value: String
    var note: String = ""
    var urgent = false
    var body: some View {
        VStack(spacing: 0) {
            Para(key, 12, color: Fomo.muted)
            Text(value).css(17, 900, lh: 1.3, tracking: -0.5).lineLimit(1).minimumScaleFactor(0.6)
            if !note.isEmpty { Text(note).css(12, urgent ? 800 : 400, color: urgent ? Fomo.orangeDark : Fomo.ink).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .multilineTextAlignment(.center)
        .block(.center).padding(.vertical, 12).padding(.horizontal, 10)
        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// .cv-section h2：履歷的小節標題（13px、字距 2、底下一條淺橘線）
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).css(13, 900, color: Color(hex: 0x8F4317), tracking: 2).block()
            .padding(.bottom, 11).ruleBottom(Color(hex: 0xEFC89E), 2).mb(15)
    }
}

// MARK: - 表單

/// input、textarea：白底、淡框 1.5px、圓角 12、padding 10 13。一般的欄位 15px，高是一行 24 加上下留白與框線（大約 47）；
/// search 是篩選列裡的搜尋框——網頁把它包在 label 裡，字跟著 label 變成 13px 粗體，高 44
struct FieldBox: ViewModifier {
    var search = false
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.font(.px(search ? 13 : 15, search ? 800 : 400)).foregroundStyle(Fomo.ink).tint(Fomo.orange)
            .focused($focused)
            .padding(.horizontal, 13 + Fomo.thin).padding(.vertical, search ? 0 : 10 + Fomo.thin).frame(minHeight: search ? 44 : 44 + 2 * Fomo.thin)
            .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Fomo.ink : Fomo.lineStrong, lineWidth: Fomo.thin) }
            .background { if focused { RoundedRectangle(cornerRadius: 15).fill(Fomo.yellow).padding(-3) } }          // 聚焦時外面一圈 3px 的黃色
    }
}
extension View {
    func fieldBox() -> some View { modifier(FieldBox()) }
    /// 篩選列裡的搜尋框
    func searchBox() -> some View { modifier(FieldBox(search: true)) }
}

/// 輸入框裡的提示字（::placeholder）；search 是篩選列的搜尋框
func Placeholder(_ text: String, search: Bool = false) -> Text { Text(text).font(.px(search ? 13 : 15)).foregroundColor(Fomo.hint) }          // ::placeholder 的粗細固定是 400

/// input：一行的輸入框（框和字的樣式由外面的 fieldBox()／searchBox() 給）。
/// 提示字自己畫在上面：系統的提示字比框長時後面會變成「…」，網頁的 ::placeholder 是照樣寫下去、超出框的直接截掉（AI 助理的輸入框、科目搜尋）
struct InputField: View {
    @Binding var text: String
    let placeholder: String
    var search = false
    init(_ text: Binding<String>, _ placeholder: String, search: Bool = false) { _text = text; self.placeholder = placeholder; self.search = search }
    var body: some View {
        TextField("", text: $text)
            .accessibilityHint(Text(text.isEmpty ? placeholder : ""))
            .overlay(alignment: .leading) {
                if text.isEmpty && !placeholder.isEmpty {
                    Placeholder(placeholder, search: search).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped().allowsHitTesting(false).accessibilityHidden(true)      // 要寫 minWidth: 0，不然框會跟著字變寬、截不到
                }
            }
    }
}

/// .filterbar：搜尋框加右邊的東西（按鈕或下拉）。放得下就同一列（搜尋框至少 260 寬），放不下右邊的換到下一列
struct FilterBar<Field: View, Trailing: View>: View {
    @ViewBuilder let field: () -> Field
    @ViewBuilder let trailing: () -> Trailing
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { field().frame(minWidth: 260, idealWidth: 260, maxWidth: .infinity); trailing().fixedSize() }
            VStack(alignment: .leading, spacing: 12) { field(); trailing().fixedSize() }
        }
    }
}

/// .field：一欄輸入——上面是標題（label 13px 粗體），下面可以有一行說明（.hint）
struct LabeledField<Content: View>: View {
    let label: String
    var hint: String = ""
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Para(label, 13, 800).mb(5)
            content()
            if !hint.isEmpty { Hint(hint).mt(4) }
        }
        .block()
    }
}

/// select 右邊的箭頭，照瀏覽器畫的那一個：細線的 V（寬 8、高 4，線寬不到 1），右端離框的外緣 5（量網頁：箭頭 x 354.7–363.3，框的右緣 368）。
/// 瀏覽器把箭頭畫在右邊的 padding 裡，字的右界另外留 20，所以外面排版時仍然留原本的位置、再把箭頭往右移
struct SelectArrow: View {
    var body: some View {
        Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 4, y: 4)); p.addLine(to: CGPoint(x: 8, y: 0)) }
            .stroke(Fomo.ink, style: StrokeStyle(lineWidth: 0.9, lineCap: .butt, lineJoin: .miter))
            .frame(width: 8, height: 4)
    }
}
/// select：白底淡框、高 44，右邊一個向下的箭頭；點了用系統的選單選。
/// 寬度和網頁一樣照最長的那個選項算（外面加 fixedSize() 就是 width: auto）；small 是包在 label 裡的（13px 粗體）
struct SelectBox<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    /// 分組（optgroup）：每一組的名稱和它的選項；options 裡的排在最前面、不分組
    var groups: [(name: String, options: [(value: Value, label: String)])] = []
    var placeholder: String = ""
    var label: String = ""
    var small = false
    var disabled = false
    /// 不能選的選項（照樣列出來，灰掉）
    var off: Set<Value> = []
    private var all: [(value: Value, label: String)] { options + groups.flatMap { $0.options } }
    private var current: String { all.first { $0.value == selection }?.label ?? placeholder }
    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.value) { o in Text(o.label).tag(o.value).disabled(off.contains(o.value)) }
                ForEach(groups, id: \.name) { g in Section(g.name) { ForEach(g.options, id: \.value) { o in Text(o.label).tag(o.value).disabled(off.contains(o.value)) } } }
            }
        } label: {
            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, o in Text(o.label).lineLimit(1).hidden() }      // 只用來撐出寬度
                    // 分組（optgroup）裡的選項在選單裡是縮排的，瀏覽器算寬度時前面多四個空白
                    ForEach(Array(groups.flatMap { $0.options }.enumerated()), id: \.offset) { _, o in Text(verbatim: "\u{00A0}\u{00A0}\u{00A0}\u{00A0}" + I18n.fd(o.label)).lineLimit(1).hidden() }
                    Text(current).foregroundStyle(Fomo.ink).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                }
                .font(.px(small ? 13 : 15, small ? 800 : 400))
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()                    // 字比框長時從右邊截掉，不加「…」（和瀏覽器的 select 一樣）
                SelectArrow().frame(width: 14, height: 14).offset(x: 12.5)      // 位置留在原地（字的右界不變），箭頭畫到離右緣 5 的地方
            }
            .padding(.horizontal, 13 + Fomo.thin).frame(height: 44)
            .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Fomo.lineStrong, lineWidth: Fomo.thin) }
            .contentShape(Rectangle())
        }
        .disabled(disabled).compositingGroup().opacity(disabled ? 0.55 : 1)
        .accessibilityLabel(Text(label.isEmpty ? current : label + P("：") + current))
    }
}

/// textarea：至少 84 高（rows 給了就照行數算），字打多了往下長。limit 是最多幾個字
struct TextArea: View {
    @Binding var text: String
    var placeholder: String = ""
    var limit: Int? = nil
    var rows = 2
    /// 等寬字（Prompt 的內容）
    var mono = false
    var size: CGFloat = 15
    @FocusState private var focused: Bool
    @Environment(\.reveal) private var reveal
    /// 這一格在捲動區裡的記號，和現在整格多高
    @State private var spot = UUID()
    @State private var boxHeight: CGFloat = 0
    /// 把整格捲到看得到（已經看得到就不動）。格子已經長得很高時不捲：整格本來就放不進鍵盤上面那一段，交給系統跟著游標
    private func show() {
        guard boxHeight < 280, let go = reveal else { return }
        let id = spot
        DispatchQueue.main.async { go(id) }
    }
    var body: some View {
        let font = mono ? WebFont.mono(size) : WebFont.scaled(size, bold: false)
        let extra = 1.6 * font.pointSize - (font.ascender - font.descender)      // 行高 1.6：行和行之間補上差額，上下各補一半（和 css() 相同）
        let side: CGFloat = 13 + Fomo.thin, top: CGFloat = 10 + Fomo.thin + extra / 2
        let least: CGFloat = max(84, CGFloat(rows) * size * 1.6 + 20 + 2 * Fomo.thin)
        // 最多長到 most 行，再多在框裡捲。SwiftUI 算「最多幾行有多高」時用的是字體原本的行高、不算行距（量過：寫 14 行只有 14 × 14.5 高，
        // Prompt 的框只看得到十行半，下面空了一截），所以行數要換算過再給；多出來不到一行的高度留在下面的 padding 裡，框不會跟著變高
        let most = max(rows, 14)
        let tall = CGFloat(most) * 1.6 * font.pointSize - max(0, extra)
        let cap = max(most, Int((tall / max(1, font.lineHeight)).rounded(.up)))
        TextField("", text: $text, axis: .vertical)
            .lineLimit(rows...cap)
            .font(Font(font as CTFont)).foregroundStyle(Fomo.ink).tint(Fomo.orange)
            .lineSpacing(max(0, extra))
            .focused($focused)
            .frame(maxHeight: tall, alignment: .top)
            .padding(.horizontal, side).padding(.vertical, top)
            .frame(minHeight: least, alignment: .topLeading)
            .overlay(alignment: .topLeading) {                                 // 提示字自己畫：系統的提示字只有一行、太長會變成「…」，網頁的 textarea 會換行
                if text.isEmpty && !placeholder.isEmpty {
                    Para(placeholder, size, color: Fomo.hint).multilineTextAlignment(.leading)
                        .padding(.horizontal, side).padding(.top, 10 + Fomo.thin).allowsHitTesting(false)
                }
            }
            .clipped()
            .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Fomo.ink : Fomo.lineStrong, lineWidth: Fomo.thin) }
            .background { if focused { RoundedRectangle(cornerRadius: 15).fill(Fomo.yellow).padding(-3) } }
            .contentShape(Rectangle()).onTapGesture { focused = true }
            .onChange(of: text) { _, new in if let n = limit, new.count > n { text = String(new.prefix(n)) } }
            .padding(.bottom, 6.5)                            // textarea 是行內的方塊，瀏覽器在它下面留了字的下緣那一段（量網頁是 6.5）
            // 鍵盤開著的時候：點進來，整格（至少兩行）都要看得到；字多了格子長高，新的那一行也要看得到。系統只在點進來的那一刻把游標那一行捲出來
            .background { GeometryReader { g in Color.clear.onChange(of: g.size.height, initial: true) { _, h in
                let grew = h > boxHeight + 1
                boxHeight = h
                if grew && focused { show() }
            } } }
            .onChange(of: focused) { _, on in if on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if focused { show() } } } }
            .id(spot)
    }
}

/// input[type=date]：看起來和輸入框一樣，右邊一個月曆；點了用系統的日期選擇器選。date 是 nil 就顯示提示字（可以不填的日期右邊有一個 × 清掉）
struct DateField: View {
    @Binding var date: Date?
    var label: String = ""
    var optional = true
    private static let show: DateFormatter = { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy/MM/dd"; return f }()
    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let d = date { Text(DateField.show.string(from: d)).foregroundStyle(Fomo.ink) } else { Text(L("年/月/日")).foregroundStyle(Fomo.hint) }
            }
            .font(.px(15)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "calendar").font(.system(size: 15)).foregroundStyle(Fomo.ink).accessibilityHidden(true)      // 裝飾：欄位本身已經有名稱
        }
        .padding(.horizontal, 13 + Fomo.thin).frame(height: 46 + 2 * Fomo.thin)
        .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Fomo.lineStrong, lineWidth: Fomo.thin) }
        .overlay {
            DatePicker(label, selection: Binding(get: { date ?? Date() }, set: { date = $0 }), displayedComponents: .date).labelsHidden().datePickerStyle(.compact)
                .scaleEffect(x: 4, y: 1.6).opacity(0.02)          // 整個框都點得到；看得到的是下面那行字
                .blendMode(.destinationOver)                       // 再把系統的日期鈕畫到白底的後面（只用很淡的透明度，在新的系統上還是透出一點字）
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        }
        .compositingGroup()
        .overlay(alignment: .trailing) {
            if optional && date != nil {
                Button(action: { date = nil }) { Text("×").font(.px(18)).foregroundStyle(Fomo.muted).frame(width: 36, height: 44).background(Fomo.card) }
                    .buttonStyle(.plain).padding(.trailing, 34).accessibilityLabel(Text(L("不填")))
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(Text(label))
    }
}

/// input[type=number]：只能打數字的輸入框
struct NumberField: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...999
    var placeholder: String = ""
    var disabled = false
    @State private var text = ""
    var body: some View {
        InputField($text, placeholder)
            .keyboardType(.numberPad).disabled(disabled).compositingGroup().opacity(disabled ? 0.55 : 1)
            .fieldBox()
            .onAppear { text = String(value) }
            .onChange(of: value) { _, v in if Int(text) != v { text = String(v) } }
            .onChange(of: text) { _, t in
                let digits = t.filter { $0.isASCII && $0.isNumber }
                if digits != t { text = digits; return }
                if let n = Int(digits) { let c = min(max(n, range.lowerBound), range.upperBound); if c != value { value = c } }
            }
    }
}
/// 可以留空的數字欄位（每隊人數上下限、入學學年度）
struct OptionalNumberField: View {
    @Binding var value: Int?
    var range: ClosedRange<Int> = 0...999
    var placeholder: String = ""
    @State private var text = ""
    var body: some View {
        InputField($text, placeholder)
            .keyboardType(.numberPad).fieldBox()
            .onAppear { text = value.map { String($0) } ?? "" }
            .onChange(of: value) { _, v in if Int(text) != v { text = v.map { String($0) } ?? "" } }
            .onChange(of: text) { _, t in
                let digits = t.filter { $0.isASCII && $0.isNumber }
                if digits != t { text = digits; return }
                let n = Int(digits).map { min($0, range.upperBound) }
                if n != value { value = n }
            }
    }
}

/// input[type=checkbox]／radio：18×18，勾起來是橘色（accent-color）。
/// 外面留瀏覽器給它的預設外距（勾選框上 3、右 3、下 3、左 4；單選鈕上 3、右 3、下 0、左 5）——網頁沒有把它歸零，勾選框所在的那一格因此高 2、寬 7
struct CheckMark: View {
    let on: Bool
    var radio = false
    var accent: Color = Fomo.orange
    /// 上面的外距（註冊頁那兩格寫了 margin-top: 3px，和預設相同）
    var top: CGFloat = 3
    var body: some View {
        ZStack {
            if radio {
                Circle().fill(Fomo.card)
                Circle().strokeBorder(on ? accent : Color(hex: 0x767676), lineWidth: on ? 2 : Fomo.thin)
                if on { Circle().fill(accent).frame(width: 9, height: 9) }
            } else {
                RoundedRectangle(cornerRadius: 3).fill(on ? accent : Fomo.card)
                if !on { RoundedRectangle(cornerRadius: 3).strokeBorder(Color(hex: 0x767676), lineWidth: Fomo.thin) }
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(.white) }
            }
        }
        .frame(width: 18, height: 18)
        .padding(EdgeInsets(top: top, leading: radio ? 5 : 4, bottom: radio ? 0 : 3, trailing: 3))
        .accessibilityHidden(true)
    }
}
/// .pick：可以勾選的膠囊（想找的技能）。選到的是黃底深色框；plain 是 AI 成長建議那一排——勾了也不變色、比較矮
struct PickChip: View {
    let text: String
    let on: Bool
    var check = true
    var plain = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: plain ? 6 : 7) {
                if check { CheckMark(on: on) }
                Para(text, 13, plain ? 600 : 800)
            }
            .padding(.horizontal, 14 + Fomo.thin).padding(.vertical, 8 + Fomo.thin).frame(minHeight: plain ? 32 : 44)
            .background(on && !plain ? Fomo.yellow : Fomo.card).clipShape(Capsule())
            .overlay { Capsule().strokeBorder(on && !plain ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// .choices label：一格可以勾的選項（互評的標籤、註冊的「開放被邀請」）。淡框圓角 12，選到的是黃底深色框
struct ChoiceBox: View {
    let text: String
    let on: Bool
    var radio = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                CheckMark(on: on, radio: radio)
                Para(text, 14, 800).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12 + Fomo.thin).padding(.vertical, 10 + Fomo.thin).frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .leading)      // 同一列的格子一樣高
            .background(on ? Fomo.yellow : Fomo.paper).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Fomo.ink : Fomo.line, lineWidth: Fomo.thin) }
        }
        .buttonStyle(.plain).disabled(disabled).compositingGroup().opacity(disabled ? 0.45 : 1)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// .switch：56×30 的開關，深色框；開的時候是橘色
struct FomoSwitch: View {
    let on: Bool
    var disabled = false
    let label: String
    let change: (Bool) -> Void
    var body: some View {
        Button(action: { change(!on) }) {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? Fomo.orange : Color(hex: 0xDDDDDD))
                Capsule().strokeBorder(Fomo.ink, lineWidth: 2)
                Circle().fill(.white).frame(width: 20, height: 20).padding(.horizontal, 5)
            }
            .frame(width: 56, height: 30)
            .padding(.vertical, 9).padding(.horizontal, 4).contentShape(Rectangle())          // 看起來是 56×30，可以點的範圍放大到 44 以上
            .animation(.easeInOut(duration: 0.2), value: on)
        }
        .buttonStyle(.plain).disabled(disabled).compositingGroup().opacity(disabled ? 0.45 : 1)
        .padding(.vertical, -9).padding(.horizontal, -4)
        .accessibilityLabel(Text(label)).accessibilityValue(Text(L(on ? "已開啟" : "已關閉"))).accessibilityAddTraits(.isButton)
    }
}
/// .switchrow：一列說明加右邊的開關（淡框、圓角 15、底色是 paper）
struct SwitchRow: View {
    let title: String
    let note: String
    let on: Bool
    var disabled = false
    let change: (Bool) -> Void
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Para(title, 15, 700)
                if !note.isEmpty { SubSmall(note) }
            }
            .block()
            FomoSwitch(on: on, disabled: disabled, label: title, change: change)
        }
        .box(fill: Fomo.paper, border: Fomo.line, width: Fomo.thin, radius: 15, padding: EdgeInsets(15))
    }
}

// MARK: - 頭像與松鼠

/// 品牌松鼠圖（圖檔由同學提供）。都是裝飾用，不帶替代文字。
/// stand：去背站姿（.mascot）。head、wink：去背半身，放進圓框（.sq-frame）。phone、cheer：圓形貼圖，有黃色位移陰影（.sticker）。size 是高度，圓形的就是直徑。
struct Squirrel: View {
    enum Pose: String { case stand, head, wink, phone, cheer }
    var pose: Pose = .stand
    var size: CGFloat = 110
    /// 圓框要不要畫框線（頁首的 AI 助理按鈕外面已經有一圈，裡面就不畫）
    var framed = true
    var body: some View {
        Group {
            switch pose {
            case .stand:
                Image("squirrel-stand").resizable().scaledToFit().frame(width: size * 345 / 464, height: size)
            // 圖鋪滿的是框「裡面」那一塊（.sq-frame img、.sticker 都是 box-sizing: border-box，框 2）：邊長比整顆少 4。沒有框的（頁首的 AI 助理）才鋪滿
            case .head, .wink:
                Image(pose == .head ? "squirrel-head" : "squirrel-wink").resizable().scaledToFill()
                    .frame(width: size - (framed ? 4 : 0), height: size - (framed ? 4 : 0), alignment: .bottom).clipped()
                    .frame(width: size, height: size).background(Fomo.card).clipShape(Circle())
                    .overlay { if framed { Circle().strokeBorder(Fomo.ink, lineWidth: 2) } }
            case .phone, .cheer:
                Image(pose == .phone ? "sticker-phone" : "sticker-cheer").resizable().scaledToFill()
                    .frame(width: size - 4, height: size - 4).clipped()
                    .frame(width: size, height: size).background(Fomo.cream).clipShape(Circle())
                    .overlay { Circle().strokeBorder(Fomo.ink, lineWidth: 2) }
                    .background { Circle().fill(Fomo.yellow).offset(x: 3, y: 4) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// .ava（Avatar.vue）：圓角方塊的頭像，深色 2px 框。選了松鼠就顯示那一張，沒選用姓名的第一個字。不開放上傳照片。
struct AvatarView: View {
    let name: String?
    var avatar: String? = nil
    var size: CGFloat = 52
    static let images = ["head": "squirrel-head", "wink": "squirrel-wink", "phone": "sticker-phone", "cheer": "sticker-cheer"]
    var body: some View {
        let radius = (size * 0.32).rounded()
        return Group {
            if let a = avatar, let image = AvatarView.images[a] {
                // .ava img { width: 100%; height: 100%; object-fit: cover }：圖鋪滿的是框「裡面」那一塊（邊長少 4），不是整格
                Image(image).resizable().scaledToFill().frame(width: size - 4, height: size - 4).clipped().frame(width: size, height: size)
            } else {
                Text(Fmt.initial(name)).font(.px((size * 0.4).rounded(), 900)).foregroundStyle(Fomo.ink).frame(width: size, height: size)
            }
        }
        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Fomo.ink, lineWidth: 2) }
        .accessibilityHidden(true)
    }
}
/// .avatar：圓形的小頭像（訊息頁）。一般 40、sm 30；team 是黃底深色框的隊伍圖示，ring 是加一圈深色框
struct AvatarDot: View {
    var name: String? = nil
    var small = false
    var team = false
    var ring = false
    var body: some View {
        let d: CGFloat = small ? 30 : 40
        return Group {
            if team { Ico(name: "team", size: small ? 15 : 18).foregroundStyle(Fomo.ink) }
            else { Text(Fmt.initial(name)).font(.px(small ? 12 : 15, 900)).foregroundStyle(Fomo.ink) }
        }
        .frame(width: d, height: d)
        .background(team ? Fomo.yellow : Fomo.peach).clipShape(Circle())
        .overlay { if team || ring { Circle().strokeBorder(Fomo.ink, lineWidth: Fomo.thin) } }
        .accessibilityHidden(true)
    }
}
/// 舊名稱：隊伍群組的頭像
struct TeamAvatar: View {
    var size: CGFloat = 40
    var body: some View { AvatarDot(small: size < 36, team: true) }
}

// MARK: - 排版

/// 寬度照 CSS 的 shrink-to-fit：放得下就照內容的寬度；放不下就佔滿給的寬度，字在裡面換行。
/// （SwiftUI 的字換行之後只回報最寬那一行的寬度，外面的底色和框會跟著縮窄；網頁上換了行的按鈕、標籤是佔滿整列的。）
/// wraps 是 false 時不換行，永遠照內容的寬度（white-space: nowrap）
struct FitWidth: Layout {
    var wraps = true
    var alignment: Alignment = .leading
    /// 剛好放得下也算放得下。瀏覽器斷行時多讓 1/64 px；這裡的寬度是浮點數，而表格的欄寬和字寬常常來自同一組字（欄寬 = 表頭最長的詞，裡面的字剛好一樣寬），
    /// 只差最後一位就會被擠到下一行（英文介面技能表的「Course grade」每一列多一行）
    static let slack: CGFloat = 1.0 / 32
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let ideal = s.sizeThatFits(.unspecified)
        guard wraps, let w = proposal.width, w + FitWidth.slack < ideal.width else { return ideal }
        let fitted = s.sizeThatFits(ProposedViewSize(width: w + FitWidth.slack, height: nil))
        return CGSize(width: fitted.width <= w + FitWidth.slack ? w : fitted.width, height: fitted.height)          // 比最長的一個字還窄的時候，至少那個字的寬度（min-content）
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let s = subviews.first else { return }
        let w = bounds.width + (wraps ? FitWidth.slack : 0)
        let size = s.sizeThatFits(ProposedViewSize(width: w, height: nil))
        let x = alignment == .center ? bounds.midX - size.width / 2 : alignment == .trailing ? bounds.maxX - size.width : bounds.minX
        s.place(at: CGPoint(x: x, y: bounds.midY - size.height / 2), proposal: ProposedViewSize(width: w, height: nil))
    }
}

/// 會換行的橫排（.row、.tags、.fpills）：gap 是項目之間的距離，橫的直的相同
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// 列和列之間的距離（row-gap）；沒給就和 spacing 一樣
    var lineSpacing: CGFloat? = nil
    var alignment: Alignment = .leading
    /// 同一列的項目對齊中線（align-items: center）
    var centered = true
    /// 同一列的項目對齊下緣（align-items: flex-end）
    var bottom = false
    /// 同一列的項目拉成和最高的那一項一樣高（align-items: stretch，flex 沒寫 align-items 時的預設）。裡面的東西要肯長高（見 stretchY）
    var stretch = false
    /// justify-content: space-between：同一列有兩個以上的項目時，多出來的寬度平均放在項目之間
    var between = false
    /// 每個項目 flex: 1：同一列的項目平分整列的寬度（一個項目自己一列就佔滿）。換不換列看的是每個項目縮到最窄有多寬，和網頁相同
    var fill = false
    /// 最後一個項目靠右（margin-left: auto）
    var pushLast = false
    /// 配合 fill：不換列，全部排在同一列（放不下就超出去，.subtabs 這種沒有 flex-wrap 的）
    var oneRow = false
    /// 寬度只到內容那麼寬（行內的 span），不佔滿整列
    var hug = false

    /// lead：這一項和同一列前一項之間的距離（列首是 0）。adv：這一項在列裡佔多寬——有給實際寬度（exactWidth）就用它，沒有就是量出來的寬度
    private typealias Item = (index: Int, size: CGSize, lead: CGFloat, adv: CGFloat, tail: CGFloat)
    private typealias Row = (items: [Item], width: CGFloat, height: CGFloat)

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        if fill { return filled(width, subviews) }
        var out: [Row] = []
        var cur: [Item] = [], x: CGFloat = 0, h: CGFloat = 0
        var space: CGFloat = 0                                                                              // 前一項後面的空白（spaceAfter）
        var loose = 0                                                                                       // 這一列有幾項的寬度是量出來的
        for (i, s) in subviews.enumerated() {
            var sz = s.sizeThatFits(.unspecified)
            if sz.width > width { sz = s.sizeThatFits(ProposedViewSize(width: width, height: nil)) }          // 比一整列還寬的（很長的文字）：讓它在這個寬度裡換行
            let exact = s[ExactWidthKey.self]
            let adv = exact.map { min($0, sz.width) } ?? sz.width
            // 放不放得下：網頁是「加起來超過就換列」。量出來的寬度每一項最多多算 1/3 點（進位到整數像素），所以每有一項這種的就多容許 1/8 點；
            // 全部都是實際寬度時幾乎不容許。（原本一律容許半點：網頁只超過 0.3px 就換列的地方，這裡會留在同一列）
            let slack = 0.02 + 0.125 * CGFloat(loose + (exact == nil ? 1 : 0))
            if !cur.isEmpty, x + spacing + space + adv > width + slack { out.append((cur, x, h)); cur = []; x = 0; h = 0; loose = 0 }
            let lead = cur.isEmpty ? 0 : spacing + space
            x += lead + adv; h = max(h, sz.height)
            space = s[SpaceAfterKey.self]
            cur.append((i, sz, lead, adv, space))
            if exact == nil { loose += 1 }
        }
        if !cur.isEmpty { out.append((cur, x, h)) }
        return out
    }
    /// flex: 1 的排法：先照「縮到最窄」的寬度決定哪幾個同一列，再把這一列平分；有人縮不到平分的寬度，就先拿自己要的，其餘的再平分
    private func filled(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var groups: [[(index: Int, least: CGFloat)]] = [], cur: [(index: Int, least: CGFloat)] = [], used: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let least = min(width, s.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width)
            if !oneRow, !cur.isEmpty, used + spacing + least > width + 0.5 { groups.append(cur); cur = []; used = 0 }
            used += (cur.isEmpty ? 0 : spacing) + least
            cur.append((i, least))
        }
        if !cur.isEmpty { groups.append(cur) }
        return groups.map { g in
            let room = width - spacing * CGFloat(g.count - 1)
            var w = g.map { $0.least }, fixed = g.map { _ in false }
            for _ in g.indices {
                var taken: CGFloat = 0, free = 0
                for k in g.indices { if fixed[k] { taken += w[k] } else { free += 1 } }
                guard free > 0 else { break }
                let share = (room - taken) / CGFloat(free)
                var again = false
                for k in g.indices where !fixed[k] {
                    if g[k].least > share + 0.5 { w[k] = g[k].least; fixed[k] = true; again = true } else { w[k] = share }
                }
                if !again { break }
            }
            var items: [Item] = [], h: CGFloat = 0
            for (k, it) in g.enumerated() {
                let height = subviews[it.index].sizeThatFits(ProposedViewSize(width: w[k], height: nil)).height
                items.append((it.index, CGSize(width: w[k], height: height), k == 0 ? 0 : spacing, w[k], 0)); h = max(h, height)
            }
            return (items, width, h)
        }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 10_000
        let r = rows(width, subviews)
        let height = r.reduce(0) { $0 + $1.height } + (lineSpacing ?? spacing) * CGFloat(max(0, r.count - 1))
        let widest = r.map { $0.width }.max() ?? 0
        if proposal.width == 0 { return CGSize(width: widest, height: height) }      // 量「最窄可以多窄」：最寬的那一項（表格分欄寬的時候用）
        // hug：排成一列放得下時，寬度只到內容；放不下換了列，就是給它的整個寬度（網頁上被擠窄的 flex 項目也是這樣：寬度是剩下的空間，不是最長那一行的寬度）
        return CGSize(width: hug ? (r.count > 1 ? width : min(width, widest)) : (proposal.width ?? widest), height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let spread = between && row.items.count > 1
            var x = bounds.minX + (spread || fill ? 0 : alignment == .center ? (bounds.width - row.width) / 2 : alignment == .trailing ? bounds.width - row.width : 0)
            let more = spread ? max(0, bounds.width - row.width) / CGFloat(row.items.count - 1) : 0          // space-between：多出來的寬度平均放在項目之間
            for item in row.items {
                let size = item.size
                if item.index != row.items[0].index { x += item.lead + more }
                if pushLast && item.index == subviews.count - 1 { x = max(x, bounds.maxX - size.width) }
                let dy = stretch ? 0 : bottom ? row.height - size.height : centered ? (row.height - size.height) / 2 : 0
                // 給它的寬度：自己的寬度；同一列後面還有東西時，加上它後面的空白（行內連結的詞會伸展過去，底線才連得起來；一般的字不會伸展，沒有影響）
                let last = item.index == row.items[row.items.count - 1].index
                subviews[item.index].place(at: CGPoint(x: x, y: y + dy), proposal: ProposedViewSize(width: size.width + (last ? 0 : item.tail), height: stretch ? row.height : size.height))
                x += item.adv
            }
            y += row.height + (lineSpacing ?? spacing)
        }
    }
}

/// 捲動區（一頁、彈窗）放進環境的動作：把某一個東西整個捲到看得到的地方，已經看得到就不動。
/// 多行輸入框用：點進去的時候系統只把游標那一行捲出來，鍵盤開著時第二行還在鍵盤或彈窗下緣的下面，打到第二行就看不到自己打的字
private struct RevealKey: EnvironmentKey { static let defaultValue: ((AnyHashable) -> Void)? = nil }
extension EnvironmentValues {
    var reveal: ((AnyHashable) -> Void)? { get { self[RevealKey.self] } set { self[RevealKey.self] = newValue } }
}
extension View {
    /// 接在 ScrollView 後面：裡面的多行輸入框可以要求把自己捲到看得到
    func revealing(_ proxy: ScrollViewProxy) -> some View {
        let go: ((AnyHashable) -> Void)? = { id in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: nil) } }
        return environment(\.reveal, go)
    }
}

/// .page：一頁的捲動容器。米白底，padding 20 14；最下面多留一段，內容不會被底部選單遮住。裡面的區塊自己用 mb() 留白
struct PageScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, Fomo.gutter).padding(.top, 20).padding(.bottom, 50)             // 網頁是 110，其中 60 被固定在底部的選單蓋住
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .revealing(proxy)
        }
        .background(Fomo.bg)
        .scrollDismissesKeyboard(.interactively)
    }
}
/// .stack：直排，區塊之間 18
struct Stack<Content: View>: View {
    var spacing: CGFloat = 18
    @ViewBuilder let content: () -> Content
    var body: some View { VStack(alignment: .leading, spacing: spacing) { content() }.block() }
}
/// .crumb：內頁最上面那一行（找比賽 ／ 比賽名稱）。前面那一段可以點，回上一層
struct Crumb: View {
    let parent: String
    var current: String = ""
    let back: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Button(action: back) { Text(parent).css(13, 800).underline() }.buttonStyle(.plain)
            if !current.isEmpty { Text(F("　／　{0}", current)).css(13, color: Fomo.muted).lineLimit(2) }
        }
        .block().mb(14)
    }
}

// MARK: - 彈窗（.overlay、.modal）

/// 網頁的彈窗：整個畫面蓋一層半透明的深色，下面浮一個白底、深色 3px 框、黃色位移陰影的框；右上角是圓形的 ×。點外面或按 × 關閉。
/// footer 是固定在框底的一列（送出前確認的那兩顆按鈕，內容捲到哪裡都按得到）
struct ModalFrame<Head: View, Content: View, Footer: View>: View {
    @EnvironmentObject var app: AppState
    let close: () -> Void
    @ViewBuilder let head: () -> Head
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color(hex: 0x1D160E, alpha: Double(0x88) / 255).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: close)
                    .accessibilityLabel(Text(L("關閉"))).accessibilityAddTraits(.isButton)
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .top, spacing: 15) {
                                    head().block()
                                    Button(action: close) {
                                        Text("×").font(.px(22)).foregroundStyle(Fomo.ink).frame(width: 44, height: 44).background(Fomo.greyBg).clipShape(Circle())
                                    }
                                    .buttonStyle(.plain).accessibilityLabel(Text(L("關閉")))
                                }
                                .mb(14)
                                content()
                            }
                            .padding(.horizontal, 18 + 3).padding(.top, 18 + 3).padding(.bottom, Footer.self != EmptyView.self ? 0 : 18 + 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .revealing(proxy)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    if Footer.self != EmptyView.self {
                        footer().block().padding(.top, 12).ruleTop(Fomo.line, Fomo.thin).padding(.horizontal, 18 + 3).padding(.bottom, 18 + 3).background(Fomo.card)
                    }
                }
                .frame(maxHeight: geo.size.height * 0.88)
                .fixedSize(horizontal: false, vertical: true)
                .background(Fomo.card)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .background { RoundedRectangle(cornerRadius: 20).fill(Fomo.yellow).offset(x: 4, y: 5) }
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Fomo.ink, lineWidth: 3) }
                .padding(10)
                if let t = app.toast { ToastView(toast: t).padding(.bottom, 84).onTapGesture { app.toast = nil } }      // 彈窗開著的時候，提示訊息要畫在彈窗上面
            }
        }
        .tint(Fomo.ink)
        .environment(\.openURL, OpenURLAction { url in
            guard let link = AppLinks.link(url) else { return .systemAction }
            close(); Task { await app.open(link: link) }
            return .handled
        })
        .animation(.default, value: app.toast)
    }
}
extension View {
    /// 開一個網頁樣式的彈窗（Modal.vue）。title 是左上角的標題
    func fomoModal<Content: View>(isPresented: Binding<Bool>, title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        fullScreenCover(isPresented: isPresented) {
            ModalFrame(close: { isPresented.wrappedValue = false }, head: { H2(title) }, content: content, footer: { EmptyView() })
                .presentationBackground(.clear)
        }
        .transaction { $0.disablesAnimations = true }
    }
    /// 依一筆資料開彈窗（資料變成 nil 就關掉）；標題的位置放自己的內容
    func fomoModal<Item: Identifiable, Head: View, Content: View>(item: Binding<Item?>, @ViewBuilder head: @escaping (Item) -> Head, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        fomoModal(item: item, head: head, content: content, footer: { _ in EmptyView() })
    }
    /// 同上，框底多一列固定的按鈕
    func fomoModal<Item: Identifiable, Head: View, Content: View, Footer: View>(item: Binding<Item?>, @ViewBuilder head: @escaping (Item) -> Head, @ViewBuilder content: @escaping (Item) -> Content,
                                                                                @ViewBuilder footer: @escaping (Item) -> Footer) -> some View {
        fullScreenCover(item: item) { value in
            ModalFrame(close: { item.wrappedValue = nil }, head: { head(value) }, content: { content(value) }, footer: { footer(value) })
                .presentationBackground(.clear)
        }
        .transaction { $0.disablesAnimations = true }
    }
}

// MARK: - 提示訊息與語言切換

/// .toast：畫面下方（底部選單上面）跳出來的一行訊息，深色底白字；成功是綠底、失敗是紅底。3.5 秒後自己消失
struct ToastView: View {
    let toast: Toast
    var body: some View {
        Para(toast.message, 14, 700, color: .white).multilineTextAlignment(.leading)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background {
                RoundedRectangle(cornerRadius: 13).fill(Fomo.yellow).offset(x: 4, y: 5)
                RoundedRectangle(cornerRadius: 13).fill(toast.kind == .error ? Fomo.red : toast.kind == .success ? Fomo.green : Fomo.ink)
            }
            .padding(.horizontal, 20)
            .accessibilityAddTraits(.isStaticText).accessibilityIdentifier("toast")
    }
}

/// 語言切換（LangSwitch.vue）：每個選項用那個語言自己的寫法，不論現在是哪一種語言都看得懂。按下去整個畫面用新的語言重畫；登入中會把選擇存進帳號
struct LangSwitch: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Segment(options: I18n.locales.map { (value: $0.code, label: $0.label) }, selection: Binding(get: { app.lang }, set: { app.setLanguage($0) }), minWidth: 84)
            .accessibilityElement(children: .contain).accessibilityLabel(Text("語言 / Language"))          // 兩種語言並列，不經過字典
    }
}

/// 鍵盤有沒有開著：開著的時候把底部選單收起來（網頁上鍵盤會蓋住底部選單）
final class KeyboardWatcher: ObservableObject {
    @Published var up = false
    private var tokens: [NSObjectProtocol] = []
    init() {
        let nc = NotificationCenter.default
        // 通知可能在 SwiftUI 更新畫面的途中送到（輸入框拿到游標的那一刻），所以晚一拍再改，不在更新途中改 @Published 的資料
        tokens.append(nc.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.async { [weak self] in self?.up = true } })
        tokens.append(nc.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.async { [weak self] in self?.up = false } })
    }
    deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
}
