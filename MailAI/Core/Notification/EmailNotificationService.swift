import Foundation
import UserNotifications
import SwiftData

// MARK: - 邮件通知服务

@MainActor
class EmailNotificationService: ObservableObject {
    static let shared = EmailNotificationService()

    @Published var isEnabled = false
    @Published var isAuthorized = false
    @Published var settings = EmailNotificationSettings()

    // MARK: - 初始化

    init() {
        loadSettings()
        Task {
            await checkAuthorizationStatus()
        }
    }

    // MARK: - 权限管理

    /// 请求通知权限
    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            return granted
        } catch {
            print("通知权限请求失败: \(error)")
            return false
        }
    }

    /// 检查通知权限状态
    func checkAuthorizationStatus() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        isAuthorized = settings.authorizationStatus == .authorized
    }

    // MARK: - 设置管理

    /// 加载设置
    func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: "emailNotificationSettings"),
           let decoded = try? JSONDecoder().decode(EmailNotificationSettings.self, from: data) {
            self.settings = decoded
        }
        isEnabled = settings.isEnabled
    }

    /// 保存设置
    func saveSettings() {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: "emailNotificationSettings")
        }
        isEnabled = settings.isEnabled
    }

    /// 更新设置
    func updateSettings(_ newSettings: EmailNotificationSettings) {
        settings = newSettings
        saveSettings()
    }

    // MARK: - 重要发件人管理

    /// 添加重要发件人
    func addImportantSender(email: String, name: String? = nil) {
        if !settings.importantSenders.contains(where: { $0.email.lowercased() == email.lowercased() }) {
            settings.importantSenders.append(ImportantSender(email: email, name: name))
            saveSettings()
        }
    }

    /// 移除重要发件人
    func removeImportantSender(email: String) {
        settings.importantSenders.removeAll { $0.email.lowercased() == email.lowercased() }
        saveSettings()
    }

    /// 检查是否是重要发件人
    func isImportantSender(email: String) -> Bool {
        return settings.importantSenders.contains { $0.email.lowercased() == email.lowercased() }
    }

    // MARK: - 关键词管理

    /// 添加关键词
    func addKeyword(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !trimmed.isEmpty && !settings.notificationKeywords.contains(trimmed) {
            settings.notificationKeywords.append(trimmed)
            saveSettings()
        }
    }

    /// 移除关键词
    func removeKeyword(_ keyword: String) {
        settings.notificationKeywords.removeAll { $0.lowercased() == keyword.lowercased() }
        saveSettings()
    }

    // MARK: - 通知判断

    /// 判断邮件是否需要发送通知
    func shouldNotify(for email: Email) -> Bool {
        guard settings.isEnabled else { return false }

        // 检查免打扰时间
        if isInDoNotDisturbPeriod() {
            return false
        }

        // 检查文件夹
        if !settings.notifyFolders.contains(email.folder.rawValue) {
            return false
        }

        // 检查是否需要只通知未读邮件
        if settings.onlyUnread && email.isRead {
            return false
        }

        // 检查重要发件人
        if isImportantSender(email: email.senderEmail) && settings.notifyImportantSenders {
            return true
        }

        // 检查星标邮件
        if email.isStarred && settings.notifyStarred {
            return true
        }

        // 检查通知类型
        switch settings.notificationType {
        case .all:
            return true
        case .important:
            return isImportantEmail(email)
        case .starred:
            return email.isStarred
        case .custom:
            return matchesCustomRules(email)
        }
    }

    /// 判断是否是重要邮件
    private func isImportantEmail(_ email: Email) -> Bool {
        let content = "\(email.subject) \(email.body)".lowercased()

        // 重要关键词
        let importantKeywords = [
            "紧急", "重要", "紧急", "urgent", "important", "critical",
            "截止", "deadline", "必须", "请务必", "必须", "asap",
            "请尽快", "请马上", "现在", "立即"
        ]

        for keyword in importantKeywords {
            if content.contains(keyword) {
                return true
            }
        }

        // 检查是否有附件
        if email.hasAttachments && settings.notifyWithAttachments {
            return true
        }

        return false
    }

    /// 检查是否匹配自定义规则
    private func matchesCustomRules(_ email: Email) -> Bool {
        let content = "\(email.subject) \(email.body)".lowercased()

        // 检查关键词
        for keyword in settings.notificationKeywords {
            if content.contains(keyword) {
                return true
            }
        }

        // 检查重要发件人
        if isImportantSender(email: email.senderEmail) {
            return true
        }

        return false
    }

    /// 检查是否在免打扰时间段
    func isInDoNotDisturbPeriod() -> Bool {
        guard settings.doNotDisturbEnabled else { return false }

        let now = Date()
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)

        if settings.doNotDisturbStart < settings.doNotDisturbEnd {
            // 同一天内（如 22:00 - 07:00 表示晚上22点到次日早上7点）
            if settings.doNotDisturbStart <= hour && hour < settings.doNotDisturbEnd {
                return true
            }
        } else {
            // 跨天（如 22:00 - 07:00 表示晚上22点到次日早上7点）
            if hour >= settings.doNotDisturbStart || hour < settings.doNotDisturbEnd {
                return true
            }
        }

        return false
    }

    // MARK: - 发送通知

    /// 为邮件发送通知
    func sendNotification(for email: Email) async {
        guard shouldNotify(for: email) else { return }
        guard isAuthorized else {
            _ = await requestAuthorization()
            return
        }

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()

        // 设置通知内容
        content.title = email.senderName.isEmpty ? email.senderEmail : email.senderName
        content.subtitle = email.subject

        // 根据设置决定是否显示预览
        if settings.showPreview {
            content.body = String(email.body.prefix(100))
        } else {
            content.body = "点击查看邮件内容"
        }

        content.sound = settings.notificationSoundName == "default" ? .default : UNNotificationSound(named: .init(settings.notificationSoundName))
        content.badge = 1
        content.categoryIdentifier = "EMAIL_NOTIFICATION"

        // 添加用户信息用于点击处理
        content.userInfo = [
            "emailId": email.id,
            "type": "email"
        ]

        // 创建唯一标识符
        let identifier = "email_\(email.id)"

        // 立即发送
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        do {
            try await center.add(request)
            print("邮件通知已发送: \(email.subject)")
        } catch {
            print("发送通知失败: \(error)")
        }
    }

    /// 为多封邮件发送批量通知
    func sendBatchNotification(for emails: [Email]) async {
        for email in emails {
            await sendNotification(for: email)
        }
    }

    /// 清除邮件通知 Badge
    func clearBadge() async {
        let center = UNUserNotificationCenter.current()

        // 获取所有待处理通知
        let pending = await center.pendingNotificationRequests()
        let emailNotifications = pending.filter { $0.identifier.hasPrefix("email_") }

        // 移除所有邮件通知
        let identifiers = emailNotifications.map { $0.identifier }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)

        // 清除 Badge
        await MainActor.run {
            UNUserNotificationCenter.current().setBadgeCount(0)
        }
    }

    // MARK: - 通知类别

    /// 注册通知类别（用于操作按钮）
    func registerNotificationCategories() {
        let center = UNUserNotificationCenter.current()

        // 标记已读操作
        let markReadAction = UNNotificationAction(
            identifier: "MARK_READ",
            title: "标记已读",
            options: []
        )

        // 回复操作
        let replyAction = UNTextInputNotificationAction(
            identifier: "REPLY",
            title: "回复",
            options: [],
            textInputButtonTitle: "发送",
            textInputPlaceholder: "输入回复内容..."
        )

        // 查看操作
        let viewAction = UNNotificationAction(
            identifier: "VIEW",
            title: "查看",
            options: [.foreground]
        )

        // 归档操作
        let archiveAction = UNNotificationAction(
            identifier: "ARCHIVE",
            title: "归档",
            options: []
        )

        // 创建类别
        let emailCategory = UNNotificationCategory(
            identifier: "EMAIL_NOTIFICATION",
            actions: [viewAction, replyAction, markReadAction, archiveAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )

        center.setNotificationCategories([emailCategory])
    }
}

