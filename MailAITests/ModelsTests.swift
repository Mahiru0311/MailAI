import XCTest
@testable import MailAI

final class ModelsTests: XCTestCase {

    // MARK: - Email 模型测试

    func testEmailCreation() throws {
        let email = Email(
            id: "test-id-123",
            messageId: "msg-123",
            subject: "测试主题",
            senderName: "发件人",
            senderEmail: "sender@example.com",
            recipientEmail: "recipient@example.com",
            body: "邮件正文内容",
            bodyHTML: "<p>HTML内容</p>",
            date: Date(),
            isRead: false,
            isStarred: true,
            isArchived: false,
            hasAttachments: true,
            labels: ["重要", "工作"],
            threadId: "thread-123",
            snippet: "邮件摘要...",
            folder: .inbox,
            attachmentsData: []
        )

        XCTAssertEqual(email.id, "test-id-123")
        XCTAssertEqual(email.subject, "测试主题")
        XCTAssertEqual(email.senderName, "发件人")
        XCTAssertEqual(email.senderEmail, "sender@example.com")
        XCTAssertEqual(email.body, "邮件正文内容")
        XCTAssertEqual(email.bodyHTML, "<p>HTML内容</p>")
        XCTAssertFalse(email.isRead)
        XCTAssertTrue(email.isStarred)
        XCTAssertTrue(email.hasAttachments)
        XCTAssertEqual(email.folder, .inbox)
    }

    func testEmailDefaultValues() throws {
        let email = Email()

        XCTAssertEqual(email.subject, "")
        XCTAssertEqual(email.senderName, "")
        XCTAssertEqual(email.senderEmail, "")
        XCTAssertEqual(email.body, "")
        XCTAssertFalse(email.isRead)
        XCTAssertFalse(email.isStarred)
        XCTAssertFalse(email.isArchived)
        XCTAssertFalse(email.hasAttachments)
        XCTAssertEqual(email.folder, .inbox)
        XCTAssertEqual(email.labels, [])
    }

    // MARK: - EmailCategory 枚举测试

    func testEmailCategoryValues() throws {
        XCTAssertEqual(EmailCategory.meeting.rawValue, "MEETING")
        XCTAssertEqual(EmailCategory.notification.rawValue, "NOTIFICATION")
        XCTAssertEqual(EmailCategory.personal.rawValue, "PERSONAL")
        XCTAssertEqual(EmailCategory.work.rawValue, "WORK")
        XCTAssertEqual(EmailCategory.general.rawValue, "GENERAL")
    }

    func testEmailCategoryDisplayNames() throws {
        XCTAssertEqual(EmailCategory.meeting.displayName, "会议")
        XCTAssertEqual(EmailCategory.notification.displayName, "通知")
        XCTAssertEqual(EmailCategory.personal.displayName, "个人")
        XCTAssertEqual(EmailCategory.work.displayName, "工作")
        XCTAssertEqual(EmailCategory.general.displayName, "一般")
    }

    func testEmailCategoryColors() throws {
        XCTAssertEqual(EmailCategory.meeting.color, "#FF9500")
        XCTAssertEqual(EmailCategory.notification.color, "#007AFF")
        XCTAssertEqual(EmailCategory.personal.color, "#34C759")
        XCTAssertEqual(EmailCategory.work.color, "#AF52DE")
        XCTAssertEqual(EmailCategory.general.color, "#8E8E93")
    }

    func testEmailCategoryIcons() throws {
        XCTAssertEqual(EmailCategory.meeting.icon, "person.3")
        XCTAssertEqual(EmailCategory.notification.icon, "bell")
        XCTAssertEqual(EmailCategory.personal.icon, "person")
        XCTAssertEqual(EmailCategory.work.icon, "briefcase")
        XCTAssertEqual(EmailCategory.general.icon, "envelope")
    }

    // MARK: - TodoItem 模型测试

    func testTodoItemCreation() throws {
        let dueDate = Date()
        let todo = TodoItem(
            id: "todo-123",
            title: "完成任务",
            descriptionText: "详细描述",
            dueDate: dueDate,
            isCompleted: false,
            createdAt: Date(),
            completedAt: nil,
            sourceEmailId: "email-123",
            sourceEmailSubject: "原邮件主题",
            priority: .high,
            calendarEventId: "event-123"
        )

        XCTAssertEqual(todo.id, "todo-123")
        XCTAssertEqual(todo.title, "完成任务")
        XCTAssertEqual(todo.descriptionText, "详细描述")
        XCTAssertEqual(todo.dueDate, dueDate)
        XCTAssertFalse(todo.isCompleted)
        XCTAssertNil(todo.completedAt)
        XCTAssertEqual(todo.sourceEmailId, "email-123")
        XCTAssertEqual(todo.priority, .high)
        XCTAssertEqual(todo.calendarEventId, "event-123")
    }

