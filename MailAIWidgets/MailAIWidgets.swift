import WidgetKit
import SwiftUI

// MARK: - Widget 入口

@main
struct MailAIWidgetBundle: WidgetBundle {
    var body: some Widget {
        MailAIWidget()
    }
}

// MARK: - Widget 定义

struct MailAIWidget: Widget {
    let kind: String = "MailAIWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MailAIProvider()) { entry in
            MailAIWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("MailAI 小组件")
        .description("快速查看未读邮件和待办事项")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 时间线数据提供者

struct MailAIProvider: TimelineProvider {
    func placeholder(in context: Context) -> MailAIEntry {
        MailAIEntry(date: Date(), emails: MailWidgetData.sampleEmails, unreadCount: 5, pendingTodos: 3)
    }

    func getSnapshot(in context: Context, completion: @escaping (MailAIEntry) -> Void) {
        let entry = MailAIEntry(
            date: Date(),
            emails: loadRecentEmails(),
            unreadCount: loadUnreadCount(),
            pendingTodos: loadPendingTodos()
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MailAIEntry>) -> Void) {
        let currentDate = Date()
        let entry = MailAIEntry(
            date: currentDate,
            emails: loadRecentEmails(),
            unreadCount: loadUnreadCount(),
            pendingTodos: loadPendingTodos()
        )

        // 每15分钟刷新一次
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: currentDate)!
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }

    // MARK: - 从 App Groups 加载数据

    private func loadRecentEmails() -> [MailWidgetEmail] {
        guard let sharedDefaults = UserDefaults(suiteName: "group.com.mailai.app"),
              let data = sharedDefaults.data(forKey: "widget_emails"),
              let emails = try? JSONDecoder().decode([MailWidgetEmail].self, from: data) else {
            return MailWidgetData.sampleEmails
        }
        return Array(emails.prefix(5))
    }

    private func loadUnreadCount() -> Int {
        guard let sharedDefaults = UserDefaults(suiteName: "group.com.mailai.app") else {
            return 3
        }
        return sharedDefaults.integer(forKey: "widget_unread_count")
    }

    private func loadPendingTodos() -> Int {
        guard let sharedDefaults = UserDefaults(suiteName: "group.com.mailai.app") else {
            return 2
        }
        return sharedDefaults.integer(forKey: "widget_pending_todos")
    }
}

// MARK: - Widget 数据条目

struct MailAIEntry: TimelineEntry {
    let date: Date
    let emails: [MailWidgetEmail]
    let unreadCount: Int
    let pendingTodos: Int
}

// MARK: - Widget 视图

struct MailAIWidgetEntryView: View {
    var entry: MailAIEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - 小尺寸组件

struct SmallWidgetView: View {
    let entry: MailAIEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 顶部：图标 + 未读数
            HStack {
                Image(systemName: "envelope.badge.shield.half.filled")
                    .font(.title2)
                    .foregroundColor(.blue)

                Spacer()

                if entry.unreadCount > 0 {
                    Text("\(entry.unreadCount)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red)
                        .clipShape(Capsule())
                }
            }

            Spacer()

            // 中部：待办数
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "checklist")
                        .font(.caption)
                        .foregroundColor(.green)
                    Text("\(entry.pendingTodos) 个待办")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Text("封未读邮件")
                    .font(.headline)
                    .fontWeight(.bold)
            }

            Spacer()

            // 底部：快捷操作
            HStack {
                Link(destination: URL(string: "mailai://inbox")!) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                        .foregroundColor(.blue)
                }

                Spacer()

                Text(entry.date.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
    }
}

// MARK: - 中尺寸组件

struct MediumWidgetView: View {
    let entry: MailAIEntry

