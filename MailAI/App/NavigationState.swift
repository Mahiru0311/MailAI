import SwiftUI

/// 单一导航状态管理器
@MainActor
class NavigationState: ObservableObject {
    static let shared = NavigationState()

    @Published var currentScreen: Screen = .loading
    @Published var showLoginSheet = false

    enum Screen {
        case loading
        case onboarding
        case main
    }

    private init() {
        // 读取保存的状态
        if UserDefaults.standard.bool(forKey: "hasCompletedOnboarding") {
            let provider = UserDefaults.standard.string(forKey: "email_provider")
            let email = UserDefaults.standard.string(forKey: "email_account")
            if provider != nil && email != nil && !email!.isEmpty {
                currentScreen = .main
            } else {
                currentScreen = .onboarding
            }
        } else {
            currentScreen = .onboarding
        }

        // 监听登录成功
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("emailLoginSuccess"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            print("[NavigationState] 收到登录成功通知!")
            Task { @MainActor in
                self?.navigateToMain()
            }
        }
    }

    func navigateToMain() {
        print("[NavigationState] navigateToMain 被调用，当前 screen: \(currentScreen)")
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        withAnimation {
            currentScreen = .main
            print("[NavigationState] currentScreen 已设置为 .main")
        }
    }

    func navigateToOnboarding() {
        withAnimation {
            currentScreen = .onboarding
        }
    }
}
