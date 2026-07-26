import SwiftUI
import UIKit

// MARK: - 深色模式主题管理器

@MainActor
class DarkModeTheme: ObservableObject {
    static let shared = DarkModeTheme()

    /// UserDefaults 持久化键
    private static let storageKey = "appThemeMode"

    enum ThemeMode: String, CaseIterable {
        case system = "system"
        case light = "light"
        case dark = "dark"

        var displayName: String {
            switch self {
            case .system: return "跟随系统"
            case .light: return "浅色模式"
            case .dark: return "深色模式"
            }
        }

        var icon: String {
            switch self {
            case .system: return "circle.lefthalf.filled"
            case .light: return "sun.max"
            case .dark: return "moon"
            }
        }
    }

    /// 当前主题模式
    /// 注意：使用 @Published + didSet 手动持久化，
    /// 不能用 @AppStorage —— @AppStorage 放在 ObservableObject 中不会触发 objectWillChange，主题切换不会实时生效。
    @Published var currentMode: ThemeMode {
        didSet {
            UserDefaults.standard.set(currentMode.rawValue, forKey: Self.storageKey)
        }
    }

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey)
        currentMode = stored.flatMap { ThemeMode(rawValue: $0) } ?? .system
    }

    var colorScheme: ColorScheme? {
        switch currentMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var isDarkMode: Bool {
        switch currentMode {
        case .system: return UITraitCollection.current.userInterfaceStyle == .dark
        case .light: return false
        case .dark: return true
        }
    }
}

// MARK: - 自适应颜色集

struct AdaptiveColors {
    // MARK: 背景色
    static let primaryBackground = Color("PrimaryBackground")
    static let secondaryBackground = Color("SecondaryBackground")
    static let tertiaryBackground = Color("TertiaryBackground")
    static let cardBackground = Color("CardBackground")
    static let elevatedBackground = Color("ElevatedBackground")

    // MARK: 文本色
    static let primaryText = Color("PrimaryText")
    static let secondaryText = Color("SecondaryText")
    static let tertiaryText = Color("TertiaryText")
    static let placeholderText = Color("PlaceholderText")

    // MARK: 分割线
    static let separator = Color("Separator")
    static let border = Color("Border")

    // MARK: 功能色
    static let success = Color("Success")
    static let warning = Color("Warning")
    static let error = Color("Error")
    static let info = Color("Info")

    // MARK: 分类颜色
    static let meetingColor = Color("MeetingColor")
    static let workColor = Color("WorkColor")
    static let personalColor = Color("PersonalColor")
    static let notificationColor = Color("NotificationColor")
}

// MARK: - 颜色扩展（深浅模式适配）

extension Color {
    // MARK: 背景色

    /// 主要背景色
    static var primaryBg: Color {
        Color(.systemBackground)
    }

    /// 次级背景色
    static var secondaryBg: Color {
        Color(.secondarySystemBackground)
    }

    /// 分组背景色
    static var groupedBg: Color {
        Color(.systemGroupedBackground)
    }

    /// 卡片背景色
    static var cardBg: Color {
        Color(.secondarySystemGroupedBackground)
    }

    /// 提升层背景色
    static var elevatedBg: Color {
        Color(.tertiarySystemBackground)
    }

    /// 填充背景色
    static var fillBg: Color {
        Color(.systemFill)
    }

    /// 次级填充背景色
    static var secondaryFillBg: Color {
        Color(.secondarySystemFill)
    }

    // MARK: 文本色

    /// 主要文本色
    static var primaryLabel: Color {
        Color(.label)
    }

    /// 次级文本色
    static var secondaryLabel: Color {
        Color(.secondaryLabel)
    }

    /// 第三级文本色
    static var tertiaryLabel: Color {
        Color(.tertiaryLabel)
    }

    /// 占位符文本色
    static var placeholderLabel: Color {
        Color(.placeholderText)
    }

    // MARK: 分隔符

    /// 分隔线颜色
    static var separatorColor: Color {
        Color(.separator)
    }

    /// 不透明分隔线
    static var opaqueSeparator: Color {
        Color(.opaqueSeparator)
    }

    // MARK: 功能色

    /// 成功色
    static var successColor: Color {
        Color(light: Color(hex: "#34C759"), dark: Color(hex: "#30D158"))
    }

    /// 警告色
    static var warningColor: Color {
        Color(light: Color(hex: "#FF9500"), dark: Color(hex: "#FFD60A"))
    }