    var body: some View {
        HStack(spacing: 0) {
            // 左侧：统计信息
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .font(.title)
                        .foregroundColor(.blue)
                    Text("MailAI")
                        .font(.headline)
                        .fontWeight(.bold)
                }

                Spacer()

                VStack(alignment: .leading, spacing: 6) {
                    StatRow(icon: "envelope.badge", value: "\(entry.unreadCount)", label: "封未读", color: .red)
                    StatRow(icon: "checklist", value: "\(entry.pendingTodos)", label: "个待办", color: .green)
                }

                Spacer()

                HStack {
                    Link(destination: URL(string: "mailai://compose")!) {
                        Label("写信", systemImage: "square.and.pencil")
                            .font(.caption)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()

            // 分隔线
            Divider()
                .padding(.vertical, 8)

            // 右侧：最近邮件
            VStack(alignment: .leading, spacing: 6) {
                Text("最近邮件")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fontWeight(.medium)

                ForEach(entry.emails.prefix(3)) { email in
                    Link(destination: URL(string: "mailai://email/\(email.id)")!) {
                        EmailRowWidget(email: email)
                    }
                }

                if entry.emails.isEmpty {
                    Text("暂无邮件")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing)
        }
    }
}

struct StatRow: View {
    let icon: String
    let value: String
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(color)
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

struct EmailRowWidget: View {
    let email: MailWidgetEmail

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(email.sender)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(.primary)
                .lineLimit(1)

            Text(email.subject)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - 大尺寸组件

struct LargeWidgetView: View {
    let entry: MailAIEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 头部
            HStack {
                Image(systemName: "envelope.badge.shield.half.filled")
                    .font(.title2)
                    .foregroundColor(.blue)

                Text("MailAI")
                    .font(.headline)
                    .fontWeight(.bold)

                Spacer()

                // 统计徽章
                HStack(spacing: 8) {
                    if entry.unreadCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "envelope.badge")
                                .font(.caption2)
                            Text("\(entry.unreadCount)")
                                .font(.caption2)
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red)
                        .clipShape(Capsule())
                    }

                    if entry.pendingTodos > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "checklist")
                                .font(.caption2)
                            Text("\(entry.pendingTodos)")
                                .font(.caption2)
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            // 邮件列表
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("最近邮件")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fontWeight(.medium)
                    Spacer()
                    Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)
                .padding(.vertical, 6)

                ForEach(entry.emails.prefix(5)) { email in
                    Link(destination: URL(string: "mailai://email/\(email.id)")!) {
                        LargeEmailRow(email: email)
                    }
                    if email.id != entry.emails.prefix(5).last?.id {
                        Divider()
                            .padding(.leading, 44)
                    }
                }

                if entry.emails.isEmpty {
                    VStack {
                        Spacer()
                        Text("暂无邮件")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            Spacer()

            // 底部快捷操作
            HStack(spacing: 16) {
                Link(destination: URL(string: "mailai://compose")!) {
                    Label("写信", systemImage: "square.and.pencil")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.blue.opacity(0.15))
                        .foregroundColor(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Link(destination: URL(string: "mailai://inbox")!) {
                    Label("收件箱", systemImage: "tray")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.gray.opacity(0.15))
                        .foregroundColor(.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Link(destination: URL(string: "mailai://todos")!) {
                    Label("待办", systemImage: "checklist")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.green.opacity(0.15))
                        .foregroundColor(.green)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
    }
}

struct LargeEmailRow: View {
    let email: MailWidgetEmail

    var body: some View {
        HStack(spacing: 10) {
            // 发件人头像
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.2))
                    .frame(width: 36, height: 36)

                Text(String(email.sender.prefix(1)))
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.blue)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(email.sender)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text(email.timeAgo)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Text(email.subject)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}

// MARK: - Widget 数据模型

struct MailWidgetEmail: Codable, Identifiable {
    let id: String
    let sender: String
    let subject: String
    let snippet: String
    let timeAgo: String
    let hasAttachment: Bool
}

// MARK: - 示例数据

struct MailWidgetData {
    static let sampleEmails: [MailWidgetEmail] = [
        MailWidgetEmail(
            id: "1",
            sender: "张三",
            subject: "项目进度汇报",
            snippet: "本周项目进展顺利...",
            timeAgo: "刚刚",
            hasAttachment: true
        ),
        MailWidgetEmail(
            id: "2",
            sender: "人事部",
            subject: "周一会议通知",
            snippet: "请准时参加周一的...",
            timeAgo: "10分钟前",
            hasAttachment: false
        ),
        MailWidgetEmail(
            id: "3",
            sender: "系统通知",
            subject: "您的账户安全提醒",
            snippet: "我们检测到您的账户...",
            timeAgo: "30分钟前",
            hasAttachment: false
        ),
        MailWidgetEmail(
            id: "4",
            sender: "李四",
            subject: "Re: 周末聚餐安排",
            snippet: "好的，我确认参加...",
            timeAgo: "1小时前",
            hasAttachment: false
        ),
        MailWidgetEmail(
            id: "5",
            sender: "客服团队",
            subject: "您的问题已解决",
            snippet: "感谢您反馈的问题...",
            timeAgo: "2小时前",
            hasAttachment: true
        )
    ]
}

// MARK: - 预览

#Preview(as: .systemSmall) {
    MailAIWidget()
} timeline: {
    MailAIEntry(date: .now, emails: MailWidgetData.sampleEmails, unreadCount: 5, pendingTodos: 3)
}

#Preview(as: .systemMedium) {
    MailAIWidget()
} timeline: {
    MailAIEntry(date: .now, emails: MailWidgetData.sampleEmails, unreadCount: 5, pendingTodos: 3)
}

#Preview(as: .systemLarge) {
    MailAIWidget()
} timeline: {
    MailAIEntry(date: .now, emails: MailWidgetData.sampleEmails, unreadCount: 5, pendingTodos: 3)
}
