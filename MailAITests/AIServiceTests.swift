import XCTest
@testable import MailAI

@MainActor
final class AIServiceTests: XCTestCase {

    // MARK: - 文本分类测试

    func testTextClassifierMeeting() async throws {
        let classifier = TextClassifier()

        let meetingTexts = [
            "明天有个会议，请准时参加",
            "Meeting scheduled for 3pm tomorrow",
            "会议邀请：项目讨论会",
            "Calendar: Team standup at 10 AM"
        ]

        for text in meetingTexts {
            let category = try await classifier.classify(text: text)
            XCTAssertEqual(category, .meeting, "文本应被分类为会议: \(text)")
        }
    }

    func testTextClassifierNotification() async throws {
        let classifier = TextClassifier()

        let notificationTexts = [
            "系统通知：您的密码已更改",
            "Alert: New login detected",
            "通知：服务器维护公告",
            "System notification: Account update"
        ]

        for text in notificationTexts {
            let category = try await classifier.classify(text: text)
            XCTAssertEqual(category, .notification, "文本应被分类为通知: \(text)")
        }
    }

    func testTextClassifierWork() async throws {
        let classifier = TextClassifier()

        let workTexts = [
            "项目进展报告已完成",
            "Task assigned: Review pull request",
            "请查收项目文档",
            "Work report needs your approval"
        ]

        for text in workTexts {
            let category = try await classifier.classify(text: text)
            XCTAssertEqual(category, .work, "文本应被分类为工作: \(text)")
        }
    }

    func testTextClassifierPersonal() async throws {
        let classifier = TextClassifier()

        let personalTexts = [
            "周末聚会见",
            "生日快乐！",
            "家人聚餐安排",
            "朋友生日派对邀请"
        ]

        for text in personalTexts {
            let category = try await classifier.classify(text: text)
            XCTAssertEqual(category, .personal, "文本应被分类为个人: \(text)")
        }
    }

    func testTextClassifierGeneral() async throws {
        let classifier = TextClassifier()

        // 不匹配任何特定分类的文本应返回 general
        let generalTexts = [
            "你好",
            "今天天气不错",
            "随便写点什么"
        ]

        for text in generalTexts {
            let category = try await classifier.classify(text: text)
            XCTAssertEqual(category, .general, "文本应被分类为一般: \(text)")
        }
    }

    // MARK: - 摘要生成测试

    func testSummarizerBasic() async throws {
        let summarizer = Summarizer()

        let text = """
        这是一个用于测试的较长的文本内容。
        这个段落包含了大量的信息需要被总结。
        邮件的主要目的是通知收件人关于某个重要的事项。
        请在阅读后给出简要的摘要说明。
        这是额外的第五句话用于增加文本长度。
        """
        let summary = try await summarizer.summarize(text: text)

        XCTAssertFalse(summary.isEmpty)
        XCTAssertTrue(summary.count < text.count, "摘要应该比原文短")
    }

    func testSummarizerEmptyText() async throws {
        let summarizer = Summarizer()

        let summary = try await summarizer.summarize(text: "")
        XCTAssertEqual(summary, "无法生成摘要")
    }

    func testSummarizerShortText() async throws {
        let summarizer = Summarizer()

        let text = "短文本"
        let summary = try await summarizer.summarize(text: text)

        XCTAssertFalse(summary.isEmpty)
    }

    func testEnhancedSummarize() async throws {
        let summarizer = Summarizer()

        let text = """
        这封邮件包含重要信息。
        请在明天之前完成报告。
        关键点：第一季度销售增长。
        """

        let enhancedSummary = try await summarizer.enhancedSummarize(text: text)

        XCTAssertFalse(enhancedSummary.summary.isEmpty)
        XCTAssertTrue(enhancedSummary.keyPoints.count > 0)
        XCTAssertTrue(enhancedSummary.keywords.count > 0)
    }

    func testSentimentAnalysis() async throws {
        let summarizer = Summarizer()

        // 测试正面情感
        let positiveText = "非常感谢您的帮助！太棒了，一切都很完美！"
        let positiveResult = try await summarizer.enhancedSummarize(text: positiveText)
        XCTAssertEqual(positiveResult.sentiment, .positive)

        // 测试负面情感
        let negativeText = "这是一个严重的问题。报告有错误，请务必尽快修复。"
        let negativeResult = try await summarizer.enhancedSummarize(text: negativeText)
        XCTAssertEqual(negativeResult.sentiment, .negative)

        // 测试中性情感
        let neutralText = "会议将在明天举行。请准时参加。"
        let neutralResult = try await summarizer.enhancedSummarize(text: neutralText)
        XCTAssertEqual(neutralResult.sentiment, .neutral)
    }

    // MARK: - 待办提取测试

    func testTodoExtractorBasic() async throws {
        let extractor = TodoExtractor()

        let text = "请在明天之前完成这份报告。谢谢！"
        let todos = try await extractor.extract(text: text)

        XCTAssertFalse(todos.isEmpty, "应该提取到待办事项")
    }

    func testTodoExtractorHighPriority() async throws {
        let extractor = TodoExtractor()

        let text = "请务必在周五之前提交所有文件。urgent: Complete immediately."
        let todos = try await extractor.extract(text: text)

        let hasHighPriority = todos.contains { $0.priority == .high }
        XCTAssertTrue(hasHighPriority, "应该包含高优先级待办")
    }

    func testTodoExtractorMediumPriority() async throws {
        let extractor = TodoExtractor()

        let text = "请查收附件中的文档，需要您确认签字。"
        let todos = try await extractor.extract(text: text)

        let hasMediumPriority = todos.contains { $0.priority == .medium }
        XCTAssertTrue(hasMediumPriority, "应该包含中优先级待办")
    }

    func testTodoExtractorWithDate() async throws {
        let extractor = TodoExtractor()

        let text = "请在3月15日之前完成审批流程。"
        let todos = try await extractor.extract(text: text)

        XCTAssertFalse(todos.isEmpty, "应该提取到带日期的待办")
    }

    func testTodoExtractorEmpty() async throws {
        let extractor = TodoExtractor()

        let todos = try await extractor.extract(text: "没有任何待办事项的普通文本。")
        XCTAssertTrue(todos.isEmpty, "普通文本不应提取到待办")
    }

    // MARK: - 性能测试

    func testPerformanceOfClassification() async throws {
        let classifier = TextClassifier()
        let testText = "这是一个包含多种关键词的测试文本，可能涉及会议、工作和个人内容。"

        try await measureAsync {
            for _ in 0..<100 {
                _ = try await classifier.classify(text: testText)
            }
        }
    }

    func testPerformanceOfSummarization() async throws {
        let summarizer = Summarizer()
        let testText = """
        第一段内容。这是第二句话。第三句话也在这里。
        第四句话。第五句话。第六句话。
        第七句话。第八句话。第九句话和最后一句。
        """

        try await measureAsync {
            for _ in 0..<100 {
                _ = try await summarizer.summarize(text: testText)
            }
        }
    }

    private func measureAsync(_ operation: () async throws -> Void) async throws {
        let start = Date()
        try await operation()
        let end = Date()
        print("Async operation took: \(end.timeIntervalSince(start)) seconds")
    }
}
