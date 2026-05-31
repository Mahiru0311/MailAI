import Foundation
import Network
import os.log

// MARK: - IMAP 邮件服务（完整版）

private let logger = Logger(subsystem: "com.mailai.app", category: "IMAP")

// NSLog 风格的日志函数，确保输出到系统日志
private let osLogger = OSLog(subsystem: "com.mailai.app", category: "IMAP")

func imapLog(_ message: String) {
    // 使用多种方式输出日志
    NSLog("[IMAP] %@", message)
    os_log("[IMAP] %{public}s", log: osLogger, type: .default, message)
    // 输出到 stderr，确保能在控制台看到
    fflush(stdout)
    FileHandle.standardError.write((("[IMAP] " + message + "\n").data(using: .utf8)!))
}

@MainActor
class IMAPEmailService: ObservableObject {
    @Published var isConnected = false
    @Published var isLoading = false
    @Published var error: Error?
    @Published var currentFolder: String = "INBOX"
    @Published var totalEmails: Int = 0
    @Published var unreadCount: Int = 0

    private var socket: IMAPSocket?
    private var currentEmail: String = ""
    private var currentPassword: String = ""
    private var currentConfig: EmailProviderConfig?
    private var isReconnecting = false  // 防止重复重连

    // MARK: - 连接