    func testTodoItemDefaultValues() throws {
        let todo = TodoItem(title: "简单待办")

        XCTAssertEqual(todo.title, "简单待办")
        XCTAssertNil(todo.descriptionText)
        XCTAssertNil(todo.dueDate)
        XCTAssertFalse(todo.isCompleted)
        XCTAssertNil(todo.completedAt)
        XCTAssertNil(todo.sourceEmailId)
        XCTAssertEqual(todo.priority, .medium)
        XCTAssertNil(todo.calendarEventId)
    }

    // MARK: - TodoPriority 枚举测试

    func testTodoPriorityValues() throws {
        XCTAssertEqual(TodoPriority.low.rawValue, "LOW")
        XCTAssertEqual(TodoPriority.medium.rawValue, "MEDIUM")
        XCTAssertEqual(TodoPriority.high.rawValue, "HIGH")
    }

    func testTodoPriorityDisplayNames() throws {
        XCTAssertEqual(TodoPriority.low.displayName, "低")
        XCTAssertEqual(TodoPriority.medium.displayName, "中")
        XCTAssertEqual(TodoPriority.high.displayName, "高")
    }

    func testTodoPriorityColors() throws {
        XCTAssertEqual(TodoPriority.low.color, "#8E8E93")
        XCTAssertEqual(TodoPriority.medium.color, "#007AFF")
        XCTAssertEqual(TodoPriority.high.color, "#FF3B30")
    }

    // MARK: - EmailFolder 枚举测试

    func testEmailFolderValues() throws {
        XCTAssertEqual(EmailFolder.inbox.rawValue, "INBOX")
        XCTAssertEqual(EmailFolder.sent.rawValue, "SENT")
        XCTAssertEqual(EmailFolder.draft.rawValue, "DRAFT")
        XCTAssertEqual(EmailFolder.archive.rawValue, "ARCHIVE")
        XCTAssertEqual(EmailFolder.spam.rawValue, "SPAM")
        XCTAssertEqual(EmailFolder.trash.rawValue, "TRASH")
    }

    func testEmailFolderDisplayNames() throws {
        XCTAssertEqual(EmailFolder.inbox.displayName, "收件箱")
        XCTAssertEqual(EmailFolder.sent.displayName, "已发送")
        XCTAssertEqual(EmailFolder.draft.displayName, "草稿")
        XCTAssertEqual(EmailFolder.archive.displayName, "归档")
        XCTAssertEqual(EmailFolder.spam.displayName, "垃圾邮件")
        XCTAssertEqual(EmailFolder.trash.displayName, "废纸篓")
    }

    func testEmailFolderIcons() throws {
        XCTAssertEqual(EmailFolder.inbox.icon, "tray")
        XCTAssertEqual(EmailFolder.sent.icon, "paperplane")
        XCTAssertEqual(EmailFolder.draft.icon, "doc")
        XCTAssertEqual(EmailFolder.archive.icon, "archivebox")
        XCTAssertEqual(EmailFolder.spam.icon, "exclamationmark.shield")
        XCTAssertEqual(EmailFolder.trash.icon, "trash")
    }

    // MARK: - Attachment 模型测试

    func testAttachmentCreation() throws {
        let attachment = Attachment(
            id: "att-123",
            filename: "document.pdf",
            mimeType: "application/pdf",
            size: 1024 * 1024
        )

        XCTAssertEqual(attachment.id, "att-123")
        XCTAssertEqual(attachment.filename, "document.pdf")
        XCTAssertEqual(attachment.mimeType, "application/pdf")
        XCTAssertEqual(attachment.size, 1024 * 1024)
    }

    func testAttachmentIconForImage() throws {
        let imageAttachment = Attachment(
            filename: "photo.png",
            mimeType: "image/png",
            size: 500
        )
        XCTAssertEqual(imageAttachment.icon, "photo")
    }

    func testAttachmentIconForPDF() throws {
        let pdfAttachment = Attachment(
            filename: "doc.pdf",
            mimeType: "application/pdf",
            size: 1000
        )
        XCTAssertEqual(pdfAttachment.icon, "doc.richtext")
    }

    func testAttachmentIconForZip() throws {
        let zipAttachment = Attachment(
            filename: "archive.zip",
            mimeType: "application/zip",
            size: 5000
        )
        XCTAssertEqual(zipAttachment.icon, "doc.zipper")
    }

    func testAttachmentIconForVideo() throws {
        let videoAttachment = Attachment(
            filename: "video.mp4",
            mimeType: "video/mp4",
            size: 100000
        )
        XCTAssertEqual(videoAttachment.icon, "video")
    }

    func testAttachmentIconForAudio() throws {
        let audioAttachment = Attachment(
            filename: "music.mp3",
            mimeType: "audio/mpeg",
            size: 3000
        )
        XCTAssertEqual(audioAttachment.icon, "music.note")
    }

    // MARK: - TranslationCache 模型测试

