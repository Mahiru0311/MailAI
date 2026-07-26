import SwiftUI
import SwiftData
import EventKit
import UserNotifications

// MARK: - 智能邮件处理设置视图

struct SmartMailSettingsView: View {
    // 各开关通过 @AppStorage 持久化，避免每次进入页面重置
    @AppStorage("smartMailEnableClassification") private var enableSmartClassification = true
    @AppStorage("smartMailAutoExtractTodos") private var autoExtractTodos = true
    @AppStorage("smartMailAutoAddToCalendar") private var autoAddToCalendar = true
    @AppStorage("smartMailSendNotifications") private var sendNotifications = true
    @AppStorage("smartMailReminderMinutesBefore") private var reminderMinutesBefore = 60
    @AppStorage("smartMailClassifyAdvertisements") private var classifyAdvertisements = true
    @AppStorage("smartMailClassifyWork") private var classifyWork = true
    @AppStorage("smartMailClassifyPersonal") private var classifyPersonal = true

    // 真实系统权限状态（nil 表示尚未查询完成）
    @State private var calendarGranted: Bool?
    @State private var notificationGranted: Bool?

    @State private var showingPermissionAlert = false
    @State private var permissionMessage = ""

    var body: some View {
        NavigationStack {
            List {
                // 功能开关
                Section {
                    Toggle("启用智能分类", isOn: $enableSmartClassification)
                    Toggle("自动提取待办事项", isOn: $autoExtractTodos)
                    Toggle("自动添加到日历", isOn: $autoAddToCalendar)
                    Toggle("发送通知提醒", isOn: $sendNotifications)
                } header: {
                    Text("功能开关")
                } footer: {
                    Text("当前版本不会在后台自动处理邮件，需在邮件详情页手动触发 AI 处理；以上开关为处理时的偏好设置。")
                }

                // 分类选项
                Section("分类设置") {
                    Toggle("识别广告邮件", isOn: $classifyAdvertisements)
                    Toggle("分类工作邮件", isOn: $classifyWork)
                    Toggle("分类生活邮件", isOn: $classifyPersonal)
                }

                // 提醒设置
                Section("提醒设置") {
                    Stepper("提前 \(reminderMinutesBefore) 分钟提醒",
                            value: $reminderMinutesBefore,
                            in: 5...120,
                            step: 5)
                }

                // 权限状态（查询真实系统授权状态）
                Section("权限状态") {
                    PermissionStatusRow(
                        title: "日历权限",
                        icon: "calendar",
                        isGranted: calendarGranted
                    )

                    PermissionStatusRow(
                        title: "通知权限",
                        icon: "bell",
                        isGranted: notificationGranted
                    )
                }

                // 操作按钮
                Section {
                    Button(action: requestPermissions) {
                        Label("请求所需权限", systemImage: "hand.raised")
                    }
                }

                // 说明
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("智能邮件处理功能")
                            .font(.headline)

                        Text("在邮件详情页触发处理后，MailAI 将：")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            Label("识别并分类广告邮件", systemImage: "shield.checkered")
                            Label("提取邮件中的待办事项", systemImage: "checklist")
                            Label("将任务添加到日历", systemImage: "calendar.badge.plus")
                            Label("在截止时间前发送提醒", systemImage: "bell.badge")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("智能处理设置")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await refreshPermissionStatus()
            }
            .alert("权限提示", isPresented: $showingPermissionAlert) {
                Button("确定") { }
            } message: {
                Text(permissionMessage)
            }
        }
    }

    /// 查询真实的系统权限状态
    @MainActor
    private func refreshPermissionStatus() async {
        // 日历权限
        let calendarStatus = EKEventStore.authorizationStatus(for: .event)
        switch calendarStatus {
        case .fullAccess, .writeOnly:
            calendarGranted = true
        default:
            calendarGranted = false
        }

        // 通知权限
        let notificationSettings = await UNUserNotificationCenter.current().notificationSettings()
        switch notificationSettings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            notificationGranted = true
        default:
            notificationGranted = false
        }
    }

    private func requestPermissions() {
        Task {
            var failures: [String] = []

            // 通知权限
            do {
                _ = try await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .badge, .sound])
            } catch {
                failures.append("通知权限请求失败: \(error.localizedDescription)")
            }

            // 日历权限
            do {
                _ = try await EKEventStore().requestFullAccessToEvents()
            } catch {
                failures.append("日历权限请求失败: \(error.localizedDescription)")
            }

            await refreshPermissionStatus()

            permissionMessage = failures.isEmpty
                ? "权限请求已完成，可在上方查看授权结果。如被拒绝，请前往系统设置开启。"
                : failures.joined(separator: "\n")
            showingPermissionAlert = true
        }
    }
}

