// 型別檢查用的 SwiftUI 介面樁（stub）：只宣告 App 用到的型別與修飾器的「簽章」，沒有任何實作。
// 目的：在沒有 Xcode 的 Linux／CI 上，用 Swift 編譯器檢查 App 自己的程式（欄位名稱、參數標籤、Optional、async/await、型別）。
// 限制：簽章依 iOS 17 SDK 的公開介面手寫，不保證與 Apple 的 SwiftUI 完全一致；通過這裡的檢查不等於 Xcode 編譯通過。
@_exported import Foundation
@_exported import UIKit

// MARK: - View 與 ViewBuilder
@MainActor @preconcurrency public protocol View {
    associatedtype Body: View
    @ViewBuilder @MainActor var body: Self.Body { get }
}
extension Never: View { public typealias Body = Never; public var body: Never { fatalError() } }
public protocol _Primitive: View where Body == Never {}
public extension _Primitive { @MainActor var body: Never { fatalError() } }

@resultBuilder public enum ViewBuilder {
    public static func buildExpression<Content: View>(_ content: Content) -> Content { content }
    public static func buildBlock() -> EmptyView { EmptyView() }
    public static func buildBlock<Content: View>(_ content: Content) -> Content { content }
    public static func buildBlock<each Content: View>(_ content: repeat each Content) -> TupleView<(repeat each Content)> { TupleView((repeat each content)) }
    public static func buildIf<Content: View>(_ content: Content?) -> Content? { content }
    public static func buildEither<T: View, F: View>(first: T) -> _ConditionalContent<T, F> { _ConditionalContent() }
    public static func buildEither<T: View, F: View>(second: F) -> _ConditionalContent<T, F> { _ConditionalContent() }
    public static func buildLimitedAvailability<Content: View>(_ content: Content) -> AnyView { AnyView() }
}
public struct EmptyView: _Primitive { public init() {} }
public struct AnyView: _Primitive { public init() {}; public init<V: View>(_ view: V) {} }
public struct TupleView<T>: _Primitive { public init(_ value: T) {} }
public struct _ConditionalContent<T: View, F: View>: _Primitive { init() {} }
extension Optional: View where Wrapped: View { public typealias Body = Never; public var body: Never { fatalError() } }
public struct _Modified: _Primitive { init() {} }

// MARK: - 資料流
public protocol DynamicProperty {}
public protocol ObservableObject: AnyObject {}
@propertyWrapper public struct Published<Value> { public var wrappedValue: Value; public init(wrappedValue: Value) { self.wrappedValue = wrappedValue } }

@propertyWrapper @dynamicMemberLookup public struct Binding<Value>: DynamicProperty {
    public var wrappedValue: Value { get { fatalError() } nonmutating set {} }
    public var projectedValue: Binding<Value> { self }
    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {}
    public init(projectedValue: Binding<Value>) {}
    public static func constant(_ value: Value) -> Binding<Value> { fatalError() }
    public subscript<Subject>(dynamicMember keyPath: WritableKeyPath<Value, Subject>) -> Binding<Subject> { fatalError() }
}
@propertyWrapper public struct State<Value>: DynamicProperty {
    public init(wrappedValue value: Value) {}
    public init(initialValue value: Value) {}
    public var wrappedValue: Value { get { fatalError() } nonmutating set {} }
    public var projectedValue: Binding<Value> { fatalError() }
}
extension State where Value: ExpressibleByNilLiteral { public init() {} }
@propertyWrapper public struct EnvironmentObject<ObjectType: ObservableObject>: DynamicProperty {
    @dynamicMemberLookup public struct Wrapper { public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, Subject>) -> Binding<Subject> { fatalError() } }
    public init() {}
    @MainActor public var wrappedValue: ObjectType { fatalError() }
    @MainActor public var projectedValue: Wrapper { fatalError() }
}
@propertyWrapper public struct StateObject<ObjectType: ObservableObject>: DynamicProperty {
    public init(wrappedValue thunk: @autoclosure @escaping () -> ObjectType) {}
    @MainActor public var wrappedValue: ObjectType { fatalError() }
    @MainActor public var projectedValue: EnvironmentObject<ObjectType>.Wrapper { fatalError() }
}
public struct DismissAction { @MainActor public func callAsFunction() {} }
public struct EnvironmentValues { public var dismiss: DismissAction { DismissAction() } }
public protocol EnvironmentKey { associatedtype Value; static var defaultValue: Value { get } }
public extension EnvironmentValues { subscript<K: EnvironmentKey>(key: K.Type) -> K.Value { get { K.defaultValue } set {} } }
@propertyWrapper public struct Environment<Value>: DynamicProperty {
    public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {}
    public var wrappedValue: Value { fatalError() }
}

