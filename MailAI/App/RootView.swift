import SwiftUI

extension Notification.Name {
    static let emailLoginSuccess = Notification.Name("emailLoginSuccess")
}

enum NavigationDestination: Hashable {
    case onboarding
    case login
    case emailSetup(provider: EmailProvider)
    case main
}

struct RootView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var navigationPath = NavigationPath()
    @State private var showMainView = false
    @State private var showLoginError = false
    @State private var loginErrorMessage = ""

    var body: some View {
        ZStack {
            if showMainView {
                MainTabView()
            } else {
                NavigationStack(path: $navigationPath) {
                    OnboardingContentView(
                        onLoginSuccess: {
                            navigationPath.append(NavigationDestination.login)
                        },
                        onSkip: {
                            hasCompletedOnboarding = true
                            withAnimation {
                                showMainView = true
                            }
                        }
                    )
                    .navigationDestination(for: NavigationDestination.self) { destination in
                        switch destination {
                        case .login:
                            LoginContentView(
                                onProviderSelected: { provider in
                                    if provider == .gmail {
                                        handleGoogleSignIn()
                                    } else {
                                        navigationPath.append(NavigationDestination.emailSetup(provider: provider))
                                    }
                                },
                                onSuccess: {
                                    hasCompletedOnboarding = true
                                    withAnimation {
                                        showMainView = true
                                    }
                                }
                            )
                        case .emailSetup(let provider):
                            EmailSetupContentView(
                                provider: provider,
                                onSuccess: {
                                    hasCompletedOnboarding = true
                                    withAnimation {
                                        showMainView = true
                                    }
                                }
                            )
                        default:
                            EmptyView()
                        }
                    }
                }
            }
        }
        .alert("登录失败", isPresented: $showLoginError) {
            Button("确定") { }
        } message: {
            Text(loginErrorMessage)
        }
        .onAppear {
            if hasCompletedOnboarding {
                showMainView = true
            }
        }
    }

    private func handleGoogleSignIn() {
        Task {
            do {
                try await EmailService.shared.signInWithGoogle()

                guard let account = EmailService.shared.currentAccount else {
                    throw EmailServiceError.notAuthenticated
                }

                await MainActor.run {
                    AuthSessionCoordinator.completeLogin(account: account)
                    withAnimation {
                        showMainView = true
                    }
                }
            } catch {
                await MainActor.run {
                    loginErrorMessage = error.localizedDescription
                    showLoginError = true
                }
            }
        }
    }
}

