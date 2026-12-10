// 型別檢查用的 UIKit 介面樁：只宣告 App 用到的符號，沒有任何實作。
// 用途見 ios/Checks/README.md。這不是 UIKit，也不能用來執行 App。
@_exported import Foundation

public final class UIColor: @unchecked Sendable {
    public static let systemFill = UIColor(), secondarySystemFill = UIColor(), tertiarySystemFill = UIColor()
    public static let systemBackground = UIColor(), secondarySystemBackground = UIColor(), tertiarySystemBackground = UIColor()
    public static let systemGroupedBackground = UIColor(), secondarySystemGroupedBackground = UIColor()
    public static let systemGray = UIColor(), systemGray2 = UIColor(), systemGray3 = UIColor(), systemGray4 = UIColor(), systemGray5 = UIColor(), systemGray6 = UIColor()
    public static let label = UIColor(), secondaryLabel = UIColor(), separator = UIColor()
    public init() {}
}
public final class UIPasteboard { nonisolated(unsafe) public static let general = UIPasteboard(); public var string: String? }
public enum UIKeyboardType { case `default`, asciiCapable, numbersAndPunctuation, URL, numberPad, phonePad, emailAddress, decimalPad }
@MainActor public final class UIApplication {
    public static let shared = UIApplication()
    public func registerForRemoteNotifications() {}
    public var connectedScenes: Set<UIScene> { [] }
}
// 以下是畫面快照工具（DevShots.swift）用到的部分
@MainActor open class UIResponder: Hashable {
    public init() {}
    nonisolated public static func == (a: UIResponder, b: UIResponder) -> Bool { a === b }
    nonisolated public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
@MainActor open class UIScene: UIResponder {}
@MainActor open class UIWindowScene: UIScene { public var windows: [UIWindow] { [] } }
@MainActor open class UIView: UIResponder {
    public var subviews: [UIView] { [] }
    public var bounds = CGRect.zero, frame = CGRect.zero
    public var isHidden = false
    public func drawHierarchy(in rect: CGRect, afterScreenUpdates afterUpdates: Bool) -> Bool { true }
}
@MainActor open class UIWindow: UIView { public var isKeyWindow: Bool { false }; public var rootViewController: UIViewController? }
@MainActor open class UIViewController: UIResponder {
    public var view: UIView! { nil }
    public var presentedViewController: UIViewController? { nil }
    public var isBeingPresented: Bool { false }
    public var isBeingDismissed: Bool { false }
    public func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {}
}
public struct UIEdgeInsets: Sendable { public var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0; public init() {} }
@MainActor open class UIScrollView: UIView {
    public var contentOffset = CGPoint.zero, contentSize = CGSize.zero
    public var adjustedContentInset: UIEdgeInsets { UIEdgeInsets() }
    public func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {}
}
public final class UIImage { public init() {}; public func pngData() -> Data? { nil } }
public final class UIGraphicsImageRendererFormat { public var scale: CGFloat = 1; public init() {} }
public final class UIGraphicsImageRendererContext {}
public final class UIGraphicsImageRenderer {
    public init(bounds: CGRect, format: UIGraphicsImageRendererFormat) {}
    public func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage { UIImage() }
}
public struct UITextContentType: Hashable, Sendable {
    public static let username = UITextContentType(), password = UITextContentType(), newPassword = UITextContentType(), name = UITextContentType(), emailAddress = UITextContentType(), oneTimeCode = UITextContentType()
}

// 以下是網頁樣式的畫面（Theme.swift、RootTabView.swift）用到的部分：字體、鍵盤通知
public final class UIFontDescriptor: @unchecked Sendable {
    public struct AttributeName: Hashable, Sendable { public static let name = AttributeName(), cascadeList = AttributeName(), featureSettings = AttributeName(); let id = UUID() }
    public init(fontAttributes attributes: [AttributeName: Any] = [:]) {}
    public func addingAttributes(_ attributes: [AttributeName: Any] = [:]) -> UIFontDescriptor { self }
}
public final class UIFont: @unchecked Sendable {
    public struct Weight: Hashable, Sendable { public static let regular = Weight(), semibold = Weight(), bold = Weight(); let id = UUID() }
    public init(descriptor: UIFontDescriptor, size pointSize: CGFloat) {}
    public static func monospacedSystemFont(ofSize size: CGFloat, weight: Weight) -> UIFont { UIFont(descriptor: UIFontDescriptor(), size: size) }
    public var fontDescriptor: UIFontDescriptor { UIFontDescriptor() }
    public var lineHeight: CGFloat { 0 }
    public var ascender: CGFloat { 0 }
    public var descender: CGFloat { 0 }
    public var leading: CGFloat { 0 }
    public var pointSize: CGFloat { 0 }
    public var fontName: String { "" }
}
/// 真的 SDK 裡 UIFont 可以直接轉成 CTFont（toll-free bridging）
public typealias CTFont = UIFont
/// CoreText 的 OpenType 功能鍵（真的 SDK 裡是 CFString）
public let kCTFontOpenTypeFeatureTag = "CTFeatureOpenTypeTag", kCTFontOpenTypeFeatureValue = "CTFeatureOpenTypeValue"
public let kCTFontFeatureTypeSelectorsKey = "CTFeatureTypeSelectors"
public func CTFontCopyFeatures(_ font: CTFont) -> NSArray? { nil }
public extension NSAttributedString.Key { static let font = NSAttributedString.Key(rawValue: "NSFont") }
public extension NSString { func size(withAttributes attrs: [NSAttributedString.Key: Any]? = nil) -> CGSize { .zero } }
public final class UIFontMetrics: @unchecked Sendable {
    public static let `default` = UIFontMetrics()
    public func scaledFont(for font: UIFont) -> UIFont { font }
    public func scaledValue(for value: CGFloat) -> CGFloat { value }
}
public extension UIResponder {
    nonisolated static var keyboardWillShowNotification: Notification.Name { Notification.Name("UIKeyboardWillShowNotification") }
    nonisolated static var keyboardWillHideNotification: Notification.Name { Notification.Name("UIKeyboardWillHideNotification") }
}
public extension UIScrollView {
    var adjustedContentInsetTop: CGFloat { 0 }
}
public extension UIView {
    var window: UIWindow? { nil }
    func convert(_ rect: CGRect, to view: UIView?) -> CGRect { rect }
    var superview: UIView? { nil }
    func layoutIfNeeded() {}
    func sizeThatFits(_ size: CGSize) -> CGSize { size }
}
public extension UIWindow { var safeAreaInsets: UIEdgeInsets { UIEdgeInsets() } }
@MainActor public final class UIDevice { public static let current = UIDevice(); public var systemName: String { "" }; public var systemVersion: String { "" }; public var name: String { "" } }
public struct UIContentSizeCategory: RawRepresentable, Hashable, Sendable { public var rawValue: String; public init(rawValue: String) { self.rawValue = rawValue } }
public final class UITraitCollection: @unchecked Sendable {
    nonisolated(unsafe) public static var current = UITraitCollection()
    public var displayScale: CGFloat { 2 }
    public var preferredContentSizeCategory: UIContentSizeCategory { UIContentSizeCategory(rawValue: "") }
    public init() {}
}
