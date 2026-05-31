import SwiftUI

// MARK: - 主题设置视图

struct ThemeSettingsView: View {
    @StateObject private var theme = DarkModeTheme.shared
    @State private var selectedAccentColor: AccentColorOption = .blue

    var body: some View {
        List {
            // 外观模式
            Section {
                ForEach(DarkModeTheme.ThemeMode.allCases, id: \.self) { mode in
                    Button {
                        theme.currentMode = mode
                    } label: {
                        HStack {
                            Image(systemName: mode.icon)
                                .font(.title2)
                                .foregroundColor(.accentColor)
                                .frame(width: 32)

                            Text(mode.displayName)
                                .foregroundColor(.primary)

                            Spacer()

                            if theme.currentMode == mode {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            } header: {
                Text("外观")
            } footer: {
                Text("选择应用的显示模式。深色模式可以减少眼睛疲劳并节省电量。")
            }

            // 强调色
            Section {
                ForEach(AccentColorOption.allCases, id: \.self) { option in
                    Button {
                        selectedAccentColor = option
                    } label: {
                        HStack {
                            Circle()
                                .fill(option.color)
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if selectedAccentColor == option {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundColor(.white)
                                    }
                                }

                            Text(option.displayName)
                                .foregroundColor(.primary)

                            Spacer()
                        }
                    }
                }
            } header: {
                Text("强调色")
            } footer: {
                Text("选择强调色将影响整个应用中的按钮、链接等元素的颜色。")
            }

            // 预览
            Section {
                VStack(spacing: 16) {
                    // 邮件卡片预览
                    EmailCardPreview(isDark: theme.isDarkMode)

                    // 分类标签预览
                    HStack(spacing: 8) {
                        CategoryBadge(category: .meeting, isDark: theme.isDarkMode)
                        CategoryBadge(category: .work, isDark: theme.isDarkMode)
                        CategoryBadge(category: .personal, isDark: theme.isDarkMode)
                        CategoryBadge(category: .notification, isDark: theme.isDarkMode)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("预览")
            }
        }
        .navigationTitle("主题设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadAccentColor()
        }
    }

    private func loadAccentColor() {
        if let savedColor = UserDefaults.standard.string(forKey: "accentColorOption"),
           let option = AccentColorOption(rawValue: savedColor) {
            selectedAccentColor = option
        }
    }
}

// MARK: - 强调色选项

enum AccentColorOption: String, CaseIterable {
    case blue = "blue"
    case purple = "purple"
    case pink = "pink"
    case red = "red"
    case orange = "orange"
    case yellow = "yellow"
    case green = "green"
    case teal = "teal"

    var displayName: String {
        switch self {
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .pink: return "粉色"
        case .red: return "红色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .green: return "绿色"
        case .teal: return "青色"
        }
    }

    var color: Color {
        switch self {
        case .blue: return Color(hex: "#007AFF")
        case .purple: return Color(hex: "#AF52DE")
        case .pink: return Color(hex: "#FF2D55")
        case .red: return Color(hex: "#FF3B30")
        case .orange: return Color(hex: "#FF9500")
        case .yellow: return Color(hex: "#FFCC00")
        case .green: return Color(hex: "#34C759")
        case .teal: return Color(hex: "#5AC8FA")
        }
    }
}

// MARK: - 邮件卡片预览

struct EmailCardPreview: View {
    let isDark: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                // 发件人头像
                Circle()
                    .fill(Color(hex: "#4ECDC4"))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text("发")
                            .font(.headline)
                            .foregroundColor(.white)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("发件人名称")
                            .font(.headline)
                        if !isDark {
                            Circle()
                                .fill(Color.blue)
                                .frame(width: 8, height: 8)
                        }
                    }
                    Text("test@example.com")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text("刚刚")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Text("邮件主题示例")
                .font(.subheadline)
                .fontWeight(.medium)

            Text("这是邮件内容的预览文本，显示邮件的简要摘要...")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)

            HStack(spacing: 12) {
                Label("会议", systemImage: "person.3")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.meetingColor.opacity(0.15))
                    .foregroundStyle(Color.meetingColor)
                    .clipShape(Capsule())

                Label("高优先级", systemImage: "exclamationmark.circle")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.highPriorityColor.opacity(0.15))
                    .foregroundStyle(Color.highPriorityColor)
                    .clipShape(Capsule())

                Spacer()

                Image(systemName: "star")
                    .foregroundStyle(Color.starredColor)
            }
        }
        .padding()
        .background(Color.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .darkModeShadow()
    }
}

// MARK: - 分类标签预览

struct CategoryBadge: View {
    let category: EmailCategory
    let isDark: Bool

    var color: Color {
        switch category {
        case .meeting: return .meetingColor
        case .work: return .workColor
        case .personal: return .personalColor
        case .notification: return .notificationColor
        case .general: return .generalColor
        case .shopping: return Color(hex: "#FF2D55")
        case .social: return Color(hex: "#5856D6")
        case .spam: return Color(hex: "#FF3B30")
        }
    }

    var body: some View {
        Label(category.displayName, systemImage: category.icon)
            .font(.caption2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

#Preview {
    NavigationStack {
        ThemeSettingsView()
    }
}
