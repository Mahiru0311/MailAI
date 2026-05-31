import Foundation
import SwiftData
import EventKit

// MARK: - 待办服务

@MainActor
class TodoService: ObservableObject {
    @Published var isLoading = false
    @Published var error: Error?

    private let reminderService = ReminderService()

    // MARK: - 创建待办事项

    /// 创建待办事项
    /// - Parameter todo: 待办信息
    /// - Returns: 创建的待办 ID
    func createTodo(_ todo: ExtractedTodo) async throws -> String {
        let todoItem = TodoItem(
            title: todo.title,
            descriptionText: todo.description,
            dueDate: todo.dueDate,
            priority: todo.priority
        )
        return todoItem.id
    }

    /// 创建待办并添加到日历
    /// - Parameter todo: 待办信息
    /// - Returns: 创建的待办和日历事件 ID
    func createTodoWithCalendar(_ todo: ExtractedTodo) async throws -> (todoId: String, eventId: String?) {
        // 创建待办
        let todoItem = TodoItem(
            title: todo.title,
            descriptionText: todo.description,
            dueDate: todo.dueDate,
            priority: todo.priority
        )

        // 如果有截止日期，创建日历事件
        var eventId: String?
        if todo.dueDate != nil {
            eventId = try await reminderService.createCalendarEvent(for: todo)
            todoItem.calendarEventId = eventId
        }

        return (todoItem.id, eventId)
    }

    // MARK: - 日历事件

    /// 创建日历事件
    /// - Parameter todo: 待办信息
    /// - Returns: 事件 ID
    func createCalendarEvent(for todo: ExtractedTodo) async throws -> String? {
        return try await reminderService.createCalendarEvent(for: todo)
    }

    /// 删除日历事件
    /// - Parameter eventId: 事件 ID
    func deleteCalendarEvent(eventId: String) throws {
        try reminderService.deleteCalendarEvent(eventId: eventId)
    }

    /// 更新日历事件
    /// - Parameters:
    ///   - eventId: 事件 ID
    ///   - title: 新标题
    ///   - dueDate: 新日期
    func updateCalendarEvent(eventId: String, title: String? = nil, dueDate: Date? = nil) throws {
        try reminderService.updateCalendarEvent(eventId: eventId, title: title, dueDate: dueDate)
    }
}

// MARK: - 待办数据库操作

extension TodoService {
    /// 保存待办到数据库
    func saveTodo(_ todo: TodoItem, in context: ModelContext) {
        context.insert(todo)
        try? context.save()
    }

    /// 从数据库删除待办
    func deleteTodo(_ todo: TodoItem, in context: ModelContext) {
        // 如果有关联的日历事件，先删除事件
        if let eventId = todo.calendarEventId {
            try? reminderService.deleteCalendarEvent(eventId: eventId)
        }

        context.delete(todo)
        try? context.save()
    }

    /// 标记待办为完成
    func markAsCompleted(_ todo: TodoItem, in context: ModelContext) {
        todo.isCompleted = true
        todo.completedAt = Date()
        try? context.save()
    }

    /// 标记待办为未完成
    func markAsIncomplete(_ todo: TodoItem, in context: ModelContext) {
        todo.isCompleted = false
        todo.completedAt = nil
        try? context.save()
    }
}