    /// 使用配置连接邮箱
    func connect(config: EmailProviderConfig, email: String, password: String) async throws {
        isLoading = true
        error = nil
        defer { isLoading = false }

        self.currentEmail = email
        self.currentPassword = password
        self.currentConfig = config

        // 创建 socket 并连接
        self.socket = IMAPSocket()
        imapLog("开始连接 \(config.imapServer):\(config.imapPort)")

        // 监听连接状态变化，断线时自动重连
        self.socket!.onConnectionStateChanged = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready:
                    print("IMAP: 连接状态变为就绪")
                    self?.isReconnecting = false
                case .failed, .cancelled:
                    print("IMAP: 连接已断开，尝试重连...")
                    self?.isConnected = false
                    self?.attemptReconnect()
                case .waiting:
                    print("IMAP: 连接等待中...")
                default:
                    break
                }
            }
        }

        // 连接（30秒超时）
        try await withTaskTimeout(seconds: 30) {
            try await self.socket!.connect(host: config.imapServer, port: config.imapPort)
        }
        imapLog("连接成功")

        // 重要：开始接收数据
        self.socket!.startReading()

        // 读取服务器问候语（15秒超时）
        let greeting = try await withTaskTimeout(seconds: 15) {
            try await self.socket!.readResponse()
        }
        imapLog("Greeting: \(greeting.prefix(200))")

        // 发送登录命令（30秒超时）
        let loginResponse: String
        switch config.authType {
        case .xoauth2:
            let authString = createXOAuth2String(user: email, token: password)
            loginResponse = try await withTaskTimeout(seconds: 30) {
                try await self.socket!.sendCommand("AUTHENTICATE XOAUTH2 \(authString)")
            }
        case .password:
            let loginCmd = "LOGIN \(encodeIMAPString(email)) \(encodeIMAPString(password))"
            imapLog("发送 LOGIN 命令")
            loginResponse = try await withTaskTimeout(seconds: 30) {
                try await self.socket!.sendCommand(loginCmd)
            }
        }

        imapLog("Login Response: \(loginResponse.prefix(500))")

        // 检查登录响应
        if loginResponse.contains("NO") {
            throw IMAPError.authenticationFailed
        }

        if !loginResponse.contains("OK") {
            throw IMAPError.authenticationFailed
        }

        self.isConnected = true
        print("IMAP: 登录成功")

        // 选择收件箱
        print("IMAP: 选择 INBOX")
        try await self.selectFolder("INBOX")
        print("IMAP: 完成")
    }

    /// 尝试自动重连（防重复）
    private func attemptReconnect() {
        guard !isReconnecting else {
            print("IMAP: 正在重连中，跳过")
            return
        }
        guard currentConfig != nil else {
            print("IMAP: 无配置信息，跳过重连")
            return
        }

        isReconnecting = true
        print("IMAP: 5秒后尝试重连...")

        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }

            do {
                print("IMAP: 执行自动重连...")
                try await reconnect()
                print("IMAP: 自动重连成功")
            } catch {
                print("IMAP: 自动重连失败: \(error)")
                await MainActor.run {
                    self.isReconnecting = false
                }
                // 30秒后再试一次
                Task {
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    self.attemptReconnect()
                }
            }
        }
    }

    /// 重新连接
    func reconnect() async throws {
        guard let config = currentConfig else { return }
        try await connect(config: config, email: currentEmail, password: currentPassword)
    }

    /// 创建 XOAUTH2 认证字符串
    private func createXOAuth2String(user: String, token: String) -> String {
        let authString = "user=\(user)\u{01}auth=Bearer \(token)\u{01}"
        return Data(authString.utf8).base64EncodedString()
    }

    /// 断开连接
    func disconnect() async {
        isReconnecting = false
        if let socket = socket {
            _ = try? await socket.sendCommand("LOGOUT")
            socket.close()
        }
        socket = nil
        currentConfig = nil
        isConnected = false
    }

    // MARK: - 文件夹操作

    /// 获取所有文件夹
    func listFolders() async throws -> [EmailFolder] {
        guard isConnected else { throw IMAPError.notConnected }

        let response = try await socket!.sendCommand("LIST \"\" \"*\"")
        return parseFolderList(response)
    }

    /// 选择文件夹
    func selectFolder(_ folder: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        // 重置文件夹状态
        totalEmails = 0
        unreadCount = 0
        imapLog("selectFolder: 重置状态 totalEmails=0, unreadCount=0")

        // 首先尝试直接选择指定的文件夹
        imapLog("selectFolder: 尝试选择 \(folder)")

        // 如果是标准文件夹名称，尝试多个可能的 IMAP 名称
        let possibleNames = getPossibleFolderNames(folder)

        for folderName in possibleNames {
            imapLog("selectFolder: 尝试文件夹名称: \(folderName)")
            do {
                let response = try await socket!.sendCommand("SELECT \(encodeIMAPString(folderName))")
                imapLog("selectFolder 响应 (\(folderName)): \(response.prefix(300))")
                if response.contains("OK") {
                    imapLog("selectFolder: 成功选择 \(folderName)")
                    currentFolder = folderName
                    parseFolderStatus(response)
                    return
                }
            } catch {
                imapLog("selectFolder: 选择 \(folderName) 失败: \(error)")
            }
        }

        // 所有尝试都失败
        imapLog("selectFolder: 所有文件夹名称尝试失败")
        throw IMAPError.operationFailed
    }

    /// 获取可能的文件夹名称列表
    private func getPossibleFolderNames(_ folder: String) -> [String] {
        switch folder.uppercased() {
        case "SENT", "已发送", "SENT MESSAGES", "SENTMAIL":
            return ["Sent Messages", "SENT", "已发送", "已发件", "Sent", "SENT MESSAGES", "Sent Mail"]
        case "DRAFT", "草稿":
            return ["Drafts", "DRAFT", "草稿箱", "草稿", "Draft"]
        case "TRASH", "废纸篓":
            return ["Deleted Messages", "TRASH", "废纸篓", "已删除", "垃圾箱", "Deleted"]
        case "SPAM", "垃圾邮件":
            return ["Junk", "SPAM", "垃圾邮件", "Junk Mail"]
        case "ARCHIVE", "归档":
            return ["Archive", "ARCHIVE", "归档", "All Mail"]
        case "STARRED", "星标":
            return ["Starred", "STARRED", "星标", "Flagged"]
        case "INBOX", "收件箱":
            return ["INBOX"]
        default:
            return [folder]
        }
    }

    /// 解析文件夹列表
    private func parseFolderList(_ response: String) -> [EmailFolder] {
        var folders: [EmailFolder] = []
        let lines = response.components(separatedBy: "\r\n")

        for line in lines {
            // 匹配格式: * LIST (...) "folder_name"
            if line.contains("\"") && !line.contains("NOSELECT") {
                // 提取文件夹名称 - 查找最后一个 "..." 之后的内容
                if let lastQuoteRange = line.range(of: "\"", options: .regularExpression, range: nil, locale: nil) {
                    let afterLastQuote = String(line[lastQuoteRange.upperBound...])
                    if let endQuoteIdx = afterLastQuote.firstIndex(of: "\"") {
                        let folderName = String(afterLastQuote[..<endQuoteIdx])
                        if let folder = EmailFolder.fromIMAPName(folderName) {
                            folders.append(folder)
                        }
                    }
                }
            }
        }

        // 确保包含默认文件夹
        if folders.isEmpty {
            folders = [.inbox, .sent, .draft, .trash, .spam]
        }

        return folders
    }

    /// 解析文件夹状态（邮件总数和未读数）
    private func parseFolderStatus(_ response: String) {
        let lines = response.components(separatedBy: "\r\n")
        imapLog("parseFolderStatus: 开始解析, 共\(lines.count)行")

        for line in lines {
            // 解析 EXISTS 数量（邮件总数）- 格式: * 781 EXISTS
            if line.hasPrefix("*") && line.contains("EXISTS") {
                let pattern = #"\*\s+(\d+)\s+EXISTS"#
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range(at: 1), in: line) {
                    totalEmails = Int(line[range]) ?? 0
                    imapLog("解析到邮件总数: \(totalEmails)")
                }
            }

            // 解析 RECENT 数量 - 格式: * 0 RECENT
            if line.hasPrefix("*") && line.contains("RECENT") {
                let pattern = #"\*\s+(\d+)\s+RECENT"#
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range(at: 1), in: line) {
                    let recentCount = Int(line[range]) ?? 0
                    imapLog("解析到最近消息数: \(recentCount)")
                }
            }

            // 解析 UNSEEN 数量 - 格式: * OK [UNSEEN 7] 或 [UNSEEN 7 消息 7]
            if line.contains("UNSEEN") {
                let pattern = #"UNSEEN\s+(\d+)"#
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                   let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range(at: 1), in: line) {
                    unreadCount = Int(line[range]) ?? 0
                    imapLog("parseFolderStatus: 解析到未读数: \(unreadCount), 原始行: \(line.prefix(100))")
                }
            }
        }

        imapLog("parseFolderStatus 完成: totalEmails=\(totalEmails), unreadCount=\(unreadCount)")
    }

    // MARK: - 邮件操作

    /// 获取邮件列表（优化版）
    func fetchEmailList(folder: EmailFolder = .inbox, limit: Int = 50, offset: Int = 0) async throws -> [Email] {
        guard isConnected else { throw IMAPError.notConnected }

        // 选择文件夹
        imapLog("fetchEmailList: 开始选择文件夹 \(folder.rawValue)")
        try await selectFolder(folder.rawValue)
        imapLog("fetchEmailList: 文件夹选择完成")

        // 获取邮件总数
        imapLog("fetchEmailList: 邮件总数: \(totalEmails), 未读数: \(unreadCount)")

        let fetchCount = min(limit, totalEmails)
        if fetchCount == 0 {
            imapLog("fetchEmailList: 文件夹为空，返回空数组")
            return []
        }

        imapLog("fetchEmailList: 需要获取最后 \(fetchCount) 封邮件")

        // 策略1：直接用 UID FETCH 获取指定范围的邮件（最快）
        // totalEmails 是 SELECT 返回的邮件总数，使用序号范围获取最新邮件
        let startSeq = max(1, totalEmails - fetchCount + 1 - offset)
        let endSeq = totalEmails - offset

        imapLog("fetchEmailList: 策略1 - 使用 FETCH \(startSeq):\(endSeq) 直接获取")

        do {
            let fetchCommand = "FETCH \(startSeq):\(endSeq) (UID FLAGS INTERNALDATE ENVELOPE)"
            let fetchResponse = try await withTaskTimeout(seconds: 120) {
                try await self.socket!.sendCommand(fetchCommand)
            }
            imapLog("fetchEmailList: UID FETCH 响应长度: \(fetchResponse.count)")

            let emails = parseBatchEmailResponse(fetchResponse, folder: folder)
            imapLog("fetchEmailList: 直接 FETCH 解析到 \(emails.count) 封邮件")

            if !emails.isEmpty {
                // 按日期倒序排列，最新的在最上面
                let sortedEmails = emails.sorted { $0.date > $1.date }
                imapLog("fetchEmailList: 排序完成，按日期倒序")
                return sortedEmails
            }
        } catch {
            imapLog("fetchEmailList: 策略1失败: \(error)，尝试策略2")
        }

        // 策略2：使用 UID SEARCH 获取最近的 UID 列表（带更长超时）
        imapLog("fetchEmailList: 策略2 - 使用 UID SEARCH 获取 UID 列表")
        let uidSearchResponse = try await withTaskTimeout(seconds: 180) {
            try await self.socket!.sendCommand("UID SEARCH 1:*")
        }
        imapLog("fetchEmailList: UID SEARCH 响应长度: \(uidSearchResponse.count)")

        let uids = parseUIDs(uidSearchResponse)
        imapLog("fetchEmailList: 解析到 \(uids.count) 个 UID")

        if uids.isEmpty {
            imapLog("fetchEmailList: UID SEARCH 返回空，使用备选方案")
            return try await fetchEmailsWithSimpleFetch(folder: folder, limit: limit, offset: offset)
        }

        // 获取最新的邮件
        let sortedUids = uids.sorted(by: >)
        let paginatedUids = Array(sortedUids.dropFirst(offset).prefix(limit))

        imapLog("fetchEmailList: 开始批量获取 \(paginatedUids.count) 封邮件")
        var emails: [Email] = []

        // 分批获取（每批 20 封）
        let batchSize = 20
        for batchStart in stride(from: 0, to: paginatedUids.count, by: batchSize) {
            let batchEnd = min(batchStart + batchSize, paginatedUids.count)
            let batchUids = paginatedUids[batchStart..<batchEnd]
            let uidList = batchUids.map { String($0) }.joined(separator: ",")

            imapLog("fetchEmailList: 获取批次 \(batchStart / batchSize + 1), UIDs: \(uidList)")

            let fetchCommand = "UID FETCH \(uidList) (UID FLAGS INTERNALDATE ENVELOPE)"
            let fetchResponse = try await socket!.sendCommand(fetchCommand)
            imapLog("fetchEmailList: 批次响应长度: \(fetchResponse.count)")

            let parsedEmails = parseBatchEmailResponse(fetchResponse, folder: folder)
            emails.append(contentsOf: parsedEmails)
            imapLog("fetchEmailList: 批次解析到 \(parsedEmails.count) 封邮件")
        }

        imapLog("fetchEmailList: 完成，共获取 \(emails.count) 封邮件")
        // 按日期倒序排列，最新的在最上面
        let sortedEmails = emails.sorted { $0.date > $1.date }
        imapLog("fetchEmailList: 排序完成，按日期倒序")
        return sortedEmails
    }

    /// 使用简单的 FETCH 获取邮件（备选方案）
    private func fetchEmailsWithSimpleFetch(folder: EmailFolder, limit: Int, offset: Int) async throws -> [Email] {
        imapLog("fetchEmailsWithSimpleFetch: 开始获取")

        // 搜索所有邮件
        let searchResponse = try await socket!.sendCommand("SEARCH ALL")
        imapLog("fetchEmailsWithSimpleFetch: SEARCH 响应: \(searchResponse.prefix(200))")

        let emailIds = parseEmailIds(searchResponse)
        imapLog("fetchEmailsWithSimpleFetch: 解析到 \(emailIds.count) 个邮件 ID")

        if emailIds.isEmpty {
            return []
        }

        // 按 ID 降序排列
        let sortedIds = emailIds.sorted { Int($0) ?? 0 > Int($1) ?? 0 }
        let paginatedIds = Array(sortedIds.dropFirst(offset).prefix(limit))

        var emails: [Email] = []
        for id in paginatedIds {
            if let email = try await fetchEmailHeaders(messageId: id) {
                let emailWithFolder = email
                emailWithFolder.folder = folder
                emails.append(emailWithFolder)
            }
        }

        return emails
    }

    /// 解析 UID SEARCH 响应
    private func parseUIDs(_ response: String) -> [Int] {
        var uids: [Int] = []
        let lines = response.components(separatedBy: "\r\n")

        for line in lines {
            if line.hasPrefix("* SEARCH") {
                let content = line.dropFirst("* SEARCH".count).trimmingCharacters(in: .whitespaces)
                if !content.isEmpty {
                    let parts = content.split(separator: " ")
                    uids = parts.compactMap { Int($0) }
                }
                break
            }
        }

        return uids
    }

    /// 解析批量 FETCH 响应
    private func parseBatchEmailResponse(_ response: String, folder: EmailFolder) -> [Email] {
        var emails: [Email] = []
        imapLog("parseBatchEmailResponse: 开始解析，响应长度: \(response.count)")

        // 移除 TAG 响应行（A001 OK ...）
        var lines = response.components(separatedBy: "\r\n")
        lines = lines.filter { line in
            !line.isEmpty && line.range(of: #"^A\d{3} (OK|NO|BAD)"#, options: .regularExpression) == nil
        }
        let cleanedResponse = lines.joined(separator: "\r\n")

        imapLog("parseBatchEmailResponse: 清理后响应长度: \(cleanedResponse.count)")

        // 使用正则表达式匹配每个 FETCH 块，支持跨行 ENVELOPE
        // 格式: * N FETCH (UID X FLAGS (...) ENVELOPE (...))
        let pattern = #"\*\s+(\d+)\s+FETCH\s+\(([\s\S]*?)\)(?=\s*\*|\s*A\d{3}\s|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            imapLog("parseBatchEmailResponse: 正则表达式创建失败")
            return emails
        }

        let range = NSRange(cleanedResponse.startIndex..., in: cleanedResponse)
        let matches = regex.matches(in: cleanedResponse, options: [], range: range)

        imapLog("parseBatchEmailResponse: 找到 \(matches.count) 个 FETCH 块")

        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }

            let seqNum = String(cleanedResponse[Range(match.range(at: 1), in: cleanedResponse)!])
            let fetchContent = String(cleanedResponse[Range(match.range(at: 2), in: cleanedResponse)!])

            imapLog("parseBatchEmailResponse: 解析块 seq=\(seqNum), 内容长度=\(fetchContent.count)")

            // 从 FETCH 内容中提取 UID
            var uid = seqNum
            if let uidRange = fetchContent.range(of: #"UID\s+(\d+)"#, options: .regularExpression) {
                let uidMatched = String(fetchContent[uidRange])
                uid = uidMatched.replacingOccurrences(of: "UID", with: "").trimmingCharacters(in: .whitespaces)
            }

            // 提取 FLAGS
            let isRead = fetchContent.contains("\\Seen")
            let isStarred = fetchContent.contains("\\Flagged")

            // 找到 ENVELOPE 块
            if let envelopeStart = fetchContent.range(of: "ENVELOPE") {
                var braceStart = envelopeStart.upperBound
                while braceStart < fetchContent.endIndex && fetchContent[braceStart] != "(" {
                    braceStart = fetchContent.index(after: braceStart)
                }

                if braceStart < fetchContent.endIndex {
                    // 找到 ENVELOPE 对应的右括号（考虑引号内的括号）
                    var braceEnd: String.Index?
                    var depth = 0
                    var inString = false

                    for idx in fetchContent[braceStart...].indices {
                        let char = fetchContent[idx]
                        if !inString {
                            if char == "\"" {
                                inString = true
                            } else if char == "(" {
                                depth += 1
                            } else if char == ")" {
                                depth -= 1
                                if depth == 0 {
                                    braceEnd = idx
                                    break
                                }
                            }
                        } else {
                            if char == "\"" {
                                inString = false
                            }
                        }
                    }

                    if let endIdx = braceEnd, endIdx > braceStart {
                        let envelopeSection = String(fetchContent[braceStart...endIdx])

                        // 解析日期
                        let date = parseInternalDate(from: fetchContent) ?? parseEnvelopeDate(envelopeSection) ?? Date()

                        // 解析主题
                        let subject = extractEnvelopeSubject(envelopeSection) ?? "(无主题)"

                        // 解析发件人
                        let (senderName, senderEmail) = parseEnvelopeFrom(envelopeSection)

                        let email = Email(
                            id: uid,
                            messageId: uid,
                            subject: subject,
                            senderName: senderName,
                            senderEmail: senderEmail,
                            recipientEmail: currentEmail,
                            body: "",
                            date: date,
                            isRead: isRead,
                            isStarred: isStarred,
                            hasAttachments: false,
                            labels: [],
                            threadId: uid,
                            snippet: "",
                            folder: folder,
                            attachmentsData: []
                        )
                        emails.append(email)
                        imapLog("parseBatchEmailResponse: 解析到邮件 UID=\(uid), 主题=\(subject.prefix(50))")
                    }
                }
            }
        }

        imapLog("parseBatchEmailResponse: 共解析到 \(emails.count) 封邮件")
        return emails
    }

    /// 获取邮件完整详情
    func fetchEmailDetail(messageId: String) async throws -> Email? {
        guard isConnected else { throw IMAPError.notConnected }

        imapLog("fetchEmailDetail: messageId=\(messageId)")

        guard !messageId.isEmpty else {
            imapLog("fetchEmailDetail: messageId 为空，跳过")
            return nil
        }

        // 同时获取 ENVELOPE 和 BODY[TEXT]，一次 FETCH 完成
        // 这样可以减少网络往返，提高效率
        do {
            let fetchCommand = "UID FETCH \(messageId) (FLAGS INTERNALDATE ENVELOPE BODY[TEXT]<0.1048576>)"
            imapLog("fetchEmailDetail: 发送 UID FETCH (ENVELOPE + BODY[TEXT]) 命令")

            let response = try await withTaskTimeout(seconds: 60) {
                try await self.socket!.sendCommand(fetchCommand)
            }
            imapLog("fetchEmailDetail: 响应长度: \(response.count)")

            if !response.isEmpty {
                let email = parseEmailHeaders(messageId: messageId, response: response)
                if let email = email {
                    imapLog("fetchEmailDetail: 解析成功，主题: \(email.subject.prefix(50))")

                    // 尝试解析正文
                    if let parsed = parseEmailBodyOnly(response: response) {
                        await MainActor.run {
                            email.body = parsed.body
                            email.snippet = String(parsed.body.prefix(200))
                            email.hasAttachments = parsed.hasAttachments
                        }
                        imapLog("fetchEmailDetail: 正文解析成功，长度: \(parsed.body.count)")
                    }

                    return email
                }
            }
        } catch {
            imapLog("fetchEmailDetail: 综合 FETCH 失败: \(error)，尝试单独获取正文")
        }

        // 如果综合 FETCH 失败，尝试单独获取 ENVELOPE
        do {
            let fetchCommand = "UID FETCH \(messageId) (FLAGS INTERNALDATE ENVELOPE)"
            let response = try await withTaskTimeout(seconds: 30) {
                try await self.socket!.sendCommand(fetchCommand)
            }

            if !response.isEmpty {
                let email = parseEmailHeaders(messageId: messageId, response: response)
                if let email = email {
                    imapLog("fetchEmailDetail: ENVELOPE 解析成功，尝试获取正文")
                    await loadEmailBody(email: email)
                    return email
                }
            }
        } catch {
            imapLog("fetchEmailDetail: ENVELOPE FETCH 也失败: \(error)")
        }

        imapLog("fetchEmailDetail: 无有效响应")
        return nil
    }

    /// 异步加载邮件正文（带重试）
    private func loadEmailBody(email: Email) async {
        imapLog("loadEmailBody: 开始加载邮件正文, messageId=\(email.messageId)")

        // 尝试获取正文，最多重试2次
        for attempt in 1...3 {
            do {
                // 获取前 1MB 的正文内容（使用部分 fetch）
                let fetchCommand = "UID FETCH \(email.messageId) (BODY[TEXT]<0.1048576>)"
                let timeout: TimeInterval = attempt == 1 ? 30 : 45  // 首次30秒，重试45秒

                let response = try await withTaskTimeout(seconds: timeout) {
                    try await self.socket!.sendCommand(fetchCommand)
                }
                imapLog("loadEmailBody: 第\(attempt)次尝试，正文响应长度: \(response.count)")

                if let parsed = parseEmailBodyOnly(response: response) {
                    await MainActor.run {
                        email.body = parsed.body
                        email.snippet = String(parsed.body.prefix(200))
                        email.hasAttachments = parsed.hasAttachments
                    }
                    imapLog("loadEmailBody: 正文加载成功，长度: \(parsed.body.count)")
                    return
                }

                imapLog("loadEmailBody: 正文解析失败，重试第\(attempt + 1)次")
            } catch {
                imapLog("loadEmailBody: 第\(attempt)次尝试失败: \(error)")
            }

            // 重试前等待一下
            if attempt < 3 {
                try? await Task.sleep(nanoseconds: 1_000_000_000) // 等待1秒
            }
        }

        // 所有尝试都失败
        imapLog("loadEmailBody: 所有重试都失败，设置占位符")
        await MainActor.run {
            if email.body.isEmpty {
                email.body = "(邮件内容加载失败，请点击刷新)"
            }
        }
    }

    /// 只解析正文部分
    private func parseEmailBodyOnly(response: String) -> (body: String, hasAttachments: Bool)? {
        imapLog("parseEmailBodyOnly: 开始解析, 响应长度: \(response.count)")

        // 首先提取 Content-Type
        let contentType = extractContentType(from: response)

        // 提取 charset 信息
        let charset = detectCharset(from: contentType)
        imapLog("parseEmailBodyOnly: 检测到 charset: \(charset)")

        // 方法1：匹配 BODY[TEXT]<offset.size> {actual_size} 格式
        // QQ邮箱返回: BODY[TEXT]<0.1048576> {actual_size}\r\n<内容>
        let bodyPattern = #"BODY\[TEXT\]<[\d.]+>\s*\{(\d+)\}"#

        if let regex = try? NSRegularExpression(pattern: bodyPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
           let sizeRange = Range(match.range(at: 1), in: response),
           let bodySize = Int(response[sizeRange]) {
            imapLog("parseEmailBodyOnly: 方法1 - 找到 BODY[TEXT], 预期大小: \(bodySize)")

            let matchEnd = match.range.upperBound
            guard response.index(response.startIndex, offsetBy: matchEnd, limitedBy: response.endIndex) != nil else {
                imapLog("parseEmailBodyOnly: matchEnd 超出范围")
                return nil
            }
            let startIdx = response.index(response.startIndex, offsetBy: matchEnd)

            // 跳过 \r\n（IMAP 格式：{size}\r\n<内容>）
            var actualStartIdx = startIdx
            if response[actualStartIdx...].hasPrefix("\r\n") {
                actualStartIdx = response.index(actualStartIdx, offsetBy: 2)
            } else if response[actualStartIdx...].hasPrefix("\n") {
                actualStartIdx = response.index(actualStartIdx, offsetBy: 1)
            }

            // 提取正文（限制最大 1MB）
            var endIdx = actualStartIdx
            for _ in 0..<min(bodySize, 1048576) {
                guard endIdx < response.endIndex else { break }
                endIdx = response.index(after: endIdx)
            }

            let rawBody = String(response[actualStartIdx..<endIdx])
            imapLog("parseEmailBodyOnly: 提取到原始正文, 长度: \(rawBody.count)")

            var decoded: String

            // 检查是否是 multipart
            if contentType.lowercased().contains("multipart") {
                imapLog("parseEmailBodyOnly: 检测到 multipart 内容，使用 MIME 解析")
                decoded = parseMultipartBody(rawBody, contentType: contentType)
            } else {
                decoded = decodeEmailBody(rawBody, contentTransferEncoding: detectBodyEncoding(rawBody: rawBody, fromResponse: response), defaultCharset: charset)

                // 如果解码后的内容是HTML，提取纯文本
                if decoded.lowercased().contains("<html") || decoded.lowercased().contains("<body") {
                    imapLog("parseEmailBodyOnly: 检测到HTML内容，提取纯文本")
                    let extractedText = extractTextFromHTML(decoded)
                    if !extractedText.isEmpty && extractedText.count < decoded.count {
                        imapLog("parseEmailBodyOnly: 成功提取HTML文本，长度: \(extractedText.count)")
                        decoded = extractedText
                    }
                }
            }

            let hasAttachments = response.contains("FILENAME")
            imapLog("parseEmailBodyOnly: 解析成功, 解码后长度: \(decoded.count)")
            return (decoded, hasAttachments)
        }

        // 方法2：尝试匹配 BODY[TEXT] {size} 格式（无 offset）
        let altPattern = #"BODY\[TEXT\]\s*\{(\d+)\}"#
        if let altRegex = try? NSRegularExpression(pattern: altPattern, options: .caseInsensitive),
           let altMatch = altRegex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
           let sizeRange = Range(altMatch.range(at: 1), in: response),
           let bodySize = Int(response[sizeRange]) {
            imapLog("parseEmailBodyOnly: 方法2 - 使用备用格式解析, 大小: \(bodySize)")
            let matchEnd = altMatch.range.upperBound
            guard response.index(response.startIndex, offsetBy: matchEnd, limitedBy: response.endIndex) != nil else {
                return nil
            }
            let startIdx = response.index(response.startIndex, offsetBy: matchEnd)

            var actualStartIdx = startIdx
            if response[actualStartIdx...].hasPrefix("\r\n") {
                actualStartIdx = response.index(actualStartIdx, offsetBy: 2)
            } else if response[actualStartIdx...].hasPrefix("\n") {
                actualStartIdx = response.index(actualStartIdx, offsetBy: 1)
            }

            var endIdx = actualStartIdx
            for _ in 0..<min(bodySize, 1048576) {
                guard endIdx < response.endIndex else { break }
                endIdx = response.index(after: endIdx)
            }

            let rawBody = String(response[actualStartIdx..<endIdx])
            var decoded = decodeEmailBody(rawBody, contentTransferEncoding: detectBodyEncoding(rawBody: rawBody, fromResponse: response), defaultCharset: charset)

            // 如果解码后的内容是HTML，提取纯文本
            if decoded.lowercased().contains("<html") || decoded.lowercased().contains("<body") {
                imapLog("parseEmailBodyOnly: 方法2 - 检测到HTML内容，提取纯文本")
                let extractedText = extractTextFromHTML(decoded)
                if !extractedText.isEmpty && extractedText.count < decoded.count {
                    decoded = extractedText
                }
            }

            let hasAttachments = response.contains("FILENAME")
            return (decoded, hasAttachments)
        }

        // 方法3：尝试直接在 FETCH 响应中查找正文内容（使用字面量查找）
        imapLog("parseEmailBodyOnly: 方法3 - 尝试字面量查找")

        // 查找 BODY[TEXT] 后面跟着的内容
        let searchPatterns = [
            "BODY[TEXT]<0.1048576>",
            "BODY[TEXT]<0.65536>",
            "BODY[TEXT]<0.32768>",
            "BODY[TEXT]<0.16384>",
            "BODY[TEXT]<0.8192>",
            "BODY[TEXT]<0.4096>",
            "BODY[TEXT]<0.2048>",
            "BODY[TEXT]<0.1024>",
            "BODY[TEXT]<0>",
            "BODY[TEXT]<",
        ]

        for pattern in searchPatterns {
            if let range = response.range(of: pattern, options: .caseInsensitive) {
                // 找到模式后，查找 {size}
                let afterPattern = response[range.upperBound...]
                imapLog("parseEmailBodyOnly: 找到 \(pattern), 后续内容长度: \(afterPattern.count)")

                // 跳过空白
                var searchStart = afterPattern.startIndex
                while searchStart < afterPattern.endIndex && (afterPattern[searchStart] == " " || afterPattern[searchStart] == "\t") {
                    searchStart = afterPattern.index(after: searchStart)
                }

                // 查找 {数字}
                if searchStart < afterPattern.endIndex && afterPattern[searchStart] == "{" {
                    // 找到 { 后，查找 }
                    var braceEnd = afterPattern.index(after: searchStart)
                    while braceEnd < afterPattern.endIndex && afterPattern[braceEnd] != "}" {
                        braceEnd = afterPattern.index(after: braceEnd)
                    }

                    if braceEnd < afterPattern.endIndex {
                        let sizeStr = String(afterPattern[afterPattern.index(after: searchStart)..<braceEnd])
                        if let bodySize = Int(sizeStr) {
                            imapLog("parseEmailBodyOnly: 找到正文大小: \(bodySize)")

                            // 跳过 } 和可能的 \r\n
                            var contentStart = afterPattern.index(after: braceEnd)
                            while contentStart < afterPattern.endIndex && (afterPattern[contentStart] == "\r" || afterPattern[contentStart] == "\n" || afterPattern[contentStart] == " ") {
                                if afterPattern[contentStart] == "\r" || afterPattern[contentStart] == "\n" {
                                    contentStart = afterPattern.index(after: contentStart)
                                    if contentStart < afterPattern.endIndex && afterPattern[contentStart] == "\n" {
                                        contentStart = afterPattern.index(after: contentStart)
                                    }
                                    break
                                }
                                contentStart = afterPattern.index(after: contentStart)
                            }

                            // 提取正文
                            var contentEnd = contentStart
                            for _ in 0..<min(bodySize, 1048576) {
                                guard contentEnd < afterPattern.endIndex else { break }
                                contentEnd = afterPattern.index(after: contentEnd)
                            }

                            let rawBody = String(afterPattern[contentStart..<contentEnd])
                            imapLog("parseEmailBodyOnly: 提取到原始正文, 长度: \(rawBody.count)")

                            var decoded = decodeEmailBody(rawBody, contentTransferEncoding: detectBodyEncoding(rawBody: rawBody, fromResponse: response), defaultCharset: charset)

                            // 如果解码后的内容是HTML，提取纯文本
                            if decoded.lowercased().contains("<html") || decoded.lowercased().contains("<body") {
                                imapLog("parseEmailBodyOnly: 方法3 - 检测到HTML内容，提取纯文本")
                                let extractedText = extractTextFromHTML(decoded)
                                if !extractedText.isEmpty && extractedText.count < decoded.count {
                                    decoded = extractedText
                                }
                            }

                            let hasAttachments = response.contains("FILENAME")
                            imapLog("parseEmailBodyOnly: 方法3 解析成功, 解码后长度: \(decoded.count)")
                            return (decoded, hasAttachments)
                        }
                    }
                }
            }
        }

        // 方法4：最后的备用方案：尝试直接提取 HTML/纯文本内容
        imapLog("parseEmailBodyOnly: 方法4 - 尝试备用提取")
        if let decoded = extractBodyFallback(from: response) {
            imapLog("parseEmailBodyOnly: 方法4 解析成功, 长度: \(decoded.count)")
            return (decoded, response.contains("FILENAME"))
        }

        imapLog("parseEmailBodyOnly: 所有解析方法失败")
        return nil
    }

    /// 备用正文提取方法 - 直接从响应中提取内容
    private func extractBodyFallback(from response: String) -> String? {
        // 尝试查找 \r\n\r\n 分隔符（header 和 body 之间）
        if let separatorRange = response.range(of: "\r\n\r\n") {
            let potentialBody = String(response[separatorRange.upperBound...])
            if !potentialBody.isEmpty && potentialBody.count > 10 {
                // 首先从 Content-Type 中提取 charset
                let contentType = extractContentType(from: response)
                let charset = detectCharset(from: contentType)

                var decoded: String?

                // 检查是否包含 HTML 标签
                if potentialBody.contains("<html") || potentialBody.contains("<div") || potentialBody.contains("<p>") {
                    imapLog("extractBodyFallback: 提取到 HTML 内容")
                    decoded = decodeEmailBody(potentialBody, contentTransferEncoding: detectBodyEncoding(rawBody: potentialBody, fromResponse: response), defaultCharset: charset)
                    // 如果解码后仍然是HTML，提取纯文本
                    if let unwrapped = decoded, unwrapped.lowercased().contains("<html") {
                        let extracted = extractTextFromHTML(unwrapped)
                        if !extracted.isEmpty {
                            imapLog("extractBodyFallback: HTML提取成功，长度: \(extracted.count)")
                            return extracted
                        }
                    }
                }
                // 检查是否是 Base64
                else {
                    let trimmed = potentialBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.count > 50 && isLikelyBase64(trimmed) {
                        if let unwrapped = try? decodeBase64String(trimmed) {
                            imapLog("extractBodyFallback: Base64 解码成功")
                            decoded = unwrapped
                            // 如果解码后是HTML，提取纯文本
                            if unwrapped.lowercased().contains("<html") {
                                let extracted = extractTextFromHTML(unwrapped)
                                if !extracted.isEmpty {
                                    return extracted
                                }
                            }
                        }
                    }
                }

                return decoded
            }
        }
        return nil
    }

    /// 解码 Base64 字符串（支持多种编码）
    private func decodeBase64String(_ base64: String) throws -> String {
        let cleanBase64 = base64
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard let data = Data(base64Encoded: cleanBase64, options: .ignoreUnknownCharacters) else {
            throw NSError(domain: "IMAP", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid Base64"])
        }

        // 尝试多种编码
        let encodings: [String.Encoding] = [.utf8, .isoLatin1, .windowsCP1252, .unicode]
        for encoding in encodings {
            if let decoded = String(data: data, encoding: encoding), isValidDecodedString(decoded) {
                imapLog("decodeBase64String: 使用 \(encoding) 解码成功")
                return decoded
            }
        }

        // 尝试 GB18030（中文编码）
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80093130)))
        if let decoded = String(data: data, encoding: gb18030), isValidDecodedString(decoded) {
            imapLog("decodeBase64String: 使用 GB18030 解码成功")
            return decoded
        }

        // 尝试 GBK
        let cfGBK = CFStringEncoding(0x80000631)
        let gbkEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfGBK))
        if let decoded = String(data: data, encoding: gbkEncoding), isValidDecodedString(decoded) {
            imapLog("decodeBase64String: 使用 GBK 解码成功")
            return decoded
        }

        // 如果都失败，返回十六进制表示
        return data.map { String(format: "%02X", $0) }.joined()
    }

    /// 从HTML内容中提取纯文本
    private func extractTextFromHTML(_ html: String) -> String {
        var text = html

        // 移除脚本和样式
        text = text.replacingOccurrences(of: "<style[^>]*>.*?</style>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<script[^>]*>.*?</script>", with: "", options: .regularExpression)

        // 替换常见HTML标签为换行
        text = text.replacingOccurrences(of: "</div>", with: "\n")
        text = text.replacingOccurrences(of: "</p>", with: "\n\n")
        text = text.replacingOccurrences(of: "<br[^>]*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</li>", with: "\n")
        text = text.replacingOccurrences(of: "</tr>", with: "\n")

        // 移除所有HTML标签
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        // 解码HTML实体
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&ldquo;", with: "\"")
        text = text.replacingOccurrences(of: "&rdquo;", with: "\"")
        text = text.replacingOccurrences(of: "&hellip;", with: "…")

        // 清理多余的空白
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        return text
    }

    /// 从响应中提取 Content-Type
    private func extractContentType(from response: String) -> String {
        let patterns = [
            #"Content-Type:\s*([^;\r\n]+)"#,
            #"CONTENT-TYPE:\s*([^;\r\n]+)"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
               let range = Range(match.range(at: 1), in: response) {
                return String(response[range]).trimmingCharacters(in: .whitespaces)
            }
        }

        return "text/plain"
    }

    /// 获取邮件头部信息
    private func fetchEmailHeaders(messageId: String) async throws -> Email? {
        guard isConnected else { throw IMAPError.notConnected }

        // 获取信封信息（发件人、主题、日期等）
        let fetchCommand = "FETCH \(messageId) (FLAGS INTERNALDATE ENVELOPE RFC822.SIZE)"
        imapLog("fetchEmailHeaders: 获取邮件 \(messageId)")
        let response = try await socket!.sendCommand(fetchCommand)
        imapLog("fetchEmailHeaders 响应长度: \(response.count)")

        let email = parseEmailHeaders(messageId: messageId, response: response)
        if email != nil {
            imapLog("成功解析邮件: \(email!.subject)")
        } else {
            imapLog("解析邮件失败，响应片段: \(response.prefix(200))")
        }
        return email
    }

    /// 解析邮件 ID 列表
    private func parseEmailIds(_ searchResponse: String) -> [String] {
        imapLog("parseEmailIds 原始响应: \(searchResponse.prefix(500))")
        var ids: [String] = []
        let lines = searchResponse.components(separatedBy: "\r\n")

        for line in lines {
            if line.hasPrefix("* SEARCH") {
                let content = line.dropFirst("* SEARCH".count).trimmingCharacters(in: .whitespaces)
                if content.isEmpty {
                    imapLog("SEARCH 返回空结果")
                } else {
                    let parts = content.split(separator: " ")
                    ids = parts.compactMap { Int($0) }.map { String($0) }
                    imapLog("解析到 \(ids.count) 个邮件 ID")
                }
                break
            }
        }

        if ids.isEmpty {
            imapLog("未找到任何邮件 ID")
        }
        return ids
    }

    /// 解析邮件头部
    private func parseEmailHeaders(messageId: String, response: String) -> Email? {
        // 提取信封信息 - 使用括号计数法
        guard let envelopeStart = response.range(of: "ENVELOPE") else {
            imapLog("ENVELOPE 关键字未找到")
            return nil
        }

        // 找到 ENVELOPE 后第一个左括号
        let startIndex = response.index(after: envelopeStart.upperBound)
        guard startIndex < response.endIndex, response[startIndex] == "(" else {
            imapLog("ENVELOPE 后没有左括号")
            return nil
        }

        // 使用括号计数找到匹配的右括号
        var depth = 0
        var endIndex = startIndex
        for char in response[startIndex...] {
            if char == "(" {
                depth += 1
            } else if char == ")" {
                depth -= 1
                if depth == 0 {
                    break
                }
            }
            endIndex = response.index(after: endIndex)
        }

        let envelopeStr = String(response[startIndex...endIndex])
        imapLog("ENVELOPE 解析成功，长度: \(envelopeStr.count)")

        // 解析日期（第一个字符串）
        let date = parseInternalDate(from: response) ?? parseEnvelopeDate(envelopeStr) ?? Date()

        // 解析主题（第二个字符串）
        let subject = extractEnvelopeSubject(envelopeStr) ?? "(无主题)"

        // 解析发件人
        let (senderName, senderEmail) = parseEnvelopeFrom(envelopeStr)

        // 检查已读和星标状态
        let isRead = response.contains("\\Seen")
        let isStarred = response.contains("\\Flagged")

        return Email(
            id: messageId,
            messageId: messageId,
            subject: subject,
            senderName: senderName,
            senderEmail: senderEmail,
            recipientEmail: currentEmail,
            body: "",
            date: date,
            isRead: isRead,
            isStarred: isStarred,
            hasAttachments: false,
            labels: [],
            threadId: messageId,
            snippet: "",
            folder: .inbox,
            attachmentsData: []
        )
    }

    /// 解析邮件完整详情
    private func parseEmailDetail(messageId: String, response: String) -> Email? {
        let email = parseEmailHeaders(messageId: messageId, response: response) ?? Email(
            id: messageId,
            messageId: messageId,
            subject: "(无主题)",
            senderName: "未知",
            senderEmail: "",
            recipientEmail: currentEmail,
            body: "",
            date: Date(),
            isRead: false,
            isStarred: false,
            hasAttachments: false,
            labels: [],
            threadId: messageId,
            snippet: "",
            folder: .inbox,
            attachmentsData: []
        )

        // 提取正文 - 查找 BODY[TEXT] 后面的内容
        // 格式: BODY[TEXT] {size}\r\n<内容>
        let bodyPattern = #"BODY\[TEXT\]\s*\{(\d+)\}"#
        guard let regex = try? NSRegularExpression(pattern: bodyPattern),
              let match = regex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
              let sizeRange = Range(match.range(at: 1), in: response),
              let bodySize = Int(response[sizeRange]) else {
            imapLog("parseEmailDetail: 未找到 BODY[TEXT]")
            return email
        }

        // 找到匹配结束位置
        let matchEnd = match.range.upperBound
        let responseStart = response.startIndex
        guard matchEnd <= response.count else {
            imapLog("parseEmailDetail: matchEnd 超出范围")
            return email
        }

        // 从 matchEnd 开始，跳过 \r\n（IMAP 格式：{size}\r\n<内容>）
        let bodyStartIdx = response.index(responseStart, offsetBy: matchEnd)
        var actualStartIdx = bodyStartIdx

        // 跳过开头的 \r\n（如果存在）
        if response[actualStartIdx...].hasPrefix("\r\n") {
            actualStartIdx = response.index(actualStartIdx, offsetBy: 2)
        } else if response[actualStartIdx...].hasPrefix("\n") {
            actualStartIdx = response.index(actualStartIdx, offsetBy: 1)
        }

        // 提取指定大小的内容
        var bodyEndIdx = actualStartIdx
        for _ in 0..<bodySize {
            guard bodyEndIdx < response.endIndex else { break }
            bodyEndIdx = response.index(after: bodyEndIdx)
        }

        guard actualStartIdx < bodyEndIdx else {
            imapLog("parseEmailDetail: 无有效内容")
            return email
        }

        let rawBody = String(response[actualStartIdx..<bodyEndIdx])
        imapLog("parseEmailDetail: 提取到正文原始长度: \(rawBody.count), bodySize: \(bodySize)")

        // 自动检测编码类型并解码
        let detectedEncoding = detectBodyEncoding(rawBody: rawBody, fromResponse: response)
        imapLog("parseEmailDetail: 检测到正文编码: \(detectedEncoding)")
        email.body = decodeEmailBody(rawBody, contentTransferEncoding: detectedEncoding)
        email.snippet = String(email.body.prefix(200))

        // 检查附件
        email.hasAttachments = response.contains("BODY[1.2]") || response.contains("FILENAME")

        return email
    }

    /// 检测并解析 MIME 多部分邮件
    private func parseMultipartBody(_ body: String, contentType: String) -> String {
        // 解析 multipart 邮件，返回最适合显示的部分（优先 HTML）
        let boundary = extractBoundary(from: contentType)
        guard let boundary = boundary else {
            return body
        }

        // 分割多部分内容
        let parts = body.components(separatedBy: "--" + boundary)

        var htmlContent = ""
        var plainContent = ""
        var bestContent = ""

        for part in parts {
            guard !part.isEmpty && !part.hasPrefix("--") else { continue }

            // 提取 part 的头部和正文
            let (partHeaders, partBody) = extractPartHeadersAndBody(part)

            // 获取 Content-Type
            let partContentType = partHeaders["Content-Type"] ?? "text/plain"
            let partBodyEncoding = extractEncoding(from: partHeaders["Content-Transfer-Encoding"] ?? "")

            // 解码 part 正文
            var decodedPartBody = decodeEmailBody(partBody, contentTransferEncoding: partBodyEncoding)

            // 检查是否有内嵌的多部分
            if partContentType.lowercased().contains("multipart") {
                // 递归处理内嵌的多部分
                if extractBoundary(from: partContentType) != nil {
                    let innerContent = parseMultipartBody(partBody, contentType: partContentType)
                    if !innerContent.isEmpty {
                        decodedPartBody = innerContent
                    }
                }
            }

            // 分类存储内容
            if partContentType.lowercased().contains("text/html") {
                htmlContent = decodedPartBody
            } else if partContentType.lowercased().contains("text/plain") {
                plainContent = decodedPartBody
            }
        }

        // 优先返回 HTML 内容（如果存在），否则返回纯文本
        if !htmlContent.isEmpty {
            bestContent = htmlContent
            // 从HTML中提取纯文本
            let extractedText = extractTextFromHTML(htmlContent)
            if !extractedText.isEmpty && extractedText.count < htmlContent.count {
                imapLog("parseMultipartBody: 从HTML提取纯文本成功")
                return extractedText
            }
        } else if !plainContent.isEmpty {
            bestContent = plainContent
        } else {
            bestContent = body
        }

        return bestContent
    }

    /// 从 Content-Type 中提取 boundary
    private func extractBoundary(from contentType: String) -> String? {
        let pattern = #"boundary=["']?([^"';\s]+)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: contentType, range: NSRange(contentType.startIndex..., in: contentType)),
           let range = Range(match.range(at: 1), in: contentType) {
            return String(contentType[range])
        }
        return nil
    }

    /// 从 Content-Transfer-Encoding 中提取编码类型
    private func extractEncoding(from encoding: String) -> String {
        return encoding.lowercased()
            .replacingOccurrences(of: "content-transfer-encoding:", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// 提取 part 的头部和正文
    private func extractPartHeadersAndBody(_ part: String) -> ([String: String], String) {
        var headers: [String: String] = [:]
        var body = part

        // 查找头部和正文的分隔位置（两个连续的 CRLF）
        if let separatorRange = part.range(of: "\r\n\r\n") {
            let headerStr = String(part[..<separatorRange.lowerBound])
            body = String(part[separatorRange.upperBound...])

            // 解析头部
            let headerLines = headerStr.components(separatedBy: "\r\n")
            for line in headerLines {
                if let colonIndex = line.firstIndex(of: ":") {
                    let name = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                    let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
                    headers[name] = value
                }
            }
        }

        return (headers, body)
    }

    /// 从 Content-Type 中提取 charset
    private func detectCharset(from contentType: String) -> String {
        let patterns = [
            #"charset=["']?([^"'\s;]+)"#,
            #"charset=["']?([^"'\r\n;]+)"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: contentType, range: NSRange(contentType.startIndex..., in: contentType)),
               let range = Range(match.range(at: 1), in: contentType) {
                let charset = String(contentType[range]).lowercased().trimmingCharacters(in: .whitespaces)
                imapLog("detectCharset: 检测到 charset: \(charset)")
                return charset
            }
        }

        return "utf-8"  // 默认使用 UTF-8
    }

    /// 自动检测正文编码类型
    private func detectBodyEncoding(rawBody: String, fromResponse response: String) -> String {
        // 首先查找 Content-Transfer-Encoding 头
        let patterns = [
            #"Content-Transfer-Encoding:\s*([^\r\n]+)"#,
            #"CONTENT-TRANSFER-ENCODING:\s*([^\r\n]+)"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
               let range = Range(match.range(at: 1), in: response) {
                let encoding = String(response[range]).lowercased().trimmingCharacters(in: .whitespaces)
                imapLog("detectBodyEncoding: 从头中检测到编码: \(encoding)")
                return encoding
            }
        }

        // 如果没有明确的头，根据正文内容特征推断
        // 检查是否是 Base64（只包含 A-Za-z0-9+/ 和 = 填充）
        let base64Pattern = #"^[A-Za-z0-9+/=\s]+$"#
        let trimmedBody = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")

        if trimmedBody.count > 50, let regex = try? NSRegularExpression(pattern: base64Pattern),
           regex.numberOfMatches(in: trimmedBody, range: NSRange(trimmedBody.startIndex..., in: trimmedBody)) > 0 {
            // 检查 Base64 特征：长度是 4 的倍数，包含 + / 或 =
            if trimmedBody.contains("=") || trimmedBody.contains("+") || trimmedBody.contains("/") {
                imapLog("detectBodyEncoding: 自动检测为 Base64")
                return "base64"
            }
        }

        // 检查是否是 Quoted-Printable（包含 =XX 格式的字符）
        let qpPattern = #"=[0-9A-Fa-f]{2}"#
        if let regex = try? NSRegularExpression(pattern: qpPattern),
           regex.numberOfMatches(in: rawBody, range: NSRange(rawBody.startIndex..., in: rawBody)) > 5 {
            imapLog("detectBodyEncoding: 自动检测为 Quoted-Printable")
            return "quoted-printable"
        }

        // 检查 HTML 标签（可能是 HTML 内容）
        if rawBody.contains("<html") || rawBody.contains("<!DOCTYPE") || rawBody.contains("<body") {
            imapLog("detectBodyEncoding: 检测为 HTML 内容")
            return "html"
        }

        imapLog("detectBodyEncoding: 默认使用 7bit")
        return "7bit"
    }

    /// 使用指定字符集解码数据
    private func decodeWithCharset(data: Data, charset: String) -> String? {
        let normalizedCharset = charset.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")

        switch normalizedCharset {
        case "utf8", "utf8bom":
            return String(data: data, encoding: .utf8)

        case "gb18030":
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80093130)))
            return String(data: data, encoding: encoding)

        case "gbk", "windows936", "cp936":
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80000631)))
            return String(data: data, encoding: encoding)

        case "gb2312", "gb23121980", "hzgb2312":
            // GB2312 通常可以用 GB18030 或 GBK 来解码
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80000631)))
            if let decoded = String(data: data, encoding: encoding) {
                // 检查是否包含合理的中文字符
                let chineseCount = decoded.unicodeScalars.filter { $0.value >= 0x4E00 && $0.value <= 0x9FFF }.count
                if chineseCount > decoded.count / 10 {
                    return decoded
                }
            }
            return nil

        case "big5", "big5hkscs":
            let encoding = CFStringEncoding(0x80000401)
            let nsEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
            return String(data: data, encoding: nsEncoding)

        case "windows1252", "cp1252", "ansi1252":
            return String(data: data, encoding: .windowsCP1252)

        case "iso88591", "latin1", "ascii":
            return String(data: data, encoding: .isoLatin1)

        case "shiftjis", "shiftjis2004", "xmacjapanese":
            return String(data: data, encoding: .shiftJIS)

        case "eucjp":
            let eucJPEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x849322F2)))
            return String(data: data, encoding: eucJPEncoding)

        case "iso2022jp", "jis":
            return String(data: data, encoding: .iso2022JP)

        default:
            return nil
        }
    }

    /// 解码邮件正文
    private func decodeEmailBody(_ body: String, contentTransferEncoding: String, defaultCharset: String = "utf-8") -> String {
        let encoding = contentTransferEncoding.lowercased()
        let charset = defaultCharset.lowercased()
        imapLog("decodeEmailBody: 编码类型=\(encoding), charset=\(charset), 原始长度=\(body.count)")

        // 尝试 Quoted-Printable 解码
        if encoding.contains("quoted-printable") || encoding == "qp" {
            if let decoded = decodeQuotedPrintable(body) {
                imapLog("Quoted-Printable 解码成功，长度: \(decoded.count)")
                return decoded
            }
        }

        // 尝试 Base64 解码
        if encoding.contains("base64") || encoding == "base64" {
            let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "")

            if let data = Data(base64Encoded: cleanBody, options: .ignoreUnknownCharacters) {
                imapLog("Base64 解码成功，数据长度: \(data.count)")

                // 首先尝试指定的 charset
                if let decoded = decodeWithCharset(data: data, charset: charset) {
                    imapLog("使用 charset \(charset) 解码成功")
                    return decoded
                }

                // 尝试 UTF-8
                if let decoded = String(data: data, encoding: .utf8) {
                    imapLog("Base64 UTF-8 解码成功")
                    return decoded
                }
                // 尝试 GB18030（中文）
                let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80093130)))
                if let decoded = String(data: data, encoding: gb18030), isValidDecodedString(decoded) {
                    imapLog("Base64 GB18030 解码成功")
                    return decoded
                }
                // 尝试 GBK（中文编码）
                let cfGBK = CFStringEncoding(0x80000631)
                let gbkEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfGBK))
                if let decoded = String(data: data, encoding: gbkEncoding), isValidDecodedString(decoded) {
                    imapLog("Base64 GBK 解码成功")
                    return decoded
                }
                // 尝试 GB2312
                if let decoded = String(data: data, encoding: .isoLatin1) {
                    // GB2312 可以通过 ISO Latin 1 近似处理
                    let cleaned = decoded.replacingOccurrences(of: "?", with: "")
                    if !cleaned.isEmpty && cleaned.count > decoded.count / 2 {
                        imapLog("Base64 ISO Latin 1 解码成功")
                        return cleaned
                    }
                }
                // 尝试 Windows CP1252
                if let decoded = String(data: data, encoding: .windowsCP1252), isValidDecodedString(decoded) {
                    imapLog("Base64 Windows CP1252 解码成功")
                    return decoded
                }
            }
        }

        // 自动检测：如果包含大量 =XX 格式，尝试 QP 解码
        if containsQPChars(body) {
            if let decoded = decodeQuotedPrintable(body) {
                imapLog("QP 自动解码成功，长度: \(decoded.count)")
                return decoded
            }
        }

        // 自动检测：如果看起来像 Base64，尝试解码
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        if trimmedBody.count > 20 && isLikelyBase64(trimmedBody) {
            if let data = Data(base64Encoded: trimmedBody, options: .ignoreUnknownCharacters) {
                // 首先尝试指定的 charset
                if let decoded = decodeWithCharset(data: data, charset: charset) {
                    imapLog("自动检测 - 使用 charset \(charset) 解码成功")
                    return decoded
                }

                // 尝试 UTF-8
                if let decoded = String(data: data, encoding: .utf8) {
                    imapLog("自动 Base64 UTF-8 解码成功")
                    return decoded
                }
                // 尝试 GB18030
                let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x80093130)))
                if let decoded = String(data: data, encoding: gb18030), isValidDecodedString(decoded) {
                    imapLog("自动 Base64 GB18030 解码成功")
                    return decoded
                }
                // 尝试 GBK
                let cfGBK = CFStringEncoding(0x80000631)
                let gbkEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfGBK))
                if let decoded = String(data: data, encoding: gbkEncoding), isValidDecodedString(decoded) {
                    imapLog("自动 Base64 GBK 解码成功")
                    return decoded
                }
                // 尝试 GB2312
                if let decoded = String(data: data, encoding: .isoLatin1) {
                    let cleaned = decoded.replacingOccurrences(of: "?", with: "")
                    if !cleaned.isEmpty && cleaned.count > decoded.count / 2 {
                        imapLog("自动 Base64 ISO Latin 1 解码成功")
                        return cleaned
                    }
                }
                // 尝试 Windows CP1252
                if let decoded = String(data: data, encoding: .windowsCP1252), isValidDecodedString(decoded) {
                    imapLog("自动 Base64 Windows CP1252 解码成功")
                    return decoded
                }
            }
        }

        // 返回原始内容
        imapLog("使用原始文本")
        return body
    }

    /// 检查字符串是否可能是 Base64 编码
    private func isLikelyBase64(_ str: String) -> Bool {
        let base64Chars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        let charCount = str.unicodeScalars.filter { base64Chars.contains($0) }.count
        let ratio = Double(charCount) / Double(str.count)
        // 如果超过 90% 的字符是 Base64 字符，认为可能是 Base64
        return ratio > 0.9
    }

    /// 检查字符串是否包含 Quoted-Printable 特征
    private func containsQPChars(_ str: String) -> Bool {
        // QP 特征: =XX 格式的十六进制编码
        let pattern = #"=[0-9A-Fa-f]{2}"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           regex.numberOfMatches(in: str, range: NSRange(str.startIndex..., in: str)) > 3 {
            return true
        }
        return false
    }

    /// 解码 Quoted-Printable 编码
    private func decodeQuotedPrintable(_ input: String) -> String? {
        var result = ""
        var index = input.startIndex

        while index < input.endIndex {
            let char = input[index]

            if char == "=" {
                // 检查是否有十六进制编码
                let nextIndex = input.index(after: index)
                if nextIndex < input.endIndex {
                    let nextChar = input[nextIndex]

                    if nextChar == "\r" || nextChar == "\n" {
                        // 软换行 = 后面跟换行，表示该行继续
                        index = input.index(after: nextIndex)
                        continue
                    }

                    // 检查 =XX 格式
                    let hexStart = nextIndex
                    let hexEnd = input.index(hexStart, offsetBy: 2, limitedBy: input.endIndex) ?? input.endIndex

                    if hexEnd >= input.endIndex {
                        result.append(char)
                        index = input.index(after: index)
                        continue
                    }

                    let hexStr = String(input[hexStart..<hexEnd])
                    if let hexValue = UInt8(hexStr, radix: 16) {
                        result.append(Character(UnicodeScalar(hexValue)))
                        index = hexEnd
                        continue
                    }
                }
                result.append(char)
                index = input.index(after: index)
            } else {
                result.append(char)
                index = input.index(after: index)
            }
        }

        return result
    }

    /// 解析信封日期
    private func parseEnvelopeDate(_ envelopeStr: String) -> Date? {
        // ENVELOPE 格式: (date subject from sender reply-to to cc bcc in-reply-to message-id)
        // date 是第一个元素，可能是 NIL 或带引号的日期字符串

        // 查找第一个引号包裹的字符串（日期）
        // 格式可能是: "02 Apr 2026 10:00:00 +0800" 或 NIL
        let firstQuotedPattern = #"^\s*\(\s*"([^"]+)""#

        if let regex = try? NSRegularExpression(pattern: firstQuotedPattern),
           let match = regex.firstMatch(in: envelopeStr, range: NSRange(envelopeStr.startIndex..., in: envelopeStr)),
           let range = Range(match.range(at: 1), in: envelopeStr) {
            let dateStr = String(envelopeStr[range])
            imapLog("parseEnvelopeDate: 找到日期字符串: \(dateStr)")
            if let date = parseEmailDate(dateStr) {
                return date
            }
        }

        // 备用方案：查找任何看起来像日期的字符串
        let datePattern = #"(\d{1,2}\s+[A-Za-z]{3}\s+\d{4}\s+\d{1,2}:\d{2}:\d{2}\s*[+-]?\d*)"#
        if let regex = try? NSRegularExpression(pattern: datePattern),
           let match = regex.firstMatch(in: envelopeStr, range: NSRange(envelopeStr.startIndex..., in: envelopeStr)),
           let range = Range(match.range(at: 1), in: envelopeStr) {
            let dateStr = String(envelopeStr[range])
            imapLog("parseEnvelopeDate: 备用解析日期: \(dateStr)")
            return parseEmailDate(dateStr)
        }

        return nil
    }

    /// 解析服务器接收时间
    private func parseInternalDate(from response: String) -> Date? {
        let pattern = #"INTERNALDATE\s+"([^"]+)""#

        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: response, range: NSRange(response.startIndex..., in: response)),
           let range = Range(match.range(at: 1), in: response) {
            let dateString = String(response[range])
            imapLog("parseInternalDate: 找到 INTERNALDATE=\(dateString)")
            return parseEmailDate(dateString)
        }

        return nil
    }

    /// 提取信封主题
    private func extractEnvelopeSubject(_ envelopeStr: String) -> String? {
        // 主题是信封中的第三个元素（索引2），格式: NIL 或 "主题" 或 =?charset?B?base64?=

        // 找到 ENVELOPE 后的内容（去掉前面的日期和发件人等）
        guard let envelopeStart = envelopeStr.range(of: "(") else { return nil }

        var depth = 0
        var elements: [String] = []
        var currentElement = ""
        var inString = false
        var escaped = false

        for char in envelopeStr[envelopeStart.upperBound...] {
            if escaped {
                currentElement.append(char)
                escaped = false
                continue
            }

            if char == "\\" && inString {
                currentElement.append(char)
                escaped = true
                continue
            }

            if char == "\"" {
                inString.toggle()
                currentElement.append(char)
                continue
            }

            if inString {
                currentElement.append(char)
                continue
            }

            if char == "(" {
                depth += 1
                if depth == 1 {
                    if !currentElement.trimmingCharacters(in: .whitespaces).isEmpty {
                        elements.append(currentElement.trimmingCharacters(in: .whitespaces))
                    }
                    currentElement = ""
                } else {
                    currentElement.append(char)
                }
            } else if char == ")" {
                depth -= 1
                if depth == 0 {
                    if !currentElement.trimmingCharacters(in: .whitespaces).isEmpty {
                        elements.append(currentElement.trimmingCharacters(in: .whitespaces))
                    }
                    break
                } else {
                    currentElement.append(char)
                }
            } else if char == " " && depth == 0 && !currentElement.isEmpty {
                if !currentElement.trimmingCharacters(in: .whitespaces).isEmpty {
                    elements.append(currentElement.trimmingCharacters(in: .whitespaces))
                }
                currentElement = ""
            } else {
                currentElement.append(char)
            }
        }

        // ENVELOPE 结构: (date subject from sender reply-to to cc bcc in-reply-to message-id)
        // date 是索引 0，subject 是索引 1
        // 直接检查索引 1（主题位置）
        imapLog("extractEnvelopeSubject: 解析到 \(elements.count) 个元素, 前5个: \(elements.prefix(5))")
        if elements.count > 1 {
            let subjectElement = elements[1].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            imapLog("extractEnvelopeSubject: 索引1值: \"\(subjectElement)\"")
            if !subjectElement.isEmpty && subjectElement != "NIL" {
                var subject = subjectElement
                // 解码 Base64 编码的主题
                if subject.hasPrefix("=?") && subject.hasSuffix("?=") {
                    subject = decodeIMAPEncodedWord(subject) ?? subject
                }
                imapLog("extractEnvelopeSubject: 找到主题 (索引1): \(subject.prefix(50))")
                return subject
            } else {
                imapLog("extractEnvelopeSubject: 索引1为空或NIL，跳过")
            }
        } else {
            imapLog("extractEnvelopeSubject: 元素不足2个，无法获取主题")
        }

        // 如果索引1没有主题，尝试其他位置
        for (index, element) in elements.enumerated() {
            if index > 1 && !element.isEmpty && element != "NIL" && !element.hasPrefix("((") {
                var subject = element.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                // 解码 Base64 编码的主题
                if subject.hasPrefix("=?") && subject.hasSuffix("?=") {
                    subject = decodeIMAPEncodedWord(subject) ?? subject
                }
                imapLog("extractEnvelopeSubject: 找到主题 (索引\(index)): \(subject.prefix(50))")
                return subject
            }
        }

        return nil
    }

    /// 解码 IMAP 编码字符（Base64 或 Quoted-Printable）
    private func decodeIMAPEncodedWord(_ encoded: String) -> String? {
        // 格式: =?charset?B?base64?= 或 =?charset?Q?qp?= 或 =?charset?b?base64?=
        // 使用大小写不敏感匹配

        // 首先尝试 Base64 解码 (=?charset?B?...?= 或 =?charset?b?...?=)
        let base64Pattern = #"=\?([^?]+)\?([Bb])\?([^?]+)\?="#
        if let regex = try? NSRegularExpression(pattern: base64Pattern),
           let match = regex.firstMatch(in: encoded, range: NSRange(encoded.startIndex..., in: encoded)),
           let base64Range = Range(match.range(at: 3), in: encoded) {
            let base64 = String(encoded[base64Range])
            let charset = String(encoded[Range(match.range(at: 1), in: encoded)!]).uppercased()
            imapLog("decodeIMAPEncodedWord: 尝试 Base64 解码, charset=\(charset), base64=\(base64.prefix(30))")
            if let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) {
                // 根据 charset 尝试不同编码
                // 注意：Swift 不直接支持 GB2312/GBK，但 isoLatin1 可以处理部分中文
                let encodings: [String.Encoding] = [
                    .utf8,  // UTF-8（表情符号）
                    .unicode,  // Unicode
                    .isoLatin1,  // ISO Latin-1（可处理 GB2312 编码的中文）
                    .windowsCP1252,  // Windows Latin-1
                    .ascii  // ASCII
                ]

                for encoding in encodings {
                    if let decoded = String(data: data, encoding: encoding) {
                        imapLog("decodeIMAPEncodedWord: \(encoding) 解码成功: \(decoded.prefix(30))")
                        // 验证解码结果不包含太多无效字符
                        if isValidDecodedString(decoded) {
                            return decoded
                        }
                    }
                }

                // 如果标准编码都失败，尝试基于 charset 的特定解码
                if charset.contains("GB") || charset.contains("CN") {
                    // 对于中文编码，尝试作为 GB18030（兼容 GBK/GB2312）处理
                    if let decoded = try? decodeWithGB18030(data) {
                        imapLog("decodeIMAPEncodedWord: GB18030 解码成功")
                        return decoded
                    }
                }
            }
        }

        // 尝试 Quoted-Printable 解码 (=?charset?Q?...?= 或 =?charset?q?...?=)
        let qpPattern = #"=\?([^?]+)\?([Qq])\?([^?]+)\?="#
        if let regex = try? NSRegularExpression(pattern: qpPattern),
           let match = regex.firstMatch(in: encoded, range: NSRange(encoded.startIndex..., in: encoded)),
           let qpRange = Range(match.range(at: 3), in: encoded) {
            let qpStr = String(encoded[qpRange])
            imapLog("decodeIMAPEncodedWord: 尝试 QP 解码, qpStr=\(qpStr.prefix(30))")
            if let decoded = decodeQuotedPrintable(qpStr) {
                imapLog("decodeIMAPEncodedWord: QP 解码成功: \(decoded.prefix(30))")
                return decoded
            }
        }

        imapLog("decodeIMAPEncodedWord: 解码失败，返回原始值")
        return nil
    }

    /// 验证解码后的字符串是否有效
    private func isValidDecodedString(_ str: String) -> Bool {
        // 检查是否包含太多控制字符（排除换行和Tab）
        var controlCount = 0
        let controlSet = CharacterSet.controlCharacters
        for scalar in str.unicodeScalars {
            // 检查是否是控制字符，但排除常见的换行和Tab
            if controlSet.contains(scalar) && scalar != "\n" && scalar != "\r" && scalar != "\t" {
                controlCount += 1
            }
        }
        let ratio = Double(controlCount) / Double(max(str.count, 1))
        return ratio < 0.1  // 控制字符少于 10%
    }

    /// 使用 GB18030 编码解码数据（兼容 GBK/GB2312）
    private func decodeWithGB18030(_ data: Data) throws -> String? {
        // GB18030 是 GBK 的超集，编码范围更广
        // 由于 Swift 不直接支持 GB18030，我们手动实现解码
        var result = ""
        var index = 0
        let bytes = [UInt8](data)

        while index < bytes.count {
            let byte = bytes[index]

            if byte < 0x80 {
                // ASCII 范围
                result.append(Character(UnicodeScalar(byte)))
                index += 1
            } else if byte >= 0x81 && byte <= 0xFE {
                // 双字节区域（GBK/GB2312/GB18030）
                if index + 1 < bytes.count {
                    let byte2 = bytes[index + 1]
                    if byte2 >= 0x40 && byte2 <= 0xFE && byte2 != 0x7F {
                        // 有效的 GBK 双字节
                        // GB2312 范围: 0xA1A1 - 0xF7FE
                        // GBK 范围: 0x8140 - 0xFEFE
                        // GB18030 四字节: 0x81308130 - 0xFE39FE39
                        let codePoint = Int(byte) << 8 | Int(byte2)
                        if let scalar = UnicodeScalar(codePoint) {
                            result.append(Character(scalar))
                        } else {
                            // 尝试使用 isoLatin1 作为后备
                            if let latin1Char = String(bytes: [byte, byte2], encoding: .isoLatin1) {
                                result.append(latin1Char)
                            }
                        }
                        index += 2
                    } else if byte2 >= 0x30 && byte2 <= 0x39 && index + 3 < bytes.count {
                        // GB18030 四字节序列
                        let byte3 = bytes[index + 2]
                        let byte4 = bytes[index + 3]
                        if byte3 >= 0x81 && byte3 <= 0xFE && byte4 >= 0x30 && byte4 <= 0x39 {
                            // GB18030 四字节编码
                            let gb18030Code = Int(byte) << 24 | Int(byte2) << 16 | Int(byte3) << 8 | Int(byte4)
                            // GB18030 编码映射到 Unicode
                            if let scalar = UnicodeScalar(gb18030Code) {
                                result.append(Character(scalar))
                            } else {
                                // 尝试用替代字符
                                result.append("?")
                            }
                            index += 4
                        } else {
                            result.append(Character(UnicodeScalar(byte)))
                            index += 1
                        }
                    } else {
                        // 无效的第二个字节
                        result.append(Character(UnicodeScalar(byte)))
                        index += 1
                    }
                } else {
                    result.append(Character(UnicodeScalar(byte)))
                    index += 1
                }
            } else {
                // 其他情况，直接追加
                result.append(Character(UnicodeScalar(byte)))
                index += 1
            }
        }

        // 如果结果包含有效的中文字符，返回它
        let chinesePattern = "[\\u{4e00}-\\u{9fff}]"
        if let regex = try? NSRegularExpression(pattern: chinesePattern, options: []),
           regex.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)) != nil {
            return result
        }

        // 如果没有中文字符，返回 nil 让调用方尝试其他方法
        return nil
    }

    /// 解析信封发件人
    private func parseEnvelopeFrom(_ envelopeStr: String) -> (name: String, email: String) {
        // 发件人格式: (("Name" NIL "user" "domain.com")) 或 ((NIL NIL "user" "domain.com"))

        // 查找第一个地址结构
        let pattern = #"\(\s*\(\s*"([^"]*)"\s+(NIL|"[^"]*")\s+"([^"]+)"\s+"([^"]+)"\s*\)"#

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ("未知发件人", "")
        }

        let matches = regex.matches(in: envelopeStr, range: NSRange(envelopeStr.startIndex..., in: envelopeStr))

        if let match = matches.first {
            var name = ""
            if let nameRange = Range(match.range(at: 1), in: envelopeStr) {
                name = String(envelopeStr[nameRange])
            }

            var email = ""
            if let userRange = Range(match.range(at: 3), in: envelopeStr),
               let domainRange = Range(match.range(at: 4), in: envelopeStr) {
                let user = String(envelopeStr[userRange])
                let domain = String(envelopeStr[domainRange])
                email = "\(user)@\(domain)"
            }

            // 解码 Base64 编码的名字
            if name.hasPrefix("=?") && name.hasSuffix("?=") {
                if let decoded = decodeIMAPEncodedWord(name) {
                    name = decoded
                }
            }

            return (name.isEmpty ? email : name, email)
        }

        return ("未知发件人", "")
    }

    /// 标记邮件为已读
    func markAsRead(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        let response = try await socket!.sendCommand("STORE \(messageId) +FLAGS (\\Seen)")
        if !response.contains("OK") {
            throw IMAPError.operationFailed
        }

        // 更新本地未读数
        if unreadCount > 0 {
            unreadCount -= 1
            imapLog("markAsRead: 未读数 -1，当前未读数: \(unreadCount)")
        }
    }

    /// 标记邮件为未读
    func markAsUnread(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        let response = try await socket!.sendCommand("STORE \(messageId) -FLAGS (\\Seen)")
        if !response.contains("OK") {
            throw IMAPError.operationFailed
        }

        // 更新本地未读数
        unreadCount += 1
        imapLog("markAsUnread: 未读数 +1，当前未读数: \(unreadCount)")
    }

    /// 添加星标
    func addStar(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        let response = try await socket!.sendCommand("STORE \(messageId) +FLAGS (\\Flagged)")
        if !response.contains("OK") {
            throw IMAPError.operationFailed
        }
    }

    /// 移除星标
    func removeStar(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        let response = try await socket!.sendCommand("STORE \(messageId) -FLAGS (\\Flagged)")
        if !response.contains("OK") {
            throw IMAPError.operationFailed
        }
    }

    /// 删除邮件（移动到废纸篓）
    func deleteEmail(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        // 先标记为已删除
        let response = try await socket!.sendCommand("STORE \(messageId) +FLAGS (\\Deleted)")
        if !response.contains("OK") {
            throw IMAPError.operationFailed
        }
    }

    /// 永久删除邮件
    func expungeEmail(_ messageId: String) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        try await deleteEmail(messageId)
        let expungeResponse = try await socket!.sendCommand("EXPUNGE")
        if !expungeResponse.contains("OK") {
            throw IMAPError.operationFailed
        }
    }

    /// 移动邮件到文件夹
    func moveEmail(_ messageId: String, toFolder: EmailFolder) async throws {
        guard isConnected else { throw IMAPError.notConnected }

        // IMAP 移动需要 COPY + DELETE
        let copyResponse = try await socket!.sendCommand("COPY \(messageId) \(encodeIMAPString(toFolder.rawValue))")
        if !copyResponse.contains("OK") {
            throw IMAPError.operationFailed
        }

        // 删除原邮件
        try await deleteEmail(messageId)
    }

    /// 编码 IMAP 字符串
    private func encodeIMAPString(_ string: String) -> String {
        if string.contains(" ") || string.contains("@") || string.contains("%") || string.contains("*") {
            return "\"\(string)\""
        }
        return string
    }

    /// 解析邮件日期
    private func parseEmailDate(_ dateStr: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let formats = [
            "dd-MMM-yyyy HH:mm:ss Z",
            "dd-MMM-yyyy HH:mm:ssz",
            "dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE MMM dd yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd HH:mm:ss",
            "d-MMM-yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss z",
            "d MMM yyyy HH:mm:ss Z"
        ]

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: dateStr) {
                imapLog("parseEmailDate: 解析成功: \(dateStr) -> \(format) -> \(date)")
                return date
            }
        }

        imapLog("parseEmailDate: 无法解析日期: \(dateStr)")
        return nil
    }

    /// 获取未读数
    func getUnreadCount(folder: EmailFolder = .inbox) async throws -> Int {
        guard isConnected else { throw IMAPError.notConnected }

        // 方法1：使用 STATUS 命令获取文件夹状态（不改变当前选择）
        let imapFolderName = getIMAPFolderName(folder)
        let statusResponse = try await socket!.sendCommand("STATUS \(encodeIMAPString(imapFolderName)) (MESSAGES UNSEEN)")

        imapLog("getUnreadCount STATUS 响应: \(statusResponse.prefix(300))")

        // 解析 UNSEEN 数量 - 使用正则精确提取 UNSEEN 后面的数字
        // 格式: * STATUS "INBOX" (MESSAGES 784 UNSEEN 4)
        if let unseenMatch = statusResponse.range(of: #"UNSEEN\s+(\d+)"#, options: .regularExpression) {
            let matched = String(statusResponse[unseenMatch])
            let digits = matched.replacingOccurrences(of: "UNSEEN", with: "").trimmingCharacters(in: .whitespaces)
            if let count = Int(digits), count > 0 {
                unreadCount = count
                imapLog("getUnreadCount: 解析到未读数 \(count) (STATUS 命令)")
                return count
            }
        }

        // 备用：从 MESSAGES 提取（但注意这可能不准确）
        if let messagesMatch = statusResponse.range(of: #"MESSAGES\s+(\d+)"#, options: .regularExpression) {
            let matched = String(statusResponse[messagesMatch])
            let digits = matched.replacingOccurrences(of: "MESSAGES", with: "").trimmingCharacters(in: .whitespaces)
            if let count = Int(digits), count > 0 {
                imapLog("getUnreadCount: STATUS 未找到 UNSEEN，使用 MESSAGES: \(count)")
                // 不设置 unreadCount，继续尝试方法2
            }
        }

        // 方法2：选择文件夹后解析 UNSEEN（备选方案）
        try await selectFolder(imapFolderName)
        imapLog("getUnreadCount: 返回 \(unreadCount)")
        return unreadCount
    }

    /// 获取 IMAP 文件夹名称
    private func getIMAPFolderName(_ folder: EmailFolder) -> String {
        switch folder {
        case .inbox: return "INBOX"
        case .sent: return "SENT"
        case .draft: return "DRAFT"
        case .trash: return "TRASH"
        case .spam: return "SPAM"
        case .starred: return "STARRED"
        case .archive: return "ARCHIVE"
        }
    }
}

