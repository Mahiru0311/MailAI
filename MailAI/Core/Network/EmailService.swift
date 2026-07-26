import Foundation
import AuthenticationServices

// MARK: - 邮件服务（完整版）

@MainActor
class EmailService: ObservableObject {
    static let shared = EmailService()

    @Published var isConnected = false
    @Published var isLoading = false
    @Published var error: Error?
    @Published var currentProvider: EmailProvider?

    // 未读数 - 代理到 imapService
    var unreadCount: Int {
        get { imapService.unreadCount }
        set { imapService.unreadCount = newValue }
    }

    // IMAP 和 SMTP 服务
    let imapService = IMAPEmailService()
    let smtpService = SMTPEmailService()

    private let gmailAuth = GmailAuthService.shared
    private let imapGmailService = IMAPService()
    var currentAccount: EmailAccount?

    private init() {
        SecureStore.shared.migrateLegacyValues()
    }

    // MARK: - 邮箱账户管理

    /// IMAP/IMAPS 邮箱登录
    func signInWithIMAP(provider: EmailProvider, email: String, password: String) async throws {
        guard let config = EmailProviderConfig.configs[provider] else {
            throw EmailServiceError.unsupportedProvider
        }

        isLoading = true
        error = nil

        do {
            // 连接 IMAP 服务器
            try await imapService.connect(config: config, email: email, password: password)

            // 连接 SMTP 服务器
            try await smtpService.connect(config: config, email: email, password: password)

            // 保存账户信息
            self.currentAccount = EmailAccount(
                email: email,
                displayName: provider.displayName,
                provider: provider,
                isConnected: true,
                lastSyncDate: Date()
            )
            self.currentProvider = provider
            self.isConnected = true

            // 保存非敏感账户信息，密码交给 Keychain
            UserDefaults.standard.set(provider.rawValue, forKey: "email_provider")
            UserDefaults.standard.set(email, forKey: "email_account")
            try? SecureStore.shared.set(password, for: .emailPassword)

            isLoading = false
        } catch {
            isLoading = false
            self.error = error
            throw error
        }
    }

    /// Gmail 登录
    func signInWithGoogle() async throws {
        try await gmailAuth.signIn(presentationContextProvider: gmailAuth)
        self.isConnected = gmailAuth.isAuthenticated
        if gmailAuth.isAuthenticated {
            let account = EmailAccount(
                email: gmailAuth.userEmail,
                displayName: gmailAuth.userName,
                provider: .gmail,
                isConnected: true,
                lastSyncDate: Date()
            )
            self.currentAccount = account
            self.currentProvider = .gmail

            UserDefaults.standard.set(EmailProvider.gmail.rawValue, forKey: "email_provider")
            UserDefaults.standard.set(gmailAuth.userEmail, forKey: "email_account")
        }
    }

    /// 检查是否已登录
    func checkAuthStatus() async -> Bool {
        // 检查 Gmail 认证状态
        gmailAuth.loadSavedAuthData()
        if gmailAuth.isAuthenticated && gmailAuth.accessToken.isEmpty {
            do {
                try await gmailAuth.silentSignIn()
            } catch {
                gmailAuth.signOut()
            }
        }

        // 检查是否有 Gmail 账户
        if gmailAuth.isAuthenticated && !gmailAuth.userEmail.isEmpty {
            isConnected = true
            currentProvider = .gmail
            currentAccount = EmailAccount(
                email: gmailAuth.userEmail,
                displayName: gmailAuth.userName,
                provider: .gmail,
                isConnected: true,
                lastSyncDate: Date()
            )
            return true
        }

        // 检查是否有 IMAP 账户
        if let providerStr = UserDefaults.standard.string(forKey: "email_provider"),
           let email = UserDefaults.standard.string(forKey: "email_account"),
           !email.isEmpty {
            let provider = EmailProvider(rawValue: providerStr) ?? .other

            // 尝试重新连接
            if let password = SecureStore.shared.string(for: .emailPassword),
               let config = EmailProviderConfig.configs[provider] {
                do {
                    try await imapService.connect(config: config, email: email, password: password)
                    try await smtpService.connect(config: config, email: email, password: password)
                    isConnected = true
                    currentProvider = provider
                    currentAccount = EmailAccount(
                        email: email,
                        displayName: provider.displayName,
                        provider: provider,
                        isConnected: true,
                        lastSyncDate: Date()
                    )
                    return true
                } catch {
                    // 连接失败
                    isConnected = false
                    return false
                }
            }

            currentAccount = EmailAccount(
                email: email,
                displayName: provider.displayName,
                provider: provider,
                isConnected: false,
                lastSyncDate: nil
            )
        }

        isConnected = false
        return false
    }

