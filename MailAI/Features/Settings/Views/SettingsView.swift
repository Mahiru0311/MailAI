import SwiftUI

struct SettingsView: View {
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("autoExtractTodos") private var autoExtractTodos = true
    @AppStorage("autoSummarize") private var autoSummarize = false
    @AppStorage("offlineTranslation") private var offlineTranslation = true
    @AppStorage("aiProvider") private var aiProvider = "openai"
    @AppStorage("translationLanguage") private var translationLanguage = "zh"
    @State private var showingLogoutAlert = false
    @State private var showingLogin = false
    @ObservedObject private var authViewModel = AuthViewModel.shared
    @StateObject private var modelDownloadService = ModelDownloadService.shared

    var downloadedModelsCount: String {
        let count = modelDownloadService.downloadedModels.count
        return count > 0 ? "\(count) 个已下载" : "未下载"
    }

    var body: some View {
        NavigationStack {
            List {
                // 账户部分
                Section {
                    if authViewModel.isAuthenticated {
                        AccountRow(account: authViewModel.currentUser)
                    } else {
                        Button(action: { showingLogin = true }) {
                            HStack {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .font(.title)
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading) {
                                    Text("添加账户")
                                        .font(.headline)
                                    Text("连接您的邮箱")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .sheet(isPresented: $showingLogin) {
                            LoginView()
                        }
                    }
                } header: {
                    Text("账户")
                }
                .onReceive(NotificationCenter.default.publisher(for: .emailLoginSuccess)) { _ in
                    // 登录成功，刷新账户状态
                    authViewModel.checkAuthStatus()
                }

                // AI 设置部分
                Section {
                    NavigationLink {
                        AIProviderSettingsView()
                    } label: {
                        HStack {
                            Label("AI 提供商", systemImage: "brain")
                            Spacer()
                            Text(aiProviderDisplayName)
                                .foregroundColor(.secondary)
                        }
                    }

                    NavigationLink {
                        ModelManagementView()
                    } label: {
                        HStack {
                            Label("AI 模型管理", systemImage: "cpu")
                            Spacer()
                            Text(downloadedModelsCount)
                                .foregroundColor(.secondary)
                        }
                    }

                    NavigationLink {
                        ClassificationRulesView()
                    } label: {
                        HStack {
                            Label("分类规则", systemImage: "text.badge.checkmark")
                            Spacer()
                            Text("自定义")
                                .foregroundColor(.secondary)
                        }
                    }

                    NavigationLink {
                        SmartMailSettingsView()
                    } label: {
                        HStack {
                            Label("智能邮件处理", systemImage: "brain.head.profile")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Toggle(isOn: $autoExtractTodos) {
                        Label("自动提取待办", systemImage: "checklist")
                    }

                    Toggle(isOn: $autoSummarize) {
                        Label("自动生成摘要", systemImage: "text.alignleft")
                    }
                } header: {
                    Text("AI 功能")
                } footer: {
                    Text("开启自动提取待办后，收到邮件时会自动分析并提取待办事项。")
                }

                // 翻译设置部分
                Section {
                    NavigationLink {
                        TranslationSettingsView()
                    } label: {
                        HStack {
                            Label("默认翻译语言", systemImage: "character.bubble")
                            Spacer()
                            Text(translationLanguageDisplay)
                                .foregroundColor(.secondary)
                        }
                    }

                    Toggle(isOn: $offlineTranslation) {
                        Label("离线翻译缓存", systemImage: "arrow.down.circle")
                    }
                } header: {
                    Text("翻译")
                } footer: {
                    Text("开启离线缓存后，已翻译的内容可以在无网络时查看。")
                }

                // 通知设置部分
                Section {
                    Toggle(isOn: $notificationsEnabled) {
                        Label("推送通知", systemImage: "bell")
                    }

                    if notificationsEnabled {
                        NavigationLink {
                            NotificationSettingsView()
                        } label: {
                            Label("通知偏好", systemImage: "bell.badge")
                        }
                    }
                } header: {
                    Text("通知")
                }

                // 外观设置部分
                Section {
                    NavigationLink {
                        ThemeSettingsView()
                    } label: {
                        HStack {
                            Label("主题与外观", systemImage: "paintbrush")
                            Spacer()
                            Text(themeModeDisplay)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("外观")
                }

                // 隐私设置部分
                Section {
                    NavigationLink {
                        PrivacySettingsView()
                    } label: {
                        Label("隐私设置", systemImage: "hand.raised")
                    }

                    NavigationLink {
                        DataManagementView()
                    } label: {
                        Label("数据管理", systemImage: "externaldrive")
                    }
                } header: {
                    Text("隐私与数据")
                }

                // 关于部分
                Section {
                    HStack {
                        Label("版本", systemImage: "info.circle")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }

                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("关于 MailAI", systemImage: "questionmark.circle")
                    }

                    Link(destination: URL(string: "mailto:support@mailai.app")!) {
                        Label("联系支持", systemImage: "envelope")
                    }
                } header: {
                    Text("关于")
                }

                // 登出
                if authViewModel.isAuthenticated {
                    Section {
                        Button(role: .destructive, action: { showingLogoutAlert = true }) {
                            HStack {
                                Spacer()
                                Text("退出登录")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("设置")
            .alert("退出登录", isPresented: $showingLogoutAlert) {
                Button("取消", role: .cancel) { }
                Button("退出", role: .destructive) {
                    authViewModel.signOut()
                }
            } message: {
                Text("确定要退出当前账户吗？")
            }
        }
    }

    var aiProviderDisplayName: String {
        switch aiProvider {
        case "openai": return "OpenAI"
        case "anthropic": return "Anthropic"
        case "local": return "本地模型"
        default: return aiProvider
        }
    }

    var themeModeDisplay: String {
        DarkModeTheme.shared.currentMode.displayName
    }

    var translationLanguageDisplay: String {
        switch translationLanguage {
        case "zh": return "中文"
        case "en": return "英文"
        case "ja": return "日文"
        default: return translationLanguage
        }
    }
}

// MARK: - 账户行

struct AccountRow: View {
    let account: EmailAccount?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: account?.provider.icon ?? "person.circle.fill")
                .font(.system(size: 50))
                .foregroundColor(Color(hex: account?.provider.color ?? "#0078D4"))

            VStack(alignment: .leading, spacing: 4) {
                Text(account?.email ?? "未连接")
                    .font(.headline)
                Text(account?.provider.displayName ?? "未知")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let lastSync = account?.lastSyncDate {
                    Text("最后同步: \(lastSync, style: .relative)前")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
        }
    }
}

// MARK: - AI 提供商设置

struct AIProviderSettingsView: View {
    @AppStorage("aiProvider") private var aiProvider = "openai"
    @AppStorage("openaiModel") private var openaiModel = "gpt-4.1-mini"
    @State private var openaiApiKey = ""
    @State private var anthropicApiKey = ""

    var body: some View {
        List {
            Section {
                ForEach(["openai", "anthropic", "local"], id: \.self) { provider in
                    ProviderRow(
                        id: provider,
                        name: providerName(provider),
                        description: providerDescription(provider),
                        isSelected: aiProvider == provider
                    ) {
                        aiProvider = provider
                    }
                }
            } header: {
                Text("选择 AI 提供商")
            }

            if aiProvider == "openai" {
                Section {
                    SecureField("API Key", text: $openaiApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("模型", text: $openaiModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("OpenAI 配置")
                } footer: {
                    Text("API Key 会安全存储在 Keychain 中。默认模型为 gpt-4.1-mini，可改成你自己的 OpenAI 可用模型。获取 Key: https://platform.openai.com/api-keys")
                }
            }

            if aiProvider == "anthropic" {
                Section {
                    SecureField("API Key", text: $anthropicApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Anthropic API Key")
                } footer: {
                    Text("API Key 会安全存储在 Keychain 中。获取 Key: https://console.anthropic.com/settings/keys")
                }
            }

            if aiProvider == "local" {
                Section {
                    HStack {
                        Image(systemName: "cpu")
                            .foregroundColor(.accentColor)
                        Text("本地 Core ML 模型")
                    }
                } header: {
                    Text("本地模型")
                } footer: {
                    Text("使用设备端 AI 模型，保护隐私，无需网络连接。")
                }
            }
        }
        .navigationTitle("AI 提供商")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadSecureKeys)
        .onChange(of: openaiApiKey) { _, newValue in
            persistSecureValue(newValue, for: .openAIAPIKey)
        }
        .onChange(of: anthropicApiKey) { _, newValue in
            persistSecureValue(newValue, for: .anthropicAPIKey)
        }
    }

    func providerName(_ id: String) -> String {
        switch id {
        case "openai": return "OpenAI"
        case "anthropic": return "Anthropic"
        case "local": return "本地模型"
        default: return id
        }
    }

    func providerDescription(_ id: String) -> String {
        switch id {
        case "openai": return "使用 OpenAI Responses API"
        case "anthropic": return "预留 Anthropic 接入位"
        case "local": return "使用 Core ML 端侧模型"
        default: return ""
        }
    }

    private func loadSecureKeys() {
        SecureStore.shared.migrateLegacyValues()
        openaiApiKey = SecureStore.shared.string(for: .openAIAPIKey) ?? ""
        anthropicApiKey = SecureStore.shared.string(for: .anthropicAPIKey) ?? ""
    }

    private func persistSecureValue(_ value: String, for key: SecureStoreKey) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            SecureStore.shared.removeValue(for: key)
            return
        }

        try? SecureStore.shared.set(trimmed, for: key)
    }
}

struct ProviderRow: View {
    let id: String
    let name: String
    let description: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.accentColor)
                }
            }
        }
    }
}

// MARK: - 翻译设置

struct TranslationSettingsView: View {
    @AppStorage("translationLanguage") private var translationLanguage = "zh"

    let languages = [
        ("zh", "中文"),
        ("en", "英文"),
        ("ja", "日文"),
        ("ko", "韩文"),
        ("fr", "法文"),
        ("de", "德文")
    ]

    var body: some View {
        List {
            Section {
                ForEach(languages, id: \.0) { lang in
                    Button(action: { translationLanguage = lang.0 }) {
                        HStack {
                            Text(lang.1)
                                .foregroundColor(.primary)
                            Spacer()
                            if translationLanguage == lang.0 {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            } header: {
                Text("默认翻译目标语言")
            }
        }
        .navigationTitle("翻译设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 通知设置

struct NotificationSettingsView: View {
    @StateObject private var notificationService = EmailNotificationService.shared
    @State private var showingAddSender = false
    @State private var newSenderEmail = ""
    @State private var newSenderName = ""
    @State private var showingAddKeyword = false
    @State private var newKeyword = ""

    var body: some View {
        List {
            // 开关部分
            Section {
                Toggle("开启邮件通知", isOn: $notificationService.settings.isEnabled)
                    .onChange(of: notificationService.settings.isEnabled) { _, _ in
                        notificationService.saveSettings()
                    }
            }

            if notificationService.settings.isEnabled {
                // 通知类型
                Section {
                    Picker("通知类型", selection: $notificationService.settings.notificationType) {
                        ForEach(EmailNotificationSettings.NotificationType.allCases, id: \.self) { type in
                            Label(type.displayName, systemImage: type.icon)
                                .tag(type)
                        }
                    }
                    .onChange(of: notificationService.settings.notificationType) { _, _ in
                        notificationService.saveSettings()
                    }
                } header: {
                    Text("通知类型")
                } footer: {
                    Text(notificationTypeDescription)
                }

                // 文件夹选择
                Section {
                    ForEach(Array(notificationService.settings.emailFolders), id: \.self) { folder in
                        HStack {
                            Label(folder.displayName, systemImage: folder.icon)
                            Spacer()
                            Button {
                                notificationService.settings.removeFolder(folder)
                                notificationService.saveSettings()
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundColor(.red)
                            }
                        }
                    }

                    Menu {
                        ForEach(EmailFolder.allCases.filter { !notificationService.settings.emailFolders.contains($0) }, id: \.self) { folder in
                            Button {
                                notificationService.settings.addFolder(folder)
                                notificationService.saveSettings()
                            } label: {
                                Label(folder.displayName, systemImage: folder.icon)
                            }
                        }
                    } label: {
                        Label("添加文件夹", systemImage: "plus.circle")
                    }
                } header: {
                    Text("通知文件夹")
                }

                // 通知选项
                Section {
                    Toggle("仅通知未读邮件", isOn: $notificationService.settings.onlyUnread)
                        .onChange(of: notificationService.settings.onlyUnread) { _, _ in
                            notificationService.saveSettings()
                        }

                    Toggle("重要发件人邮件", isOn: $notificationService.settings.notifyImportantSenders)
                        .onChange(of: notificationService.settings.notifyImportantSenders) { _, _ in
                            notificationService.saveSettings()
                        }

                    Toggle("星标邮件", isOn: $notificationService.settings.notifyStarred)
                        .onChange(of: notificationService.settings.notifyStarred) { _, _ in
                            notificationService.saveSettings()
                        }

                    Toggle("带附件邮件", isOn: $notificationService.settings.notifyWithAttachments)
                        .onChange(of: notificationService.settings.notifyWithAttachments) { _, _ in
                            notificationService.saveSettings()
                        }

                    Toggle("显示邮件预览", isOn: $notificationService.settings.showPreview)
                        .onChange(of: notificationService.settings.showPreview) { _, _ in
                            notificationService.saveSettings()
                        }
                } header: {
                    Text("通知选项")
                }

                // 重要发件人
                Section {
                    ForEach(notificationService.settings.importantSenders) { sender in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(sender.name ?? sender.email)
                                    .font(.headline)
                                Text(sender.email)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                notificationService.removeImportantSender(email: sender.email)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        showingAddSender = true
                    } label: {
                        Label("添加重要发件人", systemImage: "plus.circle")
                    }
                } header: {
                    Text("重要发件人")
                } footer: {
                    Text("来自重要发件人的邮件会获得更高优先级的通知。")
                }

                // 自定义关键词
                Section {
                    ForEach(notificationService.settings.notificationKeywords, id: \.self) { keyword in
                        HStack {
                            Text(keyword)
                            Spacer()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                notificationService.removeKeyword(keyword)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        showingAddKeyword = true
                    } label: {
                        Label("添加关键词", systemImage: "plus.circle")
                    }
                } header: {
                    Text("自定义关键词")
                } footer: {
                    Text("邮件主题或正文中包含这些关键词时会发送通知。")
                }

                // 免打扰设置
                Section {
                    Toggle("开启免打扰", isOn: $notificationService.settings.doNotDisturbEnabled)
                        .onChange(of: notificationService.settings.doNotDisturbEnabled) { _, _ in
                            notificationService.saveSettings()
                        }

                    if notificationService.settings.doNotDisturbEnabled {
                        Stepper(
                            "开始时间: \(formatHour(notificationService.settings.doNotDisturbStart))",
                            value: $notificationService.settings.doNotDisturbStart,
                            in: 0...23
                        )
                        .onChange(of: notificationService.settings.doNotDisturbStart) { _, _ in
                            notificationService.saveSettings()
                        }

                        Stepper(
                            "结束时间: \(formatHour(notificationService.settings.doNotDisturbEnd))",
                            value: $notificationService.settings.doNotDisturbEnd,
                            in: 0...23
                        )
                        .onChange(of: notificationService.settings.doNotDisturbEnd) { _, _ in
                            notificationService.saveSettings()
                        }
                    }
                } header: {
                    Text("免打扰")
                } footer: {
                    Text("在免打扰时间段内不会发送通知。")
                }
            }
        }
        .navigationTitle("通知设置")
        .navigationBarTitleDisplayMode(.inline)
        .alert("添加重要发件人", isPresented: $showingAddSender) {
            TextField("邮箱地址", text: $newSenderEmail)
                .textContentType(.emailAddress)
            TextField("显示名称（可选）", text: $newSenderName)
            Button("取消", role: .cancel) {
                newSenderEmail = ""
                newSenderName = ""
            }
            Button("添加") {
                if !newSenderEmail.isEmpty {
                    notificationService.addImportantSender(email: newSenderEmail, name: newSenderName.isEmpty ? nil : newSenderName)
                    newSenderEmail = ""
                    newSenderName = ""
                }
            }
        }
        .alert("添加关键词", isPresented: $showingAddKeyword) {
            TextField("关键词", text: $newKeyword)
            Button("取消", role: .cancel) {
                newKeyword = ""
            }
            Button("添加") {
                if !newKeyword.isEmpty {
                    notificationService.addKeyword(newKeyword)
                    newKeyword = ""
                }
            }
        }
    }

    var notificationTypeDescription: String {
        switch notificationService.settings.notificationType {
        case .all:
            return "收到所有邮件时都会发送通知"
        case .important:
            return "仅在收到重要邮件时发送通知（包含关键词或来自重要发件人）"
        case .starred:
            return "仅在收到星标邮件时发送通知"
        case .custom:
            return "根据您设置的关键词和发件人规则发送通知"
        }
    }

    func formatHour(_ hour: Int) -> String {
        if hour == 0 {
            return "12:00 AM"
        } else if hour < 12 {
            return "\(hour):00 AM"
        } else if hour == 12 {
            return "12:00 PM"
        } else {
            return "\(hour - 12):00 PM"
        }
    }
}

// MARK: - 隐私设置

struct PrivacySettingsView: View {
    @AppStorage("localProcessingOnly") private var localProcessingOnly = true
    @AppStorage("analyticsEnabled") private var analyticsEnabled = false

    var body: some View {
        List {
            Section {
                Toggle("本地处理优先", isOn: $localProcessingOnly)
            } header: {
                Text("数据处理")
            } footer: {
                Text("开启后，邮件内容将在设备端处理，不会上传到服务器。")
            }

            Section {
                Toggle("发送使用统计", isOn: $analyticsEnabled)
            } header: {
                Text("分析")
            } footer: {
                Text("帮助我们改进 MailAI 的功能体验。")
            }

            Section {
                NavigationLink {
                    PrivacyPolicyView()
                } label: {
                    Text("隐私政策")
                }

                NavigationLink {
                    TermsOfServiceView()
                } label: {
                    Text("服务条款")
                }
            } header: {
                Text("法律")
            }
        }
        .navigationTitle("隐私设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 数据管理

struct DataManagementView: View {
    @State private var cacheSize = "23.5 MB"
    @State private var showingClearAlert = false

    var body: some View {
        List {
            Section {
                HStack {
                    Text("缓存大小")
                    Spacer()
                    Text(cacheSize)
                        .foregroundColor(.secondary)
                }

                Button(role: .destructive, action: { showingClearAlert = true }) {
                    Text("清除缓存")
                }
            } header: {
                Text("存储")
            }

            Section {
                Button(role: .destructive) {
                    // 导出并删除所有数据
                } label: {
                    Text("导出并删除所有数据")
                }
            } header: {
                Text("数据删除")
            }
        }
        .navigationTitle("数据管理")
        .navigationBarTitleDisplayMode(.inline)
        .alert("清除缓存", isPresented: $showingClearAlert) {
            Button("取消", role: .cancel) { }
            Button("清除", role: .destructive) {
                cacheSize = "0 MB"
            }
        } message: {
            Text("确定要清除所有缓存数据吗？这不会影响您的邮件和设置。")
        }
    }
}

// MARK: - 关于视图

struct AboutView: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .font(.system(size: 60))
                        .foregroundColor(.accentColor)

                    Text("MailAI")
                        .font(.title)
                        .fontWeight(.bold)

                    Text("版本 1.0.0")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("基于大模型的智能邮件管理")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }

            Section {
                Link(destination: URL(string: "https://mailai.app")!) {
                    Label("官方网站", systemImage: "globe")
                }

                Link(destination: URL(string: "https://mailai.app/privacy")!) {
                    Label("隐私政策", systemImage: "hand.raised")
                }

                Link(destination: URL(string: "https://mailai.app/terms")!) {
                    Label("服务条款", systemImage: "doc.text")
                }
            } header: {
                Text("链接")
            }

            Section {
                HStack {
                    Text("设计")
                    Spacer()
                    Text("Apple Human Interface Guidelines")
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("开发")
                    Spacer()
                    Text("MailAI Team")
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("Credits")
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 隐私政策视图

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("隐私政策")
                    .font(.title)
                    .fontWeight(.bold)

                Text("""
                MailAI 致力于保护您的隐私。本隐私政策说明了我们如何处理您的数据。

                **数据收集**
                我们仅收集提供服务质量所需的最少数据。

                **本地处理**
                您的邮件内容默认在设备端处理，不会上传到我们的服务器。

                **云端处理**
                如需使用云端 AI 功能，数据将仅用于处理您的请求。

                **数据安全**
                我们采用行业标准的安全措施保护您的数据。

                **联系我们**
                如有任何隐私相关问题，请联系 privacy@mailai.app
                """)
                .font(.body)
            }
            .padding()
        }
        .navigationTitle("隐私政策")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 服务条款视图

struct TermsOfServiceView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("服务条款")
                    .font(.title)
                    .fontWeight(.bold)

                Text("""
                欢迎使用 MailAI。使用我们的服务即表示您同意以下条款。

                **服务描述**
                MailAI 提供基于 AI 的邮件管理服务。

                **使用规范**
                • 您需对账户安全负责
                • 不得滥用服务
                • 遵守当地法律法规

                **免责声明**
                服务按"现状"提供，我们不对服务做任何保证。

                **联系我们**
                如有问题，请联系 support@mailai.app
                """)
                .font(.body)
            }
            .padding()
        }
        .navigationTitle("服务条款")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SettingsView()
}