// MARK: - EmailFolder 扩展

extension EmailFolder {
    /// 从 IMAP 文件夹名称获取 EmailFolder
    static func fromIMAPName(_ name: String) -> EmailFolder? {
        let upperName = name.uppercased()

        // INBOX
        if upperName == "INBOX" {
            return .inbox
        }

        // 已发送邮件 (SENT)
        if upperName == "SENT" || upperName == "SENT MAIL" ||
           name.contains("已发送") || name.contains("已发件") ||
           upperName == "SENT MESSAGES" || upperName == "SENTITEMS" ||
           name.contains("Sent") {
            return .sent
        }

        // 草稿 (DRAFT)
        if upperName == "DRAFT" || upperName == "DRAFTS" ||
           name.contains("草稿") || upperName == "DRAFT FOLDER" {
            return .draft
        }

        // 垃圾箱 (TRASH)
        if upperName == "TRASH" || upperName == "DELETED" ||
           name.contains("已删除") || upperName == "DELETED MESSAGES" ||
           name.contains("垃圾") {
            return .trash
        }

        // 垃圾邮件 (SPAM)
        if upperName == "SPAM" || upperName == "JUNK" ||
           name.contains("垃圾邮件") || upperName == "JUNK MAIL" {
            return .spam
        }

        // 星标 (STARRED)
        if upperName == "STARRED" || name.contains("星标") ||
           upperName == "FLAGGED" {
            return .starred
        }

        // 归档 (ARCHIVE)
        if upperName == "ARCHIVE" || upperName == "ARCHIVED" ||
           name.contains("归档") || upperName == "ALL MAIL" {
            return .archive
        }

        // 如果不匹配任何已知文件夹，返回 nil
        return nil
    }
}

