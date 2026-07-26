import Foundation
import EventKit
import UserNotifications

// MARK: - 智能邮件处理器

/// 智能邮件处理器 - 自动分类邮件、提取待办事项、添加到日历并发送提醒
@MainActor
class SmartMailProcessor: ObservableObject {
    @Published var isProcessing = false
    @Published var processingProgress: Double = 0
    @Published var lastProcessedDate: Date?
    @Published var error: Error?

    // 服务依赖
    private let aiService = AIService()
    private let reminderService = ReminderService()
    private let todoService = TodoService()

    // 设置（从 UserDefaults 读取，与设置页 SmartMailSettingsView 的 @AppStorage 键保持一致，
    // 否则设置页的开关对实际处理零生效）
    @Published var settings = SmartMailSettings.load()

    // MARK: - 设置

    struct SmartMailSettings {
        // 是否启用智能分类
        var enableSmartClassification = true
        // 是否自动提取待办事项
        var autoExtractTodos = true
        // 是否自动添加到日历
        var autoAddToCalendar = true
        // 是否发送通知提醒
        var sendNotifications = true
        // 提醒时间（提前多少分钟）
        var reminderMinutesBefore = 60
        // 是否分类广告邮件
        var classifyAdvertisements = true
        // 是否分类工作邮件
        var classifyWork = true
        // 是否分类生活邮件
        var classifyPersonal = true

        /// 从 UserDefaults 读取设置页持久化的开关（键未写入过时用默认值 true/60）
        static func load() -> SmartMailSettings {
            let defaults = UserDefaults.standard
            func bool(_ key: String) -> Bool {
                defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
            }
            var settings = SmartMailSettings()
            settings.enableSmartClassification = bool("smartMailEnableClassification")
            settings.autoExtractTodos = bool("smartMailAutoExtractTodos")
            settings.autoAddToCalendar = bool("smartMailAutoAddToCalendar")
            settings.sendNotifications = bool("smartMailSendNotifications")
            let minutes = defaults.integer(forKey: "smartMailReminderMinutesBefore")
            settings.reminderMinutesBefore = minutes > 0 ? minutes : 60
            settings.classifyAdvertisements = bool("smartMailClassifyAdvertisements")
            settings.classifyWork = bool("smartMailClassifyWork")
            settings.classifyPersonal = bool("smartMailClassifyPersonal")
            return settings
        }
    }

    /// 重新读取设置（设置页更改后、开始处理前调用）
    func reloadSettings() {
        settings = SmartMailSettings.load()
    }

    // MARK: - 处理结果

    struct ProcessingResult {
        let processedCount: Int
        let classifiedEmails: [EmailClassification]
        let extractedTodos: [ExtractedTodo]
        let addedToCalendar: Int
        let scheduledReminders: Int
        let errors: [Error]
    }

    struct EmailClassification {
        let email: Email
        let category: ProcessedCategory
        let confidence: Double
    }

    enum ProcessedCategory: String, CaseIterable {
        case advertisement = "广告"
        case work = "工作"
        case personal = "个人"
        case meeting = "会议"
        case notification = "通知"
        case general = "一般"

        var folder: EmailFolder {
            switch self {
            case .advertisement: return .spam
            case .work: return .inbox
            case .personal: return .inbox
            case .meeting: return .inbox
            case .notification: return .inbox
            case .general: return .inbox
            }
        }
    }

    // MARK: - 主处理函数

    /// 处理单封邮件
    func processEmail(_ email: Email) async throws -> ProcessingResult {
        reloadSettings()
        isProcessing = true
        defer { isProcessing = false }

        var classifications: [EmailClassification] = []
        var extractedTodos: [ExtractedTodo] = []
        var addedToCalendar = 0
        var scheduledReminders = 0
        var errors: [Error] = []

        do {
            // 1. 智能分类
            if settings.enableSmartClassification {
                let classification = try await classifyEmail(email)
                classifications.append(classification)
                print("[SmartMailProcessor] 邮件分类: \(classification.category.rawValue) (置信度: \(classification.confidence))")
            }

            // 2. 提取待办事项
            if settings.autoExtractTodos {
                let todos = try await extractTodos(from: email)
                extractedTodos.append(contentsOf: todos)
                print("[SmartMailProcessor] 提取到 \(todos.count) 个待办事项")

                // 3. 添加到日历
                if settings.autoAddToCalendar {
                    for todo in todos {
                        do {
                            let eventId = try await addToCalendar(todo)
                            if eventId != nil {
                                addedToCalendar += 1
                            }
                        } catch {
                            errors.append(error)
                        }
                    }
                }

                // 4. 发送提醒
                if settings.sendNotifications {
                    for todo in extractedTodos {
                        do {
                            try await scheduleReminder(for: todo)
                            scheduledReminders += 1
                        } catch {
                            errors.append(error)
                        }
                    }
                }
            }

            lastProcessedDate = Date()

            return ProcessingResult(
                processedCount: 1,
                classifiedEmails: classifications,
                extractedTodos: extractedTodos,
                addedToCalendar: addedToCalendar,
                scheduledReminders: scheduledReminders,
                errors: errors
            )
        } catch {
            self.error = error
            throw error
        }
    }

