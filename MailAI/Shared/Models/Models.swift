import Foundation
import SwiftUI
import SwiftData

// MARK: - 附件模型

struct Attachment: Identifiable, Codable, Equatable {
    var id: String
    var filename: String
    var mimeType: String
    var size: Int

    init(
        id: String = UUID().uuidString,
        filename: String,
        mimeType: String,
        size: Int
    ) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.size = size
    }

    var sizeFormatted: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(size))
    }

    var icon: String {
        if mimeType.hasPrefix("image/") {
            return "photo"
        } else if mimeType.hasPrefix("video/") {
            return "video"
        } else if mimeType.hasPrefix("audio/") {
            return "music.note"
        } else if mimeType == "application/pdf" {
            return "doc.richtext"
        } else if mimeType.contains("zip") || mimeType.contains("archive") {
            return "doc.zipper"
        } else {
            return "doc"
        }
    }
}

// MARK: - 邮件模型

@Model
final class Email {
    @Attribute(.unique) var id: String
    var messageId: String
    var subject: String
    var senderName: String
    var senderEmail: String
    var recipientEmail: String
    var body: String
    var bodyHTML: String?
    var date: Date
    var isRead: Bool
    var isStarred: Bool
    var isArchived: Bool
    var hasAttachments: Bool
    var labels: [String]
    var threadId: String
    var snippet: String
    var folder: EmailFolder
    var attachmentsData: [Attachment]

    init(
        id: String = UUID().uuidString,
        messageId: String = "",
        subject: String = "",
        senderName: String = "",
        senderEmail: String = "",
        recipientEmail: String = "",
        body: String = "",
        bodyHTML: String? = nil,
        date: Date = Date(),
        isRead: Bool = false,
        isStarred: Bool = false,
        isArchived: Bool = false,
        hasAttachments: Bool = false,
        labels: [String] = [],
        threadId: String = "",
        snippet: String = "",
        folder: EmailFolder = .inbox,
        attachmentsData: [Attachment] = []
    ) {
        self.id = id
        self.messageId = messageId
        self.subject = subject
        self.senderName = senderName
        self.senderEmail = senderEmail
        self.recipientEmail = recipientEmail
        self.body = body
        self.bodyHTML = bodyHTML
        self.date = date
        self.isRead = isRead
        self.isStarred = isStarred
        self.isArchived = isArchived
        self.hasAttachments = hasAttachments
        self.labels = labels
        self.threadId = threadId
        self.snippet = snippet
        self.folder = folder
        self.attachmentsData = attachmentsData
    }
}

enum EmailFolder: String, Codable, CaseIterable {
    case inbox = "INBOX"
    case starred = "STARRED"
    case sent = "SENT"
    case draft = "DRAFT"
    case archive = "ARCHIVE"
    case spam = "SPAM"
    case trash = "TRASH"

    var displayName: String {
        switch self {
        case .inbox: return "收件箱"
        case .starred: return "星标"
        case .sent: return "已发送"
        case .draft: return "草稿"
        case .archive: return "归档"
        case .spam: return "垃圾邮件"
        case .trash: return "废纸篓"
        }
    }

    var icon: String {
        switch self {
        case .inbox: return "tray"
        case .starred: return "star"
        case .sent: return "paperplane"
        case .draft: return "doc"
        case .archive: return "archivebox"
        case .spam: return "exclamationmark.shield"
        case .trash: return "trash"
        }
    }
}

// MARK: - 待办事项模型

@Model
final class TodoItem {
    @Attribute(.unique) var id: String
    var title: String
    var descriptionText: String?
    var dueDate: Date?
    var isCompleted: Bool
    var createdAt: Date
    var completedAt: Date?
    var sourceEmailId: String?
    var sourceEmailSubject: String?
    var priority: TodoPriority
    var calendarEventId: String?

