import SwiftUI
import SwiftData

// 全局登录 sheet 状态与深链目标
class GlobalState: ObservableObject {
    static let shared = GlobalState()
    @Published var showLoginSheet = false
    /// 小组件深链要跳转的 Tab（由 MainTabView 消费后清空）
    @Published var pendingTab: TabItem?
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
                .onOpenURL { url in
                    Self.handleDeepLink(url)
                }
        }
    }

    /// 处理 mailai:// 深链（小组件点击等）
    private static func handleDeepLink(_ url: URL) {
        guard url.scheme == "mailai" else { return }
        switch url.host {
        case "login":
            GlobalState.shared.triggerLogin()
        case "todos":
            GlobalState.shared.pendingTab = .todo
        case "inbox", "compose", "email":
            GlobalState.shared.pendingTab = .mailbox
        default:
            GlobalState.shared.pendingTab = .mailbox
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

// MARK: - App Delegate

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // SMTP 冒烟测试是纯开发工具，只允许出现在调试构建里
        #if DEBUG
        Task { @MainActor in
            await SMTPDebugSmokeRunner.runIfRequested()
        }
        #endif
        return true
    }
}
