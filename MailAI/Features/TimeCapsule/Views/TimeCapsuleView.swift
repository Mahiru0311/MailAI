import SwiftUI
import SwiftData
import Charts

struct TimeCapsuleView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var emails: [Email]
    @StateObject private var viewModel = TimeCapsuleViewModel()
    @State private var selectedRange: TimeCapsuleRange = .week
    @State private var selectedDate: Date = Date()
    @State private var customStartDate: Date?
    @State private var customEndDate: Date?

    var filteredEmails: [Email] {
        let startDate: Date
        var endDate = Date()

        switch selectedRange {
        case .week:
            startDate = Calendar.current.date(byAdding: .day, value: -7, to: endDate) ?? endDate
        case .month:
            startDate = Calendar.current.date(byAdding: .day, value: -30, to: endDate) ?? endDate
        case .custom:
            guard let customStart = customStartDate else { return [] }
            startDate = customStart
            // 自定义范围要尊重用户选择的结束日期（取当天末尾）
            if let customEnd = customEndDate {
                endDate = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: customEnd)) ?? customEnd
            }
        }

        return emails.filter { $0.date >= startDate && $0.date <= endDate }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // 时间范围选择器
                    TimeRangePicker(
                        selectedRange: $selectedRange,
                        customStartDate: $customStartDate,
                        customEndDate: $customEndDate
                    )

                    // 统计概览
                    StatisticsCard(emails: filteredEmails)

                    // 活动趋势图
                    ActivityChart(emails: filteredEmails)

                    // AI 摘要卡片
                    if !filteredEmails.isEmpty {
                        AISummarySection(emails: filteredEmails, viewModel: viewModel)
                    }

                    // 关键事件时间线
                    KeyEventsTimeline(emails: filteredEmails)

                    // 分类统计
                    CategoryBreakdown(emails: filteredEmails)
                }
                .padding()
            }
            .navigationTitle("时间胶囊")
            .refreshable {
                await viewModel.refresh()
            }
        }
    }
}

// MARK: - 时间范围选择器

