import Foundation
import SwiftData

@MainActor
class TimeCapsuleViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var summary: String?
    @Published var keyEvents: [KeyEvent] = []
    @Published var error: Error?

    private let aiService = AIService()

    /// 刷新数据
    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        // 模拟刷新
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    /// 生成 AI 摘要
    /// - Parameter emails: 邮件列表
    func generateSummary(for emails: [Email]) async {
        guard !emails.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            // 合并所有邮件内容
            let allContent = emails.map { "\($0.subject): \($0.body)" }.joined(separator: "\n\n")

            // 生成摘要
            summary = try await aiService.summarize(allContent)

            // 提取关键事件
            keyEvents = extractKeyEvents(from: emails)
        } catch {
            self.error = error
        }
    }

    /// 从邮件中提取关键事件
    private func extractKeyEvents(from emails: [Email]) -> [KeyEvent] {
        var events: [KeyEvent] = []

        for email in emails {
            // 检测会议相关邮件
            if email.body.localizedCaseInsensitiveContains("会议") ||
               email.body.localizedCaseInsensitiveContains("meeting") {
                events.append(KeyEvent(
                    title: email.subject,
                    date: email.date,
                    type: .meeting,
                    source: email.senderName
                ))
            }

            // 检测截止日期相关邮件
            if email.body.localizedCaseInsensitiveContains("截止") ||
               email.body.localizedCaseInsensitiveContains("deadline") {
                events.append(KeyEvent(
                    title: email.subject,
                    date: email.date,
                    type: .deadline,
                    source: email.senderName
                ))
            }

            // 检测通知相关邮件
            if email.labels.contains("重要") || email.isStarred {
                events.append(KeyEvent(
                    title: email.subject,
                    date: email.date,
                    type: .important,
                    source: email.senderName
                ))
            }
        }

        return events.sorted { $0.date > $1.date }
    }

    /// 获取指定时间范围内的邮件统计
    func getStatistics(for emails: [Email]) -> TimeCapsuleStatistics {
        let unreadCount = emails.filter { !$0.isRead }.count
        let starredCount = emails.filter { $0.isStarred }.count
        let attachmentCount = emails.filter { $0.hasAttachments }.count

        // 按类别分组
        let categoryStats = Dictionary(grouping: emails) { email -> String in
            if email.labels.isEmpty {
                return "一般"
            }
            return email.labels.first ?? "一般"
        }

        // 按发件人分组
        let senderStats = Dictionary(grouping: emails) { $0.senderName }

        // 计算每日邮件数量
        let calendar = Calendar.current
        let dailyStats = Dictionary(grouping: emails) { email in
            calendar.startOfDay(for: email.date)
        }

        return TimeCapsuleStatistics(
            totalEmails: emails.count,
            unreadEmails: unreadCount,
            starredEmails: starredCount,
            emailsWithAttachments: attachmentCount,
            categoryDistribution: categoryStats.mapValues { $0.count },
            topSenders: senderStats.mapValues { $0.count }
                .sorted { $0.value > $1.value }
                .prefix(5)
                .map { ($0.key, $0.value) },
            dailyDistribution: dailyStats.mapValues { $0.count }
        )
    }
}

// MARK: - 关键事件

struct KeyEvent: Identifiable {
    let id = UUID()
    let title: String
    let date: Date
    let type: EventType
    let source: String

    enum EventType {
        case meeting
        case deadline
        case important
        case reminder
        case general

        var icon: String {
            switch self {
            case .meeting: return "person.3"
            case .deadline: return "clock.badge.exclamationmark"
            case .important: return "star.fill"
            case .reminder: return "bell"
            case .general: return "envelope"
            }
        }

        var color: String {
            switch self {
            case .meeting: return "#FF9500"
            case .deadline: return "#FF3B30"
            case .important: return "#FFCC00"
            case .reminder: return "#007AFF"
            case .general: return "#8E8E93"
            }
        }
    }
}

// MARK: - 统计数据

struct TimeCapsuleStatistics {
    let totalEmails: Int
    let unreadEmails: Int
    let starredEmails: Int
    let emailsWithAttachments: Int
    let categoryDistribution: [String: Int]
    let topSenders: [(String, Int)]
    let dailyDistribution: [Date: Int]
}
