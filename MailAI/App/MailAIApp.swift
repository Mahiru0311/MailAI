import SwiftUI
import SwiftData

// 全局登录 sheet 状态
class GlobalState: ObservableObject {
    static let shared = GlobalState()
    @Published var showLoginSheet = false
    private init() {}

    func triggerLogin() {
        DispatchQueue.main.async {
            self.showLoginSheet = true
        }
    }
}

@main
struct MailAIApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var theme = DarkModeTheme.shared
    @StateObject private var globalState = GlobalState.shared

    let modelContainer: ModelContainer

    init() {
        modelContainer = Self.makeModelContainer()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modelContainer(modelContainer)
                .preferredColorScheme(theme.colorScheme)
                .environmentObject(theme)
                .environmentObject(globalState)
        }
    }

    private static func makeModelContainer() -> ModelContainer {
        let schema = Schema([
            Email.self,
            TodoItem.self,
            TranslationCache.self,
            EmailSummary.self
        ])

        do {
            let persistentConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            return try ModelContainer(for: schema, configurations: [persistentConfiguration])
        } catch {
            print("[MailAIApp] 持久化 ModelContainer 初始化失败，切换到内存模式: \(error)")

            do {
                let inMemoryConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                return try ModelContainer(for: schema, configurations: [inMemoryConfiguration])
            } catch {
                fatalError("无法初始化备用 ModelContainer: \(error)")
            }
        }
    }
}

// MARK: - App Delegate 处理 Google 登录回调

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Task { @MainActor in
            await SMTPDebugSmokeRunner.runIfRequested()
        }
        return true
    }

    // 处理 Google 登录回调 URL
    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        // 检查是否是 mailai:// 登录 URL
        if url.scheme == "mailai" || url.host == "login" {
            GlobalState.shared.triggerLogin()
            return true
        }

        // 通知 EmailService 处理 Google 登录回调
        NotificationCenter.default.post(
            name: .handleGoogleSignInCallback,
            object: nil,
            userInfo: ["url": url]
        )

        return GIDSignIn.sharedInstance.handle(url)
    }
}

// MARK: - 通知名称扩展

extension Notification.Name {
    static let handleGoogleSignInCallback = Notification.Name("handleGoogleSignInCallback")
}
