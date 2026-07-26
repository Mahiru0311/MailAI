import Foundation
import SwiftUI
import SwiftData
import WidgetKit

// MARK: - Widget 数据管理器

/// 负责将主应用数据写入 App Groups，供 Widget 小组件读取
@MainActor
class WidgetDataManager: ObservableObject {
    static let shared = WidgetDataManager()

    private let suiteName = "group.com.mailai.app"
    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    // MARK: - 更新 Widget 数据

    /// 更新邮件小组件数据
    func updateWidgetEmails(_ emails: [Email]) {
        let recentEmails = emails.prefix(5).map { email in
            MailWidgetEmailData(
                id: email.id,
                sender: email.senderName,
                subject: email.subject,
                snippet: email.snippet.isEmpty ? String(email.body.prefix(50)) : email.snippet,
                timeAgo: email.date.relativeFormatted,
                hasAttachment: email.hasAttachments
            )
        }

        if let data = try? JSONEncoder().encode(Array(recentEmails)) {
            sharedDefaults?.set(data, forKey: "widget_emails")
        }
    }

    /// 更新未读邮件数
    func updateUnreadCount(_ count: Int) {
        sharedDefaults?.set(count, forKey: "widget_unread_count")
    }

    /// 更新待办事项数
    func updatePendingTodos(_ count: Int) {
        sharedDefaults?.set(count, forKey: "widget_pending_todos")
    }

    /// 刷新所有 Widget 数据
    func refreshAllWidgets() {
        // 通知所有 Widget 刷新
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 刷新指定 Widget
    func refreshWidget(kind: String) {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}

// MARK: - Widget 数据模型

struct MailWidgetEmailData: Codable {
    let id: String
    let sender: String
    let subject: String
    let snippet: String
    let timeAgo: String
    let hasAttachment: Bool
}

// MARK: - App Groups 配置辅助

extension WidgetDataManager {
    /// 检查 App Groups 是否可用
    var isAppGroupsAvailable: Bool {
        sharedDefaults != nil
    }

    /// 清除所有 Widget 数据
    func clearAllData() {
        sharedDefaults?.removeObject(forKey: "widget_emails")
        sharedDefaults?.removeObject(forKey: "widget_unread_count")
        sharedDefaults?.removeObject(forKey: "widget_pending_todos")
    }
}

// MARK: - Widget 刷新辅助视图

/// 在后台自动刷新 Widget 的视图修饰器
struct WidgetRefreshModifier: ViewModifier {
    let emails: [Email]
    let pendingTodos: Int
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear {
                syncToWidget(reloadTimelines: true)
            }
            .onChange(of: emails.count) { _, _ in
                syncToWidget(reloadTimelines: false)
            }
            // 仅靠邮件数量变化会漏掉已读状态/待办完成的变化，退后台时全量刷新一次
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    syncToWidget(reloadTimelines: true)
                }
            }
    }

    private func syncToWidget(reloadTimelines: Bool) {
        Task { @MainActor in
            let manager = WidgetDataManager.shared
            manager.updateWidgetEmails(emails)
            manager.updateUnreadCount(emails.filter { !$0.isRead }.count)
            manager.updatePendingTodos(pendingTodos)
            if reloadTimelines {
                manager.refreshAllWidgets()
            }
        }
    }
}

extension View {
    func refreshWidgetData(emails: [Email], pendingTodos: Int) -> some View {
        modifier(WidgetRefreshModifier(emails: emails, pendingTodos: pendingTodos))
    }
}