    /// 错误色
    static var errorColor: Color {
        Color(light: Color(hex: "#FF3B30"), dark: Color(hex: "#FF453A"))
    }

    /// 信息色
    static var infoColor: Color {
        Color(light: Color(hex: "#007AFF"), dark: Color(hex: "#0A84FF"))
    }

    // MARK: 分类颜色

    /// 会议分类颜色
    static var meetingColor: Color {
        Color(light: Color(hex: "#FF9500"), dark: Color(hex: "#FF9F0A"))
    }

    /// 工作分类颜色
    static var workColor: Color {
        Color(light: Color(hex: "#AF52DE"), dark: Color(hex: "#BF5AF2"))
    }

    /// 个人分类颜色
    static var personalColor: Color {
        Color(light: Color(hex: "#34C759"), dark: Color(hex: "#30D158"))
    }

    /// 通知分类颜色
    static var notificationColor: Color {
        Color(light: Color(hex: "#007AFF"), dark: Color(hex: "#0A84FF"))
    }

    /// 一般分类颜色
    static var generalColor: Color {
        Color(light: Color(hex: "#8E8E93"), dark: Color(hex: "#98989D"))
    }

    // MARK: 优先级颜色

    /// 高优先级颜色
    static var highPriorityColor: Color {
        Color(light: Color(hex: "#FF3B30"), dark: Color(hex: "#FF453A"))
    }

    /// 中优先级颜色
    static var mediumPriorityColor: Color {
        Color(light: Color(hex: "#FF9500"), dark: Color(hex: "#FFD60A"))
    }

    /// 低优先级颜色
    static var lowPriorityColor: Color {
        Color(light: Color(hex: "#8E8E93"), dark: Color(hex: "#98989D"))
    }

    // MARK: UI 元素颜色

    /// 强调色
    static var accent: Color {
        Color.accentColor
    }

    /// 次级强调色
    static var secondaryAccent: Color {
        Color(light: Color(hex: "#007AFF"), dark: Color(hex: "#0A84FF"))
    }

    /// 链接颜色
    static var linkColor: Color {
        Color(light: Color(hex: "#007AFF"), dark: Color(hex: "#0A84FF"))
    }

    /// 背景色遮罩
    static var backgroundOverlay: Color {
        Color.black.opacity(0.4)
    }

    // MARK: 邮件相关颜色

    /// 未读邮件标记色
    static var unreadBadge: Color {
        Color(hex: "#007AFF")
    }

    /// 星标颜色
    static var starredColor: Color {
        Color(light: Color(hex: "#FFD60A"), dark: Color(hex: "#FFD60A"))
    }

    /// 附件图标颜色
    static var attachmentIcon: Color {
        Color(light: Color(hex: "#8E8E93"), dark: Color(hex: "#98989D"))
    }

    /// 发送者颜色列表（用于头像背景）
    static let senderColors: [Color] = [
        Color(hex: "#FF6B6B"),
        Color(hex: "#4ECDC4"),
        Color(hex: "#45B7D1"),
        Color(hex: "#96CEB4"),
        Color(hex: "#FFEAA7"),
        Color(hex: "#DDA0DD"),
        Color(hex: "#98D8C8"),
        Color(hex: "#F7DC6F"),
        Color(hex: "#BB8FCE"),
        Color(hex: "#85C1E9")
    ]

    /// 根据字符串获取发送者颜色
    static func senderColor(for string: String) -> Color {
        let hash = abs(string.hashValue)
        let index = hash % senderColors.count
        return senderColors[index]
    }

    // MARK: 渐变

    /// 主渐变色
    static var primaryGradient: LinearGradient {
        LinearGradient(
            colors: [Color.accentColor, Color.accentColor.opacity(0.7)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 会议分类渐变
    static var meetingGradient: LinearGradient {
        LinearGradient(
            colors: [meetingColor, meetingColor.opacity(0.7)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 时间胶囊渐变
    static var timeCapsuleGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: "#FF9500"), Color(hex: "#FF6B00")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 翻译渐变
    static var translationGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: "#AF52DE"), Color(hex: "#8B5CF6")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: 辅助方法

    /// 创建支持深色模式的颜色
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traitCollection in
            switch traitCollection.userInterfaceStyle {
            case .dark:
                return UIColor(dark)
            default:
                return UIColor(light)
            }
        })
    }
}

// MARK: - 视图扩展：深色模式条件修饰符

extension View {
    /// 深色模式时应用样式
    @ViewBuilder
    func darkModeOnly<Content: View>(@ViewBuilder transform: (Self) -> Content) -> some View {
        if DarkModeTheme.shared.isDarkMode {
            transform(self)
        } else {
            self
        }
    }