    init(
        id: String = UUID().uuidString,
        title: String,
        descriptionText: String? = nil,
        dueDate: Date? = nil,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        sourceEmailId: String? = nil,
        sourceEmailSubject: String? = nil,
        priority: TodoPriority = .medium,
        calendarEventId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.descriptionText = descriptionText
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.sourceEmailId = sourceEmailId
        self.sourceEmailSubject = sourceEmailSubject
        self.priority = priority
        self.calendarEventId = calendarEventId
    }
}

enum TodoPriority: String, Codable, CaseIterable {
    case low = "LOW"
    case medium = "MEDIUM"
    case high = "HIGH"

    var color: String {
        switch self {
        case .low: return "#8E8E93"
        case .medium: return "#007AFF"
        case .high: return "#FF3B30"
        }
    }

    var displayName: String {
        switch self {
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }
}

// MARK: - 翻译缓存模型

@Model
final class TranslationCache {
    @Attribute(.unique) var id: String
    var originalText: String
    var translatedText: String
    var sourceLanguage: String
    var targetLanguage: String
    var summary: String?
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        originalText: String,
        translatedText: String,
        sourceLanguage: String,
        targetLanguage: String,
        summary: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.originalText = originalText
        self.translatedText = translatedText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.summary = summary
        self.createdAt = createdAt
    }
}

// MARK: - 邮件摘要模型

@Model
final class EmailSummary {
    @Attribute(.unique) var id: String
    var emailId: String
    var summary: String
    var keyPoints: [String]
    var category: EmailCategory
    var date: Date

    init(
        id: String = UUID().uuidString,
        emailId: String,
        summary: String,
        keyPoints: [String] = [],
        category: EmailCategory = .general,
        date: Date = Date()
    ) {
        self.id = id
        self.emailId = emailId
        self.summary = summary
        self.keyPoints = keyPoints
        self.category = category
        self.date = date
    }
}

enum EmailCategory: String, Codable, CaseIterable {
    case meeting = "MEETING"
    case notification = "NOTIFICATION"
    case personal = "PERSONAL"
    case work = "WORK"
    case shopping = "SHOPPING"
    case social = "SOCIAL"
    case spam = "SPAM"
    case general = "GENERAL"

    var displayName: String {
        switch self {
        case .meeting: return "会议"
        case .notification: return "通知"
        case .personal: return "个人"
        case .work: return "工作"
        case .shopping: return "购物"
        case .social: return "社交"
        case .spam: return "垃圾邮件"
        case .general: return "一般"
        }
    }

    var color: String {
        switch self {
        case .meeting: return "#FF9500"
        case .notification: return "#007AFF"
        case .personal: return "#34C759"
        case .work: return "#AF52DE"
        case .shopping: return "#FF2D55"
        case .social: return "#5856D6"
        case .spam: return "#FF3B30"
        case .general: return "#8E8E93"
        }
    }

    var icon: String {
        switch self {
        case .meeting: return "person.3"
        case .notification: return "bell"
        case .personal: return "person"
        case .work: return "briefcase"
        case .shopping: return "cart"
        case .social: return "bubble.left.and.bubble.right"
        case .spam: return "exclamationmark.shield"
        case .general: return "envelope"
        }
    }
}

// MARK: - 用户账户模型

struct EmailAccount: Identifiable, Codable {
    let id: String
    var email: String
    var displayName: String
    var provider: EmailProvider
    var isConnected: Bool
    var lastSyncDate: Date?

    init(
        id: String = UUID().uuidString,
        email: String,
        displayName: String,
        provider: EmailProvider,
        isConnected: Bool = false,
        lastSyncDate: Date? = nil
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.provider = provider
        self.isConnected = isConnected
        self.lastSyncDate = lastSyncDate
    }
}

enum EmailProvider: String, Codable, CaseIterable {
    case gmail = "GMAIL"
    case outlook = "OUTLOOK"
    case icloud = "ICLOUD"
    case yahoo = "YAHOO"
    case qq = "QQ"
    case email163 = "EMAIL163"
    case other = "OTHER"

