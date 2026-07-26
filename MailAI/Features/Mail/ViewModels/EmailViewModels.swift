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

    // 每个操作独立的任务引用：共用一个引用会导致 A 操作取消 B 操作，
    // 被取消任务的 defer 跳过状态复位，B 的按钮永久转圈
    private var extractTask: Task<Void, Never>?
    private var summaryTask: Task<Void, Never>?
    private var translateTask: Task<Void, Never>?

    // 取消所有正在进行的任务
    func cancelAllTasks() {
        extractTask?.cancel()
        summaryTask?.cancel()
        translateTask?.cancel()
        extractTask = nil
        summaryTask = nil
        translateTask = nil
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
        // 只取消同类操作，不影响其他操作
        extractTask?.cancel()

        extractTask = Task {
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
        // 只取消同类操作，不影响其他操作
        summaryTask?.cancel()

        summaryTask = Task {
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
        // 只取消同类操作，不影响其他操作
        translateTask?.cancel()

        translateTask = Task {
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
