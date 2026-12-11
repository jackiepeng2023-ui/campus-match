import SwiftUI
import UIKit

/// 主畫面的外框，和網頁的 App.vue 相同：最上面固定的頁首（.top）、中間是目前那一頁、最下面是五格選單（.tabbar）。
/// 每一格自己一疊頁面；內頁沒有系統的導覽列，返回的連結和網頁一樣畫在頁面裡（.crumb），另外保留從螢幕左緣往右滑回上一頁。
struct RootTabView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var keyboard = KeyboardWatcher()

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            if app.online == .polling { OfflineBar() }
            // 值沒有變就不寫回去：SwiftUI 在更新畫面的途中會把同樣的值再寫一次，那時候改 @Published 的資料會被警告
            TabView(selection: Binding(get: { app.tab }, set: { if app.tab != $0 { app.tab = $0 } })) {
                stack(.competitions) { CompetitionsView() }
                stack(.teams) { TeamsView() }
                stack(.teachers) { TeachersView() }
                stack(.messages) { MessagesView() }
                stack(.profile) { ProfileView() }
            }
            if !keyboard.up { TabBar() }                    // 鍵盤開著的時候收起來（網頁上鍵盤會蓋住這一列）
        }
        .background(Fomo.bg)
    }

    private func stack<Root: View>(_ tab: AppTab, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: Binding(get: { app.paths[tab] ?? [] }, set: { if (app.paths[tab] ?? []) != $0 { app.paths[tab] = $0 } })) {
            root()
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(.hidden, for: .tabBar)
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                        .toolbar(.hidden, for: .navigationBar)
                        .toolbar(.hidden, for: .tabBar)
                }
        }
        .tag(tab)
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .competition(let id): CompetitionDetailView(id: id)
        case .chat(let id): ChatView(conversationId: id)
        case .resume(let id): ResumeView(userId: id)
        case .notifications: NotificationsView()
        case .account: AccountView()
        case .team(let id): TeamView(id: id)
        case .review(let id): ReviewView(caseId: id)
        case .assistant: AssistantView()
        }
    }
}

extension AppState {
    /// 目前這一格最上面那一頁（nil 是這一格的第一頁）
    var topRoute: Route? { paths[tab]?.last }
    /// 底部選單哪一格要亮：和網頁照網址判斷的結果相同。通知中心、個人管理中心、AI 助理不屬於任何一格
    var activeTab: AppTab? {
        switch topRoute {
        case nil: return tab
        case .competition: return .competitions
        case .team, .review: return .teams
        case .chat: return .messages
        case .resume: return .profile
        case .notifications, .account, .assistant: return nil
        }
    }
    /// 按底部選單：到那一格的第一頁（和網頁的連結一樣）
    func go(_ t: AppTab) {
        paths[t] = []
        if t == .teams { teamsPeople = false }
        if t == .profile { profileTab = .view }
        tab = t
    }
    /// 回上一頁（.crumb 的連結）
    func back() { if var p = paths[tab], !p.isEmpty { p.removeLast(); paths[tab] = p } }
}

