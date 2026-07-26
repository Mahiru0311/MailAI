import Foundation
import EventKit
import UserNotifications

// MARK: - 提醒服务

@MainActor
class ReminderService: ObservableObject {
    @Published var isAuthorized = false
    @Published var isNotificationAuthorized = false
    @Published var error: Error?

    private let eventStore = EKEventStore()

    // MARK: - 权限管理

    /// 请求日历权限
    func requestCalendarAccess() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await eventStore.requestFullAccessToEvents()
        } else {
            return try await eventStore.requestAccess(to: .event)
        }
    }

    /// 检查日历权限状态
    func checkAuthorizationStatus() -> Bool {
        let status: EKAuthorizationStatus
        if #available(iOS 17.0, *) {
            status = EKEventStore.authorizationStatus(for: .event)
        } else {
            status = EKEventStore.authorizationStatus(for: .event)
        }

        switch status {
        case .authorized, .fullAccess:
            return true
        default:
            return false
        }
    }

    // MARK: - 本地通知

    /// 请求通知权限
    func requestNotificationAccess() async throws -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            isNotificationAuthorized = granted
            return granted
        } catch {
            self.error = error
            return false
        }
    }

    /// 检查通知权限状态
    func checkNotificationStatus() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        isNotificationAuthorized = settings.authorizationStatus == .authorized
    }

    /// 安排本地通知
    /// - Parameters:
    ///   - title: 通知标题
    ///   - body: 通知内容
    ///   - date: 触发日期
    ///   - identifier: 通知标识符
    func scheduleNotification(title: String, body: String, date: Date, identifier: String) async throws {
        if !isNotificationAuthorized {
            let granted = try await requestNotificationAccess()
            if !granted {
                throw ReminderError.accessDenied
            }
        }

        let center = UNUserNotificationCenter.current()

        // 创建通知内容
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.badge = 1

        // 计算触发时间
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

        // 创建请求
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        // 安排通知
        try await center.add(request)
    }

    /// 安排带提醒的通知（提前提醒）
    /// - Parameters:
    ///   - title: 通知标题
    ///   - body: 通知内容
    ///   - date: 原定日期
    ///   - minutesBefore: 提前多少分钟提醒
    ///   - identifier: 通知标识符
    func scheduleReminderNotification(title: String, body: String, date: Date, minutesBefore: Int = 60, identifier: String) async throws {
        if !isNotificationAuthorized {
            let granted = try await requestNotificationAccess()
            if !granted {
                throw ReminderError.accessDenied
            }
        }

        let center = UNUserNotificationCenter.current()

        // 创建通知内容
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        // 计算提醒时间（提前指定分钟）
        guard let reminderDate = Calendar.current.date(byAdding: .minute, value: -minutesBefore, to: date) else {
            throw ReminderError.saveFailed
        }

        // 如果提醒时间已过，使用当前时间
        let triggerDate: Date = reminderDate > Date() ? reminderDate : Date()
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

        // 创建请求
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        // 安排通知
        try await center.add(request)
    }

    /// 取消通知
    /// - Parameter identifier: 通知标识符
    func cancelNotification(identifier: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    /// 取消所有通知
    func cancelAllNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
    }

    /// 为待办事项安排通知
    /// - Parameters:
    ///   - todo: 待办事项
    ///   - sourceEmail: 来源邮件（可选）
    func scheduleNotificationForTodo(_ todo: ExtractedTodo, sourceEmail: Email? = nil) async throws {
        let title = todo.title
        var body = "待办事项提醒"

        if let email = sourceEmail {
            body = "来自邮件: \(email.subject)"
        }

        // ExtractedTodo.id 每次提取都会重新生成，不能用作通知标识符，
        // 否则同一待办每次提取都会重复注册提醒；改用内容派生的稳定标识
        let stableIdentifier = "todo_\(todo.title)_\(todo.dueDate?.timeIntervalSince1970 ?? 0)"

        if let dueDate = todo.dueDate {
            // 使用提前1小时提醒
            try await scheduleReminderNotification(
                title: title,
                body: body,
                date: dueDate,
                minutesBefore: 60,
                identifier: stableIdentifier
            )
        } else {
            // 没有截止日期，立即发送通知
            try await scheduleNotification(
                title: title,
                body: body,
                date: Date().addingTimeInterval(60), // 1分钟后
                identifier: stableIdentifier
            )
        }
    }

    // MARK: - 待办事项操作

    /// 创建日历事件
    /// - Parameter todo: 待办事项
    /// - Returns: 创建的事件 ID
    func createCalendarEvent(for todo: ExtractedTodo) async throws -> String? {
        if !isAuthorized && !checkAuthorizationStatus() {
            let granted = try await requestCalendarAccess()
            if !granted {
                throw ReminderError.accessDenied
            }
        }

        let event = EKEvent(eventStore: eventStore)

        // 设置事件标题
        event.title = todo.title

        // 设置事件描述
        if let description = todo.description {
            event.notes = description
        }

        // 设置日期
        if let dueDate = todo.dueDate {
            event.startDate = dueDate
            event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: dueDate) ?? dueDate
            event.calendar = eventStore.defaultCalendarForNewEvents
        } else {
            // 如果没有截止日期，创建从现在开始的1小时后事件
            event.startDate = Date()
            event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
            event.calendar = eventStore.defaultCalendarForNewEvents
        }

        // 设置提醒
        let alarm = EKAlarm(relativeOffset: -3600) // 提前1小时提醒
        event.addAlarm(alarm)

        // 保存事件
        try eventStore.save(event, span: .thisEvent)

        return event.eventIdentifier
    }

    /// 删除日历事件
    /// - Parameter eventId: 事件 ID
    func deleteCalendarEvent(eventId: String) throws {
        guard let event = eventStore.event(withIdentifier: eventId) else {
            throw ReminderError.eventNotFound
        }

        try eventStore.remove(event, span: .thisEvent)
    }

    /// 更新日历事件
    /// - Parameters:
    ///   - eventId: 事件 ID
    ///   - title: 新标题
    ///   - dueDate: 新截止日期
    func updateCalendarEvent(eventId: String, title: String? = nil, dueDate: Date? = nil) throws {
        guard let event = eventStore.event(withIdentifier: eventId) else {
            throw ReminderError.eventNotFound
        }

        if let title = title {
            event.title = title
        }

        if let dueDate = dueDate {
            event.startDate = dueDate
            event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: dueDate) ?? dueDate
        }

        try eventStore.save(event, span: .thisEvent)
    }

    // MARK: - 获取事件

    /// 获取指定日期范围内的事件
    /// - Parameters:
    ///   - startDate: 开始日期
    ///   - endDate: 结束日期
    /// - Returns: 事件数组
    func fetchEvents(from startDate: Date, to endDate: Date) throws -> [EKEvent] {
        let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: nil)
        return eventStore.events(matching: predicate)
    }

    /// 获取今天的待办事件
    /// - Returns: 今日事件数组
    func fetchTodayEvents() throws -> [EKEvent] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? Date()
        return try fetchEvents(from: startOfDay, to: endOfDay)
    }
}