// MARK: - 续体恢复守卫

/// 线程安全的"一次性恢复"守卫，避免在并发回调中重复 resume 续体。
/// 用引用类型 + 锁封装状态，替代被多个并发闭包捕获的局部 `var`。
final class ContinuationResumeGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    /// 是否已恢复过。
    var hasResumed: Bool {
        lock.lock(); defer { lock.unlock() }
        return resumed
    }

    /// 原子地尝试标记为已恢复；首次调用返回 `true`，之后返回 `false`。
    func tryResume() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if resumed { return false }
        resumed = true
        return true
    }
}

// MARK: - IMAP Socket

final class IMAPSocket: @unchecked Sendable {
    private var connection: NWConnection?
    private var tag: Int = 0
    private let queue = DispatchQueue(label: "com.mailai.imap", qos: .userInitiated)
    private let lock = NSLock()  // 线程锁，保护 tag 和 pendingContinuations
    private var responseData = Data()
    private var pendingContinuations: [Int: CheckedContinuation<String, Error>] = [:]
    private var greetingContinuation: CheckedContinuation<String, Error>?
    private var isReadingGreeting = true

    /// 连接状态变化回调
    var onConnectionStateChanged: ((NWConnection.State) -> Void)?

    /// 连接是否已就绪
    private var isConnectionReady = false

