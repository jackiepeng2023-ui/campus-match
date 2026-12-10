import SwiftUI

// Fomo鬆 的樣式：米白底、深色粗框、黃色位移陰影、橘色主要按鈕。配色與網頁 style.css 的變數同名、同值；
// 操作慣例依 iOS（底部分頁列、返回手勢、可點的東西至少 44 點高）。只有淺色一種外觀，和網頁相同。

enum Fomo {
    static let bg = Color(hex: 0xFFF9EF), paper = Color(hex: 0xFFFEFA), card = Color.white
    static let ink = Color(hex: 0x26211E), muted = Color(hex: 0x6F5F52), faint = Color(hex: 0xA89A8D)
    static let line = Color(hex: 0xE9D9C7), lineStrong = Color(hex: 0xD9C8B6)
    static let orange = Color(hex: 0xFF642D), orangeDark = Color(hex: 0xB8400F), yellow = Color(hex: 0xFFD447)
    static let cream = Color(hex: 0xFFF1DC), peach = Color(hex: 0xFFE3CF)
    static let greenBg = Color(hex: 0xE1F3DC), green = Color(hex: 0x256B2C), blueBg = Color(hex: 0xDCEBFF), blue = Color(hex: 0x1F4F94)
    static let redBg = Color(hex: 0xFFE3DF), red = Color(hex: 0xB3261E), purpleBg = Color(hex: 0xECE6FF), purple = Color(hex: 0x4B3A9B)
    static let greyBg = Color(hex: 0xF3EEE8), greyText = Color(hex: 0x6B5A4E)
}
extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

/// 介面文字一律經過 L()（見 Models.swift）；T("找比賽") 是 Text(L("找比賽")) 的簡寫
func T(_ zh: String) -> Text { Text(L(zh)) }

// MARK: - 卡片

/// 卡片：白底、深色 2 點框、圓角 20、黃色位移陰影；soft 是淡框、沒有陰影的那一種
struct CardModifier: ViewModifier {
    var soft = false
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if soft { RoundedRectangle(cornerRadius: 16).fill(Fomo.card) }
                else {
                    RoundedRectangle(cornerRadius: 20).fill(Fomo.yellow).offset(x: 5, y: 6)
                    RoundedRectangle(cornerRadius: 20).fill(Fomo.card)
                }
            }
            .overlay { RoundedRectangle(cornerRadius: soft ? 16 : 20).stroke(soft ? Fomo.line : Fomo.ink, lineWidth: soft ? 1.5 : 2) }
            .padding(.trailing, soft ? 0 : 5)
            .padding(.bottom, soft ? 0 : 6)
    }
}
extension View {
    func card(padding: CGFloat = 18) -> some View { modifier(CardModifier(soft: false, padding: padding)) }
    func softCard(padding: CGFloat = 16) -> some View { modifier(CardModifier(soft: true, padding: padding)) }
    /// 整頁的底色與左右留白
    func pageBackground() -> some View { background(Fomo.bg) }
}

// MARK: - 按鈕

/// 按鈕：圓角 13、深色 2 點框、黃色位移陰影；按下去會往陰影的方向移
struct FomoButtonStyle: ButtonStyle {
    enum Kind { case primary, white, danger, ghost }
    var kind: Kind = .primary
    var small = false
    var block = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shadow: CGSize = kind == .ghost ? .zero : small ? CGSize(width: 2, height: 2) : CGSize(width: 3, height: 4)
        return configuration.label
            .font((small ? Font.footnote : Font.subheadline).weight(.heavy))
            .foregroundStyle(kind == .danger ? Fomo.red : Fomo.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, kind == .ghost ? 8 : small ? 13 : 17)
            .padding(.vertical, small ? 6 : 9)
            .frame(maxWidth: block ? .infinity : nil, minHeight: 44)
            .background {
                if kind != .ghost {
                    RoundedRectangle(cornerRadius: 13).fill(kind == .danger ? Fomo.redBg : Fomo.yellow)
                        .offset(x: pressed ? 1 : shadow.width, y: pressed ? 1 : shadow.height)
                    RoundedRectangle(cornerRadius: 13).fill(kind == .primary ? Fomo.orange : Fomo.card)
                }
            }
            .overlay { if kind != .ghost { RoundedRectangle(cornerRadius: 13).stroke(kind == .danger ? Fomo.red : Fomo.ink, lineWidth: 2) } }
            .offset(x: pressed && kind != .ghost ? 2 : 0, y: pressed && kind != .ghost ? 3 : 0)
            .opacity(enabled ? 1 : 0.45)
            .padding(.trailing, shadow.width)
            .padding(.bottom, shadow.height)
            .contentShape(Rectangle())
    }
}
extension ButtonStyle where Self == FomoButtonStyle {
    /// 橘色主要按鈕
    static var fomo: FomoButtonStyle { FomoButtonStyle() }
    static func fomo(_ kind: FomoButtonStyle.Kind, small: Bool = false, block: Bool = false) -> FomoButtonStyle { FomoButtonStyle(kind: kind, small: small, block: block) }
}