// MARK: - 系统提醒服务

@MainActor
class SystemReminderService: ObservableObject {
    @Published var isAuthorized = false

    private let eventStore = EKEventStore()

    /// 请求提醒事项权限
    func requestAccess() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await eventStore.requestFullAccessToReminders()
        } else {
            return try await eventStore.requestAccess(to: .reminder)
        }
    }

    /// 创建系统提醒
    /// - Parameters:
    ///   - title: 提醒标题
    ///   - dueDate: 截止日期
    /// - Returns: 创建的提醒 ID
    func createReminder(title: String, dueDate: Date?) async throws -> String? {
        let hasAccess = try await requestAccess()
        guard hasAccess else {
            throw ReminderError.accessDenied
        }

        // 获取默认日历
        guard let calendar = eventStore.defaultCalendarForNewReminders() else {
            throw ReminderError.noCalendarFound
        }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.calendar = calendar

        if let dueDate = dueDate {
            // 设置截止日期
            let components = Calendar.current.dateComponents([.year, .month, .day], from: dueDate)
            reminder.dueDateComponents = components

            // 设置闹钟
            let alarm = EKAlarm(absoluteDate: dueDate)
            reminder.addAlarm(alarm)
        }

        try eventStore.save(reminder, commit: true)

        return reminder.calendarItemIdentifier
    }

    /// 删除提醒
    /// - Parameter identifier: 提醒 ID
    func deleteReminder(identifier: String) throws {
        guard let reminder = eventStore.calendarItem(withIdentifier: identifier) as? EKReminder else {
            throw ReminderError.eventNotFound
        }

        try eventStore.remove(reminder, commit: true)
    }

    /// 将提醒标记为完成
    /// - Parameter identifier: 提醒 ID
    func markAsCompleted(identifier: String) throws {
        guard let reminder = eventStore.calendarItem(withIdentifier: identifier) as? EKReminder else {
            throw ReminderError.eventNotFound
        }

        reminder.isCompleted = true
        reminder.completionDate = Date()

        try eventStore.save(reminder, commit: true)
    }
}

// MARK: - 错误类型

enum ReminderError: LocalizedError {
    case accessDenied
    case eventNotFound
    case noCalendarFound
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "没有日历访问权限，请在设置中授权"
        case .eventNotFound:
            return "找不到指定的日历事件"
        case .noCalendarFound:
            return "没有找到可用的日历"
        case .saveFailed:
            return "保存失败"
        }
    }
}

// MARK: - 待办转换扩展

extension TodoItem {
    /// 从待办事项创建日历事件
    func toCalendarEvent(using service: ReminderService) async throws -> String? {
        let extractedTodo = ExtractedTodo(
            title: self.title,
            description: self.descriptionText,
            dueDate: self.dueDate,
            priority: self.priority,
            confidence: 1.0
        )

        let eventId = try await service.createCalendarEvent(for: extractedTodo)
        self.calendarEventId = eventId
        return eventId
    }
}