    /// 重新连接
    func reconnect() async throws {
        guard let account = currentAccount else {
            throw EmailServiceError.notAuthenticated
        }

        guard let provider = currentProvider else {
            throw EmailServiceError.notAuthenticated
        }

        // 获取保存的密码
        let password = SecureStore.shared.string(for: .emailPassword) ?? ""
        guard !password.isEmpty else {
            throw EmailServiceError.notAuthenticated
        }

        // 重新连接 IMAP
        if let config = EmailProviderConfig.configs[provider] {
            try await imapService.connect(config: config, email: account.email, password: password)
        }

        // 重新连接 SMTP
        if let config = EmailProviderConfig.configs[provider] {
            try await smtpService.connect(config: config, email: account.email, password: password)
        }

        self.isConnected = true
    }

    /// 退出登录
    func signOut() async {
        gmailAuth.signOut()
        await clearAccessToken()

        // 断开 IMAP/SMTP 连接
        await imapService.disconnect()
        await smtpService.disconnect()

        // 清理 IMAP 账户数据，保留引导状态
        UserDefaults.standard.removeObject(forKey: "email_provider")
        UserDefaults.standard.removeObject(forKey: "email_account")
        UserDefaults.standard.removeObject(forKey: "email_password")
        SecureStore.shared.removeValue(for: .emailPassword)
        SecureStore.shared.removeValue(for: .gmailRefreshToken)
        SecureStore.shared.removeValue(for: .gmailAccessToken)

        self.currentAccount = nil
        self.currentProvider = nil
        self.isConnected = false
    }

    // MARK: - 获取邮件

    /// 获取邮件列表
    func fetchEmails(folder: EmailFolder, limit: Int = 50, offset: Int = 0) async throws -> [Email] {
        print("[EmailService] fetchEmails() 被调用, isConnected=\(isConnected)")

        // 如果未连接且有保存的凭据，尝试重新连接
        if !isConnected {
            if let provider = UserDefaults.standard.string(forKey: "email_provider"),
               let email = UserDefaults.standard.string(forKey: "email_account"),
               let password = SecureStore.shared.string(for: .emailPassword),
               let config = EmailProviderConfig.configs[EmailProvider(rawValue: provider) ?? .other] {
                print("[EmailService] 尝试重新连接 IMAP...")
                do {
                    try await imapService.connect(config: config, email: email, password: password)
                    self.isConnected = true
                    print("[EmailService] IMAP 重新连接成功")
                } catch {
                    print("[EmailService] IMAP 重新连接失败: \(error)")
                    throw EmailServiceError.notConnected
                }
            } else {
                print("[EmailService] 没有保存的凭据，抛出错误")
                throw EmailServiceError.notConnected
            }
        }

        isLoading = true
        error = nil

        defer { isLoading = false }

        // 根据提供商选择获取方式
        if currentProvider == .gmail {
            // Gmail 使用 API（401 时自动刷新 token 重试）
            return try await withGmailToken { accessToken in
                try await self.imapGmailService.fetchEmails(
                    folder: folder.rawValue,
                    accessToken: accessToken,
                    maxResults: limit,
                    offset: offset
                )
            }
        } else {
            // IMAP 邮箱
            print("[EmailService] 使用 IMAP 获取邮件")
            return try await imapService.fetchEmailList(folder: folder, limit: limit, offset: offset)
        }
    }