// MARK: - 邮件通知设置

struct EmailNotificationSettings: Codable {
    var isEnabled: Bool = true
    var notificationType: NotificationType = .important
    var notifyFolders: Set<String> = ["INBOX"]
    var onlyUnread: Bool = true
    var notifyImportantSenders: Bool = true
    var notifyStarred: Bool = true
    var notifyWithAttachments: Bool = false
    var showPreview: Bool = true
    var notificationSoundName: String = "default"

    // 免打扰设置
    var doNotDisturbEnabled: Bool = false
    var doNotDisturbStart: Int = 22 // 晚上10点
    var doNotDisturbEnd: Int = 7     // 早上7点

    // 重要发件人
    var importantSenders: [ImportantSender] = []

    // 自定义关键词
    var notificationKeywords: [String] = []

    enum NotificationType: String, Codable, CaseIterable {
        case all = "all"
        case important = "important"
        case starred = "starred"
        case custom = "custom"

        var displayName: String {
            switch self {
            case .all: return "所有邮件"
            case .important: return "重要邮件"
            case .starred: return "星标邮件"
            case .custom: return "自定义规则"
            }
        }

        var icon: String {
            switch self {
            case .all: return "envelope.badge"
            case .important: return "star.fill"
            case .starred: return "star.circle"
            case .custom: return "slider.horizontal.3"
            }
        }
    }

    // Computed property for EmailFolder conversion
    var emailFolders: Set<EmailFolder> {
        Set(notifyFolders.compactMap { EmailFolder(rawValue: $0) })
    }

    mutating func addFolder(_ folder: EmailFolder) {
        notifyFolders.insert(folder.rawValue)
    }

    mutating func removeFolder(_ folder: EmailFolder) {
        notifyFolders.remove(folder.rawValue)
    }
}

// MARK: - 重要发件人

struct ImportantSender: Codable, Identifiable, Equatable {
    var id: String { email }
    var email: String
    var name: String?

    init(email: String, name: String? = nil) {
        self.email = email
        self.name = name
    }
}
