import Foundation
import SwiftUI

// MARK: - Color 扩展

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    // MARK: - 深色模式自适应颜色

    /// 邮件应用主题色
    static let mailPrimary = Color("AccentColor")
    /// 待办事项主题色
    static let todoPrimary = Color(hex: "#34C759")
    /// 时间胶囊主题色
    static let timeCapsulePrimary = Color(hex: "#FF9500")
    /// 翻译主题色
    static let translationPrimary = Color(hex: "#AF52DE")
    /// 高优先级颜色
    static let highPriority = Color(hex: "#FF3B30")
    /// 中优先级颜色
    static let mediumPriority = Color(hex: "#007AFF")
    /// 低优先级颜色
    static let lowPriority = Color(hex: "#8E8E93")

    /// 自适应背景色
    static var adaptiveBackground: Color {
        Color(.systemBackground)
    }

    /// 自适应次级背景色
    static var adaptiveSecondaryBackground: Color {
        Color(.secondarySystemBackground)
    }

    /// 自适应分组背景色
    static var adaptiveGroupedBackground: Color {
        Color(.systemGroupedBackground)
    }
}

// MARK: - Date 扩展

extension Date {
    /// 相对时间格式化（如"刚刚"、"5分钟前"、"昨天"等）
    var relativeFormatted: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: self, relativeTo: Date())
    }

    /// 邮件列表中显示的真实接收时间
    var mailboxDisplayFormatted: String {
        let formatter = DateFormatter()
        formatter.locale = Locale.autoupdatingCurrent

        if isToday {
            formatter.dateFormat = "HH:mm"
        } else if Calendar.current.isDate(self, equalTo: Date(), toGranularity: .year) {
            formatter.dateFormat = "MM-dd HH:mm"
        } else {
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
        }

        return formatter.string(from: self)
    }

    /// 判断是否为今天
    var isToday: Bool {
        Calendar.current.isDateInToday(self)
    }

    /// 判断是否为昨天
    var isYesterday: Bool {
        Calendar.current.isDateInYesterday(self)
    }

    /// 判断是否为本周
    var isThisWeek: Bool {
        Calendar.current.isDate(self, equalTo: Date(), toGranularity: .weekOfYear)
    }

    /// 格式化日期
    func formatted(date: DateFormatter.Style, time: DateFormatter.Style) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = date
        formatter.timeStyle = time
        return formatter.string(from: self)
    }

    /// 获取日期的开始时间
    var startOfDay: Date {
        Calendar.current.startOfDay(for: self)
    }

    /// 获取日期的结束时间
    var endOfDay: Date {
        var components = DateComponents()
        components.day = 1
        components.second = -1
        return Calendar.current.date(byAdding: components, to: startOfDay) ?? self
    }

    /// 添加天数
    func addingDays(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }

    /// 获取星期几
    var weekday: Int {
        Calendar.current.component(.weekday, from: self)
    }
}

// MARK: - String 扩展

extension String {
    /// 截取字符串
    func truncated(to length: Int, trailing: String = "...") -> String {
        if self.count > length {
            return String(self.prefix(length)) + trailing
        }
        return self
    }

    /// 判断是否包含指定字符串（不区分大小写）
    func containsCaseInsensitive(_ string: String) -> Bool {
        self.localizedCaseInsensitiveContains(string)
    }

    /// 移除 HTML 标签
    var strippingHTML: String {
        replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    /// 去除首尾空白
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 判断是否为有效的邮箱格式
    var isValidEmail: Bool {
        let emailRegex = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        let emailPredicate = NSPredicate(format: "SELF MATCHES %@", emailRegex)
        return emailPredicate.evaluate(with: self)
    }

    /// 判断是否为有效的 URL
    var isValidURL: Bool {
        guard let url = URL(string: self) else { return false }
        return url.scheme != nil && url.host != nil
    }

    /// 转为 URL（如果有效）
    var asURL: URL? {
        URL(string: self)
    }
}

// MARK: - Array 扩展

extension Array {
    /// 安全获取元素（越界返回 nil）
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }

    /// 按指定数量分块
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

// MARK: - Optional 扩展

extension Optional where Wrapped == String {
    /// 判断字符串是否为空或 nil
    var isNilOrEmpty: Bool {
        self?.isEmpty ?? true
    }

    /// 判断字符串是否有内容
    var hasContent: Bool {
        !isNilOrEmpty
    }
}

// MARK: - View 扩展

extension View {
    /// 添加加载状态遮罩
    func loading(_ isLoading: Bool, message: String = "加载中...") -> some View {
        self.overlay {
            if isLoading {
                ZStack {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(.white)
                        Text(message)
                            .font(.subheadline)
                            .foregroundColor(.white)
                    }
                    .padding(24)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    /// 添加错误提示
    func errorAlert(error: Binding<Error?>, buttonTitle: String = "确定") -> some View {
        self.alert(
            "错误",
            isPresented: .init(
                get: { error.wrappedValue != nil },
                set: { if !$0 { error.wrappedValue = nil } }
            )
        ) {
            Button(buttonTitle) {
                error.wrappedValue = nil
            }
        } message: {
            Text(error.wrappedValue?.localizedDescription ?? "")
        }
    }

    /// 条件应用修饰符
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }

    /// 隐藏键盘
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - URL 扩展

extension URL {
    /// 从 URL 获取查询参数
    func queryParameters() -> [String: String] {
        guard let components = URLComponents(url: self, resolvingAgainstBaseURL: true),
              let queryItems = components.queryItems else {
            return [:]
        }
        return queryItems.reduce(into: [String: String]()) { result, item in
            result[item.name] = item.value
        }
    }
}

// MARK: - Data 扩展

extension Data {
    /// 转为十六进制字符串
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    /// 判断是否为有效的 JSON
    var isValidJSON: Bool {
        do {
            _ = try JSONSerialization.jsonObject(with: self)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Decimal 扩展

extension Decimal {
    /// 保留指定小数位
    func rounded(to places: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, places, .plain)
        return result
    }
}

// MARK: - Double 扩展

extension Double {
    /// 转为百分比字符串
    var percentageString: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: self / 100)) ?? "\(self)%"
    }

    /// 字节大小格式化
    var formattedByteCount: String {
        ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file)
    }
}

// MARK: - Int 扩展

extension Int {
    /// 字节大小格式化
    var formattedByteCount: String {
        Double(self).formattedByteCount
    }
}