// MARK: - 樣式
public protocol ShapeStyle {}
public struct HierarchicalShapeStyle: ShapeStyle {}
public struct Material: ShapeStyle {}
public struct TintShapeStyle: ShapeStyle {}
public struct Color: ShapeStyle, View, Hashable, Sendable {
    public typealias Body = Never
    @MainActor public var body: Never { fatalError() }
    public init(_ color: UIColor) {}
    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {}
    public func opacity(_ opacity: Double) -> Color { self }
    public static let red = Color(.label), orange = Color(.label), yellow = Color(.label), green = Color(.label), mint = Color(.label), teal = Color(.label), cyan = Color(.label)
    public static let blue = Color(.label), indigo = Color(.label), purple = Color(.label), pink = Color(.label), brown = Color(.label)
    public static let white = Color(.label), gray = Color(.label), black = Color(.label), clear = Color(.label)
    public static let primary = Color(.label), secondary = Color(.label), accentColor = Color(.label)
    public static func == (a: Color, b: Color) -> Bool { true }
    public func hash(into hasher: inout Hasher) {}
}
public extension ShapeStyle where Self == Color {
    static var red: Color { Color.red }; static var orange: Color { Color.orange }; static var yellow: Color { Color.yellow }; static var green: Color { Color.green }
    static var mint: Color { Color.mint }; static var teal: Color { Color.teal }; static var cyan: Color { Color.cyan }; static var blue: Color { Color.blue }
    static var indigo: Color { Color.indigo }; static var purple: Color { Color.purple }; static var pink: Color { Color.pink }; static var brown: Color { Color.brown }
    static var white: Color { Color.white }; static var gray: Color { Color.gray }; static var black: Color { Color.black }; static var clear: Color { Color.clear }
}
public extension ShapeStyle where Self == HierarchicalShapeStyle {
    static var primary: HierarchicalShapeStyle { .init() }; static var secondary: HierarchicalShapeStyle { .init() }
    static var tertiary: HierarchicalShapeStyle { .init() }; static var quaternary: HierarchicalShapeStyle { .init() }
}
public extension ShapeStyle where Self == Material {
    static var bar: Material { .init() }; static var regularMaterial: Material { .init() }; static var thinMaterial: Material { .init() }; static var ultraThinMaterial: Material { .init() }
}
public extension ShapeStyle where Self == TintShapeStyle { static var tint: TintShapeStyle { .init() } }

public struct Font: Hashable, Sendable {
    public enum Weight: Sendable { case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black }
    public enum Design: Sendable { case `default`, serif, rounded, monospaced }
    public static let largeTitle = Font(), title = Font(), title2 = Font(), title3 = Font(), headline = Font(), subheadline = Font(), body = Font(), callout = Font(), footnote = Font(), caption = Font(), caption2 = Font()
    public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font { Font() }
    public func weight(_ weight: Weight) -> Font { self }
    public func bold() -> Font { self }
    public func italic() -> Font { self }
    public func monospaced() -> Font { self }
    public func monospacedDigit() -> Font { self }
}
public struct Alignment: Sendable, Equatable {
    let id = UUID()
    public static let center = Alignment(), leading = Alignment(), trailing = Alignment(), top = Alignment(), bottom = Alignment(), topLeading = Alignment(), topTrailing = Alignment(), bottomLeading = Alignment(), bottomTrailing = Alignment() }
public struct ViewDimensions { public var width: CGFloat { 0 }; public var height: CGFloat { 0 } }
public struct HorizontalAlignment: Sendable, Equatable {
    let id = UUID()
    public static let leading = HorizontalAlignment(), center = HorizontalAlignment(), trailing = HorizontalAlignment() }
public struct VerticalAlignment: Sendable, Equatable {
    let id = UUID()
    public static let top = VerticalAlignment(), center = VerticalAlignment(), bottom = VerticalAlignment(), firstTextBaseline = VerticalAlignment(), lastTextBaseline = VerticalAlignment() }
public struct UnitPoint: Sendable { public static let center = UnitPoint(), top = UnitPoint(), bottom = UnitPoint(), leading = UnitPoint(), trailing = UnitPoint(), topLeading = UnitPoint(), topTrailing = UnitPoint(), bottomLeading = UnitPoint(), bottomTrailing = UnitPoint() }
public enum Edge: Sendable { case top, leading, bottom, trailing
    public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
        public static let top = Set(rawValue: 1), leading = Set(rawValue: 2), bottom = Set(rawValue: 4), trailing = Set(rawValue: 8)
        public static let horizontal: Set = [.leading, .trailing], vertical: Set = [.top, .bottom], all: Set = [.horizontal, .vertical] } }
public enum VerticalEdge: Sendable { case top, bottom }
public struct EdgeInsets: Sendable, Equatable {
    public var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0
    public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) { self.top = top; self.leading = leading; self.bottom = bottom; self.trailing = trailing }
    public init() {}
}
public enum Axis: Sendable { case horizontal, vertical
    public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2) } }
public enum Visibility: Sendable { case automatic, visible, hidden }
public enum TextAlignment: Sendable { case leading, center, trailing }
public enum ControlSize: Sendable { case mini, small, regular, large, extraLarge }
public struct ButtonRole: Sendable { public static let destructive = ButtonRole(), cancel = ButtonRole() }
public struct TextInputAutocapitalization: Sendable { public static let never = TextInputAutocapitalization(), words = TextInputAutocapitalization(), sentences = TextInputAutocapitalization(), characters = TextInputAutocapitalization() }
public struct SubmitTriggers: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let text = SubmitTriggers(rawValue: 1), search = SubmitTriggers(rawValue: 2) }
public struct Animation: Sendable, Equatable {
    public static let `default` = Animation(), easeInOut = Animation(), easeIn = Animation(), easeOut = Animation(), linear = Animation(), spring = Animation()
    public static func easeInOut(duration: Double) -> Animation { Animation() }
    public static func easeIn(duration: Double) -> Animation { Animation() }
    public static func easeOut(duration: Double) -> Animation { Animation() }
    public static func linear(duration: Double) -> Animation { Animation() }
    public func repeatForever(autoreverses: Bool = true) -> Animation { self }
    public func delay(_ delay: Double) -> Animation { self }
}
public func withAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result { try body() }
public enum NavigationBarItem { public enum TitleDisplayMode: Sendable { case automatic, inline, large } }
public struct ToolbarItemPlacement: Sendable { public static let automatic = ToolbarItemPlacement(), principal = ToolbarItemPlacement(), cancellationAction = ToolbarItemPlacement(), confirmationAction = ToolbarItemPlacement(), topBarLeading = ToolbarItemPlacement(), topBarTrailing = ToolbarItemPlacement(), bottomBar = ToolbarItemPlacement(), navigationBarTrailing = ToolbarItemPlacement(), navigationBarLeading = ToolbarItemPlacement() }