    var displayName: String {
        switch self {
        case .gmail: return "Gmail"
        case .outlook: return "Outlook"
        case .icloud: return "iCloud"
        case .yahoo: return "Yahoo"
        case .qq: return "QQ 邮箱"
        case .email163: return "163 邮箱"
        case .other: return "其他"
        }
    }

    var icon: String {
        switch self {
        case .gmail: return "envelope.badge"
        case .outlook: return "envelope.badge.fill"
        case .icloud: return "icloud"
        case .yahoo: return "yahoo"
        case .qq: return "q.circle.fill"
        case .email163: return "163.circle.fill"
        case .other: return "envelope"
        }
    }

    var color: String {
        switch self {
        case .gmail: return "#EA4335"
        case .outlook: return "#0078D4"
        case .icloud: return "#A2AAAD"
        case .yahoo: return "#6001D2"
        case .qq: return "#12B7F5"
        case .email163: return "#D43F32"
        case .other: return "#8E8E93"
        }
    }
}

// MARK: - AI 处理状态

enum AIProcessingState {
    case idle
    case processing
    case completed
    case failed(Error)
}

// MARK: - 分类规则

struct ClassificationRule: Codable, Identifiable {
    let id: UUID
    var name: String
    var conditions: [RuleCondition]
    var targetCategory: EmailCategory
    var isEnabled: Bool
    var createdAt: Date
    var priority: Int

    init(
        id: UUID = UUID(),
        name: String,
        conditions: [RuleCondition],
        targetCategory: EmailCategory,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        priority: Int = 0
    ) {
        self.id = id
        self.name = name
        self.conditions = conditions
        self.targetCategory = targetCategory
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.priority = priority
    }

    /// 检查规则是否匹配指定邮件
    func matches(email: Email) -> Bool {
        guard isEnabled else { return false }

        // 所有条件都必须满足（AND 逻辑）
        return conditions.allSatisfy { $0.evaluate(email: email) }
    }

    /// 获取规则条件的描述
    var conditionsDescription: String {
        conditions.map { $0.description }.joined(separator: " 且 ")
    }
}

// MARK: - 规则条件

enum RuleCondition: Codable, Identifiable {
    case senderContains(String)
    case subjectContains(String)
    case bodyContains(String)
    case senderDomain(String)
    case subjectContainsAny([String])
    case bodyContainsAny([String])

    // Identifiable 的 id 必须稳定：每次访问都生成新 UUID 会让
    // ForEach 认为所有条件都被替换，列表渲染/编辑行为异常。
    // 用具体 case 名（而非展示用 typeName，它对 *Contains 与 *ContainsAny 相同）避免碰撞
    var id: String {
        switch self {
        case .senderContains: return "senderContains|\(value)"
        case .subjectContains: return "subjectContains|\(value)"
        case .bodyContains: return "bodyContains|\(value)"
        case .senderDomain: return "senderDomain|\(value)"
        case .subjectContainsAny: return "subjectContainsAny|\(value)"
        case .bodyContainsAny: return "bodyContainsAny|\(value)"
        }
    }

    /// 评估条件是否匹配邮件
    func evaluate(email: Email) -> Bool {
        switch self {
        case .senderContains(let keyword):
            return email.senderName.localizedCaseInsensitiveContains(keyword) ||
                   email.senderEmail.localizedCaseInsensitiveContains(keyword)

        case .subjectContains(let keyword):
            return email.subject.localizedCaseInsensitiveContains(keyword)

        case .bodyContains(let keyword):
            return email.body.localizedCaseInsensitiveContains(keyword)

        case .senderDomain(let domain):
            return email.senderEmail.localizedCaseInsensitiveContains("@\(domain)")

        case .subjectContainsAny(let keywords):
            return keywords.contains { email.subject.localizedCaseInsensitiveContains($0) }

        case .bodyContainsAny(let keywords):
            return keywords.contains { email.body.localizedCaseInsensitiveContains($0) }
        }
    }