/// .top：頁首。左邊松鼠與 FOMO鬆（回找比賽），右邊三顆圓鈕：AI 助理、通知中心、個人管理中心。底下一條深色線
struct TopBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 6) {
            Button(action: { app.go(.competitions) }) {
                HStack(spacing: 8) {
                    Squirrel(pose: .head, size: 36)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {                                           // 品牌名稱，不翻譯。分成兩段排：接在一起時英數和中文之間會多出一段空白
                        Text("FOMO").foregroundStyle(Fomo.ink)
                        Text("鬆").foregroundStyle(Fomo.orange)
                    }
                    .font(.px(24, 900)).kerning(-2).nowrap()
                }
                .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(Text(L("Fomo鬆 首頁")))
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                round(on: app.topRoute == .assistant, fill: Fomo.card, label: L("AI 助理"), action: { app.push(.assistant) }) { Squirrel(pose: .wink, size: 40, framed: false) }
                round(on: app.topRoute == .notifications, fill: Fomo.card, label: app.unread > 0 ? F("通知中心，{0} 則未讀", app.unread) : L("通知中心"), action: { app.push(.notifications) }) {
                    Ico(name: "bell", size: 20).foregroundStyle(Fomo.ink)
                }
                // .round .badge { right: -7px; top: -8px }：位置是從圓鈕的框「裡面」算起（框 2），換成從外緣算是往右 5、往上 6
                .overlay(alignment: .topTrailing) { if app.unread > 0 { CountBadge(count: app.unread, ring: .white).offset(x: 5, y: -6) } }
                round(on: app.topRoute == .account, fill: Fomo.yellow, label: F("個人管理中心（{0}）", app.me?.name ?? ""), action: { app.push(.account) }) {
                    if let a = app.me?.profile?.avatar, let image = AvatarView.images[a] { Image(image).resizable().scaledToFill().frame(width: 40, height: 40, alignment: .top) }
                    else { Text(Fmt.initial(app.me?.name)).font(.px(15, 900)).foregroundStyle(Fomo.ink) }
                }
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 60)
        .background { Fomo.paper.ignoresSafeArea(edges: .top) }
        .ruleBottom(Fomo.ink, 2)
    }

    /// .round：44 的圓鈕，深色 2px 框；正在那一頁時外面多一圈黃色
    private func round<Content: View>(on: Bool, fill: Color, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: 44, height: 44).background(fill).clipShape(Circle())
                .overlay { Circle().strokeBorder(Fomo.ink, lineWidth: 2) }
                .background { if on { Circle().fill(Fomo.yellow).padding(-3) } }
        }
        .buttonStyle(.plain).accessibilityLabel(Text(label))
    }
}

/// .tabbar：底部五格選單。白底、上緣一條深色線；每格是線條圖示加文字，選到的那一格文字變深、上方有一條橘色
struct TabBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                let on = app.activeTab == t
                Button(action: { app.go(t) }) {
                    // 圖示 22、間距 2、文字那一行 18.4（11.5px × 1.6），合起來在 58 裡上下置中。文字要算一整行的高度，
                    // 只算字本身的高度（12.8）的話圖示會比網頁低 3
                    VStack(spacing: 2) {
                        Ico(name: t.icon, size: 22)
                        Text(t.title).css(11.5, 900, color: on ? Fomo.ink : Fomo.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Fomo.ink : Fomo.muted)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .overlay(alignment: .top) { if on { Rectangle().fill(Fomo.orange).frame(height: 4) } }
                    // .tabbar .badge { top: 5px; left: calc(50% + 8px) }：左緣在這一格正中間往右 8，不論數字幾位
                    .overlay(alignment: .topLeading) {
                        if t == .messages, app.unreadMessages > 0 {
                            GeometryReader { g in CountBadge(count: app.unreadMessages).fixedSize().offset(x: g.size.width / 2 + 8, y: 5) }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(t.title)).accessibilityValue(Text(t == .messages && app.unreadMessages > 0 ? String(app.unreadMessages) : ""))
                .accessibilityIdentifier("tab-\(t.rawValue)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background { Fomo.paper.ignoresSafeArea(edges: .bottom) }
        .ruleTop(Fomo.ink, 2)
    }
}

/// .offline：即時連線中斷時，頁首下面的一行提示
struct OfflineBar: View {
    var body: some View {
        Para(L("即時連線中斷，先改成每 10 秒更新一次，正在重新連線。"), 13).multilineTextAlignment(.center)
            .block(.center).padding(.vertical, 6).padding(.horizontal, 12)
            .background(Fomo.cream).ruleBottom(Fomo.lineStrong, Fomo.thin)
    }
}

/// 內頁沒有系統的導覽列，從螢幕左緣往右滑回上一頁的手勢還是要能用（網頁靠瀏覽器的上一頁，App 沒有）。
/// 這一段靠 Objective-C 的方法覆寫，Linux 上的型別檢查（ios/Checks/typecheck.sh）檢查不到，所以跳過；只有 Xcode 會編到
#if !FOMO_TYPECHECK
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}
#endif
