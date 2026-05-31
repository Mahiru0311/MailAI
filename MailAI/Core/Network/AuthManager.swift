import Foundation

/// 全局认证管理器（单例）
@MainActor
class AuthManager: ObservableObject {
    static let shared = AuthManager()

    @Published var isAuthenticated = false
    @Published var currentUser: EmailAccount?
    @Published var isConnected = false

    private let emailService = EmailService.shared

    private init() {
        print("[AuthManager] 初始化")
        checkAuthStatus()
    }

    /// 检查认证状态
    func checkAuthStatus() {
        print("[AuthManager] 开始检查认证状态...")
        Task {
            let status = await emailService.checkAuthStatus()
            self.isAuthenticated = status
            self.isConnected = emailService.isConnected
            self.currentUser = emailService.currentAccount
            print("[AuthManager] 认证状态: \(status), 已连接: \(emailService.isConnected)")
        }
    }

    /// 退出登录
    func signOut() {
        Task {
            await emailService.signOut()
            isAuthenticated = false
            isConnected = false
            currentUser = nil
        }
    }
}