public protocol PrimitiveButtonStyle {}
public struct PlainButtonStyle: PrimitiveButtonStyle {}; public struct BorderedButtonStyle: PrimitiveButtonStyle {}; public struct BorderedProminentButtonStyle: PrimitiveButtonStyle {}; public struct BorderlessButtonStyle: PrimitiveButtonStyle {}
public extension PrimitiveButtonStyle where Self == PlainButtonStyle { static var plain: PlainButtonStyle { .init() } }
public extension PrimitiveButtonStyle where Self == BorderedButtonStyle { static var bordered: BorderedButtonStyle { .init() } }
public extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle { static var borderedProminent: BorderedProminentButtonStyle { .init() } }
public extension PrimitiveButtonStyle where Self == BorderlessButtonStyle { static var borderless: BorderlessButtonStyle { .init() } }
public protocol PickerStyle {}
public struct SegmentedPickerStyle: PickerStyle {}; public struct MenuPickerStyle: PickerStyle {}; public struct InlinePickerStyle: PickerStyle {}; public struct WheelPickerStyle: PickerStyle {}; public struct NavigationLinkPickerStyle: PickerStyle {}
public extension PickerStyle where Self == SegmentedPickerStyle { static var segmented: SegmentedPickerStyle { .init() } }
public extension PickerStyle where Self == MenuPickerStyle { static var menu: MenuPickerStyle { .init() } }
public extension PickerStyle where Self == InlinePickerStyle { static var inline: InlinePickerStyle { .init() } }
public extension PickerStyle where Self == WheelPickerStyle { static var wheel: WheelPickerStyle { .init() } }
public extension PickerStyle where Self == NavigationLinkPickerStyle { static var navigationLink: NavigationLinkPickerStyle { .init() } }
public protocol TextFieldStyle {}
public struct RoundedBorderTextFieldStyle: TextFieldStyle {}; public struct PlainTextFieldStyle: TextFieldStyle {}
public extension TextFieldStyle where Self == RoundedBorderTextFieldStyle { static var roundedBorder: RoundedBorderTextFieldStyle { .init() } }
public extension TextFieldStyle where Self == PlainTextFieldStyle { static var plain: PlainTextFieldStyle { .init() } }
public protocol TextSelectability {}
public struct EnabledTextSelectability: TextSelectability {}; public struct DisabledTextSelectability: TextSelectability {}
public extension TextSelectability where Self == EnabledTextSelectability { static var enabled: EnabledTextSelectability { .init() } }
public extension TextSelectability where Self == DisabledTextSelectability { static var disabled: DisabledTextSelectability { .init() } }

// MARK: - 基本元件
public struct Text: _Primitive {
    public init<S: StringProtocol>(_ content: S) {}
    public init(verbatim content: String) {}
    public func font(_ font: Font?) -> Text { self }
    public func fontWeight(_ weight: Font.Weight?) -> Text { self }
    public func bold() -> Text { self }
    public func italic() -> Text { self }
    public func monospacedDigit() -> Text { self }
    public func foregroundColor(_ color: Color?) -> Text { self }
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text { self }
    public static func + (lhs: Text, rhs: Text) -> Text { lhs }
}
public struct Image: _Primitive { public init(systemName: String) {}; public init(_ name: String) {} }
public struct Spacer: _Primitive { public init(minLength: CGFloat? = nil) {} }
public struct Divider: _Primitive { public init() {} }
public struct ProgressView: _Primitive { public init() {}; public init<S: StringProtocol>(_ title: S) {} }
public struct Label<Title: View, Icon: View>: _Primitive { public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {} }
public extension Label where Title == Text, Icon == Image { init<S: StringProtocol>(_ title: S, systemImage name: String) { self.init(title: { Text(title) }, icon: { Image(systemName: name) }) } }
public struct Button<Label: View>: _Primitive {
    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {}
    public init(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {}
}
public extension Button where Label == Text {
    init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) { self.init(action: action) { Text(title) } }
    init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping () -> Void) { self.init(action: action) { Text(title) } }
}
public struct Link<Label: View>: _Primitive { public init(destination: URL, @ViewBuilder label: () -> Label) {} }
public struct ShareLink<Label: View>: _Primitive { public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {} }
public extension Link where Label == Text { init<S: StringProtocol>(_ title: S, destination: URL) { self.init(destination: destination) { Text(title) } } }
public struct TextField: _Primitive {
    public init<S: StringProtocol>(_ title: S, text: Binding<String>) {}
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, axis: Axis) {}
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {}
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?, axis: Axis) {}
}
public struct SecureField: _Primitive { public init<S: StringProtocol>(_ title: S, text: Binding<String>) {}; public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {} }
public struct Toggle: _Primitive { public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) {} }
public struct Stepper: _Primitive { public init<S: StringProtocol, V: Strideable>(_ title: S, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1) {} }
public struct Picker<SelectionValue: Hashable, Content: View>: _Primitive { public init<S: StringProtocol>(_ title: S, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {} }
public struct LabeledContent: _Primitive { public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) {} }