// MARK: - 標籤、篩選鈕、分段

/// 標籤：圓角膠囊，底色分幾種。required 會在後面加一個紅色的「必」
struct Tag: View {
    enum Tone { case cream, yellow, green, blue, red, purple, grey, peach, line }
    let text: String
    var tone: Tone = .cream
    var mark: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            Text(text)
            if let m = mark { Text(m).font(.caption2.weight(.heavy)).foregroundStyle(Fomo.red) }
        }
        .font(.caption.weight(.heavy))
        .foregroundStyle(tone == .grey ? Fomo.greyText : Fomo.ink)
        .padding(.horizontal, 11).padding(.vertical, 4)
        .background(fill)
        .clipShape(Capsule())
        .overlay { if tone == .line { Capsule().stroke(Fomo.line, lineWidth: 1.5) } }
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
/// 隊伍狀態的標籤底色
func statusTone(_ status: String) -> Tag.Tone {
    switch status {
    case "OPEN": return .peach
    case "FORMED", "IN_PROGRESS": return .green
    default: return .grey
    }
}

/// 篩選鈕：選到的是黃底深色框
struct FilterPill: View {
    let text: String
    let on: Bool
    var badge: Int = 0
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(text).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                if badge > 0 { CountBadge(count: badge) }
            }
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(on ? Fomo.yellow : Fomo.card)
            .clipShape(Capsule())
            .overlay { Capsule().stroke(on ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 分段切換（找隊伍／找同學、履歷總覽／編輯履歷／成長方向）
struct SegmentBar<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { o in
                Button(action: { selection = o.value }) {
                    Text(o.label).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if selection == o.value { RoundedRectangle(cornerRadius: 12).fill(Fomo.orange) } }
                        .overlay { if selection == o.value { RoundedRectangle(cornerRadius: 12).stroke(Fomo.ink, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o.value ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Fomo.cream)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(Fomo.line, lineWidth: 1.5) }
    }
}

/// 未讀數的小圓點
struct CountBadge: View {
    let count: Int
    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.caption2.weight(.black)).foregroundStyle(Fomo.ink)
            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
            .background(Fomo.orange).clipShape(Capsule())
    }
}

// MARK: - 文字與區塊

/// 每一頁最上面的大標題與一句說明；右邊可以放松鼠
struct PageHeader<Accessory: View>: View {
    let title: String
    let lead: String
    @ViewBuilder let accessory: () -> Accessory
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.largeTitle.weight(.black)).foregroundStyle(Fomo.ink)
                Text(lead).font(.subheadline).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            accessory()
        }
    }
}
extension PageHeader where Accessory == EmptyView {
    init(title: String, lead: String) { self.init(title: title, lead: lead) { EmptyView() } }
}

/// 提示條：左邊一條橘線、淺橘底
struct Hintbar: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Fomo.cream)
            .overlay(alignment: .leading) { Rectangle().fill(Fomo.orange).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

/// 沒有資料時的畫面：松鼠、一句粗體、一句說明、可以放按鈕
struct EmptyState<Actions: View>: View {
    let title: String
    var note: String = ""
    var pose: Squirrel.Pose? = .stand
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(spacing: 8) {
            if let p = pose { Squirrel(pose: p, size: 120) }
            Text(title).font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink).multilineTextAlignment(.center)
            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(Fomo.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            actions()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}
extension EmptyState where Actions == EmptyView {
    init(title: String, note: String = "", pose: Squirrel.Pose? = .stand) { self.init(title: title, note: note, pose: pose) { EmptyView() } }
}

/// 載入中
struct LoadingRow: View {
    var body: some View {
        HStack(spacing: 8) { ProgressView(); T("載入中…").font(.subheadline).foregroundStyle(Fomo.muted) }
            .frame(maxWidth: .infinity).padding(.vertical, 30)
    }
}

/// 小方塊的數字（報名截止、每隊人數、指導老師）
struct Tile: View {
    let key: String
    let value: String
    var note: String = ""
    var urgent = false
    var body: some View {
        VStack(spacing: 2) {
            Text(key).font(.caption).foregroundStyle(Fomo.muted)
            Text(value).font(.title3.weight(.black)).foregroundStyle(Fomo.ink).lineLimit(1).minimumScaleFactor(0.6)
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(urgent ? Fomo.orangeDark : Fomo.ink).fontWeight(urgent ? .heavy : .regular).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 8)
        .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// 履歷與設定頁的小節標題：橘色字、下面一條線
struct SectionTitle: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.subheadline.weight(.black)).foregroundStyle(Fomo.orangeDark)
            Rectangle().fill(Fomo.orange.opacity(0.55)).frame(height: 1.5)
        }
    }
}

