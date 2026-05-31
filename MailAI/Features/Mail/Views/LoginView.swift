import SwiftUI

struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = LoginViewModel()
    var onSuccess: (() -> Void)? = nil  // 登录成功回调

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                // Logo 和标题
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

                // 邮箱提供商列表
                VStack(spacing: 12) {
                    ForEach(allProviders, id: \.self) { provider in
                        EmailProviderButton(provider: provider) {
                            viewModel.selectedProvider = provider
                            if provider == .gmail {
                                viewModel.signInWithGoogle {
                                    dismiss()
                                    onSuccess?()
                                }
                            } else {
                                viewModel.showEmailSetup = true
                            }
                        }
                    }
                }
                .padding(.horizontal)

                Spacer()

                // 隐私提示
                Text("登录即表示您同意我们的隐私政策和服务条款")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.bottom)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
            }
            .alert("登录失败", isPresented: $viewModel.showError) {
                Button("确定") { }
            } message: {
                Text(viewModel.errorMessage)
            }
            .sheet(isPresented: $viewModel.showEmailSetup) {
                EmailSetupView(provider: viewModel.selectedProvider, onSuccess: {
                    viewModel.showEmailSetup = false
                    // 关闭 LoginView sheet
                    dismiss()
                    // 调用成功回调
                    onSuccess?()
                })
            }
            .overlay {
                if viewModel.isLoading {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                        VStack(spacing: 16) {
                            ProgressView()
                                .scaleEffect(1.5)
                            Text("正在连接...")
                                .font(.subheadline)
                        }
                        .padding(32)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    /// 所有支持的邮箱提供商
    private var allProviders: [EmailProvider] {
        [.gmail, .qq, .email163, .outlook, .icloud, .yahoo]
    }
}

// MARK: - 邮箱提供商按钮

struct EmailProviderButton: View {
    let provider: EmailProvider
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: provider.icon)
                    .font(.title2)
                    .foregroundStyle(Color(hex: provider.color))
                    .frame(width: 40, height: 40)
                    .background(Color(hex: provider.color).opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
                        .font(.headline)
                        .foregroundColor(.primary)

                    Text(providerHint)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private var providerHint: String {
        switch provider {
        case .gmail: return "登录邮箱"
        case .qq: return "IMAP 授权码登录"
        case .email163: return "IMAP 授权码登录"
        case .outlook: return "IMAP 密码登录"
        case .icloud: return "IMAP 密码登录"
        case .yahoo: return "IMAP 密码登录"
        case .other: return "手动配置"
        }
    }
}

// MARK: - 邮箱设置视图（统一入口）

struct EmailSetupView: View {
    @Environment(\.dismiss) private var dismiss
    // 使用 EmailService 内部的 imapService，确保连接状态被正确共享
    private var imapService: IMAPEmailService { EmailService.shared.imapService }

    let provider: EmailProvider
    var onSuccess: (() -> Void)? = nil  // 登录成功回调

    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var showError = false
    @State private var errorMessage = ""

    // 自定义设置
    @State private var customIMAPServer = ""
    @State private var customIMAPPort = "993"
    @State private var isPasswordVisible = false

    var body: some View {
        VStack(spacing: 0) {
            // 自定义导航栏
            HStack {
                Button("取消") { dismiss() }
                    .frame(width: 60, alignment: .leading)

                Spacer()

                Text(provider.displayName)
                    .font(.headline)

                Spacer()

                Button("登录") { connectAccount() }
                    .fontWeight(.semibold)
                    .frame(width: 60, alignment: .trailing)
                    .disabled(email.isEmpty || password.isEmpty || isLoading)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)

            Divider()

            formContent
        }
        .overlay {
            if isLoading {
                ZStack {
                    Color.black.opacity(0.3).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.5)
                        Text("正在连接 \(provider.displayName)...").font(.subheadline)
                        Text("请稍候").font(.caption).foregroundColor(.secondary)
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

    @ViewBuilder
    private var formContent: some View {
        Form {
            Section {
                TextField("邮箱地址", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)

                if isPasswordVisible {
                    TextField(passwordFieldTitle, text: $password)
                        .textContentType(.password)
                        .autocapitalization(.none)
                } else {
                    SecureField(passwordFieldTitle, text: $password)
                        .textContentType(.password)
                }

                Button("显示/隐藏") { isPasswordVisible.toggle() }
            } header: {
                Text("账户信息")
            } footer: {
                Text(passwordHint)
            }

            if provider == .other {
                Section {
                    TextField("IMAP 服务器", text: $customIMAPServer)
                        .autocapitalization(.none)
                    TextField("IMAP 端口", text: $customIMAPPort)
                        .keyboardType(.numberPad)
                } header: {
                    Text("服务器设置")
                }
            } else {
                Section {
                    LabeledContent("IMAP 服务器", value: currentConfig?.imapServer ?? "-")
                    LabeledContent("IMAP 端口", value: String(currentConfig?.imapPort ?? 0))
                } header: {
                    Text("服务器设置")
                }
            }
        }
    }

    private var currentConfig: EmailProviderConfig? {
        EmailProviderConfig.configs[provider]
    }

    private var passwordFieldTitle: String {
        switch provider {
        case .qq, .email163:
            return "授权码"
        default:
            return "密码"
        }
    }

    private var passwordHint: String {
        switch provider {
        case .qq:
            return "请使用授权码登录：邮箱设置 → 账户 → 开启 IMAP/SMTP → 生成授权码"
        case .email163:
            return "请使用授权码登录：邮箱设置 → POP3/SMTP/IMAP → 开启 IMAP → 获取授权码"
        case .outlook, .icloud, .yahoo:
            return "请输入您的邮箱密码"
        default:
            return "请咨询您的邮箱服务提供商"
        }
    }

    private func connectAccount() {
        isLoading = true
        errorMessage = ""

        Task {
            print("开始连接邮箱: \(provider.displayName)")
            print("邮箱: \(email)")
            print("服务器: \(currentConfig?.imapServer ?? "unknown")")

            do {
                // 构建配置
                let config: EmailProviderConfig

                if provider == .other {
                    // 自定义配置
                    guard let port = Int(customIMAPPort), !customIMAPServer.isEmpty else {
                        errorMessage = "请填写完整的服务器设置"
                        showError = true
                        isLoading = false
                        return
                    }
                    config = EmailProviderConfig(
                        name: "自定义",
                        imapServer: customIMAPServer,
                        imapPort: port,
                        smtpServer: "",
                        smtpPort: 0,
                        useSSL: true,
                        authType: .password
                    )
                } else if let predefined = currentConfig {
                    config = predefined
                } else {
                    errorMessage = "未找到 \(provider.displayName) 的服务器配置"
                    showError = true
                    isLoading = false
                    return
                }

                print("正在连接服务器: \(config.imapServer):\(config.imapPort)")

                // 连接 IMAP 服务器（必须成功）
                print("[EmailSetupView] 开始 IMAP 连接...")
                try await imapService.connect(
                    config: config,
                    email: email,
                    password: password
                )
                print("[EmailSetupView] IMAP 连接成功！")

                // 保存账户信息
                let account = EmailAccount(
                    email: email,
                    displayName: provider.displayName,
                    provider: provider,
                    isConnected: true,
                    lastSyncDate: Date()
                )

                // 保存到 UserDefaults
                UserDefaults.standard.set(provider.rawValue, forKey: "email_provider")
                UserDefaults.standard.set(email, forKey: "email_account")
                try? SecureStore.shared.set(password, for: .emailPassword)
                UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")

                // 更新 EmailService
                EmailService.shared.isConnected = true
                EmailService.shared.currentProvider = provider
                EmailService.shared.currentAccount = account

                AuthSessionCoordinator.completeLogin(account: account)

                // 在主线程关闭 loading 和调用回调
                await MainActor.run {
                    isLoading = false
                    onSuccess?()
                }

                // SMTP 连接在后台进行（不阻塞登录流程）
                Task {
                    do {
                        try await EmailService.shared.smtpService.connect(
                            config: config,
                            email: email,
                            password: password
                        )
                        print("[EmailSetupView] SMTP 后台连接成功！")
                    } catch {
                        print("[EmailSetupView] SMTP 后台连接失败: \(error)")
                    }
                }

            } catch {
                print("[EmailSetupView] 连接失败: \(error)")
                await MainActor.run {
                    errorMessage = "连接失败：\(error.localizedDescription)\n\n请检查：\n1. 邮箱地址是否正确\n2. 授权码/密码是否正确\n3. 邮箱是否开启了 IMAP 服务"
                    isLoading = false
                    // 先显示错误，然后再允许关闭
                    showError = true
                }
            }
        }
    }

    private func saveAccount(provider: EmailProvider, email: String, password: String) {
        UserDefaults.standard.set(provider.rawValue, forKey: "email_provider")
        UserDefaults.standard.set(email, forKey: "email_account")
        try? SecureStore.shared.set(password, for: .emailPassword)
        // 设置已登录
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")

        // 直接更新 EmailService 和 AuthViewModel 的状态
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

        AuthSessionCoordinator.completeLogin(account: account)
        print("[EmailSetupView] 已设置 isAuthenticated = true")
    }
}

// MARK: - 功能介绍行

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.accentColor)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - 登录视图模型

@MainActor
class LoginViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var showError = false
    @Published var showEmailSetup = false
    @Published var errorMessage = ""
    @Published var selectedProvider: EmailProvider = .gmail

    private let emailService = EmailService.shared

    func signInWithGoogle(onSuccess: @escaping () -> Void) {
        isLoading = true

        Task {
            do {
                try await emailService.signInWithGoogle()

                guard let account = emailService.currentAccount else {
                    throw EmailServiceError.notAuthenticated
                }

                AuthSessionCoordinator.completeLogin(account: account)
                isLoading = false
                onSuccess()
            } catch {
                isLoading = false
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

// MARK: - 预览

#Preview {
    LoginView()
}
