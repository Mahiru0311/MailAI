import Foundation
import Network
import os.log

// MARK: - SMTP 邮件发送服务

@MainActor
class SMTPEmailService: ObservableObject {
    @Published var isConnected = false
    @Published var isLoading = false
    @Published var error: Error?

    private var socket: SMTPSocket?
    private var currentEmail: String = ""
    private var currentPassword: String = ""  // 保存密码用于重连
    private var currentConfig: EmailProviderConfig?

    // 存储保存的凭据用于快速重连
    private(set) var savedProvider: EmailProvider?
    private(set) var savedPasswordForReconnect: String?
    private(set) var savedEmail: String = ""

    // MARK: - 日志
    private func smtpLog(_ message: String) {
        // 仅调试构建输出：日志包含收件人/账号交互，不能进入 Release 的系统日志
        #if DEBUG
        NSLog("[SMTP] %@", message)
        #endif
    }

    // MARK: - 连接

    /// 使用配置连接 SMTP 服务器
    func connect(config: EmailProviderConfig, email: String, password: String) async throws {
        isLoading = true
        error = nil
        defer { isLoading = false }

        self.currentEmail = email
        self.currentPassword = password  // 保存密码用于重连
        self.currentConfig = config

        // 始终保存密码用于快速重连（如果非空）
        if !password.isEmpty {
            self.savedPasswordForReconnect = password
            self.savedEmail = email
            // 从 config 推断 provider（通过服务器地址匹配）
            self.savedProvider = self.configToProvider(config)
        } else if self.savedPasswordForReconnect == nil {
            // 如果传入空密码但没有保存的密码，使用 currentPassword（可能之前保存过）
            self.savedPasswordForReconnect = self.currentPassword
        }

        smtpLog("开始连接 SMTP: \(config.smtpServer):\(config.smtpPort)")

        // 对于 587 端口，QQ/163 等国内邮箱使用 STARTTLS
        // Network 框架不支持 STARTTLS 升级，但很多服务器也接受直接 SSL 连接
        let useSSLFor587 = !config.useSSL && config.smtpPort == 587

        // 创建 socket 并连接
        socket = SMTPSocket()
        try await socket!.connect(
            host: config.smtpServer,
            port: config.smtpPort,
            useSSL: config.useSSL || useSSLFor587
        )

        smtpLog("SMTP 连接成功")

        // 读取服务器问候语
        let greeting = try await socket!.readResponse()
        smtpLog("SMTP Greeting: \(greeting.prefix(200))")

        // 发送 EHLO 命令
        let ehloResponse = try await socket!.sendCommand("EHLO localhost")
        smtpLog("SMTP EHLO Response: \(ehloResponse.prefix(300))")

        // 根据认证类型进行认证
        switch config.authType {
        case .xoauth2:
            // XOAUTH2 认证
            let authResponse = try await socket!.sendCommand("AUTH XOAUTH2")
            smtpLog("SMTP AUTH XOAUTH2 响应: \(authResponse.prefix(300))")
            if authResponse.contains("334") {
                let authString = createXOAuth2String(user: email, token: password)
                let authResult = try await socket!.sendCommand(authString)
                smtpLog("SMTP XOAUTH2 结果: \(authResult.prefix(300))")
                if !authResult.contains("235") {
                    throw SMTPError.authenticationFailed
                }
            }
        case .password:
            // 简单密码认证
            let authResponse = try await socket!.sendCommand("AUTH LOGIN")
            smtpLog("SMTP AUTH LOGIN 响应: \(authResponse.prefix(300))")
            if authResponse.contains("334") {
                // 发送用户名（base64 编码）
                let userResponse = try await socket!.sendCommand(base64Encode(email))
                smtpLog("SMTP 用户名响应: \(userResponse.prefix(300))")
                if userResponse.contains("334") {
                    // 发送密码（base64 编码）
                    let passResponse = try await socket!.sendCommand(base64Encode(password))
                    smtpLog("SMTP 密码响应: \(passResponse.prefix(300))")
                    if !passResponse.contains("235") {
                        throw SMTPError.authenticationFailed
                    }
                }
            }
        }

        isConnected = true
    }

    /// 断开连接
    func disconnect() async {
        if let socket = socket {
            _ = try? await socket.sendCommand("QUIT")
            socket.close()
        }
        socket = nil
        currentConfig = nil
        isConnected = false
    }