    /// 获取单个邮件详情
    func fetchEmailDetail(messageId: String) async throws -> Email? {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            return try await withGmailToken { accessToken in
                try await self.imapGmailService.fetchEmailDetail(messageId: messageId, accessToken: accessToken)
            }
        } else {
            return try await imapService.fetchEmailDetail(messageId: messageId)
        }
    }

    /// 获取文件夹列表
    func listFolders() async throws -> [EmailFolder] {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            return EmailFolder.allCases
        } else {
            return try await imapService.listFolders()
        }
    }

    /// 获取未读邮件数
    func getUnreadCount(folder: EmailFolder = .inbox) async throws -> Int {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            // Gmail API 方式
            return try await withGmailToken { accessToken in
                try await self.imapGmailService.getUnreadCount(folder: folder.rawValue, accessToken: accessToken)
            }
        } else {
            return try await imapService.getUnreadCount(folder: folder)
        }
    }

    // MARK: - 邮件操作

    /// 标记邮件为已读
    func markAsRead(_ emailId: String) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            try await withGmailToken { accessToken in
                try await self.imapGmailService.modifyEmail(emailId: emailId, flags: [.seen], accessToken: accessToken)
            }
        } else {
            try await imapService.markAsRead(emailId)
        }
    }

    /// 标记邮件为未读
    func markAsUnread(_ emailId: String) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            try await withGmailToken { accessToken in
                try await self.imapGmailService.modifyEmail(emailId: emailId, flags: [], accessToken: accessToken)
            }
        } else {
            try await imapService.markAsUnread(emailId)
        }
    }

    /// 添加星标
    func addStar(_ emailId: String) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            try await withGmailToken { accessToken in
                try await self.imapGmailService.modifyEmail(emailId: emailId, flags: [.flagged], accessToken: accessToken)
            }
        } else {
            try await imapService.addStar(emailId)
        }
    }

    /// 移除星标
    func removeStar(_ emailId: String) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            // Gmail 需要特殊处理
            return
        } else {
            try await imapService.removeStar(emailId)
        }
    }

    /// 移动邮件到文件夹
    func moveEmail(_ emailId: String, to folder: EmailFolder) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            try await withGmailToken { accessToken in
                try await self.imapGmailService.moveEmail(emailId: emailId, toFolder: folder.rawValue, accessToken: accessToken)
            }
        } else {
            try await imapService.moveEmail(emailId, toFolder: folder)
        }
    }

    /// 删除邮件
    func deleteEmail(_ emailId: String) async throws {
        guard isConnected else {
            throw EmailServiceError.notConnected
        }

        if currentProvider == .gmail {
            // Gmail API 移动到垃圾箱
            try await withGmailToken { accessToken in
                try await self.imapGmailService.moveEmail(emailId: emailId, toFolder: "TRASH", accessToken: accessToken)
            }
        } else {
            try await imapService.deleteEmail(emailId)
        }
    }

    // MARK: - 发送邮件

    /// 发送邮件
    func sendEmail(to: String, subject: String, body: String, cc: String? = nil, bcc: String? = nil) async throws {
        isLoading = true
        defer { isLoading = false }

        if currentProvider == .gmail {
            // Gmail 使用 API 发送
            try await withGmailToken { accessToken in
                try await self.imapGmailService.sendEmail(to: to, subject: subject, body: body, cc: cc, bcc: bcc, accessToken: accessToken)
            }
        } else {
            // SMTP 发送 - 先检查 SMTP 是否连接，如果没有则尝试重新连接
            if !smtpService.isConnected {
                print("[EmailService] SMTP 未连接，尝试快速重连...")

                // 首先尝试快速重连（使用已保存的凭据）
                do {
                    try await smtpService.quickReconnect()
                    print("[EmailService] SMTP 快速重连成功")
                } catch {
                    print("[EmailService] 快速重连失败，尝试从 UserDefaults 获取凭据...")
                    // 快速重连失败，尝试从 UserDefaults 获取
                    guard let providerStr = UserDefaults.standard.string(forKey: "email_provider"),
                          let email = UserDefaults.standard.string(forKey: "email_account"),
                          let password = SecureStore.shared.string(for: .emailPassword),
                          let config = EmailProviderConfig.configs[EmailProvider(rawValue: providerStr) ?? .other] else {
                        print("[EmailService] 没有保存的 SMTP 凭据")
                        throw EmailServiceError.smtpNotConnected
                    }
                    print("[EmailService] 使用 UserDefaults 凭据连接 SMTP...")
                    try await smtpService.connect(config: config, email: email, password: password)
                    print("[EmailService] SMTP 连接成功")
                }
            }

            // 检查连接状态
            guard smtpService.isConnected else {
                print("[EmailService] SMTP 仍然未连接")
                throw EmailServiceError.smtpNotConnected
            }

            print("[EmailService] 开始发送邮件到 \(to)")
            try await smtpService.sendSimpleEmail(to: to, subject: subject, body: body, cc: cc, bcc: bcc)
            print("[EmailService] 邮件发送成功")
        }
    }

    // MARK: - Token 管理

    private func getAccessToken() async -> String? {
        if !gmailAuth.accessToken.isEmpty {
            return gmailAuth.accessToken
        }
        return SecureStore.shared.string(for: .gmailAccessToken)
    }

    /// access token 过期（401）时用 refresh token 静默刷新一次，返回新 token
    private func refreshAccessToken() async -> String? {
        do {
            try await gmailAuth.silentSignIn()
            return gmailAuth.accessToken.isEmpty ? nil : gmailAuth.accessToken
        } catch {
            print("[EmailService] Gmail token 刷新失败: \(error)")
            return nil
        }
    }

    /// 执行 Gmail API 调用；401 时自动刷新 token 并重试一次
    private func withGmailToken<T>(_ operation: (String) async throws -> T) async throws -> T {
        guard let accessToken = await getAccessToken() else {
            throw EmailServiceError.notAuthenticated
        }
        do {
            return try await operation(accessToken)
        } catch EmailServiceError.authenticationFailed {
            guard let refreshed = await refreshAccessToken() else {
                throw EmailServiceError.notAuthenticated
            }
            return try await operation(refreshed)
        }
    }

    private func clearAccessToken() async {
        SecureStore.shared.removeValue(for: .gmailAccessToken)
        SecureStore.shared.removeValue(for: .gmailRefreshToken)
        UserDefaults.standard.removeObject(forKey: "gmail_access_token")
        UserDefaults.standard.removeObject(forKey: "gmail_refresh_token")
        UserDefaults.standard.removeObject(forKey: "google_access_token")
        UserDefaults.standard.removeObject(forKey: "google_refresh_token")
    }
}