    /// 批量处理邮件
    func processEmails(_ emails: [Email]) async throws -> ProcessingResult {
        reloadSettings()
        isProcessing = true
        processingProgress = 0
        defer {
            isProcessing = false
            processingProgress = 1.0
        }

        var allClassifications: [EmailClassification] = []
        var allTodos: [ExtractedTodo] = []
        var totalAddedToCalendar = 0
        var totalScheduledReminders = 0
        var allErrors: [Error] = []

        for (index, email) in emails.enumerated() {
            do {
                let result = try await processEmail(email)
                allClassifications.append(contentsOf: result.classifiedEmails)
                allTodos.append(contentsOf: result.extractedTodos)
                totalAddedToCalendar += result.addedToCalendar
                totalScheduledReminders += result.scheduledReminders
                allErrors.append(contentsOf: result.errors)
            } catch {
                allErrors.append(error)
            }

            // 更新进度
            processingProgress = Double(index + 1) / Double(emails.count)
        }

        lastProcessedDate = Date()

        return ProcessingResult(
            processedCount: emails.count,
            classifiedEmails: allClassifications,
            extractedTodos: allTodos,
            addedToCalendar: totalAddedToCalendar,
            scheduledReminders: totalScheduledReminders,
            errors: allErrors
        )
    }

    // MARK: - 智能分类

    /// 对邮件进行智能分类
    private func classifyEmail(_ email: Email) async throws -> EmailClassification {
        let content = "\(email.subject) \(email.body)"

        // 1. 首先检测是否为广告邮件
        if settings.classifyAdvertisements {
            let adResult = detectAdvertisement(content)
            if adResult.isAdvertisement {
                return EmailClassification(
                    email: email,
                    category: .advertisement,
                    confidence: adResult.confidence
                )
            }
        }

        // 2. 使用 AI 分类器进行细分类
        let aiCategory = try await aiService.classifyText(content)

        // 3. 映射到处理类别
        let processedCategory: ProcessedCategory
        switch aiCategory {
        case .spam:
            processedCategory = .advertisement
        case .work:
            processedCategory = .work
        case .personal:
            processedCategory = .personal
        case .meeting:
            processedCategory = .meeting
        case .notification:
            processedCategory = .notification
        default:
            processedCategory = .general
        }

        return EmailClassification(
            email: email,
            category: processedCategory,
            confidence: 0.8
        )
    }

    // MARK: - 广告检测

    struct AdvertisementResult {
        let isAdvertisement: Bool
        let confidence: Double
        let reasons: [String]
    }

    /// 检测是否为广告邮件
    func detectAdvertisement(_ text: String) -> AdvertisementResult {
        let lowercasedText = text.lowercased()
        var reasons: [String] = []
        var score = 0.0

        // 广告特征词（按权重排序）
        let adPatterns: [(pattern: String, weight: Double)] = [
            // 高权重特征
            ("限时优惠", 3.0), ("限时促销", 3.0), ("立即购买", 2.5), ("点击购买", 2.5),
            ("仅限今日", 2.5), ("特价", 2.0), ("折扣", 2.0), ("满减", 2.0),
            ("优惠券", 2.0), ("领券", 2.0), ("促销价", 2.5), ("优惠价", 2.0),
            ("降价", 2.0), ("亏本", 2.5), ("清仓", 2.0), ("甩卖", 2.0),

            // 中等权重
            ("新品上架", 1.5), ("热卖", 1.5), ("爆款", 1.5), ("爆款推荐", 1.5),
            ("热销", 1.5), ("推荐", 1.0), ("畅销", 1.5), ("热卖中", 1.5),
            ("立即注册", 1.5), ("免费试用", 1.5), ("免费领取", 1.5), ("免费获取", 1.5),

            // 英文广告词
            ("sale", 1.5), ("discount", 1.5), ("offer", 1.0), ("buy now", 2.0),
            ("limited time", 2.0), ("free shipping", 1.5), ("click here", 1.5),
            ("subscribe", 1.0), ("unsubscribe", 0.5), ("promotion", 1.5),
            ("special offer", 2.0), ("best price", 1.5), ("cheap", 1.0),
            ("best deal", 1.5), ("hot sale", 1.5), ("flash sale", 2.5),

            // 营销常用词
            ("恭喜", 1.0), ("中奖", 1.5), ("获得", 1.0), ("赢取", 1.5),
            ("奖励", 1.0), ("积分", 1.0), ("会员", 0.5), ("VIP", 0.5),
            ("专属", 0.5), ("定制", 0.5), ("推荐有礼", 1.5), ("邀请好友", 1.0),

            // 情感操控词
            ("不要错过", 1.5), ("错过等一年", 2.5), ("最后机会", 2.0),
            ("抢", 1.0), ("疯抢", 2.0), ("秒杀", 1.5), ("疯抢中", 2.0),
            ("立即行动", 1.5), ("马上开始", 1.0), ("立刻", 1.0),

            // 电商平台特征
            ("淘宝", 0.5), ("天猫", 0.5), ("京东", 0.5), ("拼多多", 0.5),
            ("外卖", 0.5), ("饿了么", 0.5), ("美团", 0.5),
        ]

        for (pattern, weight) in adPatterns {
            if lowercasedText.contains(pattern.lowercased()) {
                score += weight
                reasons.append(pattern)
            }
        }

        // 检查是否有太多感叹号和特殊符号（营销邮件特征）
        let exclamationCount = text.filter { $0 == "!" || $0 == "！" }.count
        if exclamationCount > 3 {
            score += 1.0
            reasons.append("过多感叹号")
        }

        // 检查是否全大写
        let upperRatio = Double(text.filter { $0.isUppercase }.count) / Double(max(text.count, 1))
        if upperRatio > 0.3 && text.count > 50 {
            score += 1.0
            reasons.append("大量大写字母")
        }

        // 置信度计算
        let isAdvertisement: Bool
        let confidence: Double

        if score >= 5.0 {
            isAdvertisement = true
            confidence = min(score / 10.0, 1.0)
        } else if score >= 3.0 {
            isAdvertisement = true
            confidence = score / 10.0
        } else if score >= 2.0 {
            isAdvertisement = score >= 2.5
            confidence = score / 10.0
        } else {
            isAdvertisement = false
            confidence = 0.0
        }

        return AdvertisementResult(
            isAdvertisement: isAdvertisement,
            confidence: confidence,
            reasons: Array(reasons.prefix(5))
        )
    }