    /// 获取条件的描述
    var description: String {
        switch self {
        case .senderContains(let keyword):
            return "发件人包含「\(keyword)」"
        case .subjectContains(let keyword):
            return "主题包含「\(keyword)」"
        case .bodyContains(let keyword):
            return "正文包含「\(keyword)」"
        case .senderDomain(let domain):
            return "发件人域名为「\(domain)」"
        case .subjectContainsAny(let keywords):
            return "主题包含任一：\(keywords.joined(separator: "、"))"
        case .bodyContainsAny(let keywords):
            return "正文包含任一：\(keywords.joined(separator: "、"))"
        }
    }

    /// 获取条件的类型名称
    var typeName: String {
        switch self {
        case .senderContains: return "发件人"
        case .subjectContains: return "主题"
        case .bodyContains: return "正文"
        case .senderDomain: return "发件人域名"
        case .subjectContainsAny: return "主题"
        case .bodyContainsAny: return "正文"
        }
    }

    /// 获取条件的值
    var value: String {
        switch self {
        case .senderContains(let value),
             .subjectContains(let value),
             .bodyContains(let value),
             .senderDomain(let value):
            return value
        case .subjectContainsAny(let values),
             .bodyContainsAny(let values):
            return values.joined(separator: ",")
        }
    }
}

// MARK: - 规则存储

struct RulesStorage: Codable {
    var rules: [ClassificationRule]

    init(rules: [ClassificationRule] = []) {
        self.rules = rules
    }
}

// MARK: - 时间胶囊类型

enum TimeCapsuleRange: String, CaseIterable {
    case week = "7DAYS"
    case month = "30DAYS"
    case custom = "CUSTOM"

    var displayName: String {
        switch self {
        case .week: return "过去 7 天"
        case .month: return "过去 30 天"
        case .custom: return "自定义"
        }
    }

    var days: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .custom: return 0
        }
    }
}

// MARK: - 邮箱配置

struct EmailProviderConfig: Codable {
    let name: String
    let imapServer: String
    let imapPort: Int
    let smtpServer: String
    let smtpPort: Int
    let useSSL: Bool
    let authType: AuthType

    enum AuthType: String, Codable {
        case password
        case xoauth2
    }

    /// 预定义配置
    static let configs: [EmailProvider: EmailProviderConfig] = [
        // 587 端口需要 STARTTLS 升级，Network.framework 不支持；
        // 统一用 465 隐式 TLS（QQ/Yahoo 官方均支持），否则 SMTP 永远连不上
        .qq: EmailProviderConfig(
            name: "QQ 邮箱",
            imapServer: "imap.qq.com",
            imapPort: 993,
            smtpServer: "smtp.qq.com",
            smtpPort: 465,
            useSSL: true,
            authType: .password
        ),
        .email163: EmailProviderConfig(
            name: "163 邮箱",
            imapServer: "imap.163.com",
            imapPort: 993,
            smtpServer: "smtp.163.com",
            smtpPort: 465,
            useSSL: true,
            authType: .password
        ),
        .outlook: EmailProviderConfig(
            name: "Outlook",
            imapServer: "outlook.office365.com",
            imapPort: 993,
            smtpServer: "smtp.office365.com",
            smtpPort: 587,
            useSSL: true,
            authType: .password
        ),
        .icloud: EmailProviderConfig(
            name: "iCloud",
            imapServer: "imap.mail.me.com",
            imapPort: 993,
            smtpServer: "smtp.mail.me.com",
            smtpPort: 587,
            useSSL: true,
            authType: .password
        ),
        .yahoo: EmailProviderConfig(
            name: "Yahoo",
            imapServer: "imap.mail.yahoo.com",
            imapPort: 993,
            smtpServer: "smtp.mail.yahoo.com",
            smtpPort: 465,
            useSSL: true,
            authType: .password
        )
    ]
}
