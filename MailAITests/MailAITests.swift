import XCTest
@testable import MailAI

final class MailAITests: XCTestCase {

    override func setUpWithError() throws {
        // 每个测试前执行
    }

    override func tearDownWithError() throws {
        // 每个测试后执行
    }

    // MARK: - 集成测试示例

    func testEmailCreation() throws {
        let email = Email(
            subject: "测试邮件",
            senderName: "发件人",
            senderEmail: "sender@example.com",
            body: "这是一封测试邮件内容"
        )

        XCTAssertEqual(email.subject, "测试邮件")
        XCTAssertEqual(email.senderName, "发件人")
        XCTAssertEqual(email.senderEmail, "sender@example.com")
        XCTAssertEqual(email.body, "这是一封测试邮件内容")
        XCTAssertFalse(email.isRead)
    }

    func testTodoItemCreation() throws {
        let todo = TodoItem(
            title: "完成报告",
            descriptionText: "需要在下周一前完成",
            priority: .high
        )

        XCTAssertEqual(todo.title, "完成报告")
        XCTAssertEqual(todo.priority, .high)
        XCTAssertFalse(todo.isCompleted)
    }

    func testEmailCategoryDisplayNames() throws {
        XCTAssertEqual(EmailCategory.meeting.displayName, "会议")
        XCTAssertEqual(EmailCategory.notification.displayName, "通知")
        XCTAssertEqual(EmailCategory.personal.displayName, "个人")
        XCTAssertEqual(EmailCategory.work.displayName, "工作")
        XCTAssertEqual(EmailCategory.general.displayName, "一般")
    }

    func testTodoPriorityColors() throws {
        XCTAssertEqual(TodoPriority.low.color, "#8E8E93")
        XCTAssertEqual(TodoPriority.medium.color, "#007AFF")
        XCTAssertEqual(TodoPriority.high.color, "#FF3B30")
    }

    func testEmailFolderDisplayNames() throws {
        XCTAssertEqual(EmailFolder.inbox.displayName, "收件箱")
        XCTAssertEqual(EmailFolder.sent.displayName, "已发送")
        XCTAssertEqual(EmailFolder.draft.displayName, "草稿")
        XCTAssertEqual(EmailFolder.archive.displayName, "归档")
    }

    func testAttachmentSizeFormatting() throws {
        let smallAttachment = Attachment(
            filename: "small.txt",
            mimeType: "text/plain",
            size: 1024
        )
        XCTAssertTrue(smallAttachment.sizeFormatted.contains("KB"))

        let largeAttachment = Attachment(
            filename: "large.zip",
            mimeType: "application/zip",
            size: 5_242_880
        )
        XCTAssertTrue(largeAttachment.sizeFormatted.contains("MB"))
    }

    func testSentimentDisplayNames() throws {
        XCTAssertEqual(Sentiment.positive.displayName, "积极")
        XCTAssertEqual(Sentiment.negative.displayName, "需关注")
        XCTAssertEqual(Sentiment.neutral.displayName, "中性")
    }

    func testTimeCapsuleRange() throws {
        XCTAssertEqual(TimeCapsuleRange.week.days, 7)
        XCTAssertEqual(TimeCapsuleRange.month.days, 30)
        XCTAssertEqual(TimeCapsuleRange.custom.days, 0)
    }

    // MARK: - 性能测试

    func testPerformanceOfEmailCreation() throws {
        self.measure {
            for i in 0..<1000 {
                _ = Email(
                    subject: "测试邮件 \(i)",
                    senderName: "发件人 \(i)",
                    senderEmail: "sender\(i)@example.com",
                    body: "这是第 \(i) 封测试邮件的内容"
                )
            }
        }
    }
}