    func testTranslationCacheCreation() throws {
        let cache = TranslationCache(
            id: "cache-123",
            originalText: "Hello",
            translatedText: "你好",
            sourceLanguage: "en",
            targetLanguage: "zh",
            summary: "翻译摘要",
            createdAt: Date()
        )

        XCTAssertEqual(cache.id, "cache-123")
        XCTAssertEqual(cache.originalText, "Hello")
        XCTAssertEqual(cache.translatedText, "你好")
        XCTAssertEqual(cache.sourceLanguage, "en")
        XCTAssertEqual(cache.targetLanguage, "zh")
        XCTAssertEqual(cache.summary, "翻译摘要")
    }

    // MARK: - EmailSummary 模型测试

    func testEmailSummaryCreation() throws {
        let summary = EmailSummary(
            id: "summary-123",
            emailId: "email-123",
            summary: "邮件摘要内容",
            keyPoints: ["关键点1", "关键点2"],
            category: .work,
            date: Date()
        )

        XCTAssertEqual(summary.id, "summary-123")
        XCTAssertEqual(summary.emailId, "email-123")
        XCTAssertEqual(summary.summary, "邮件摘要内容")
        XCTAssertEqual(summary.keyPoints, ["关键点1", "关键点2"])
        XCTAssertEqual(summary.category, .work)
    }

    // MARK: - EmailAccount 模型测试

    func testEmailAccountCreation() throws {
        let account = EmailAccount(
            id: "account-123",
            email: "user@example.com",
            displayName: "用户名",
            provider: .gmail,
            isConnected: true,
            lastSyncDate: Date()
        )

        XCTAssertEqual(account.id, "account-123")
        XCTAssertEqual(account.email, "user@example.com")
        XCTAssertEqual(account.displayName, "用户名")
        XCTAssertEqual(account.provider, .gmail)
        XCTAssertTrue(account.isConnected)
        XCTAssertNotNil(account.lastSyncDate)
    }

    // MARK: - EmailProvider 枚举测试

    func testEmailProviderValues() throws {
        XCTAssertEqual(EmailProvider.gmail.rawValue, "GMAIL")
        XCTAssertEqual(EmailProvider.outlook.rawValue, "OUTLOOK")
        XCTAssertEqual(EmailProvider.icloud.rawValue, "ICLOUD")
        XCTAssertEqual(EmailProvider.yahoo.rawValue, "YAHOO")
        XCTAssertEqual(EmailProvider.other.rawValue, "OTHER")
    }

    func testEmailProviderDisplayNames() throws {
        XCTAssertEqual(EmailProvider.gmail.displayName, "Gmail")
        XCTAssertEqual(EmailProvider.outlook.displayName, "Outlook")
        XCTAssertEqual(EmailProvider.icloud.displayName, "iCloud")
        XCTAssertEqual(EmailProvider.yahoo.displayName, "Yahoo")
        XCTAssertEqual(EmailProvider.other.displayName, "其他")
    }

    // MARK: - TimeCapsuleRange 枚举测试

    func testTimeCapsuleRangeValues() throws {
        XCTAssertEqual(TimeCapsuleRange.week.rawValue, "7DAYS")
        XCTAssertEqual(TimeCapsuleRange.month.rawValue, "30DAYS")
        XCTAssertEqual(TimeCapsuleRange.custom.rawValue, "CUSTOM")
    }

    func testTimeCapsuleRangeDays() throws {
        XCTAssertEqual(TimeCapsuleRange.week.days, 7)
        XCTAssertEqual(TimeCapsuleRange.month.days, 30)
        XCTAssertEqual(TimeCapsuleRange.custom.days, 0)
    }

    func testTimeCapsuleRangeDisplayNames() throws {
        XCTAssertEqual(TimeCapsuleRange.week.displayName, "过去 7 天")
        XCTAssertEqual(TimeCapsuleRange.month.displayName, "过去 30 天")
        XCTAssertEqual(TimeCapsuleRange.custom.displayName, "自定义")
    }

    // MARK: - Sentiment 枚举测试

    func testSentimentValues() throws {
        XCTAssertEqual(Sentiment.positive.rawValue, "positive")
        XCTAssertEqual(Sentiment.negative.rawValue, "negative")
        XCTAssertEqual(Sentiment.neutral.rawValue, "neutral")
    }

    func testSentimentDisplayNames() throws {
        XCTAssertEqual(Sentiment.positive.displayName, "积极")
        XCTAssertEqual(Sentiment.negative.displayName, "需关注")
        XCTAssertEqual(Sentiment.neutral.displayName, "中性")
    }

    func testSentimentEmojis() throws {
        XCTAssertEqual(Sentiment.positive.emoji, "😊")
        XCTAssertEqual(Sentiment.negative.emoji, "⚠️")
        XCTAssertEqual(Sentiment.neutral.emoji, "📧")
    }
}
