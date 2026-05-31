import Foundation
import Combine

@MainActor
class AuthViewModel: ObservableObject {
    static let shared = AuthViewModel()

    @Published var isAuthenticated = false
    @Published var currentUser: EmailAccount?
    @Published var isLoading = false
    @Published var error: Error?

    private let emailService = EmailService.shared
    private var cancellables = Set<AnyCancellable>()

    init() {
        // 监听 UserDefaults 变化来更新状态
        UserDefaults.standard.publisher(for: \.isLoggedIn)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isLoggedIn in
                guard let self = self else { return }
                if isLoggedIn {
                    // 用户已登录，从 UserDefaults 恢复账户信息
                    if let email = UserDefaults.standard.string(forKey: "email_account"),
                       let providerStr = UserDefaults.standard.string(forKey: "email_provider"),
                       let provider = EmailProvider(rawValue: providerStr) {
                        let account = EmailAccount(
                            email: email,
                            displayName: provider.displayName,
                            provider: provider,
                            isConnected: true,
                            lastSyncDate: Date()
                        )
                        self.currentUser = account
                        self.isAuthenticated = true
                        print("[AuthViewModel] 从 UserDefaults 恢复登录状态: \(email)")
                    }
                }
            }
            .store(in: &cancellables)
    }

    /// 强制设置认证状态（登录成功后调用）
    @MainActor
    func forceLogin(account: EmailAccount) {
        print("[AuthViewModel] forceLogin 被调用")
        self.currentUser = account
        self.isAuthenticated = true
        // 写入 UserDefaults 触发状态同步
        UserDefaults.standard.set(true, forKey: "isLoggedIn")
        print("[AuthViewModel] isAuthenticated = \(self.isAuthenticated)")
    }

    /// 检查认证状态
    @MainActor
    func checkAuthStatus() {
        print("[AuthViewModel] 开始检查认证状态...")
        Task { @MainActor in
            let status = await emailService.checkAuthStatus()
            self.isAuthenticated = status
            self.currentUser = emailService.currentAccount
            print("[AuthViewModel] checkAuthStatus: isAuthenticated = \(self.isAuthenticated)")
        }
    }

    /// 退出登录
    @MainActor
    func signOut() {
        Task { @MainActor in
            await emailService.signOut()
            isAuthenticated = false
            currentUser = nil
            UserDefaults.standard.set(false, forKey: "isLoggedIn")
        }
    }
}

// MARK: - UserDefaults 扩展
extension UserDefaults {
    @objc dynamic var isLoggedIn: Bool {
        return bool(forKey: "isLoggedIn")
    }
}
