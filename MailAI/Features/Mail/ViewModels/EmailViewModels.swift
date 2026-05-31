import Foundation
import SwiftUI
import SwiftData
import Combine

@MainActor
class EmailDetailViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var isExtractingTodos = false
    @Published var isSummarizing = false
    @Published var isTranslating = false
    @Published var todos: [ExtractedTodo] = []
    @Published var summary: String?
    @Published var enhancedSummary: EnhancedSummary?
    @Published var translation: String?
    @Published var error: Error?
    @Published var smartReplyText: String = ""

    private let aiService = AIService()
    private let todoService = TodoService()

    // 任务引用，用于取消
    private var currentTask: Task<Void, Never>?

    // 取消所有正在进行的任务
    func cancelAllTasks() {
        currentTask?.cancel()
        currentTask = nil
        isLoading = false
        isExtractingTodos = false
        isSummarizing = false
        isTranslating = false
    }

    // MARK: - 提取待办事项

    func extractTodos(from email: Email) async {
        await extractTodosFromText(email.body)
    }

    /// 从文本提取待办事项
    func extractTodosFromText(_ text: String) async {
        // 取消之前的任务
        currentTask?.cancel()

        currentTask = Task {
            isExtractingTodos = true
            defer {
                if !Task.isCancelled {
                    isExtractingTodos = false
                }
            }

            do {
                let extractedTodos = try await aiService.extractTodos(from: text)
                if !Task.isCancelled {
                    todos = extractedTodos
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error
                    print("提取待办失败: \(error)")
                }
            }
        }
    }

    // MARK: - 生成摘要

    func generateSummary(for email: Email) async {
        await generateSummaryFromText(email.body)
    }

    /// 从文本生成摘要
    func generateSummaryFromText(_ text: String) async {
        // 取消之前的任务
        currentTask?.cancel()

        currentTask = Task {
            isSummarizing = true
            defer {
                if !Task.isCancelled {
                    isSummarizing = false
                }
            }

            do {
                let result = try await aiService.enhancedSummarize(text)
                if !Task.isCancelled {
                    enhancedSummary = result
                    summary = result.summary
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error
                    print("生成摘要失败: \(error)")
                }
            }
        }
    }

    // MARK: - 翻译

    func translate(_ email: Email) async {
        await translateText(email.body)
    }

    /// 从文本翻译
    func translateText(_ text: String) async {
        // 取消之前的任务
        currentTask?.cancel()

        currentTask = Task {
            isTranslating = true
            defer {
                if !Task.isCancelled {
                    isTranslating = false
                }
            }

            do {
                let result = try await aiService.translate(text, targetLanguage: "zh")
                if !Task.isCancelled {
                    translation = result
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error
                    print("翻译失败: \(error)")
                }
            }
        }
    }

    // MARK: - 回复邮件

    func replyEmail(_ email: Email) {
        // 实现回复邮件逻辑
    }

    // MARK: - 转发邮件

    func forwardEmail(_ email: Email) {
        // 实现转发邮件逻辑
    }

    // MARK: - 删除邮件

    func deleteEmail(_ email: Email) {
        // 实现删除邮件逻辑
    }

    // MARK: - 添加待办到日历

    func addTodoToCalendar(_ todo: ExtractedTodo) async throws {
        _ = try await todoService.createCalendarEvent(for: todo)
    }
}

// MARK: - 提取的待办数据结构

struct ExtractedTodo: Identifiable {
    let id = UUID()
    let title: String
    let description: String?
    let dueDate: Date?
    let priority: TodoPriority
    let confidence: Double
}

// MARK: - 邮件列表 ViewModel

@MainActor
class MailboxViewModel: ObservableObject {
    @Published var emails: [Email] = []
    @Published var isLoading = false
    @Published var error: Error?
    @Published var selectedFolder: EmailFolder = .inbox

    private let emailService = EmailService.shared

    func loadEmails() async {
        isLoading = true
        defer { isLoading = false }

        do {
            emails = try await emailService.fetchEmails(folder: selectedFolder)
        } catch {
            self.error = error
            // 使用模拟数据
            emails = MockDataProvider.mockEmails
        }
    }