// MARK: - Onboarding
struct OnboardingContentView: View {
    @State private var currentPage = 0
    let onLoginSuccess: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ZStack {
            TabView(selection: $currentPage) {
                WelcomePage().tag(0)
                FeaturePage(icon: "envelope.badge.shield.half.filled", iconColor: .blue,
                           title: "智能邮件管理", description: "连接您的邮箱，自动整理收件箱").tag(1)
                FeaturePage(icon: "brain.head.profile", iconColor: .purple,
                           title: "AI 智能分析", description: "自动提取待办事项，生成邮件摘要").tag(2)
                FeaturePage(icon: "clock.badge.checkmark", iconColor: .orange,
                           title: "时间胶囊回顾", description: "AI 自动总结过去一段时间的邮件").tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack {
                Spacer()
                PageIndicator(currentPage: currentPage, totalPages: 4).padding(.bottom, 20)

                HStack {
                    if currentPage < 3 {
                        Button("跳过") { onSkip() }.foregroundColor(.secondary)
                        Spacer()
                        Button(action: { withAnimation { currentPage += 1 } }) {
                            HStack {
                                Text("下一步")
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Color.accentColor)
                            .clipShape(Capsule())
                        }
                    } else {
                        Button(action: onLoginSuccess) {
                            HStack {
                                Image(systemName: "envelope.badge")
                                Text("连接邮箱")
                            }
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        Button("暂不连接") { onSkip() }
                            .foregroundColor(.secondary)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
        }
        .navigationBarHidden(true)
    }
}

// MARK: - Login
struct LoginContentView: View {
    let onProviderSelected: (EmailProvider) -> Void
    let onSuccess: () -> Void

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "envelope.badge.shield.half.filled")
                    .font(.system(size: 80))
                    .foregroundColor(.accentColor)

                Text("MailAI")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("智能邮件管理助手")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            VStack(spacing: 12) {
                ForEach(allProviders, id: \.self) { provider in
                    EmailProviderButton(provider: provider) {
                        onProviderSelected(provider)
                    }
                }
            }
            .padding(.horizontal)

            Spacer()

            Text("登录即表示您同意我们的隐私政策和服务条款")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .padding(.bottom)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var allProviders: [EmailProvider] {
        [.gmail, .qq, .email163, .outlook, .icloud, .yahoo]
    }
}

// MARK: - Email Setup
struct EmailSetupContentView: View {
    let provider: EmailProvider
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    // 使用 EmailService 内部的 imapService，确保连接状态被正确共享
    private var imapService: IMAPEmailService { EmailService.shared.imapService }
    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var showError = false
    @State private var errorMessage = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 账户信息
                VStack(alignment: .leading, spacing: 8) {
                    Text("账户信息")
                        .font(.headline)
                        .foregroundColor(.primary)

                    TextField("邮箱地址", text: $email)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)

                    SecureField(passwordFieldTitle, text: $password)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.password)

                    Text(passwordHint)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)

                // 服务器设置
                VStack(alignment: .leading, spacing: 8) {
                    Text("服务器设置")
                        .font(.headline)

                    HStack {
                        Text("IMAP 服务器:")
                        Spacer()
                        Text(currentConfig?.imapServer ?? "-")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("IMAP 端口:")
                        Spacer()
                        Text(String(currentConfig?.imapPort ?? 0))
                            .foregroundColor(.secondary)
                    }
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)
            }
            .padding()
        }
        .navigationTitle(provider.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("登录") {
                    connectAccount()
                }
                .fontWeight(.semibold)
                .disabled(email.isEmpty || password.isEmpty || isLoading)
            }
        }
        .overlay {
            if isLoading {
                ZStack {
                    Color.black.opacity(0.3).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("正在连接 \(provider.displayName)...")
                            .font(.subheadline)
                        Text("请稍候")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(32)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .alert("连接失败", isPresented: $showError) {
            Button("确定") { }
        } message: {
            Text(errorMessage)
        }
    }

    private var currentConfig: EmailProviderConfig? {
        EmailProviderConfig.configs[provider]
    }

    private var passwordFieldTitle: String {
        switch provider {
        case .qq, .email163: return "授权码"
        default: return "密码"
        }
    }

    private var passwordHint: String {
        switch provider {
        case .qq: return "请使用授权码登录"
        case .email163: return "请使用授权码登录"
        default: return "请输入您的密码"
        }
    }

    private func connectAccount() {
        guard let config = currentConfig else {
            errorMessage = "未找到服务器配置"
            showError = true
            return
        }

        isLoading = true
        errorMessage = ""

        Task {
            do {
                // 连接 IMAP（必须成功）
                try await imapService.connect(config: config, email: email, password: password)
                // 连接 SMTP（失败不影响登录）
                do {
                    try await EmailService.shared.smtpService.connect(config: config, email: email, password: password)
                } catch {
                    print("[EmailSetupContentView] SMTP 连接失败（不影响登录）: \(error)")
                }

                let account = EmailAccount(
                    email: email,
                    displayName: provider.displayName,
                    provider: provider,
                    isConnected: true,
                    lastSyncDate: Date()
                )

                EmailService.shared.isConnected = true
                EmailService.shared.currentProvider = provider
                EmailService.shared.currentAccount = account

                UserDefaults.standard.set(provider.rawValue, forKey: "email_provider")
                UserDefaults.standard.set(email, forKey: "email_account")
                try? SecureStore.shared.set(password, for: .emailPassword)
                UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
                AuthSessionCoordinator.completeLogin(account: account)

                await MainActor.run {
                    isLoading = false
                    onSuccess()
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = "连接失败：\(error.localizedDescription)"
                    showError = true
                }
            }
        }
    }
}

// MARK: - Components
struct WelcomePage: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "envelope.badge.shield.half.filled")
                .font(.system(size: 80))
                .foregroundStyle(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(.bottom, 16)
            Text("欢迎使用 MailAI")
                .font(.largeTitle)
                .fontWeight(.bold)
            Text("基于 AI 的智能邮件管理助手")
                .font(.title3)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .padding()
    }
}

struct FeaturePage: View {
    let icon: String
    let iconColor: Color
    let title: String
    let description: String

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 70))
                .foregroundStyle(LinearGradient(colors: [iconColor, iconColor.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(title)
                .font(.title)
                .fontWeight(.bold)
            Text(description)
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
        .padding()
    }
}

struct PageIndicator: View {
    let currentPage: Int
    let totalPages: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<totalPages, id: \.self) { index in
                Circle()
                    .fill(index == currentPage ? Color.accentColor : Color.gray.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
    }
}
