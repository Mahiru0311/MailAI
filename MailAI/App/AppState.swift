import SwiftUI
import Combine

/// 全局应用状态
@MainActor
class AppState: ObservableObject {
    static let shared = AppState()

    @Published var isLoggedIn: Bool = false
    @Published var shouldShowMainView: Bool = false

    private init() {
        // 读取保存的登录状态
        let provider = UserDefaults.standard.string(forKey: "email_provider")
        let email = UserDefaults.standard.string(forKey: "email_account")
        isLoggedIn = (provider != nil && email != nil && !email!.isEmpty)

        // 监听登录成功通知
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("emailLoginSuccess"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            print("[AppState] 收到登录成功通知!")
            Task { @MainActor in
                self?.isLoggedIn = true
                self?.shouldShowMainView = true
            }
        }
    }

    func logout() {
        isLoggedIn = false
        shouldShowMainView = false
    }
}