struct TimeRangePicker: View {
    @Binding var selectedRange: TimeCapsuleRange
    @Binding var customStartDate: Date?
    @Binding var customEndDate: Date?

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(TimeCapsuleRange.allCases, id: \.self) { range in
                    RangeButton(
                        title: range.displayName,
                        isSelected: selectedRange == range
                    ) {
                        withAnimation {
                            selectedRange = range
                        }
                    }
                }
            }

            if selectedRange == .custom {
                HStack {
                    DatePicker("开始", selection: Binding(
                        get: { customStartDate ?? Date().addingTimeInterval(-7 * 86400) },
                        set: { customStartDate = $0 }
                    ), displayedComponents: .date)

                    Text("至")
                        .foregroundColor(.secondary)

                    DatePicker("结束", selection: Binding(
                        get: { customEndDate ?? Date() },
                        set: { customEndDate = $0 }
                    ), displayedComponents: .date)
                }
                .padding(.top, 8)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct RangeButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(isSelected ? .semibold : .regular)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(isSelected ? Color.accentColor : Color(.tertiarySystemBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 统计概览卡片

struct StatisticsCard: View {
    let emails: [Email]

    var unreadCount: Int {
        emails.filter { !$0.isRead }.count
    }

    var starredCount: Int {
        emails.filter { $0.isStarred }.count
    }

    var attachmentCount: Int {
        emails.filter { $0.hasAttachments }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("统计概览")
                .font(.headline)

            HStack(spacing: 16) {
                StatItem(
                    value: "\(emails.count)",
                    label: "邮件总数",
                    icon: "envelope",
                    color: .blue
                )

                StatItem(
                    value: "\(unreadCount)",
                    label: "未读邮件",
                    icon: "envelope.badge",
                    color: .red
                )

                StatItem(
                    value: "\(starredCount)",
                    label: "星标邮件",
                    icon: "star",
                    color: .yellow
                )

                StatItem(
                    value: "\(attachmentCount)",
                    label: "附件",
                    icon: "paperclip",
                    color: .purple
                )
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct StatItem: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)

            Text(value)
                .font(.title2)
                .fontWeight(.bold)

            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 活动趋势图

struct ActivityChart: View {
    let emails: [Email]

    var chartData: [DailyEmailCount] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: emails) { email in
            calendar.startOfDay(for: email.date)
        }

        return grouped.map { DailyEmailCount(date: $0.key, count: $0.value.count) }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("邮件活动趋势")
                .font(.headline)

            if #available(iOS 17.0, *) {
                Chart(chartData) { item in
                    BarMark(
                        x: .value("日期", item.date, unit: .day),
                        y: .value("数量", item.count)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                }
                .frame(height: 180)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { value in
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                Text(date.formatted(.dateTime.weekday(.narrow)))
                            }
                        }
                    }
                }
            } else {
                // Fallback for older iOS
                Text("需要 iOS 17 或更高版本")
                    .foregroundColor(.secondary)
                    .frame(height: 180)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct DailyEmailCount: Identifiable {
    let id = UUID()
    let date: Date
    let count: Int
}

// MARK: - AI 摘要部分

struct AISummarySection: View {
    let emails: [Email]
    @ObservedObject var viewModel: TimeCapsuleViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundColor(Color(hex: "#FF9500"))
                Text("AI 周报摘要")
                    .font(.headline)

                Spacer()

                Button(action: generateSummary) {
                    if viewModel.isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(viewModel.isLoading)
            }

            if let summary = viewModel.summary {
                Text(summary)
                    .font(.subheadline)
                    .foregroundColor(.primary)
            } else if let error = viewModel.error {
                Text("摘要生成失败：\(error.localizedDescription)")
                    .font(.subheadline)
                    .foregroundColor(.red)
            } else {
                Text("点击刷新按钮生成摘要")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color(hex: "#FF9500").opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func generateSummary() {
        // 真实调用 AI 摘要（配置 OpenAI 时走 API，否则走本地 TextRank）
        Task {
            await viewModel.generateSummary(for: emails)
        }
    }
}

// MARK: - 关键事件时间线

struct KeyEventsTimeline: View {
    let emails: [Email]

    var importantEmails: [Email] {
        emails.filter { $0.isStarred || $0.labels.contains("重要") }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("关键事件")
                .font(.headline)

            if importantEmails.isEmpty {
                Text("暂无关键事件")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding()
            } else {
                ForEach(importantEmails.prefix(5), id: \.id) { email in
                    TimelineItem(email: email)
                    if email.id != importantEmails.prefix(5).last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct TimelineItem: View {
    let email: Email

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // 时间线点
            VStack {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 10, height: 10)
                Rectangle()
                    .fill(Color.accentColor.opacity(0.3))
                    .frame(width: 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(email.date.relativeFormatted)
                    .font(.caption)
                    .foregroundColor(.secondary)

                Text(email.subject)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(2)

                Text("来自: \(email.senderName)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - 分类统计

struct CategoryBreakdown: View {
    let emails: [Email]

    var categoryStats: [CategoryStat] {
        let grouped = Dictionary(grouping: emails) { email -> String in
            if email.labels.isEmpty {
                return "一般"
            }
            return email.labels.first ?? "一般"
        }

        return grouped.map { CategoryStat(category: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("邮件分类")
                .font(.headline)

            ForEach(categoryStats.prefix(5)) { stat in
                HStack {
                    Text(stat.category)
                        .font(.subheadline)

                    Spacer()

                    Text("\(stat.count)")
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    Text("\(Int(Double(stat.count) / Double(max(emails.count, 1)) * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }

                GeometryReader { geometry in
                    let progress = CGFloat(stat.count) / CGFloat(max(emails.count, 1))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor)
                        .frame(width: geometry.size.width * progress)
                }
                .frame(height: 8)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct CategoryStat: Identifiable {
    let id = UUID()
    let category: String
    let count: Int
}

#Preview {
    TimeCapsuleView()
}
