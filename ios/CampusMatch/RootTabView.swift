import SwiftUI

/// 主畫面：底部五格分頁（找比賽、找隊友、找老師、訊息、個人頁），每一格自己一疊導覽
struct RootTabView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        TabView(selection: $app.tab) {
            stack(.competitions) { CompetitionsView() }
            stack(.teams) { TeamsView() }
            stack(.teachers) { TeachersView() }
            stack(.messages) { MessagesView() }.badge(app.unreadMessages)
            stack(.profile) { ProfileView() }
        }
        .tint(Fomo.orangeDark)
    }

    private func stack<Root: View>(_ tab: AppTab, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: Binding(get: { app.paths[tab] ?? [] }, set: { app.paths[tab] = $0 })) {
            root()
                .toolbar(.hidden, for: .navigationBar)                       // 每一格的第一層用自己畫的那一列（和網頁的頁首相同）；往下一層才用系統的導覽列與返回
                .safeAreaInset(edge: .top, spacing: 0) { TopBar() }
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarBackground(Fomo.paper, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                }
        }
        .tabItem { Label(tab.title, systemImage: tab.icon) }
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

/// 每一格第一層最上面那一列：左邊松鼠與 FOMO鬆，右邊通知鈴鐺與自己的頭像（進個人管理中心）。底下一條深色線，和網頁的頁首相同
struct TopBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 10) {
            Squirrel(pose: .head, size: 38)
            (Text("FOMO").foregroundStyle(Fomo.ink) + Text("鬆").foregroundStyle(Fomo.orange)).font(.system(size: 24, weight: .black))      // 品牌名稱，不翻譯
                .accessibilityLabel(Text("Fomo鬆"))
            Spacer(minLength: 8)
            Button(action: { app.push(.assistant) }) { Squirrel(pose: .wink, size: 40) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L("AI 助理")))
            Button(action: { app.push(.notifications) }) {
                Image(systemName: "bell").font(.system(size: 17, weight: .bold)).foregroundStyle(Fomo.ink)
                    .frame(width: 40, height: 40).background(Fomo.card).clipShape(Circle())
                    .overlay { Circle().stroke(Fomo.ink, lineWidth: 2) }
                    .overlay(alignment: .topTrailing) { if app.unread > 0 { CountBadge(count: app.unread).offset(x: 6, y: -5) } }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(app.unread > 0 ? F("通知中心，{0} 則未讀", app.unread) : L("通知中心")))
            Button(action: { app.push(.account) }) { AvatarView(name: app.me?.name, avatar: app.me?.profile?.avatar, size: 40, ring: true) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(F("個人管理中心（{0}）", app.me?.name ?? "")))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background { Fomo.paper.ignoresSafeArea(edges: .top) }
        .overlay(alignment: .bottom) { Rectangle().fill(Fomo.ink).frame(height: 2) }
    }
}

/// 連線中斷時，畫面最上面的一行提示
struct OfflineBar: View {
    var body: some View {
        T("即時連線中斷，先改成每 10 秒更新一次，正在重新連線。")
            .font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 6).padding(.horizontal, 12)
            .background(Fomo.yellow)
    }
}

/// 還沒做完的畫面（下一個階段補上）
struct ComingSoonView: View {
    var body: some View {
        PageScroll { EmptyState(title: L("這一頁還在製作中"), note: L("先用網頁版操作這一步，App 下一版會補上。"), pose: .phone).softCard() }
    }
}