    // MARK: - 待办事项提取

    /// 从邮件中提取待办事项
    private func extractTodos(from email: Email) async throws -> [ExtractedTodo] {
        let content = email.body

        // 优先使用 AI 服务提取
        if settings.autoExtractTodos {
            return try await aiService.extractTodos(from: content)
        }

        return []
    }

    // MARK: - 日历集成

    /// 将待办事项添加到日历
    private func addToCalendar(_ todo: ExtractedTodo) async throws -> String? {
        // 请求权限
        if !reminderService.checkAuthorizationStatus() {
            let granted = try await reminderService.requestCalendarAccess()
            if !granted {
                throw ReminderError.accessDenied
            }
        }

        // 创建日历事件
        return try await reminderService.createCalendarEvent(for: todo)
    }

    // MARK: - 通知提醒

    /// 为待办事项安排提醒通知
    /// - 有截止日期：按截止日期提前 reminderMinutesBefore 分钟提醒
    /// - 无截止日期：安排在次日上午 9 点提醒（不再用当前时间安排落在过去、永不送达的"立即提醒"）
    private func scheduleReminder(for todo: ExtractedTodo) async throws {
        // 请求权限
        _ = try await reminderService.requestNotificationAccess()

        let reminderDate: Date
        let minutesBefore: Int

        if let dueDate = todo.dueDate {
            reminderDate = dueDate
            minutesBefore = settings.reminderMinutesBefore
        } else {
            // 次日上午 9:00
            let calendar = Calendar.current
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86400)
            reminderDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
            minutesBefore = 0
        }

        // 创建提醒（失败会抛出，调用方只在成功时计数）
        try await reminderService.scheduleReminderNotification(
            title: "📧 邮件待办提醒",
            body: todo.title,
            date: reminderDate,
            minutesBefore: minutesBefore,
            identifier: "mail_todo_\(todo.id)"
        )
    }

    // MARK: - 权限管理

    /// 请求所有需要的权限
    func requestAllPermissions() async throws {
        // 日历权限
        _ = try await reminderService.requestCalendarAccess()

        // 通知权限
        _ = try await reminderService.requestNotificationAccess()
    }

    /// 检查权限状态
    func checkPermissionsStatus() async -> (calendar: Bool, notification: Bool) {
        let calendarAuthorized = reminderService.checkAuthorizationStatus()
        await reminderService.checkNotificationStatus()
        let notificationAuthorized = reminderService.isNotificationAuthorized

        return (calendarAuthorized, notificationAuthorized)
    }

    // MARK: - 取消操作

    /// 取消某个待办事项的所有提醒
    func cancelReminder(for todo: ExtractedTodo) {
        reminderService.cancelNotification(identifier: "mail_todo_\(todo.id)")
    }

    /// 取消所有邮件相关的提醒
    func cancelAllMailReminders() {
        reminderService.cancelAllNotifications()
    }
}

// MARK: - 智能分类视图模型

@MainActor
class SmartClassificationViewModel: ObservableObject {
    @Published var isProcessing = false
    @Published var result: SmartMailProcessor.ProcessingResult?
    @Published var settings = SmartMailProcessor.SmartMailSettings()

    private let processor = SmartMailProcessor()

    func processEmails(_ emails: [Email]) async {
        isProcessing = true
        defer { isProcessing = false }

        processor.settings = settings
        result = try? await processor.processEmails(emails)
    }

    func processSingleEmail(_ email: Email) async {
        isProcessing = true
        defer { isProcessing = false }

        processor.settings = settings
        result = try? await processor.processEmail(email)
    }
}
