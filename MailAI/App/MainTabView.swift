import SwiftUI
import SwiftData

struct MainTabView: View {
    @State private var selectedTab: TabItem = .mailbox
    @ObservedObject private var globalState = GlobalState.shared
    // 供桌面小组件使用的数据（写入 App Group）
    @Query(sort: \Email.date, order: .reverse) private var allEmails: [Email]
    @Query private var todos: [TodoItem]

    var body: some View {
        TabView(selection: $selectedTab) {
            MailboxView()
                .tabItem {
                    Label("邮件", systemImage: "envelope")
                }
                .tag(TabItem.mailbox)

            TodoListView()
                .tabItem {
                    Label("待办", systemImage: "checklist")
                }
                .tag(TabItem.todo)

            TimeCapsuleView()
                .tabItem {
                    Label("时间胶囊", systemImage: "clock.badge")
                }
                .tag(TabItem.timeCapsule)

            TranslationListView()
                .tabItem {
                    Label("翻译", systemImage: "character.bubble")
                }
                .tag(TabItem.translation)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gear")
                }
                .tag(TabItem.settings)
        }
        .tint(Color.accentColor)
        .onChange(of: globalState.pendingTab) { _, newValue in
            // 消费小组件深链的跳转请求
            if let tab = newValue {
                selectedTab = tab
                globalState.pendingTab = nil
            }
        }
        .onAppear {
            // 冷启动时深链可能在 MainTabView 挂载前就已写入，挂载时补消费一次
            if let tab = globalState.pendingTab {
                selectedTab = tab
                globalState.pendingTab = nil
            }
        }
        // 把收件箱邮件/未读数/待办数同步给桌面小组件（modifier 内部截取前5封）
        .refreshWidgetData(
            emails: allEmails.filter { $0.folder == .inbox },
            pendingTodos: todos.filter { !$0.isCompleted }.count
        )
    }
}

enum TabItem: Hashable {
    case mailbox
    case todo
    case timeCapsule
    case translation
    case settings
}

#Preview {
    MainTabView()
}
