import SwiftUI
import UserNotifications

@main
struct CampusMatchApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase

    init() { I18n.start(); DevShots.prepare() }

    var body: some Scene {
        WindowGroup {
            Group {
                AppRoot().id("\(app.lang)#\(app.dictVersion)")     // 換語言：整個畫面用新的語言重畫一次（停在哪一頁記在 AppState，不會跑掉）
            }
                .environment(\.locale, I18n.systemLocale)       // 日期選擇器這類系統元件跟著 App 的語言
                .environmentObject(app)
                .preferredColorScheme(.light)                    // 和網頁一樣只有淺色一種外觀
                .task { await app.bootstrap(); await app.openPending(); await DevShots.run(app) }
                // 憑證失效（401）是 API 客戶端在背景執行緒發現、發出通知的：回到主執行緒再登出，不然就是在背景改畫面用的資料
                .onReceive(NotificationCenter.default.publisher(for: .sessionExpired).receive(on: DispatchQueue.main)) { _ in app.logout() }
                .onReceive(NotificationCenter.default.publisher(for: .accountSuspended).receive(on: DispatchQueue.main)) { n in
                    if app.me != nil { app.logout() }
                    app.loginNotice = n.object as? String
                }
                .onReceive(NotificationCenter.default.publisher(for: .openLink)) { _ in Task { await app.openPending() } }
                .onChange(of: scenePhase) { _, phase in
                    // 回到前景：連線斷了就立刻重連，並把對話列表與未讀數補回來
                    if phase == .active, app.me != nil { app.realtime.wake(); app.loadConversationsSoon(); Task { await app.refreshUnread() } }
                }
        }
    }
}

/// APNs（D44）：取得推播權限後，把 device token 註冊到後端。點推播會換到通知帶的那一頁
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if DevShots.active { return true }                  // 畫面快照模式不問推播權限
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            if granted { DispatchQueue.main.async { application.registerForRemoteNotifications() } }
        }
        return true
    }
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(token, forKey: "deviceToken")
        Task { _ = try? await APIClient.shared.post("/me/device-tokens", DeviceTokenBody(token: token), as: EmptyResponse.self) }
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("APNs registration failed: \(error.localizedDescription)")
    }
    // App 在前景時也顯示橫幅
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }
    // 點了推播：後端在推播裡帶 link（和站內通知相同的路徑）
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let link = response.notification.request.content.userInfo["link"] as? String, !link.isEmpty {
            await MainActor.run { PendingLink.value = link; NotificationCenter.default.post(name: .openLink, object: nil) }      // App 還在啟動時先留著，主畫面出來再開
        }
    }
}

extension Notification.Name { static let openLink = Notification.Name("openLink") }