    func connect(host: String, port: Int) async throws {
        print("IMAPSocket: 创建连接 to \(host):\(port)")

        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(integerLiteral: UInt16(port))
        )

        // 创建 TLS 参数
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.enableKeepalive = true

        let tlsOptions = NWProtocolTLS.Options()

        let parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        parameters.prohibitExpensivePaths = false

        connection = NWConnection(to: endpoint, using: parameters)
        print("IMAPSocket: 连接已创建")

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let resumeGuard = ContinuationResumeGuard()

            connection?.stateUpdateHandler = { [weak self] state in
                // 已恢复后只继续转发状态变化，不再 resume
                if resumeGuard.hasResumed {
                    self?.onConnectionStateChanged?(state)
                    return
                }
                switch state {
                case .ready:
                    guard resumeGuard.tryResume() else {
                        self?.onConnectionStateChanged?(state)
                        return
                    }
                    self?.isConnectionReady = true
                    print("IMAPSocket: 连接就绪")
                    continuation.resume()
                    // 继续监控连接状态
                    self?.onConnectionStateChanged?(state)
                case .failed(let error):
                    guard resumeGuard.tryResume() else { return }
                    print("IMAPSocket: 连接失败 - \(error)")
                    self?.isConnectionReady = false
                    self?.onConnectionStateChanged?(state)
                    continuation.resume(throwing: IMAPError.connectionFailed)
                case .cancelled:
                    guard resumeGuard.tryResume() else { return }
                    print("IMAPSocket: 连接被取消")
                    self?.isConnectionReady = false
                    self?.onConnectionStateChanged?(state)
                    continuation.resume(throwing: IMAPError.connectionFailed)
                case .waiting:
                    print("IMAPSocket: 等待连接...")
                    self?.onConnectionStateChanged?(state)
                default:
                    break
                }
            }