// MARK: - Gmail API 服务

class IMAPService {
    private let baseURL = "https://gmail.googleapis.com/gmail/v1"

    /// 获取邮件列表
    func fetchEmails(folder: String, accessToken: String, maxResults: Int = 50, offset: Int = 0) async throws -> [Email] {
        let label = mapFolderToGmailLabel(folder)

        var components = URLComponents(string: "\(baseURL)/users/me/messages")!
        components.queryItems = [
            URLQueryItem(name: "maxResults", value: String(maxResults)),
            URLQueryItem(name: "labelIds", value: label)
        ]

        guard let url = components.url else {
            throw EmailServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw EmailServiceError.networkError
        }

        if httpResponse.statusCode == 401 {
            throw EmailServiceError.authenticationFailed
        }

        guard httpResponse.statusCode == 200 else {
            throw EmailServiceError.networkError
        }

        let listResponse = try JSONDecoder().decode(GmailListResponse.self, from: data)

        var emails: [Email] = []
        for messageInfo in listResponse.messages ?? [] {
            if let email = try await fetchEmailDetail(messageId: messageInfo.messageId, accessToken: accessToken, folder: folder) {
                emails.append(email)
            }
        }

        emails.sort { $0.date > $1.date }

        // 应用偏移
        if offset > 0 && offset < emails.count {
            emails = Array(emails.dropFirst(offset))
        }

        return emails
    }

    /// 获取单个邮件详情
    func fetchEmailDetail(messageId: String, accessToken: String, folder: String = EmailFolder.inbox.rawValue) async throws -> Email? {
        guard let url = URL(string: "\(baseURL)/users/me/messages/\(messageId)?format=full") else {
            throw EmailServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            return nil
        }
        if httpResponse.statusCode == 401 {
            // 让 withGmailToken 捕获后刷新 token 重试
            throw EmailServiceError.authenticationFailed
        }
        guard httpResponse.statusCode == 200 else {
            return nil
        }

        let message = try JSONDecoder().decode(GmailMessage.self, from: data)

        let headers = Dictionary(uniqueKeysWithValues: message.payload.headers.map { ($0.name.lowercased(), $0.value) })

        let from = headers["from"] ?? "Unknown"
        let to = headers["to"] ?? "Unknown"
        let subject = headers["subject"] ?? "(无主题)"
        let dateStr = headers["date"] ?? ""

        let body = extractEmailBody(from: message.payload)
        let isRead = !message.labelIds.contains("UNREAD")
        let isStarred = message.labelIds.contains("STARRED")
        let date = parseInternalDate(message.internalDate) ?? parseEmailDate(dateStr)
        let attachments = extractAttachments(from: message.payload)
        let mappedFolder = EmailFolder(rawValue: folder.uppercased()) ?? .inbox

        return Email(
            id: messageId,
            messageId: messageId,
            subject: subject,
            senderName: from,
            senderEmail: from,
            recipientEmail: to,
            body: body,
            date: date,
            isRead: isRead,
            isStarred: isStarred,
            hasAttachments: !attachments.isEmpty,
            labels: message.labelIds,
            threadId: message.threadId,
            snippet: String(body.prefix(200)),
            folder: mappedFolder,
            attachmentsData: attachments
        )
    }