    func refreshEmails() async {
        await loadEmails()
    }

    func markAsRead(_ email: Email) {
        email.isRead = true
    }

    func markAsUnread(_ email: Email) {
        email.isRead = false
    }

    func toggleStar(_ email: Email) {
        email.isStarred.toggle()
    }

    func archive(_ email: Email) {
        email.folder = .archive
    }

    func delete(_ email: Email) {
        emails.removeAll { $0.id == email.id }
    }
}

// MARK: - 模拟数据提供者

enum MockDataProvider {
    static var mockEmails: [Email] {
        [
            Email(
                id: "1",
                subject: "项目评审会议通知",
                senderName: "李经理",
                senderEmail: "li@example.com",
                recipientEmail: "me@example.com",
                body: "各位同事，\n\n请于本周五下午2点在会议室A参加项目评审会议。\n\n请提前准备以下材料：\n1. 本周工作进度汇报\n2. 遇到的问题及解决方案\n3. 下周工作计划\n\n谢谢！",
                date: Date().addingTimeInterval(-3600),
                isRead: false,
                isStarred: true,
                hasAttachments: true,
                labels: ["工作", "重要"],
                snippet: "请于本周五下午2点在会议室A参加项目评审会议...",
                folder: .inbox
            ),
            Email(
                id: "2",
                subject: "Re: 代码审查反馈",
                senderName: "王同事",
                senderEmail: "wang@example.com",
                recipientEmail: "me@example.com",
                body: "你好，\n\n我已经查看了你提交的代码，有一些建议：\n\n1. 建议添加单元测试\n2. 部分函数命名可以更清晰\n3. 错误处理可以更完善\n\n整体来说代码质量不错，继续保持！\n\nBest regards",
                date: Date().addingTimeInterval(-7200),
                isRead: true,
                isStarred: false,
                hasAttachments: false,
                labels: ["工作"],
                snippet: "我已经查看了你提交的代码，有一些建议...",
                folder: .inbox
            ),
            Email(
                id: "3",
                subject: "您的订阅已续期",
                senderName: "Apple",
                senderEmail: "no-reply@apple.com",
                recipientEmail: "me@example.com",
                body: "亲爱的用户，\n\n您的订阅已成功续期。\n\n订阅详情：\n- 服务：iCloud+\n- 费用：¥21.00/月\n- 下次扣款日期：2026年4月\n\n如有任何问题，请联系客服。",
                date: Date().addingTimeInterval(-86400),
                isRead: true,
                isStarred: false,
                hasAttachments: false,
                labels: ["订阅"],
                snippet: "您的订阅已成功续期...",
                folder: .inbox
            ),
            Email(
                id: "4",
                subject: "周末聚会邀请",
                senderName: "老同学群",
                senderEmail: "group@example.com",
                recipientEmail: "me@example.com",
                body: "嗨，大家好！\n\n这周末我们计划组织一次聚会，具体安排如下：\n\n时间：周六晚上6点\n地点：市中心餐厅\n活动：聚餐 + 游戏\n\n请大家在群里回复是否能参加，谢谢！",
                date: Date().addingTimeInterval(-172800),
                isRead: true,
                isStarred: true,
                hasAttachments: false,
                labels: ["个人"],
                snippet: "这周末我们计划组织一次聚会...",
                folder: .inbox
            ),
            Email(
                id: "5",
                subject: "Newsletter: 本月技术趋势",
                senderName: "Tech Weekly",
                senderEmail: "newsletter@techweekly.com",
                recipientEmail: "me@example.com",
                body: "本期 Newsletter 内容：\n\n1. AI 最新发展动态\n2. iOS 17 新特性解析\n3. Swift 6.0 抢先看\n4. 开发者社区热点讨论\n\n点击链接阅读完整内容。",
                date: Date().addingTimeInterval(-259200),
                isRead: false,
                isStarred: false,
                hasAttachments: false,
                labels: ["订阅"],
                snippet: "本期 Newsletter 内容...",
                folder: .inbox
            )
        ]
    }
}
