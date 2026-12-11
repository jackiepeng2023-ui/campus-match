@_exported import Foundation          // 和 Apple 的 XCTest 一樣：匯入 XCTest 就連 Foundation 一起

// 介面樁：XCTest 裡 UI 測試（XCUITest）用到的那一小部分，只有宣告、沒有實作。
// 給 ios/Checks/typecheck.sh 在沒有 Xcode 的環境檢查 ios/CampusMatchUITests/ 的型別用；真正執行要在 Xcode 裡。
// 和 Apple 的宣告一樣，會碰畫面的型別標成 @MainActor。

#if !canImport(CoreGraphics)
/// Linux 的 Foundation 沒有 CGVector
public struct CGVector: Sendable {
    public var dx: CGFloat, dy: CGFloat
    public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
}
#endif

open class XCTestCase {
    public init() {}
    public var continueAfterFailure = true
    open func setUpWithError() throws {}
    open func tearDownWithError() throws {}
    public func add(_ attachment: XCTAttachment) {}
}

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {}
public func XCTAssertTrue(_ expression: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {}

public final class XCTAttachment {
    public enum Lifetime { case keepAlways, deleteOnSuccess }
    public var name: String?
    public var lifetime: Lifetime = .deleteOnSuccess
    public init(screenshot: XCUIScreenshot) {}
    public init(string: String) {}
}

public final class XCUIScreenshot {
    public var pngRepresentation: Data { Data() }
}

@MainActor public final class XCUIScreen {
    public static var main: XCUIScreen { XCUIScreen() }
    public func screenshot() -> XCUIScreenshot { XCUIScreenshot() }
}

public struct XCUIGestureVelocity: Sendable {
    public static let `default` = XCUIGestureVelocity()
    public static let slow = XCUIGestureVelocity()
    public static let fast = XCUIGestureVelocity()
}

@MainActor public final class XCUICoordinate {
    public func withOffset(_ offset: CGVector) -> XCUICoordinate { self }
    public func tap() {}
    public func press(forDuration duration: TimeInterval) {}
    public func press(forDuration duration: TimeInterval, thenDragTo other: XCUICoordinate) {}
    public func press(forDuration duration: TimeInterval, thenDragTo other: XCUICoordinate, withVelocity velocity: XCUIGestureVelocity, thenHoldForDuration hold: TimeInterval) {}
}

@MainActor public protocol XCUIElementTypeQueryProvider {
    var firstMatch: XCUIElement { get }
    var buttons: XCUIElementQuery { get }
    var staticTexts: XCUIElementQuery { get }
    var textFields: XCUIElementQuery { get }
    var secureTextFields: XCUIElementQuery { get }
    var textViews: XCUIElementQuery { get }
    var searchFields: XCUIElementQuery { get }
    var otherElements: XCUIElementQuery { get }
    var keyboards: XCUIElementQuery { get }
    var windows: XCUIElementQuery { get }
    var alerts: XCUIElementQuery { get }
    var scrollViews: XCUIElementQuery { get }
}

/// 一個東西某一刻的樣子（XCUIElement.snapshot()）：位置、文字、能不能按一次拿齊
@MainActor public protocol XCUIElementSnapshot {
    var identifier: String { get }
    var frame: CGRect { get }
    var value: Any? { get }
    var title: String { get }
    var label: String { get }
    var elementType: XCUIElement.ElementType { get }
    var isEnabled: Bool { get }
    var placeholderValue: String? { get }
    var isSelected: Bool { get }
    var children: [any XCUIElementSnapshot] { get }
}

@MainActor open class XCUIElement: XCUIElementTypeQueryProvider {
    public enum ElementType { case any, other, button, staticText, textField, secureTextField, textView, searchField, keyboard, window, alert, scrollView }
    init() {}
    public var exists: Bool { false }
    public var isHittable: Bool { false }
    public var isEnabled: Bool { false }
    public var isSelected: Bool { false }
    public var frame: CGRect { .zero }
    public var label: String { "" }
    public var identifier: String { "" }
    public var value: Any? { nil }
    public var placeholderValue: String? { nil }
    public var elementType: ElementType { .any }
    public var debugDescription: String { "" }
    public func waitForExistence(timeout: TimeInterval) -> Bool { false }
    public func snapshot() throws -> any XCUIElementSnapshot { throw CocoaError(.featureUnsupported) }
    public func tap() {}
    public func typeText(_ text: String) {}
    public func coordinate(withNormalizedOffset offset: CGVector) -> XCUICoordinate { XCUICoordinate() }
    public func descendants(matching type: ElementType) -> XCUIElementQuery { XCUIElementQuery() }
    public func children(matching type: ElementType) -> XCUIElementQuery { XCUIElementQuery() }
    public var firstMatch: XCUIElement { self }
    public var buttons: XCUIElementQuery { XCUIElementQuery() }
    public var staticTexts: XCUIElementQuery { XCUIElementQuery() }
    public var textFields: XCUIElementQuery { XCUIElementQuery() }
    public var secureTextFields: XCUIElementQuery { XCUIElementQuery() }
    public var textViews: XCUIElementQuery { XCUIElementQuery() }
    public var searchFields: XCUIElementQuery { XCUIElementQuery() }
    public var otherElements: XCUIElementQuery { XCUIElementQuery() }
    public var keyboards: XCUIElementQuery { XCUIElementQuery() }
    public var windows: XCUIElementQuery { XCUIElementQuery() }
    public var alerts: XCUIElementQuery { XCUIElementQuery() }
    public var scrollViews: XCUIElementQuery { XCUIElementQuery() }
}

@MainActor public final class XCUIApplication: XCUIElement {
    public enum State { case unknown, notRunning, runningBackgroundSuspended, runningBackground, runningForeground }
    public override init() {}
    public var launchArguments: [String] = []
    public var launchEnvironment: [String: String] = [:]
    public var state: State { .unknown }
    public func launch() {}
    public func activate() {}
    public func terminate() {}
}

@MainActor public final class XCUIElementQuery: XCUIElementTypeQueryProvider {
    init() {}
    public var element: XCUIElement { XCUIElement() }
    public var count: Int { 0 }
    public var allElementsBoundByIndex: [XCUIElement] { [] }
    public func element(boundBy index: Int) -> XCUIElement { XCUIElement() }
    public func matching(_ predicate: NSPredicate) -> XCUIElementQuery { self }
    public func matching(identifier: String) -> XCUIElementQuery { self }
    public func matching(_ type: XCUIElement.ElementType, identifier: String?) -> XCUIElementQuery { self }
    public func containing(_ predicate: NSPredicate) -> XCUIElementQuery { self }
    public func descendants(matching type: XCUIElement.ElementType) -> XCUIElementQuery { self }
    public subscript(key: String) -> XCUIElement { XCUIElement() }
    public var firstMatch: XCUIElement { XCUIElement() }
    public var buttons: XCUIElementQuery { self }
    public var staticTexts: XCUIElementQuery { self }
    public var textFields: XCUIElementQuery { self }
    public var secureTextFields: XCUIElementQuery { self }
    public var textViews: XCUIElementQuery { self }
    public var searchFields: XCUIElementQuery { self }
    public var otherElements: XCUIElementQuery { self }
    public var keyboards: XCUIElementQuery { self }
    public var windows: XCUIElementQuery { self }
    public var alerts: XCUIElementQuery { self }
    public var scrollViews: XCUIElementQuery { self }
}