    /// 浅色模式时应用样式
    @ViewBuilder
    func lightModeOnly<Content: View>(@ViewBuilder transform: (Self) -> Content) -> some View {
        if !DarkModeTheme.shared.isDarkMode {
            transform(self)
        } else {
            self
        }
    }

    /// 根据深色模式应用不同样式
    @ViewBuilder
    func darkModeAdapt<Dark: View, Light: View>(
        @ViewBuilder dark: (Self) -> Dark,
        @ViewBuilder light: (Self) -> Light
    ) -> some View {
        if DarkModeTheme.shared.isDarkMode {
            dark(self)
        } else {
            light(self)
        }
    }

    /// 深色模式时添加阴影
    func darkModeShadow(radius: CGFloat = 10, x: CGFloat = 0, y: CGFloat = 4) -> some View {
        self.shadow(
            color: DarkModeTheme.shared.isDarkMode
                ? Color.black.opacity(0.3)
                : Color.black.opacity(0.1),
            radius: radius,
            x: x,
            y: y
        )
    }

    /// 深色模式时调整背景对比度
    func darkModeContrast(isLight: Bool = false) -> some View {
        self.modifier(DarkModeContrastModifier(isLightBackground: isLight))
    }
}

// MARK: - 深色模式对比度修饰器

struct DarkModeContrastModifier: ViewModifier {
    let isLightBackground: Bool

    func body(content: Content) -> some View {
        if DarkModeTheme.shared.isDarkMode {
            if isLightBackground {
                content
                    .colorScheme(.light)
            } else {
                content
            }
        } else {
            content
        }
    }
}

// MARK: - 主题预览

#Preview("Light Mode") {
    ThemePreviewContent()
        .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    ThemePreviewContent()
        .preferredColorScheme(.dark)
}

struct ThemePreviewContent: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 背景色
                VStack(alignment: .leading, spacing: 8) {
                    Text("背景色")
                        .font(.headline)
                    HStack(spacing: 12) {
                        ColorBox(color: .primaryBg, name: "Primary")
                        ColorBox(color: .secondaryBg, name: "Secondary")
                        ColorBox(color: .groupedBg, name: "Grouped")
                        ColorBox(color: .cardBg, name: "Card")
                    }
                }

                // 文本色
                VStack(alignment: .leading, spacing: 8) {
                    Text("文本色")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("主要文本")
                            .foregroundStyle(Color.primaryLabel)
                        Text("次级文本")
                            .foregroundStyle(Color.secondaryLabel)
                        Text("第三级文本")
                            .foregroundStyle(Color.tertiaryLabel)
                    }
                    .padding()
                    .background(Color.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                // 功能色
                VStack(alignment: .leading, spacing: 8) {
                    Text("功能色")
                        .font(.headline)
                    HStack(spacing: 12) {
                        ColorBox(color: .successColor, name: "Success")
                        ColorBox(color: .warningColor, name: "Warning")
                        ColorBox(color: .errorColor, name: "Error")
                        ColorBox(color: .infoColor, name: "Info")
                    }
                }

                // 分类颜色
                VStack(alignment: .leading, spacing: 8) {
                    Text("分类颜色")
                        .font(.headline)
                    HStack(spacing: 12) {
                        ColorBox(color: .meetingColor, name: "会议")
                        ColorBox(color: .workColor, name: "工作")
                        ColorBox(color: .personalColor, name: "个人")
                        ColorBox(color: .notificationColor, name: "通知")
                    }
                }

                // 优先级颜色
                VStack(alignment: .leading, spacing: 8) {
                    Text("优先级")
                        .font(.headline)
                    HStack(spacing: 12) {
                        ColorBox(color: .highPriorityColor, name: "高")
                        ColorBox(color: .mediumPriorityColor, name: "中")
                        ColorBox(color: .lowPriorityColor, name: "低")
                    }
                }

                // 渐变预览
                VStack(alignment: .leading, spacing: 8) {
                    Text("渐变")
                        .font(.headline)
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primaryGradient)
                            .frame(width: 80, height: 40)
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.timeCapsuleGradient)
                            .frame(width: 80, height: 40)
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.translationGradient)
                            .frame(width: 80, height: 40)
                    }
                }
            }
            .padding()
        }
    }
}

struct ColorBox: View {
    let color: Color
    let name: String

    var body: some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 8)
                .fill(color)
                .frame(width: 60, height: 40)
            Text(name)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}