// MARK: - 容器
public struct VStack<Content: View>: _Primitive { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {} }
public struct HStack<Content: View>: _Primitive { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {} }
public struct ZStack<Content: View>: _Primitive { public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) {} }
public struct LazyVStack<Content: View>: _Primitive { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {} }
public struct Group<Content: View>: _Primitive { public init(@ViewBuilder content: () -> Content) {} }
public struct Grid<Content: View>: _Primitive { public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {} }
public struct GridRow<Content: View>: _Primitive { public init(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> Content) {} }
public struct Form<Content: View>: _Primitive { public init(@ViewBuilder content: () -> Content) {} }
public struct List<Content: View>: _Primitive { public init(@ViewBuilder content: () -> Content) {} }
public struct ScrollView<Content: View>: _Primitive { public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content) {} }
public struct ScrollViewProxy { public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {} }
public struct ScrollViewReader<Content: View>: _Primitive { public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {} }
public struct GeometryProxy { public var size: CGSize { .zero }; public var safeAreaInsets: EdgeInsets { EdgeInsets() }; public func frame(in coordinateSpace: CoordinateSpace) -> CGRect { .zero } }
public struct GeometryReader<Content: View>: _Primitive { public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) {} }
public struct NavigationStack<Root: View>: _Primitive { public init(@ViewBuilder root: () -> Root) {} }
public struct NavigationLink<Label: View, Destination: View>: _Primitive {
    public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {}
    public init(destination: Destination, @ViewBuilder label: () -> Label) {}
}
public extension NavigationLink where Label == Text {
    init<S: StringProtocol>(_ title: S, destination: Destination) { self.init(destination: destination) { Text(title) } }
    init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination) { self.init(destination: destination) { Text(title) } }
}
public struct TabView<Content: View>: _Primitive { public init(@ViewBuilder content: () -> Content) {} }
public struct DisclosureGroup<Label: View, Content: View>: _Primitive {
    public init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {}
    public init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {}
}
public extension DisclosureGroup where Label == Text {
    init<S: StringProtocol>(_ label: S, @ViewBuilder content: @escaping () -> Content) { self.init(content: content) { Text(label) } }
    init<S: StringProtocol>(_ label: S, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) { self.init(content: content) { Text(label) } }
}
public struct Section<Parent, Content, Footer> { init() {} }
extension Section: View where Parent: View, Content: View, Footer: View {
    public typealias Body = Never
    @MainActor public var body: Never { fatalError() }
    public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent, @ViewBuilder footer: () -> Footer) { self.init() }
}
public extension Section where Parent == EmptyView, Content: View, Footer: View { init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) { self.init() } }
public extension Section where Parent: View, Content: View, Footer == EmptyView { init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) { self.init() } }
public extension Section where Parent == EmptyView, Content: View, Footer == EmptyView { init(@ViewBuilder content: () -> Content) { self.init() } }
public extension Section where Parent == Text, Content: View, Footer == EmptyView { init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) { self.init() } }

public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content> { init() {} }
extension ForEach: View where Content: View { public typealias Body = Never; @MainActor public var body: Never { fatalError() } }
public extension ForEach where ID == Data.Element.ID, Content: View, Data.Element: Identifiable { init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.init() } }
public extension ForEach where Content: View { init(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.init() } }
public extension ForEach where Data == Range<Int>, ID == Int, Content: View { init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) { self.init() } }
public extension ForEach where Content: View { func onDelete(perform action: ((IndexSet) -> Void)?) -> some View { _Modified() } }
public extension ForEach where Content: View {
    init<C>(_ data: Binding<C>, @ViewBuilder content: @escaping (Binding<C.Element>) -> Content) where Data == LazyMapSequence<C.Indices, (C.Index, ID)>, ID == C.Element.ID, C: MutableCollection, C: RandomAccessCollection, C.Element: Identifiable, C.Index: Hashable { self.init() }
}

public struct ToolbarItem<Content: View>: _Primitive { public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {} }