            print("IMAPSocket: 开始连接...")
            connection?.start(queue: queue)

            // 30秒超时
            queue.asyncAfter(deadline: .now() + 30) { [weak self] in
                guard !resumeGuard.hasResumed else { return }
                print("IMAPSocket: 连接超时")
                self?.connection?.cancel()
            }
        }
    }

    func startReading() {
        print("IMAPSocket: 开始读取数据")
        readNextChunk()
    }

    private func readNextChunk() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }

            if let data = data, !data.isEmpty {
                self.responseData.append(data)
                self.processData()
            }

            if !isComplete && error == nil {
                self.readNextChunk()
            }
        }
    }

    private func processData() {
        if self.isReadingGreeting {
            if let str = String(data: self.responseData, encoding: .utf8),
               (str.contains("OK") || str.contains("BYE")) {
                self.isReadingGreeting = false
                if let cont = self.greetingContinuation {
                    self.greetingContinuation = nil
                    cont.resume(returning: str)
                }
            }
        }

        self.checkForCompleteResponses()
    }

    private func checkForCompleteResponses() {
        guard let responseStr = String(data: responseData, encoding: .utf8) else { return }

        // 使用线程锁保护 pendingContinuations
        var tagToRemove: Int?
        var continuation: CheckedContinuation<String, Error>?

        lock.lock()
        for (tagNum, cont) in pendingContinuations {
            let tagPrefix = String(format: "A%03d", tagNum)

            // 简化逻辑：直接检查是否有 untagged 数据 + tag 响应
            // 1. untagged 数据：以 * 开头
            // 2. tag 响应：以 "AXXX OK" 或 "AXXX NO" 或 "AXXX BAD" 结尾（跨行）
            let hasUntagged = responseStr.contains("\n* ") || responseStr.hasPrefix("* ")
            let hasTagResponse = responseStr.contains("\(tagPrefix) OK") ||
                                  responseStr.contains("\(tagPrefix) NO") ||
                                  responseStr.contains("\(tagPrefix) BAD")

            if hasUntagged && hasTagResponse {
                tagToRemove = tagNum
                continuation = cont
                break
            }
        }
        lock.unlock()

        if let tagNum = tagToRemove, let cont = continuation {
            lock.lock()
            pendingContinuations.removeValue(forKey: tagNum)
            lock.unlock()
            cont.resume(returning: responseStr)
            responseData = Data()
        }
    }

    func readResponse() async throws -> String {
        // 不要直接返回缓存数据！必须等待匹配的 tag 响应
        // 否则会返回错误命令的响应
        return try await withCheckedThrowingContinuation { [weak self] (continuation: CheckedContinuation<String, Error>) in
            guard let self = self else {
                continuation.resume(throwing: IMAPError.connectionFailed)
                return
            }

            if self.isReadingGreeting {
                self.greetingContinuation = continuation
            } else {
                self.pendingContinuations[self.tag] = continuation
            }
        }
    }

    func sendCommand(_ command: String) async throws -> String {
        // 使用 withLock 在异步上下文中安全地保护 tag 递增（避免 async 上下文直接调用 lock/unlock）
        // 使用 IMAP 标准格式 A001, A002 等
        let (currentTag, fullCommand): (Int, String) = lock.withLock {
            tag += 1
            let tagString = String(format: "A%03d", tag)
            return (tag, "\(tagString) \(command)\r\n")
        }

        guard let data = fullCommand.data(using: .utf8) else {
            throw IMAPError.sendFailed
        }

        // 创建超时 continuation
        return try await withCheckedThrowingContinuation { [weak self] (continuation: CheckedContinuation<String, Error>) in
            guard let self = self else {
                continuation.resume(throwing: IMAPError.connectionFailed)
                return
            }

            // 使用线程锁保护 pendingContinuations
            self.lock.lock()
            self.pendingContinuations[currentTag] = continuation
            self.lock.unlock()

            // 设置超时（使用锁保护）
            self.queue.asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                if let cont = self.pendingContinuations.removeValue(forKey: currentTag) {
                    self.lock.unlock()
                    cont.resume(throwing: IMAPError.receiveFailed)
                } else {
                    self.lock.unlock()
                }
            }

            // 发送命令
            self.connection?.send(content: data, completion: .contentProcessed { [weak self] error in
                if let error = error {
                    print("IMAP Send error: \(error)")
                    guard let self = self else { return }
                    self.lock.lock()
                    if let cont = self.pendingContinuations.removeValue(forKey: currentTag) {
                        self.lock.unlock()
                        cont.resume(throwing: IMAPError.sendFailed)
                    } else {
                        self.lock.unlock()
                    }
                }
                // 响应会在 checkForCompleteResponses 中处理
            })
        }
    }

    func close() {
        connection?.cancel()
        connection = nil
        responseData = Data()
        pendingContinuations.values.forEach { $0.resume(returning: "") }
        pendingContinuations.removeAll()
        greetingContinuation?.resume(returning: "")
        greetingContinuation = nil
    }
}

