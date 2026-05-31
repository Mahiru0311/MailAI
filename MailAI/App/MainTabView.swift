import SwiftUI

struct MainTabView: View {
    @State private var selectedTab: TabItem = .mailbox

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