/// 輸入框：白底、淡框、圓角 12
struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.body).foregroundStyle(Fomo.ink)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Fomo.lineStrong, lineWidth: 1.5) }
    }
}
extension View { func fieldBox() -> some View { modifier(FieldBox()) } }

/// 有標題的一欄輸入
struct LabeledField<Content: View>: View {
    let label: String
    var hint: String = ""
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink)
            content()
            if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// MARK: - 頭像與松鼠

/// 品牌松鼠圖（圖檔由同學提供）。都是裝飾用，不帶替代文字。
/// stand：去背站姿。head、wink：去背半身，放進圓框。phone、cheer：方形貼圖，用圓框顯示。size 是高度，圓形的就是直徑。
struct Squirrel: View {
    enum Pose: String { case stand, head, wink, phone, cheer }
    var pose: Pose = .stand
    var size: CGFloat = 110
    var body: some View {
        Group {
            switch pose {
            case .stand:
                Image("squirrel-stand").resizable().scaledToFit().frame(height: size)
            case .head, .wink:
                Image(pose == .head ? "squirrel-head" : "squirrel-wink").resizable().scaledToFill()
                    .frame(width: size, height: size).background(Fomo.card).clipShape(Circle())
                    .overlay { Circle().stroke(Fomo.ink, lineWidth: 2) }
            case .phone, .cheer:
                Image(pose == .phone ? "sticker-phone" : "sticker-cheer").resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(Circle())
                    .overlay { Circle().stroke(Fomo.ink, lineWidth: 2) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 頭像：選了松鼠就顯示那一張，沒選用姓名的第一個字。不開放上傳照片。
struct AvatarView: View {
    let name: String?
    var avatar: String? = nil
    var size: CGFloat = 44
    /// ring：圓形、淡框（對話列表）；否則是圓角方塊、深色框（履歷）
    var ring = false
    private static let images = ["head": "squirrel-head", "wink": "squirrel-wink", "phone": "sticker-phone", "cheer": "sticker-cheer"]
    var body: some View {
        Group {
            if let a = avatar, let image = AvatarView.images[a] {
                Image(image).resizable().scaledToFill().frame(width: size, height: size)
            } else {
                Text(Fmt.initial(name)).font(.system(size: size * 0.4, weight: .black)).foregroundStyle(Fomo.ink).frame(width: size, height: size)
            }
        }
        .background(ring ? Fomo.peach : Fomo.cream)
        .clipShape(RoundedRectangle(cornerRadius: ring ? size / 2 : size * 0.32))
        .overlay { RoundedRectangle(cornerRadius: ring ? size / 2 : size * 0.32).stroke(Fomo.ink, lineWidth: ring ? 1.5 : 2) }
        .accessibilityHidden(true)
    }
}

/// 隊伍群組的頭像：黃底、兩個人的圖示
struct TeamAvatar: View {
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "person.2").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Fomo.ink)
            .frame(width: size, height: size).background(Fomo.yellow).clipShape(Circle())
            .overlay { Circle().stroke(Fomo.ink, lineWidth: 1.5) }
            .accessibilityHidden(true)
    }
}

// MARK: - 排版

/// 簡單的流式排版（標籤、篩選鈕換行用）
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

/// 一頁的捲動容器：米白底、左右 16 點、區塊之間 18 點
struct PageScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content() }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Fomo.bg)
        .scrollDismissesKeyboard(.immediately)
    }
}

/// 畫面上方跳出來的一行訊息（成功、失敗、新通知），3.5 秒後自己消失
struct ToastView: View {
    let toast: Toast
    var body: some View {
        Text(toast.message).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(toast.kind == .error ? Fomo.redBg : toast.kind == .success ? Fomo.greenBg : Fomo.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(toast.kind == .error ? Fomo.red : Fomo.ink, lineWidth: 2) }
            .padding(.horizontal, 16)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// 語言切換：每個選項用那個語言自己的寫法，不論現在是哪一種語言都看得懂。按下去整個畫面用新的語言重畫；登入中會把選擇存進帳號
struct LangSwitch: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        SegmentBar(options: I18n.locales.map { (value: $0.code, label: $0.label) }, selection: Binding(get: { app.lang }, set: { app.setLanguage($0) }))
            .accessibilityElement(children: .contain).accessibilityLabel(Text("語言 / Language"))          // 兩種語言並列，不經過字典
    }
}