// MARK: - 形狀、繪圖、手勢、Layout
public protocol Shape: View {}
public extension Shape {
    func fill<S: ShapeStyle>(_ style: S) -> some View { _Modified() }
    func stroke<S: ShapeStyle>(_ style: S, lineWidth: CGFloat = 1) -> some View { _Modified() }
}
public protocol InsettableShape: Shape {}
public extension InsettableShape {
    func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View { _Modified() }
    func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle, antialiased: Bool = true) -> some View { _Modified() }
}
public enum CGLineCap: Sendable { case butt, round, square }
public enum CGLineJoin: Sendable { case miter, round, bevel }
public struct StrokeStyle: Sendable, Equatable {
    public init(lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt, lineJoin: CGLineJoin = .miter, miterLimit: CGFloat = 10, dash: [CGFloat] = [], dashPhase: CGFloat = 0) {}
}
public struct _TrimmedShape: Shape, _Primitive { init() {} }
public extension Shape {
    func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some View { _Modified() }
    func trim(from startFraction: CGFloat = 0, to endFraction: CGFloat = 1) -> some Shape { _TrimmedShape() }
}
public struct Capsule: InsettableShape, _Primitive { public init() {} }
public struct Circle: InsettableShape, _Primitive { public init() {} }
public struct Rectangle: InsettableShape, _Primitive { public init() {} }
public struct RoundedRectangle: InsettableShape, _Primitive { public init(cornerRadius: CGFloat) {} }
public struct UnevenRoundedRectangle: InsettableShape, _Primitive {
    public init(topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0, topTrailingRadius: CGFloat = 0) {}
}
public struct Path: Shape, _Primitive {
    public init(_ callback: (inout Path) -> Void) {}
    public init() {}
    public init(ellipseIn rect: CGRect) {}
    public init(_ rect: CGRect) {}
    public mutating func move(to point: CGPoint) {}
    public mutating func addLine(to point: CGPoint) {}
    public mutating func closeSubpath() {}
    public mutating func addEllipse(in rect: CGRect) {}
}
public struct GraphicsContext {
    public struct Shading { public static func color(_ color: Color) -> Shading { Shading() } }
    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {}
    public func fill(_ path: Path, with shading: Shading) {}
    public func draw(_ text: Text, at point: CGPoint, anchor: UnitPoint = .center) {}
}
public struct Canvas: _Primitive { public init(opaque: Bool = false, rendersAsynchronously: Bool = false, renderer: @escaping (inout GraphicsContext, CGSize) -> Void) {} }
public enum CoordinateSpace { case local, global, named(AnyHashable) }
public struct NamedCoordinateSpace { public static func named<H: Hashable>(_ name: H) -> NamedCoordinateSpace { NamedCoordinateSpace() } }
public protocol Gesture { associatedtype Value }
public extension Gesture {
    func onChanged(_ action: @escaping (Value) -> Void) -> Self { self }
    func onEnded(_ action: @escaping (Value) -> Void) -> Self { self }
}
public struct DragGesture: Gesture {
    public struct Value { public var location: CGPoint { .zero }; public var startLocation: CGPoint { .zero }; public var translation: CGSize { .zero } }
    public init(minimumDistance: CGFloat = 10) {}
}
public struct MagnificationGesture: Gesture { public typealias Value = CGFloat; public init(minimumScaleDelta: CGFloat = 0.01) {} }
public struct ProposedViewSize: Sendable {
    public var width: CGFloat?, height: CGFloat?
    public static let unspecified = ProposedViewSize(width: nil, height: nil), zero = ProposedViewSize(width: 0, height: 0)
    public init(width: CGFloat?, height: CGFloat?) { self.width = width; self.height = height }
    public init(_ size: CGSize) { self.init(width: size.width, height: size.height) }
}
public struct LayoutSubview { public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { .zero }; public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {} }
public struct LayoutSubviews: RandomAccessCollection {
    public var startIndex: Int { 0 }; public var endIndex: Int { 0 }
    public subscript(index: Int) -> LayoutSubview { LayoutSubview() }
}
public protocol Layout {
    associatedtype Cache = Void
    typealias Subviews = LayoutSubviews
    func makeCache(subviews: Subviews) -> Cache
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache)
}
public extension Layout { func callAsFunction<V: View>(@ViewBuilder _ content: () -> V) -> some View { _Modified() } }
public extension Layout where Cache == Void { func makeCache(subviews: Subviews) {} }
public protocol LayoutValueKey { associatedtype Value; static var defaultValue: Value { get } }
public extension LayoutSubview { subscript<K: LayoutValueKey>(key: K.Type) -> K.Value { K.defaultValue } }
public extension View { func layoutValue<K: LayoutValueKey>(key: K.Type, value: K.Value) -> some View { _Modified() } }