    /// 获取未读数
    func getUnreadCount(folder: String, accessToken: String) async throws -> Int {
        let label = mapFolderToGmailLabel(folder)

        guard let url = URL(string: "\(baseURL)/users/me/messages?q=label:\(label)+is:unread") else {
            throw EmailServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw EmailServiceError.networkError
        }
        if httpResponse.statusCode == 401 {
            throw EmailServiceError.authenticationFailed
        }
        guard httpResponse.statusCode == 200 else {
            throw EmailServiceError.networkError
        }

        // 简化处理，实际应该解析响应
        return 0
    }

    /// 修改邮件标签
    func modifyEmail(emailId: String, flags: [EmailFlag], accessToken: String) async throws {
        var removeLabelIds: [String] = []
        var addLabelIds: [String] = []

        for flag in flags {
            switch flag {
            case .seen:
                removeLabelIds.append("UNREAD")
            case .flagged:
                addLabelIds.append("STARRED")
            default:
                break
            }
        }

        try await modifyLabels(emailId: emailId, addLabelIds: addLabelIds, removeLabelIds: removeLabelIds, accessToken: accessToken)
    }

    /// 移动邮件
    func moveEmail(emailId: String, toFolder: String, accessToken: String) async throws {
        let label = mapFolderToGmailLabel(toFolder)
        try await modifyLabels(emailId: emailId, addLabelIds: [label], removeLabelIds: [], accessToken: accessToken)
    }

    private func modifyLabels(emailId: String, addLabelIds: [String], removeLabelIds: [String], accessToken: String) async throws {
        guard let url = URL(string: "\(baseURL)/users/me/messages/\(emailId)/modify") else {
            throw EmailServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "addLabelIds": addLabelIds,
            "removeLabelIds": removeLabelIds
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw EmailServiceError.networkError
        }
        if httpResponse.statusCode == 401 {
            throw EmailServiceError.authenticationFailed
        }
        guard httpResponse.statusCode == 200 else {
            throw EmailServiceError.networkError
        }
    }

    /// 发送邮件
    func sendEmail(to: String, subject: String, body: String, cc: String?, bcc: String? = nil, accessToken: String) async throws {
        guard let url = URL(string: "\(baseURL)/users/me/messages/send") else {
            throw EmailServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let emailContent = buildRawEmail(to: to, subject: subject, body: body, cc: cc, bcc: bcc)
        let base64Email = encodeBase64URL(emailContent)

        let emailBody: [String: Any] = ["raw": base64Email]
        request.httpBody = try JSONSerialization.data(withJSONObject: emailBody)

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw EmailServiceError.sendFailed
        }
        if httpResponse.statusCode == 401 {
            throw EmailServiceError.authenticationFailed
        }
        guard httpResponse.statusCode == 200 else {
            throw EmailServiceError.sendFailed
        }
    }