    // MARK: - 发送邮件

    /// 发送邮件
    func sendEmail(_ email: Email, to: String, cc: String? = nil, bcc: String? = nil) async throws {
        smtpLog("sendEmail: isConnected=\(isConnected)")

        // 如果未连接，尝试重新连接
        if !isConnected {
            smtpLog("sendEmail: 未连接，尝试重新连接...")
            if let config = currentConfig {
                smtpLog("sendEmail: 使用保存的配置重新连接")
                // 优先使用保存的密码
                let passwordToUse = savedPasswordForReconnect ?? currentPassword
                do {
                    try await connect(config: config, email: currentEmail, password: passwordToUse)
                } catch {
                    smtpLog("sendEmail: 重新连接失败: \(error)")
                    throw SMTPError.notConnected
                }
            } else {
                smtpLog("sendEmail: 没有保存的配置，无法重新连接")
                throw SMTPError.notConnected
            }
        }

        smtpLog("sendEmail: 开始发送邮件到 \(to)")

        isLoading = true
        defer { isLoading = false }

        // MAIL FROM
        let fromResponse = try await socket!.sendCommand("MAIL FROM:<\(currentEmail)>")
        smtpLog("sendEmail: MAIL FROM 响应: \(fromResponse.prefix(100))")
        if !fromResponse.hasPrefix("250") {
            throw SMTPError.sendFailed
        }

        // 所有收件人（To/Cc/Bcc 均支持逗号分隔多个地址）；Bcc 只投递、不出现在邮件头
        var recipients = splitAddresses(to)
        recipients += splitAddresses(cc)
        recipients += splitAddresses(bcc)
        guard !recipients.isEmpty else { throw SMTPError.sendFailed }

        for recipient in recipients {
            let rcptResponse = try await socket!.sendCommand("RCPT TO:<\(recipient)>")
            if !rcptResponse.hasPrefix("250") && !rcptResponse.hasPrefix("251") {
                throw SMTPError.sendFailed
            }
        }

        // DATA
        let dataResponse = try await socket!.sendCommand("DATA")
        if !dataResponse.hasPrefix("354") {
            throw SMTPError.sendFailed
        }

        // 构建邮件内容（CRLF 规范化 + dot-stuffing，防止正文中的 "." 行提前终止 DATA）
        let emailContent = buildEmailContent(email: email, to: to, cc: cc)
        let wireContent = dotStuffed(normalizeCRLF(emailContent))

        // 发送邮件内容（以单独的 "." 行结束）
        let sendResponse = try await socket!.sendCommand(wireContent + "\r\n.")
        if !sendResponse.hasPrefix("250") {
            throw SMTPError.sendFailed
        }
    }