struct PermissionStatusRow: View {
    let title: String
    let icon: String
    /// nil 表示状态查询中
    let isGranted: Bool?

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(isGranted == true ? .green : .orange)
                .frame(width: 24)

            Text(title)

            Spacer()

            switch isGranted {
            case .some(true):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            case .some(false):
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundColor(.orange)
            case .none:
                ProgressView()
            }
        }
    }
}

// MARK: - 智能处理状态视图

struct SmartProcessingStatusView: View {
    @StateObject private var processor = SmartMailProcessor()
    @State private var result: SmartMailProcessor.ProcessingResult?
    @State private var showingResult = false
    let emailCount: Int
    let emails: [Email]

    var body: some View {
        VStack(spacing: 16) {
            if processor.isProcessing {
                ProcessingView(progress: processor.processingProgress)
            } else if showingResult, let result = result {
                SmartProcessingResultView(result: result)
            } else {
                ReadyView(emailCount: emailCount, onStart: startProcessing)
            }
        }
    }

    private func startProcessing() {
        Task {
            do {
                result = try await processor.processEmails(emails)
                showingResult = true
            } catch {
                print("处理失败: \(error)")
            }
        }
    }
}

struct ProcessingView: View {
    let progress: Double

    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: progress)
                .progressViewStyle(.linear)

            Text("正在处理... \(Int(progress * 100))%")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
    }
}

struct ReadyView: View {
    let emailCount: Int
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("智能邮件处理")
                .font(.title2)
                .fontWeight(.semibold)

            Text("将对 \(emailCount) 封邮件进行智能分类和待办提取")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button(action: onStart) {
                Label("开始处理", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 40)
        }
        .padding()
    }
}

struct SmartProcessingResultView: View {
    let result: SmartMailProcessor.ProcessingResult?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let result = result {
                    Section("处理统计") {
                        StatRow(icon: "envelope.fill", title: "处理邮件", value: "\(result.processedCount)")
                        StatRow(icon: "folder.fill.badge.gearshape", title: "分类邮件", value: "\(result.classifiedEmails.count)")
                        StatRow(icon: "checklist", title: "提取待办", value: "\(result.extractedTodos.count)")
                        StatRow(icon: "calendar.badge.plus", title: "添加日历", value: "\(result.addedToCalendar)")
                        StatRow(icon: "bell.badge", title: "设置提醒", value: "\(result.scheduledReminders)")

                        if !result.errors.isEmpty {
                            StatRow(icon: "exclamationmark.triangle.fill", title: "错误数", value: "\(result.errors.count)", color: .orange)
                        }
                    }

                    // 分类详情
                    if !result.classifiedEmails.isEmpty {
                        Section("分类详情") {
                            ForEach(result.classifiedEmails, id: \.email.id) { classification in
                                ClassificationRow(classification: classification)
                            }
                        }
                    }

                    // 待办详情
                    if !result.extractedTodos.isEmpty {
                        Section("待办事项") {
                            ForEach(result.extractedTodos, id: \.id) { todo in
                                TodoRow(todo: todo)
                            }
                        }
                    }
                } else {
                    Text("暂无处理结果")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("处理结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct StatRow: View {
    let icon: String
    let title: String
    let value: String
    var color: Color = .accentColor

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(color)
                .frame(width: 24)

            Text(title)

            Spacer()

            Text(value)
                .fontWeight(.semibold)
                .foregroundColor(color)
        }
    }
}

struct ClassificationRow: View {
    let classification: SmartMailProcessor.EmailClassification

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(classification.email.subject)
                    .font(.subheadline)
                    .lineLimit(1)

                Spacer()

                Text(classification.category.rawValue)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(categoryColor.opacity(0.2))
                    .foregroundColor(categoryColor)
                    .clipShape(Capsule())
            }

            Text("置信度: \(Int(classification.confidence * 100))%")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var categoryColor: Color {
        switch classification.category {
        case .advertisement: return .red
        case .work: return .purple
        case .personal: return .green
        case .meeting: return .orange
        case .notification: return .blue
        case .general: return .gray
        }
    }
}

struct TodoRow: View {
    let todo: ExtractedTodo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(todo.title)
                .font(.subheadline)
                .lineLimit(2)

            HStack {
                if let dueDate = todo.dueDate {
                    Label(dueDate.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(priorityText)
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(priorityColor.opacity(0.2))
                    .foregroundColor(priorityColor)
                    .clipShape(Capsule())
            }
        }
    }

    private var priorityText: String {
        switch todo.priority {
        case .high: return "高优先级"
        case .medium: return "中优先级"
        case .low: return "低优先级"
        }
    }

    private var priorityColor: Color {
        switch todo.priority {
        case .high: return .red
        case .medium: return .orange
        case .low: return .green
        }
    }
}

// MARK: - 预览

#Preview {
    SmartMailSettingsView()
}