// MARK: - 修飾器
public extension View {
    func font(_ font: Font?) -> some View { _Modified() }
    func fontWeight(_ weight: Font.Weight?) -> some View { _Modified() }
    func bold() -> some View { _Modified() }
    func monospacedDigit() -> some View { _Modified() }
    func foregroundStyle<S: ShapeStyle>(_ style: S) -> some View { _Modified() }
    func foregroundColor(_ color: Color?) -> some View { _Modified() }
    func tint(_ color: Color?) -> some View { _Modified() }
    func padding(_ length: CGFloat) -> some View { _Modified() }
    func padding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View { _Modified() }
    func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { _Modified() }
    func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { _Modified() }
    func background<S: ShapeStyle>(_ style: S) -> some View { _Modified() }
    func clipShape<S: Shape>(_ shape: S) -> some View { _Modified() }
    func opacity(_ opacity: Double) -> some View { _Modified() }
    func blendMode(_ mode: BlendMode) -> some View { _Modified() }
    func compositingGroup() -> some View { _Modified() }
    func position(_ position: CGPoint) -> some View { _Modified() }
    func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { _Modified() }
    func disabled(_ disabled: Bool) -> some View { _Modified() }
    func id<ID: Hashable>(_ id: ID) -> some View { _Modified() }
    func tag<V: Hashable>(_ tag: V) -> some View { _Modified() }
    func buttonStyle<S: PrimitiveButtonStyle>(_ style: S) -> some View { _Modified() }
    func pickerStyle<S: PickerStyle>(_ style: S) -> some View { _Modified() }
    func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View { _Modified() }
    func controlSize(_ size: ControlSize) -> some View { _Modified() }
    func labelsHidden() -> some View { _Modified() }
    func lineLimit(_ number: Int?) -> some View { _Modified() }
    func lineLimit(_ limit: ClosedRange<Int>) -> some View { _Modified() }
    func multilineTextAlignment(_ alignment: TextAlignment) -> some View { _Modified() }
    func textSelection<S: TextSelectability>(_ selectability: S) -> some View { _Modified() }
    func keyboardType(_ type: UIKeyboardType) -> some View { _Modified() }
    func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> some View { _Modified() }
    func autocorrectionDisabled(_ disable: Bool = true) -> some View { _Modified() }
    func listRowInsets(_ insets: EdgeInsets?) -> some View { _Modified() }
    func listRowBackground<V: View>(_ view: V?) -> some View { _Modified() }
    func navigationTitle<S: StringProtocol>(_ title: S) -> some View { _Modified() }
    func navigationBarTitleDisplayMode(_ displayMode: NavigationBarItem.TitleDisplayMode) -> some View { _Modified() }
    func toolbar<Content: View>(@ViewBuilder content: () -> Content) -> some View { _Modified() }
    func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View { _Modified() }
    func badge(_ count: Int) -> some View { _Modified() }
    func searchable<S: StringProtocol>(text: Binding<String>, prompt: S) -> some View { _Modified() }
    func onSubmit(of triggers: SubmitTriggers = .text, _ action: @escaping () -> Void) -> some View { _Modified() }
    func onAppear(perform action: (() -> Void)? = nil) -> some View { _Modified() }
    func onDisappear(perform action: (() -> Void)? = nil) -> some View { _Modified() }
    func task(priority: TaskPriority = .userInitiated, @_inheritActorContext _ action: @escaping @Sendable () async -> Void) -> some View { _Modified() }
    func refreshable(@_inheritActorContext action: @escaping @Sendable () async -> Void) -> some View { _Modified() }
    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View { _Modified() }
    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View { _Modified() }
    @available(*, deprecated, message: "iOS 17 起改用兩個參數或沒有參數的 onChange")
    func onChange<V: Equatable>(of value: V, perform action: @escaping (_ newValue: V) -> Void) -> some View { _Modified() }
    func sheet<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) -> some View { _Modified() }
    func alert<S: StringProtocol, A: View, M: View>(_ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { _Modified() }
    func alert<S: StringProtocol, A: View>(_ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { _Modified() }
    func confirmationDialog<S: StringProtocol, A: View>(_ title: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View { _Modified() }
    func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View { _Modified() }
    func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View { _Modified() }
    func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace = .local, perform action: @escaping (CGPoint) -> Void) -> some View { _Modified() }
    func gesture<T: Gesture>(_ gesture: T) -> some View { _Modified() }
    func simultaneousGesture<T: Gesture>(_ gesture: T) -> some View { _Modified() }
    func environmentObject<T: ObservableObject>(_ object: T) -> some View { _Modified() }
}

// MARK: - 3.1 新增用到的符號（依 iOS 17 SDK 的公開介面手寫；View 與相關協定自 iOS 18 SDK 起是 @MainActor）
@MainActor @preconcurrency public protocol ViewModifier {
    associatedtype Body: View
    typealias Content = _ViewModifier_Content<Self>
    @ViewBuilder @MainActor func body(content: Self.Content) -> Self.Body
}
public struct _ViewModifier_Content<Modifier: ViewModifier>: _Primitive { init() {} }
public struct ButtonStyleConfiguration {
    public struct Label: _Primitive { init() {} }
    public let role: ButtonRole?
    public let label: ButtonStyleConfiguration.Label
    public let isPressed: Bool
}
@MainActor @preconcurrency public protocol ButtonStyle {
    associatedtype Body: View
    typealias Configuration = ButtonStyleConfiguration
    @ViewBuilder @MainActor func makeBody(configuration: Self.Configuration) -> Self.Body
}
public struct AccessibilityTraits: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let isButton = AccessibilityTraits(rawValue: 1), isHeader = AccessibilityTraits(rawValue: 2), isSelected = AccessibilityTraits(rawValue: 4), isStaticText = AccessibilityTraits(rawValue: 8)
}
public struct AccessibilityChildBehavior: Sendable { public static let ignore = AccessibilityChildBehavior(), contain = AccessibilityChildBehavior(), combine = AccessibilityChildBehavior() }
public struct ScrollDismissesKeyboardMode: Sendable { public static let automatic = ScrollDismissesKeyboardMode(), immediately = ScrollDismissesKeyboardMode(), interactively = ScrollDismissesKeyboardMode(), never = ScrollDismissesKeyboardMode() }
public enum ColorScheme: Sendable { case light, dark }
public enum ScenePhase: Sendable { case background, inactive, active }
public enum ContentMode: Sendable { case fit, fill }
public struct ToolbarPlacement: Sendable { public static let automatic = ToolbarPlacement(), navigationBar = ToolbarPlacement(), tabBar = ToolbarPlacement(), bottomBar = ToolbarPlacement() }
public struct SubmitLabel: Sendable { public static let done = SubmitLabel(), go = SubmitLabel(), send = SubmitLabel(), search = SubmitLabel(), next = SubmitLabel(), `return` = SubmitLabel() }
public struct DatePickerComponents: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let date = DatePickerComponents(rawValue: 1), hourAndMinute = DatePickerComponents(rawValue: 2) }
public struct DatePicker: _Primitive { public init<S: StringProtocol>(_ title: S, selection: Binding<Date>, displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {} }
public struct TextEditor: _Primitive { public init(text: Binding<String>) {} }
public struct Menu<Label: View, Content: View>: _Primitive { public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {} }
public struct PresentationDetent: Hashable, Sendable { public static let medium = PresentationDetent(), large = PresentationDetent() }
@propertyWrapper public struct FocusState<Value: Hashable>: DynamicProperty {
    public struct Binding { public var wrappedValue: Value { get { fatalError() } nonmutating set {} }; public var projectedValue: FocusState<Value>.Binding { self } }
    public init() where Value == Bool {}
    public init<T>() where Value == T?, T: Hashable {}
    public var wrappedValue: Value { get { fatalError() } nonmutating set {} }
    public var projectedValue: FocusState<Value>.Binding { fatalError() }
}
@propertyWrapper public struct ObservedObject<ObjectType: ObservableObject>: DynamicProperty {
    public init(wrappedValue: ObjectType) {}
    @MainActor public var wrappedValue: ObjectType { fatalError() }
    @MainActor public var projectedValue: EnvironmentObject<ObjectType>.Wrapper { fatalError() }
}
public extension EnvironmentValues {
    var isEnabled: Bool { true }
    var scenePhase: ScenePhase { .active }
    var colorScheme: ColorScheme { .light }
    var multilineTextAlignment: TextAlignment { .leading }
}
public extension Text {
    init(_ attributedContent: AttributedString) { self.init(verbatim: "") }
    func underline(_ isActive: Bool = true, color: Color? = nil) -> Text { self }
    func strikethrough(_ isActive: Bool = true, color: Color? = nil) -> Text { self }
}
public extension Image { func resizable() -> Image { self } }
public extension NavigationStack {
    init<Data>(path: Binding<Data>, @ViewBuilder root: () -> Root) where Data: MutableCollection, Data: RandomAccessCollection, Data: RangeReplaceableCollection, Data.Element: Hashable { self.init(root: root) }
}
public extension NavigationLink where Destination == Never {
    init<P: Hashable>(value: P?, @ViewBuilder label: () -> Label) { fatalError() }
}
public extension TabView {
    init<SelectionValue: Hashable>(selection: Binding<SelectionValue>?, @ViewBuilder content: () -> Content) { self.init(content: content) }
}
public extension Toggle { init<L: View>(isOn: Binding<Bool>, @ViewBuilder label: () -> L) { fatalError() } }
public extension Stepper { init<L: View, V: Strideable>(value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1, @ViewBuilder label: () -> L) { fatalError() } }
public extension ButtonStyle where Self == _StubButtonStyle {}
public struct _StubButtonStyle: ButtonStyle { public func makeBody(configuration: Configuration) -> some View { configuration.label } }
public extension View {
    func modifier<T: ViewModifier>(_ modifier: T) -> some View { _Modified() }
    func buttonStyle<S: ButtonStyle>(_ style: S) -> some View { _Modified() }
    func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { _Modified() }
    func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { _Modified() }
    func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { _Modified() }
    func accessibilityIdentifier(_ id: String) -> some View { _Modified() }
    func alignmentGuide(_ g: HorizontalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View { _Modified() }
    func alignmentGuide(_ g: VerticalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View { _Modified() }
    func contentShape<S: Shape>(_ shape: S) -> some View { _Modified() }
    func scaledToFit() -> some View { _Modified() }
    func scaledToFill() -> some View { _Modified() }
    func aspectRatio(_ aspectRatio: CGFloat? = nil, contentMode: ContentMode) -> some View { _Modified() }
    func fixedSize(horizontal: Bool, vertical: Bool) -> some View { _Modified() }
    func fixedSize() -> some View { _Modified() }
    func layoutPriority(_ value: Double) -> some View { _Modified() }
    func minimumScaleFactor(_ factor: CGFloat) -> some View { _Modified() }
    func lineSpacing(_ lineSpacing: CGFloat) -> some View { _Modified() }
    func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { _Modified() }
    func clipped() -> some View { _Modified() }
    func accessibilityLabel(_ label: Text) -> some View { _Modified() }
    func accessibilityHidden(_ hidden: Bool) -> some View { _Modified() }
    func accessibilityHint(_ hint: Text) -> some View { _Modified() }
    func accessibilityAddTraits(_ traits: AccessibilityTraits) -> some View { _Modified() }
    func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { _Modified() }
    func preferredColorScheme(_ colorScheme: ColorScheme?) -> some View { _Modified() }
    func toolbarBackground<S: ShapeStyle>(_ style: S, for bars: ToolbarPlacement...) -> some View { _Modified() }
    func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { _Modified() }
    func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { _Modified() }
    func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode) -> some View { _Modified() }
    func scrollContentBackground(_ visibility: Visibility) -> some View { _Modified() }
    func navigationDestination<D: Hashable, C: View>(for data: D.Type, @ViewBuilder destination: @escaping (D) -> C) -> some View { _Modified() }
    func sheet<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Content) -> some View { _Modified() }
    func presentationDetents(_ detents: Set<PresentationDetent>) -> some View { _Modified() }
    func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View { _Modified() }
    func gridCellColumns(_ count: Int) -> some View { _Modified() }
    func submitLabel(_ submitLabel: SubmitLabel) -> some View { _Modified() }
    func focused(_ condition: FocusState<Bool>.Binding) -> some View { _Modified() }
    func textContentType(_ textContentType: UITextContentType?) -> some View { _Modified() }
    func animation<V: Equatable>(_ animation: Animation?, value: V) -> some View { _Modified() }
    func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated, @_inheritActorContext _ action: @escaping @Sendable () async -> Void) -> some View { _Modified() }
    func badge(_ label: Text?) -> some View { _Modified() }
}