    /// 拆分逗号/分号分隔的多个地址
    private func splitAddresses(_ raw: String?) -> [String] {
        guard let raw else { return [] }
        return raw
            .components(separatedBy: CharacterSet(charactersIn: ",;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 把裸 \n / \r 统一为 \r\n
    private func normalizeCRLF(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n")
    }

    /// RFC 5321 4.5.2：正文中以 "." 开头的行需要再前置一个 "."
    private func dotStuffed(_ text: String) -> String {
        text.components(separatedBy: "\r\n")
            .map { $0.hasPrefix(".") ? "." + $0 : $0 }
            .joined(separator: "\r\n")
    }

    /// 发送简单文本邮件
    func sendSimpleEmail(to: String, subject: String, body: String, cc: String? = nil, bcc: String? = nil) async throws {
        let email = Email(
            id: UUID().uuidString,
            messageId: UUID().uuidString,
            subject: subject,
            senderName: currentEmail,
            senderEmail: currentEmail,
            recipientEmail: to,
            body: body,
            date: Date(),
            isRead: true,
            isStarred: false,
            hasAttachments: false,
            labels: [],
            threadId: UUID().uuidString,
            snippet: String(body.prefix(200)),
            attachmentsData: []
        )

        try await sendEmail(email, to: to, cc: cc, bcc: bcc)
    }

    /// 构建邮件内容
    private func buildEmailContent(email: Email, to: String, cc: String?) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        let dateString = dateFormatter.string(from: email.date)

        var content = ""

        // 添加邮件头
        content += "From: \(currentEmail)\r\n"
        content += "To: \(to)\r\n"
        if let cc = cc, !cc.isEmpty {
            content += "Cc: \(cc)\r\n"
        }

        // 对主题进行 MIME 编码（支持中文等非 ASCII 字符）
        let encodedSubject = encodeSubject(email.subject)
        content += "Subject: \(encodedSubject)\r\n"

        content += "Date: \(dateString)\r\n"
        content += "MIME-Version: 1.0\r\n"
        content += "Content-Type: text/plain; charset=UTF-8\r\n"

        let domain = currentEmail.split(separator: "@").last.map(String.init) ?? "mailai.app"
        content += "Message-ID: <\(email.messageId)@\(domain)>\r\n"

        // 非 ASCII 正文用 base64 传输（声明 7bit 却发 8bit 字节会被部分服务器拒收或产生乱码）
        let bodyIsASCII = email.body.unicodeScalars.allSatisfy { $0.isASCII }
        if bodyIsASCII {
            content += "Content-Transfer-Encoding: 7bit\r\n"
            content += "\r\n"
            content += email.body
        } else {
            content += "Content-Transfer-Encoding: base64\r\n"
            content += "\r\n"
            content += base64Body(email.body)
        }

        return content
    }

    /// 正文 base64 编码并按 76 字符折行（RFC 2045）
    private func base64Body(_ body: String) -> String {
        let encoded = Data(body.utf8).base64EncodedString()
        var lines: [String] = []
        var index = encoded.startIndex
        while index < encoded.endIndex {
            let end = encoded.index(index, offsetBy: 76, limitedBy: encoded.endIndex) ?? encoded.endIndex
            lines.append(String(encoded[index..<end]))
            index = end
        }
        return lines.joined(separator: "\r\n")
    }

    /// 对邮件主题进行 MIME 编码
    /// - Parameter subject: 原始主题
    /// - Returns: 编码后的主题
    private func encodeSubject(_ subject: String) -> String {
        // 检查是否需要编码（包含非 ASCII 字符）
        let needsEncoding = subject.unicodeScalars.contains { $0.value > 127 }

        if needsEncoding {
            // 使用 UTF-8 Base64 编码
            let base64Encoded = Data(subject.utf8).base64EncodedString()
            return "=?UTF-8?B?\(base64Encoded)?="
        } else {
            // 纯 ASCII 内容，直接返回
            return subject
        }
    }

    /// 创建 XOAUTH2 认证字符串
    private func createXOAuth2String(user: String, token: String) -> String {
        let authString = "user=\(user)\u{01}auth=Bearer \(token)\u{01}"
        return Data(authString.utf8).base64EncodedString()
    }

    /// Base64 编码
    private func base64Encode(_ string: String) -> String {
        return Data(string.utf8).base64EncodedString()
    }

    /// 快速重连方法（使用已保存的凭据）
    func quickReconnect() async throws {
        guard let provider = savedProvider,
              let password = savedPasswordForReconnect,
              let config = EmailProviderConfig.configs[provider] else {
            throw SMTPError.notConnected
        }
        try await connect(config: config, email: savedEmail, password: password)
    }

    /// 根据配置推断邮箱提供商
    private func configToProvider(_ config: EmailProviderConfig) -> EmailProvider? {
        let server = config.imapServer.lowercased()
        if server.contains("qq") {
            return EmailProvider.qq
        } else if server.contains("163") || server.contains("126") {
            return EmailProvider.email163
        } else if server.contains("outlook") || server.contains("hotmail") {
            return EmailProvider.outlook
        } else if server.contains("icloud") || server.contains("apple") {
            return EmailProvider.icloud
        } else if server.contains("yahoo") {
            return EmailProvider.yahoo
        } else if server.contains("gmail") {
            return EmailProvider.gmail
        }
        return EmailProvider.other
    }
}

// MARK: - SMTP Socket

final class SMTPSocket: @unchecked Sendable {
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.mailai.smtp", qos: .userInitiated)
    private var responseData = Data()
    private var continuation: CheckedContinuation<String, Error>?

    func connect(host: String, port: Int, useSSL: Bool) async throws {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(integerLiteral: UInt16(port))
        )

        let parameters: NWParameters

        if useSSL {
            // 使用 TLS
            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.enableKeepalive = true

            let tlsOptions = NWProtocolTLS.Options()
            parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        } else {
            // 纯 TCP
            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.enableKeepalive = true
            parameters = NWParameters(tls: nil, tcp: tcpOptions)
        }

        connection = NWConnection(to: endpoint, using: parameters)

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let resumeGuard = ContinuationResumeGuard()
            connection?.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard resumeGuard.tryResume() else { return }
                    continuation.resume()
                    self?.startReading()
                case .failed:
                    guard resumeGuard.tryResume() else { return }
                    continuation.resume(throwing: SMTPError.connectionFailed)
                case .cancelled:
                    guard resumeGuard.tryResume() else { return }
                    continuation.resume(throwing: SMTPError.connectionFailed)
                default:
                    break
                }
            }