    private func encodeBase64URL(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func buildRawEmail(to: String, subject: String, body: String, cc: String?, bcc: String? = nil) -> String {
        // 非 ASCII 主题需要 RFC 2047 编码，否则中文主题在对端显示乱码
        let encodedSubject: String
        if subject.unicodeScalars.contains(where: { $0.value > 127 }) {
            encodedSubject = "=?UTF-8?B?\(Data(subject.utf8).base64EncodedString())?="
        } else {
            encodedSubject = subject
        }

        var email = ""
        email += "To: \(to)\r\n"
        if let cc = cc, !cc.isEmpty {
            email += "Cc: \(cc)\r\n"
        }
        // Gmail API 依据 Bcc 头投递密送收件人，投递后自动从对方收到的邮件里剥离
        if let bcc = bcc, !bcc.isEmpty {
            email += "Bcc: \(bcc)\r\n"
        }
        email += "Subject: \(encodedSubject)\r\n"
        email += "MIME-Version: 1.0\r\n"
        email += "Content-Type: text/plain; charset=UTF-8\r\n"
        email += "Content-Transfer-Encoding: base64\r\n"
        email += "\r\n"
        email += Data(body.utf8).base64EncodedString()
        return email
    }

    private func mapFolderToGmailLabel(_ folder: String) -> String {
        switch folder.uppercased() {
        case "INBOX": return "INBOX"
        case "SENT": return "SENT"
        case "DRAFT": return "DRAFT"
        case "TRASH": return "TRASH"
        case "SPAM": return "SPAM"
        case "STARRED": return "STARRED"
        default: return folder.uppercased()
        }
    }

    private func extractEmailBody(from payload: GmailPayload) -> String {
        if let textBody = getBody(from: payload, mimeType: "text/plain") {
            return textBody
        }
        if let htmlBody = getBody(from: payload, mimeType: "text/html") {
            return stripHTML(htmlBody)
        }
        return ""
    }

    private func getBody(from payload: GmailPayload, mimeType: String) -> String? {
        if payload.mimeType == mimeType, let data = payload.body.data {
            return decodeBase64URL(data)
        }
        if let parts = payload.parts {
            for part in parts {
                if let body = getBody(from: part, mimeType: mimeType) {
                    return body
                }
            }
        }
        return nil
    }

    private func decodeBase64URL(_ encoded: String) -> String? {
        var base64 = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }

        guard let data = Data(base64Encoded: base64) else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    private func stripHTML(_ html: String) -> String {
        return html
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n\n")
            .replacingOccurrences(of: "</div>", with: "\n")
            .replacingOccurrences(of: "</li>", with: "\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractAttachments(from payload: GmailPayload) -> [Attachment] {
        var attachments: [Attachment] = []

        if let parts = payload.parts {
            for part in parts {
                if let filename = part.filename, !filename.isEmpty {
                    let attachment = Attachment(
                        id: part.body.attachmentId ?? "",
                        filename: filename,
                        mimeType: part.mimeType,
                        size: part.body.size ?? 0
                    )
                    attachments.append(attachment)
                }
                attachments.append(contentsOf: extractAttachments(from: part))
            }
        }

        return attachments
    }

    private func parseEmailDate(_ dateStr: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd HH:mm:ss"
        ]

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: dateStr) {
                return date
            }
        }

        return Date()
    }

    private func parseInternalDate(_ value: String?) -> Date? {
        guard let millisecondsString = value,
              let milliseconds = Double(millisecondsString) else {
            return nil
        }

        return Date(timeIntervalSince1970: milliseconds / 1000)
    }
}

// MARK: - Gmail API 响应模型

struct GmailListResponse: Codable {
    // Gmail API 在空文件夹时不返回 messages 字段，必须是可选
    let messages: [GmailMessageInfo]?
    let resultSizeEstimate: Int?
}

struct GmailMessageInfo: Codable {
    let messageId: String
    let threadId: String

    enum CodingKeys: String, CodingKey {
        case messageId = "id"
        case threadId
    }
}

struct GmailMessage: Codable {
    let id: String
    let threadId: String
    let labelIds: [String]
    let snippet: String
    let internalDate: String
    let payload: GmailPayload
}

struct GmailPayload: Codable {
    let mimeType: String
    let headers: [GmailHeader]
    let body: GmailBody
    let parts: [GmailPayload]?
    let filename: String?
}

struct GmailHeader: Codable {
    let name: String
    let value: String
}

struct GmailBody: Codable {
    let attachmentId: String?
    let size: Int?
    let data: String?
}

// MARK: - 邮件标志

enum EmailFlag: String {
    case seen = "\\Seen"
    case flagged = "\\Flagged"
    case answered = "\\Answered"
    case deleted = "\\Deleted"
    case draft = "\\Draft"
}

// MARK: - 错误类型

enum EmailServiceError: LocalizedError {
    case notConnected
    case notAuthenticated
    case authenticationFailed
    case networkError
    case invalidURL
    case missingClientID
    case unknownError
    case unsupportedProvider
    case smtpNotConnected
    case sendFailed

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "未连接到邮件服务器"
        case .notAuthenticated:
            return "未登录，请先登录"
        case .authenticationFailed:
            return "认证失败"
        case .networkError:
            return "网络错误"
        case .invalidURL:
            return "无效的 URL"
        case .missingClientID:
            return "缺少 GCP 客户端 ID"
        case .unknownError:
            return "未知错误"
        case .unsupportedProvider:
            return "不支持的邮箱提供商"
        case .smtpNotConnected:
            return "SMTP 未连接，无法发送邮件"
        case .sendFailed:
            return "发送邮件失败"
        }
    }
}

