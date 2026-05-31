import Foundation

@MainActor
enum AuthSessionCoordinator {
    static func completeLogin(account: EmailAccount) {
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        AuthViewModel.shared.forceLogin(account: account)
        NotificationCenter.default.post(name: .emailLoginSuccess, object: nil)
    }
}