            connection?.start(queue: queue)

            // 30秒超时
            queue.asyncAfter(deadline: .now() + 30) { [weak self] in
                if self?.connection?.state != .ready {
                    self?.connection?.cancel()
                }
            }
        }
    }

    private func startReading() {
        readNextChunk()
    }

    private func readNextChunk() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }

            if let data = data, !data.isEmpty {
                self.responseData.append(data)

                if let response = self.dequeueCompleteResponse(),
                   let cont = self.continuation {
                    self.continuation = nil
                    cont.resume(returning: response)
                }
            }

            if !isComplete && error == nil {
                self.readNextChunk()
            }
        }
    }

    func readResponse() async throws -> String {
        return try await withCheckedThrowingContinuation { [weak self] (continuation: CheckedContinuation<String, Error>) in
            guard let self = self else {
                continuation.resume(throwing: SMTPError.connectionFailed)
                return
            }

            if let response = self.dequeueCompleteResponse() {
                continuation.resume(returning: response)
            } else {
                self.continuation = continuation

                // 30秒超时
                self.queue.asyncAfter(deadline: .now() + 30) { [weak self] in
                    if let cont = self?.continuation {
                        self?.continuation = nil
                        cont.resume(throwing: SMTPError.timeout)
                    }
                }
            }
        }
    }

    func sendCommand(_ command: String) async throws -> String {
        let fullCommand = command + "\r\n"

        guard let data = fullCommand.data(using: .utf8) else {
            throw SMTPError.sendFailed
        }

        return try await withCheckedThrowingContinuation { [weak self] (continuation: CheckedContinuation<String, Error>) in
            guard let self = self else {
                continuation.resume(throwing: SMTPError.connectionFailed)
                return
            }

            self.connection?.send(content: data, completion: .contentProcessed { error in
                if error != nil {
                    continuation.resume(throwing: SMTPError.sendFailed)
                } else {
                    Task { [weak self] in
                        guard let self = self else {
                            continuation.resume(throwing: SMTPError.connectionFailed)
                            return
                        }

                        do {
                            let response = try await self.readResponse()
                            continuation.resume(returning: response)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                }
            })
        }
    }

    private func dequeueCompleteResponse() -> String? {
        guard let buffer = String(data: responseData, encoding: .utf8) else {
            return nil
        }

        let lines = buffer.components(separatedBy: "\r\n")
        var responseLines: [String] = []
        var consumedLength = 0

        for line in lines where !line.isEmpty {
            guard line.count >= 4 else {
                return nil
            }

            let code = String(line.prefix(3))
            let separatorIndex = line.index(line.startIndex, offsetBy: 3)
            let separator = line[separatorIndex]

            guard code.allSatisfy(\.isNumber), separator == "-" || separator == " " else {
                return nil
            }

            responseLines.append(line)
            consumedLength += line.utf8.count + 2

            if separator == " " {
                responseData.removeFirst(consumedLength)
                return responseLines.joined(separator: "\r\n") + "\r\n"
            }
        }

        return nil
    }

    func close() {
        connection?.cancel()
        connection = nil
        responseData = Data()
        // 连接已关闭，挂起的等待方必须以错误结束，不能拿到空响应误当成功/失败继续走
        continuation?.resume(throwing: SMTPError.connectionFailed)
        continuation = nil
    }
}

// MARK: - 错误类型

enum SMTPError: LocalizedError {
    case connectionFailed
    case notConnected
    case authenticationFailed
    case sendFailed
    case timeout

    var errorDescription: String? {
        switch self {
        case .connectionFailed: return "连接邮件服务器失败，请检查网络设置"
        case .notConnected: return "未连接到邮件服务器"
        case .authenticationFailed: return "认证失败，请检查邮箱和密码/授权码"
        case .sendFailed: return "发送邮件失败"
        case .timeout: return "连接超时，请稍后重试"
        }
    }
}