public struct SafeAreaRegions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let container = SafeAreaRegions(rawValue: 1), keyboard = SafeAreaRegions(rawValue: 2), all = SafeAreaRegions(rawValue: 3)
}


// MARK: - 網頁樣式的畫面（Theme.swift 等）用到的符號（依 iOS 17 SDK 的公開介面手寫）
public protocol PreferenceKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func reduce(value: inout Value, nextValue: () -> Value)
}
public struct Angle: Sendable, Equatable {
    public static func degrees(_ degrees: Double) -> Angle { Angle() }
    public static func radians(_ radians: Double) -> Angle { Angle() }
    public static let zero = Angle()
}
public struct Transaction { public var disablesAnimations = false; public var animation: Animation? = nil; public init() {} }
public struct ScrollBounceBehavior: Sendable { public static let automatic = ScrollBounceBehavior(), always = ScrollBounceBehavior(), basedOnSize = ScrollBounceBehavior() }
public struct OpenURLAction {
    public struct Result { public static let handled = Result(), discarded = Result(), systemAction = Result() }
    public init(handler: @escaping (URL) -> Result) {}
    @MainActor public func callAsFunction(_ url: URL) {}
}
public extension EnvironmentValues { var openURL: OpenURLAction { get { OpenURLAction { _ in .systemAction } } set {} } }
public protocol DatePickerStyle {}
public struct CompactDatePickerStyle: DatePickerStyle {}; public struct GraphicalDatePickerStyle: DatePickerStyle {}; public struct WheelDatePickerStyle: DatePickerStyle {}
public extension DatePickerStyle where Self == CompactDatePickerStyle { static var compact: CompactDatePickerStyle { .init() } }
public extension DatePickerStyle where Self == GraphicalDatePickerStyle { static var graphical: GraphicalDatePickerStyle { .init() } }
public extension DatePickerStyle where Self == WheelDatePickerStyle { static var wheel: WheelDatePickerStyle { .init() } }
public extension AccessibilityTraits { static let isLink = AccessibilityTraits(rawValue: 16), isImage = AccessibilityTraits(rawValue: 32), updatesFrequently = AccessibilityTraits(rawValue: 64) }
public extension Image {
    enum TemplateRenderingMode: Sendable { case template, original }
    func renderingMode(_ renderingMode: TemplateRenderingMode?) -> Image { self }
}
public struct ViewThatFits<Content: View>: _Primitive { public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {} }
public struct HStackLayout: Layout {
    public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {}
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}
public struct VStackLayout: Layout {
    public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {}
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}
public struct AnyLayout: Layout {
    public init<L: Layout>(_ layout: L) {}
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}
public extension Font { init(_ font: CTFont) { self = .body } }
public extension Text {
    enum LineStyle: Sendable { case single }
    func tracking(_ tracking: CGFloat) -> Text { self }
    func kerning(_ kerning: CGFloat) -> Text { self }
}
/// 真的 SDK 裡這幾個是 SwiftUI 的文字屬性（AttributeScopes.SwiftUIAttributes）；Linux 的 Foundation 只有 link
public struct _SwiftUIAttributes { public var font: Font?; public var foregroundColor: Color?; public var backgroundColor: Color?; public var underlineStyle: Text.LineStyle?; public var strikethroughStyle: Text.LineStyle? }
public extension AttributedString { var swiftUI: _SwiftUIAttributes { get { _SwiftUIAttributes() } set {} } }
public extension View {
    func tracking(_ tracking: CGFloat) -> some View { _Modified() }
    func kerning(_ kerning: CGFloat) -> some View { _Modified() }
    func underline(_ isActive: Bool = true, color: Color? = nil) -> some View { _Modified() }
    func padding(_ insets: EdgeInsets) -> some View { _Modified() }
    func zIndex(_ value: Double) -> some View { _Modified() }
    func shadow(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View { _Modified() }
    func hidden() -> some View { _Modified() }
    func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some View { _Modified() }
    func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View { _Modified() }
    func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some View { _Modified() }
    func offset(_ offset: CGSize) -> some View { _Modified() }
    func allowsHitTesting(_ enabled: Bool) -> some View { _Modified() }
    func datePickerStyle<S: DatePickerStyle>(_ style: S) -> some View { _Modified() }
    func accessibilityValue(_ value: Text) -> some View { _Modified() }
    func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> some View { _Modified() }
    func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some View { _Modified() }
    func fullScreenCover<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) -> some View { _Modified() }
    func fullScreenCover<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Content) -> some View { _Modified() }
    func presentationBackground<S: ShapeStyle>(_ style: S) -> some View { _Modified() }
    func transaction(_ transform: @escaping (inout Transaction) -> Void) -> some View { _Modified() }
    func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View { _Modified() }
    func onPreferenceChange<K: PreferenceKey>(_ key: K.Type = K.self, perform action: @escaping (K.Value) -> Void) -> some View where K.Value: Equatable { _Modified() }
    func overlayPreferenceValue<K: PreferenceKey, T: View>(_ key: K.Type, alignment: Alignment = .center, @ViewBuilder _ transform: @escaping (K.Value) -> T) -> some View { _Modified() }
    func backgroundPreferenceValue<K: PreferenceKey, T: View>(_ key: K.Type, alignment: Alignment = .center, @ViewBuilder _ transform: @escaping (K.Value) -> T) -> some View { _Modified() }
    func coordinateSpace(_ name: NamedCoordinateSpace) -> some View { _Modified() }
    func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { _Modified() }
    func scrollIndicators(_ visibility: Visibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View { _Modified() }
    func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View { _Modified() }
    func truncationMode(_ mode: Text.TruncationMode) -> some View { _Modified() }
}
public extension Text { enum TruncationMode: Sendable { case head, middle, tail } }
public extension EnvironmentValues { var displayScale: CGFloat { 2 } }
public extension View { func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View { _Modified() } }
public enum DynamicTypeSize: Hashable, Sendable { case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge, accessibility1, accessibility2, accessibility3, accessibility4, accessibility5 }
public extension EnvironmentValues { var dynamicTypeSize: DynamicTypeSize { .large } }

public enum BlendMode: Sendable { case normal, multiply, destinationOver, destinationOut, sourceAtop }