// MARK: - IMAP 错误类型

enum IMAPError: LocalizedError {
    case connectionFailed
    case notConnected
    case authenticationFailed
    case sendFailed
    case receiveFailed
    case operationFailed
    case timeout

    var errorDescription: String? {
        switch self {
        case .connectionFailed: return "连接服务器失败，请检查网络设置"
        case .notConnected: return "未连接到邮件服务器"
        case .authenticationFailed: return "认证失败，请检查邮箱和密码/授权码"
        case .sendFailed: return "发送命令失败"
        case .receiveFailed: return "接收服务器响应超时，请稍后重试"
        case .operationFailed: return "操作失败"
        case .timeout: return "连接超时，请检查网络"
        }
    }
}

// MARK: - 超时辅助函数

/// 带超时的任务执行
func withTaskTimeout<T>(seconds: TimeInterval, operation: @escaping () async throws -> T) async throws -> T {
    return try await withThrowingTaskGroup(of: T.self) { group in
        // 添加主要任务
        group.addTask {
            try await operation()
        }

        // 添加超时任务
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw IMAPError.timeout
        }

        // 返回第一个完成的结果
        guard let result = try await group.next() else {
            throw IMAPError.operationFailed
        }

        // 取消其他任务
        group.cancelAll()

        return result
    }
}
