import SwiftUI
import SwiftData
import EventKit
import WebKit
import Foundation

struct EmailDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = EmailDetailViewModel()
    @StateObject private var ocrService = OCRService()
    let email: Email

    @State private var showingOCRResult = false
    @State private var ocrResultText = ""
    @State private var ocrLoadingAttachment: String?
    @State private var selectedAttachmentForOCR: Attachment?
    @State private var showingSmartReplies = false
    @State private var smartReplies: [SmartReply] = []
    @State private var isGeneratingSmartReplies = false
    @State private var smartReplyService = SmartReplyService()
    @State private var emailBody: String = ""
    @State private var isLoadingBody: Bool = false
    @State private var showingCompose = false
    @State private var composeMode: ComposeMode = .reply
    @State private var showingDeleteAlert = false
    @State private var deleteError: String?

    enum ComposeMode {
        case reply
        case forward
    }

    init(email: Email) {
        self.email = email
        NSLog("[EmailDetailView] 初始化: id=%@, subject=%@", email.id, String(email.subject.prefix(30)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 邮件头信息
                EmailHeaderView(email: email)

                Divider()

                // AI 操作栏
                AIActionBar(viewModel: viewModel, email: email, emailBody: emailBody, isLoadingBody: isLoadingBody)

                // AI 结果展示区域
                AIResultsSection(
                    viewModel: viewModel,
                    email: email,
                    smartReplies: smartReplies,
                    onSelectReply: { reply in
                        viewModel.smartReplyText = reply.text
                        showingSmartReplies = false
                    }
                )

                Divider()

                // 邮件正文
                if isLoadingBody {
                    ProgressView("加载邮件内容...")
                        .frame(maxWidth: .infinity)
                        .padding()
                } else if !emailBody.isEmpty {
                    EmailBodyView(emailContent: emailBody)
                } else {
                    EmailBodyView(emailContent: email.body)
                }

                // 附件区域（只在有真实附件数据时渲染）
                if !email.attachmentsData.isEmpty {
                    AttachmentsSection(
                        attachments: email.attachmentsData,
                        ocrService: ocrService,
                        ocrLoadingAttachment: $ocrLoadingAttachment,
                        selectedAttachmentForOCR: $selectedAttachmentForOCR,
                        onOCRSelect: { attachment in
                            selectedAttachmentForOCR = attachment
                        }
                    )
                }
            }
            .padding()
        }
        .navigationTitle("邮件详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(action: { email.isStarred.toggle() }) {
                        Label(email.isStarred ? "取消星标" : "标记星标",
                              systemImage: email.isStarred ? "star.slash" : "star")
                    }

                    Button(action: {
                        composeMode = .reply
                        showingCompose = true
                    }) {
                        Label("回复", systemImage: "arrowshape.turn.up.left")
                    }

                    Button(action: {
                        composeMode = .forward
                        showingCompose = true
                    }) {
                        Label("转发", systemImage: "arrowshape.turn.up.right")
                    }

                    Button(action: { generateSmartReplies() }) {
                        Label("智能回复", systemImage: "lightbulb")
                    }

                    Divider()

                    Button(role: .destructive, action: { showingDeleteAlert = true }) {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingCompose) {
            NavigationStack {
                ComposeReplyView(
                    email: email,
                    mode: composeMode
                )
            }
        }
        .alert("删除邮件", isPresented: $showingDeleteAlert) {
            Button("取消", role: .cancel) { }
            Button("删除", role: .destructive) {
                deleteEmail()
            }
        } message: {
            Text("确定要删除这封邮件吗？")
        }
        .sheet(item: $selectedAttachmentForOCR) { attachment in
            OCRResultView(attachment: attachment, ocrService: ocrService)
        }
        .onAppear {
            NSLog("[EmailDetailView] onAppear: email.id=%@", email.id)
            // 获取完整邮件内容
            Task {
                NSLog("[EmailDetailView] 开始加载邮件内容...")
                await loadEmailContent()
                NSLog("[EmailDetailView] 加载完成")
            }
            // 标记已读：本地立即生效，并同步到服务器（失败静默，本地保持已读）
            if !email.isRead {
                email.isRead = true
                Task {
                    try? await EmailService.shared.markAsRead(email.id)
                }
            }
        }
        .onDisappear {
            NSLog("[EmailDetailView] onDisappear: 取消所有 AI 任务")
            // 取消所有正在进行的 AI 任务
            viewModel.cancelAllTasks()
        }
    }

    private func loadEmailContent() async {
        NSLog("[EmailDetailView] loadEmailContent: email.body.isEmpty = %@", email.body.isEmpty ? "true" : "false")
        // 如果邮件正文为空，获取完整内容
        if email.body.isEmpty {
            await MainActor.run {
                isLoadingBody = true
            }

            do {
                NSLog("[EmailDetailView] 调用 fetchEmailDetail, messageId=%@", email.messageId)
                let fullEmail = try await EmailService.shared.fetchEmailDetail(messageId: email.messageId)
                NSLog("[EmailDetailView] fetchEmailDetail 返回: %@", fullEmail != nil ? "有数据" : "nil")
                await MainActor.run {
                    if let fullEmail = fullEmail {
                        NSLog("[EmailDetailView] 获取到邮件正文, 长度=%d", fullEmail.body.count)
                        emailBody = fullEmail.body
                    } else {
                        NSLog("[EmailDetailView] fullEmail 为 nil，使用原始 body")
                        emailBody = email.body
                    }
                    isLoadingBody = false
                }
            } catch {
                NSLog("[EmailDetailView] 获取邮件详情失败: %@", error.localizedDescription)
                await MainActor.run {
                    emailBody = email.body
                    isLoadingBody = false
                }
            }
        } else {
            NSLog("[EmailDetailView] 邮件正文不为空，使用现有内容")
            emailBody = email.body
        }
    }

    private func generateSmartReplies() {
        Task {
            isGeneratingSmartReplies = true
            let replies = await smartReplyService.generateSmartReplies(for: email)
            await MainActor.run {
                smartReplies = replies
                showingSmartReplies = true
                isGeneratingSmartReplies = false
            }
        }
    }

    private func deleteEmail() {
        Task {
            do {
                try await EmailService.shared.deleteEmail(email.id)
                // 删除成功后，返回上一级
                await MainActor.run {
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    deleteError = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 邮件头视图

struct EmailHeaderView: View {
    let email: Email

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 主题
            Text(email.subject)
                .font(.title2)
                .fontWeight(.bold)

            // 发件人信息
            HStack(spacing: 12) {
                AvatarView(name: email.senderName, size: 50)

                VStack(alignment: .leading, spacing: 2) {
                    Text(email.senderName)
                        .font(.headline)
                    Text(email.senderEmail)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(email.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(email.date.relativeFormatted)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            // 收件人
            HStack {
                Text("收件人:")
                    .foregroundColor(.secondary)
                Text(email.recipientEmail)
                    .foregroundColor(.accentColor)
            }
            .font(.caption)

            // 标签
            if !email.labels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(email.labels, id: \.self) { label in
                            Text(label)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.1))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
    }
}

// MARK: - AI 操作栏

struct AIActionBar: View {
    @ObservedObject var viewModel: EmailDetailViewModel
    let email: Email
    let emailBody: String  // 添加 emailBody 参数
    let isLoadingBody: Bool  // 添加正文加载状态

    var body: some View {
        VStack(spacing: 12) {
            Text("AI 智能处理")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                AIActionButton(
                    title: "提取待办",
                    icon: "checklist",
                    color: Color(hex: "#34C759"),
                    isLoading: viewModel.isExtractingTodos
                ) {
                    handleExtractTodos()
                }
                .disabled(isLoadingBody || !hasEmailContent)

                AIActionButton(
                    title: "生成摘要",
                    icon: "text.alignleft",
                    color: Color(hex: "#FF9500"),
                    isLoading: viewModel.isSummarizing
                ) {
                    handleGenerateSummary()
                }
                .disabled(isLoadingBody || !hasEmailContent)

                AIActionButton(
                    title: "翻译",
                    icon: "character.bubble",
                    color: Color(hex: "#AF52DE"),
                    isLoading: viewModel.isTranslating
                ) {
                    handleTranslate()
                }
                .disabled(isLoadingBody || !hasEmailContent)
            }

            // 正文加载提示
            if isLoadingBody {
                Text("正在加载邮件内容...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else if !hasEmailContent {
                Text("邮件内容为空，无法使用 AI 功能")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// 检查是否有可用的邮件内容
    private var hasEmailContent: Bool {
        let content = emailBody.isEmpty ? email.body : emailBody
        return !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 获取可用的邮件正文
    private func getAvailableContent() -> String {
        return emailBody.isEmpty ? email.body : emailBody
    }

    /// 处理提取待办
    private func handleExtractTodos() {
        let content = getAvailableContent()
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        Task {
            await viewModel.extractTodosFromText(content)
        }
    }

    /// 处理生成摘要
    private func handleGenerateSummary() {
        let content = getAvailableContent()
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        Task {
            await viewModel.generateSummaryFromText(content)
        }
    }

    /// 处理翻译
    private func handleTranslate() {
        let content = getAvailableContent()
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        Task {
            await viewModel.translateText(content)
        }
    }
}

struct AIActionButton: View {
    let title: String
    let icon: String
    let color: Color
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Image(systemName: icon)
                        .font(.title3)
                }
                Text(title)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(color.opacity(0.15))
            .foregroundColor(color)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }
}

// MARK: - 提取的待办部分

struct ExtractedTodosSection: View {
    let todos: [ExtractedTodo]
    @StateObject private var reminderService = ReminderService()
    @Environment(\.modelContext) private var modelContext
    let email: Email

    @State private var showingCalendarSheet = false
    @State private var selectedTodoForCalendar: ExtractedTodo?
    @State private var notificationScheduled: Set<String> = []
    @State private var calendarEventCreated: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "checklist")
                    .foregroundColor(Color(hex: "#34C759"))
                Text("提取的待办事项")
                    .font(.headline)

                Spacer()

                Menu {
                    Button(action: saveAllToCalendar) {
                        Label("全部添加到日历", systemImage: "calendar.badge.plus")
                    }
                    Button(action: scheduleAllNotifications) {
                        Label("全部添加提醒", systemImage: "bell.badge")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(.secondary)
                }
            }

            ForEach(todos, id: \.id) { todo in
                ExtractedTodoRow(
                    todo: todo,
                    onAddToCalendar: {
                        selectedTodoForCalendar = todo
                        showingCalendarSheet = true
                    },
                    onAddNotification: {
                        Task {
                            await scheduleNotification(for: todo)
                        }
                    },
                    onSaveTodo: {
                        saveTodoToDatabase(todo)
                    },
                    isNotificationScheduled: notificationScheduled.contains(todo.id.uuidString),
                    isCalendarEventCreated: calendarEventCreated.contains(todo.id.uuidString)
                )
            }
        }
        .padding()
        .background(Color(hex: "#34C759").opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showingCalendarSheet) {
            if let todo = selectedTodoForCalendar {
                AddToCalendarSheet(todo: todo, email: email)
            }
        }
    }

    private func scheduleNotification(for todo: ExtractedTodo) async {
        do {
            try await reminderService.scheduleNotificationForTodo(todo, sourceEmail: email)
            notificationScheduled.insert(todo.id.uuidString)
        } catch {
            print("安排通知失败: \(error)")
        }
    }

    private func scheduleAllNotifications() {
        for todo in todos {
            Task {
                await scheduleNotification(for: todo)
            }
        }
    }

    private func saveAllToCalendar() {
        // 串行创建日历事件，避免并发触发多次权限弹窗
        Task {
            for todo in todos where !calendarEventCreated.contains(todo.id.uuidString) {
                do {
                    // 真正创建日历事件（内部会申请日历权限），成功后才更新 UI 状态
                    _ = try await reminderService.createCalendarEvent(for: todo)
                    _ = await MainActor.run {
                        calendarEventCreated.insert(todo.id.uuidString)
                    }
                } catch {
                    print("添加日历事件失败: \(error)")
                }
            }
        }
    }

    private func saveTodoToDatabase(_ todo: ExtractedTodo) {
        let todoItem = TodoItem(
            title: todo.title,
            descriptionText: todo.description,
            dueDate: todo.dueDate,
            sourceEmailId: email.id,
            sourceEmailSubject: email.subject,
            priority: todo.priority
        )
        modelContext.insert(todoItem)
        try? modelContext.save()
    }
}

struct ExtractedTodoRow: View {
    let todo: ExtractedTodo
    let onAddToCalendar: () -> Void
    let onAddNotification: () -> Void
    let onSaveTodo: () -> Void
    let isNotificationScheduled: Bool
    let isCalendarEventCreated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                // 优先级指示器
                Circle()
                    .strokeBorder(Color(hex: todo.priority.color), lineWidth: 2)
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 4) {
                    Text(todo.title)
                        .font(.subheadline)
                        .fontWeight(.medium)

                    HStack(spacing: 8) {
                        // 优先级标签
                        Text(todo.priority.displayName)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: todo.priority.color).opacity(0.15))
                            .foregroundColor(Color(hex: todo.priority.color))
                            .clipShape(Capsule())

                        // 截止日期
                        if let dueDate = todo.dueDate {
                            HStack(spacing: 2) {
                                Image(systemName: "calendar")
                                    .font(.caption2)
                                Text(dueDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                            }
                            .foregroundColor(.secondary)
                        }

                        // 置信度
                        if todo.confidence > 0 {
                            Text("\(Int(todo.confidence * 100))% 置信")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()
            }

            // 操作按钮
            HStack(spacing: 12) {
                Button(action: onSaveTodo) {
                    Label("保存", systemImage: "square.and.arrow.down")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(Color(hex: "#34C759"))

                Button(action: onAddToCalendar) {
                    Label(isCalendarEventCreated ? "已添加" : "日历", systemImage: isCalendarEventCreated ? "checkmark.circle.fill" : "calendar.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(Color(hex: "#007AFF"))
                .disabled(isCalendarEventCreated)

                Button(action: onAddNotification) {
                    Label(isNotificationScheduled ? "已提醒" : "提醒", systemImage: isNotificationScheduled ? "bell.fill" : "bell")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(Color(hex: "#FF9500"))
                .disabled(isNotificationScheduled)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color(.secondarySystemBackground).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - 添加到日历表单

struct AddToCalendarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var reminderService = ReminderService()
    let todo: ExtractedTodo
    let email: Email

    @State private var eventTitle: String = ""
    @State private var eventDate: Date = Date()
    @State private var hasDate = false
    @State private var reminderMinutes: Int = 60
    @State private var eventNotes: String = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showSuccess = false

    var body: some View {
        NavigationStack {
            Form {
                Section("事件标题") {
                    TextField("输入事件标题", text: $eventTitle)
                }

                Section("日期和时间") {
                    Toggle("设置日期", isOn: $hasDate)
                    if hasDate {
                        DatePicker("选择日期", selection: $eventDate, displayedComponents: [.date, .hourAndMinute])
                    }
                }

                Section("提醒设置") {
                    Picker("提前提醒", selection: $reminderMinutes) {
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                        Text("1 小时").tag(60)
                        Text("2 小时").tag(120)
                        Text("1 天").tag(1440)
                    }
                }

                Section("备注") {
                    TextEditor(text: $eventNotes)
                        .frame(height: 80)
                }

                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("添加到日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        Task {
                            await addToCalendar()
                        }
                    }
                    .disabled(eventTitle.isEmpty || isLoading)
                }
            }
            .overlay {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.ultraThinMaterial)
                }
            }
            .alert("添加成功", isPresented: $showSuccess) {
                Button("确定") {
                    dismiss()
                }
            } message: {
                Text("已成功添加到日历")
            }
            .onAppear {
                eventTitle = todo.title
                eventDate = todo.dueDate ?? Date()
                hasDate = todo.dueDate != nil
                if let desc = todo.description {
                    eventNotes = "来源邮件: \(email.subject)\n\n\(desc)"
                } else {
                    eventNotes = "来源邮件: \(email.subject)"
                }
            }
        }
    }

    private func addToCalendar() async {
        isLoading = true
        errorMessage = nil

        let eventStore = EKEventStore()

        do {
            // 请求日历权限
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = try await eventStore.requestFullAccessToEvents()
            } else {
                granted = try await eventStore.requestAccess(to: .event)
            }

            guard granted else {
                errorMessage = "需要日历权限才能添加事件"
                isLoading = false
                return
            }

            // 创建日历事件
            let event = EKEvent(eventStore: eventStore)
            event.title = eventTitle
            event.notes = eventNotes
            event.calendar = eventStore.defaultCalendarForNewEvents

            if hasDate {
                event.startDate = eventDate
                event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: eventDate) ?? eventDate
            } else {
                event.startDate = Date()
                event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
            }

            // 添加提醒
            let alarm = EKAlarm(relativeOffset: TimeInterval(-reminderMinutes * 60))
            event.addAlarm(alarm)

            // 保存事件
            try eventStore.save(event, span: .thisEvent)

            // 同时安排本地通知
            try await reminderService.scheduleReminderNotification(
                title: eventTitle,
                body: eventNotes,
                date: event.startDate,
                minutesBefore: reminderMinutes,
                identifier: "calendar_\(event.eventIdentifier ?? UUID().uuidString)"
            )

            await MainActor.run {
                showSuccess = true
                isLoading = false
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
}

// MARK: - 摘要部分

struct SummarySection: View {
    let summary: String
    @State private var showCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "text.alignleft")
                    .foregroundColor(Color(hex: "#FF9500"))
                Text("AI 摘要")
                    .font(.headline)

                Spacer()

                Button(action: copySummary) {
                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .foregroundColor(showCopied ? .green : .accentColor)
                }
            }

            Text(summary)
                .font(.subheadline)
                .foregroundColor(.primary)
        }
        .padding()
        .background(Color(hex: "#FF9500").opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .alert("已复制", isPresented: $showCopied) {
            Button("好", role: .cancel) { }
        } message: {
            Text("摘要已复制到剪贴板")
        }
    }

    private func copySummary() {
        UIPasteboard.general.string = summary
        showCopied = true
    }
}

// MARK: - 增强摘要部分

struct EnhancedSummarySection: View {
    let enhancedSummary: EnhancedSummary
    @State private var showCopied = false
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 头部
            HStack {
                Image(systemName: "text.alignleft")
                    .foregroundColor(Color(hex: "#FF9500"))
                Text("智能摘要")
                    .font(.headline)

                // 情感标签
                SentimentBadge(sentiment: enhancedSummary.sentiment)

                Spacer()

                Button(action: copyAll) {
                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .foregroundColor(showCopied ? .green : .accentColor)
                }
            }

            // 主摘要
            Text(enhancedSummary.summary)
                .font(.subheadline)
                .foregroundColor(.primary)

            // 关键词
            if !enhancedSummary.keywords.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "tag")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("关键词")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    FlowLayout(spacing: 6) {
                        ForEach(enhancedSummary.keywords.prefix(8), id: \.self) { keyword in
                            Text(keyword)
                                .font(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.1))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            // 关键点
            if !enhancedSummary.keyPoints.isEmpty {
                DisclosureGroup(isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(enhancedSummary.keyPoints.enumerated()), id: \.offset) { index, point in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(index + 1).")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(width: 20, alignment: .leading)

                                Text(point)
                                    .font(.caption)
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    HStack {
                        Image(systemName: "list.bullet")
                            .font(.caption)
                            .foregroundColor(Color(hex: "#FF9500"))
                        Text("关键点 (\(enhancedSummary.keyPoints.count))")
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundColor(Color(hex: "#FF9500"))
                    }
                }
            }
        }
        .padding()
        .background(Color(hex: "#FF9500").opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .alert("已复制", isPresented: $showCopied) {
            Button("好", role: .cancel) { }
        } message: {
            Text("摘要已复制到剪贴板")
        }
    }

    private func copyAll() {
        UIPasteboard.general.string = enhancedSummary.formattedSummary
        showCopied = true
    }
}

// MARK: - 情感标签

struct SentimentBadge: View {
    let sentiment: Sentiment

    var color: Color {
        switch sentiment {
        case .positive: return .green
        case .negative: return .orange
        case .neutral: return .gray
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(sentiment.emoji)
                .font(.caption)
            Text(sentiment.displayName)
                .font(.caption2)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.15))
        .foregroundColor(color)
        .clipShape(Capsule())
    }
}

// MARK: - 流式布局

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                       y: bounds.minY + result.positions[index].y),
                          proposal: .unspecified)
        }
    }

    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []

        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var lineHeight: CGFloat = 0

            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)

                if x + size.width > maxWidth && x > 0 {
                    x = 0
                    y += lineHeight + spacing
                    lineHeight = 0
                }

                positions.append(CGPoint(x: x, y: y))
                lineHeight = max(lineHeight, size.height)
                x += size.width + spacing
            }

            self.size = CGSize(width: maxWidth, height: y + lineHeight)
        }
    }
}

// MARK: - 翻译部分

struct TranslationSection: View {
    let translation: String
    @State private var showCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "character.bubble")
                    .foregroundColor(Color(hex: "#AF52DE"))
                Text("翻译结果")
                    .font(.headline)

                Spacer()

                Button(action: copyTranslation) {
                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .foregroundColor(showCopied ? .green : .accentColor)
                }
            }

            Text(translation)
                .font(.subheadline)
                .foregroundColor(.primary)
        }
        .padding()
        .background(Color(hex: "#AF52DE").opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .alert("已复制", isPresented: $showCopied) {
            Button("好", role: .cancel) { }
        } message: {
            Text("翻译结果已复制到剪贴板")
        }
    }

    private func copyTranslation() {
        UIPasteboard.general.string = translation
        showCopied = true
    }
}

// MARK: - 智能回复部分

struct SmartRepliesSection: View {
    let replies: [SmartReply]
    let onSelectReply: (SmartReply) -> Void
    @State private var selectedReply: SmartReply?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(Color(hex: "#FFD60A"))
                Text("智能回复建议")
                    .font(.headline)

                Spacer()

                Text("点击使用")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // 回复语气选择器
            HStack(spacing: 8) {
                ForEach(SmartReplyTone.allCases, id: \.self) { tone in
                    ToneBadge(tone: tone, isSelected: selectedTone == tone) {
                        withAnimation {
                            selectedTone = tone
                        }
                    }
                }
            }

            // 回复列表
            VStack(spacing: 8) {
                ForEach(filteredReplies, id: \.id) { reply in
                    SmartReplyRow(reply: reply) {
                        onSelectReply(reply)
                    }
                }
            }
        }
        .padding()
        .background(Color(hex: "#FFD60A").opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @State private var selectedTone: SmartReplyTone? = nil

    private var filteredReplies: [SmartReply] {
        if let tone = selectedTone {
            return replies.filter { $0.tone == tone }
        }
        return replies
    }
}

// MARK: - AI 结果展示区域

struct AIResultsSection: View {
    @ObservedObject var viewModel: EmailDetailViewModel
    let email: Email
    let smartReplies: [SmartReply]
    let onSelectReply: (SmartReply) -> Void

    /// 检查是否有任何 AI 操作正在进行
    private var isAnyLoading: Bool {
        viewModel.isExtractingTodos || viewModel.isSummarizing || viewModel.isTranslating
    }

    /// 检查是否有任何 AI 结果
    private var hasAnyResult: Bool {
        !viewModel.todos.isEmpty ||
        !(viewModel.summary ?? "").isEmpty ||
        !(viewModel.enhancedSummary?.summary ?? "").isEmpty ||
        !(viewModel.translation ?? "").isEmpty ||
        !smartReplies.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 加载状态指示器
            if isAnyLoading {
                loadingView
            }

            // 待办事项结果
            if !viewModel.todos.isEmpty {
                ExtractedTodosSection(todos: viewModel.todos, email: email)
            }

            // 增强摘要结果
            if let enhancedSummary = viewModel.enhancedSummary, !enhancedSummary.summary.isEmpty {
                EnhancedSummarySection(enhancedSummary: enhancedSummary)
            }

            // 普通摘要结果（如果没有增强摘要）
            if let summary = viewModel.summary, !summary.isEmpty && viewModel.enhancedSummary == nil {
                SummarySection(summary: summary)
            }

            // 翻译结果
            if let translation = viewModel.translation, !translation.isEmpty {
                TranslationSection(translation: translation)
            }

            // AI 操作错误（例如未配置 OpenAI Key 时翻译会抛错，必须让用户看到原因）
            if let error = viewModel.error, !isAnyLoading {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            // 智能回复结果
            if !smartReplies.isEmpty {
                SmartRepliesSection(replies: smartReplies, onSelectReply: onSelectReply)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isAnyLoading)
        .animation(.easeInOut(duration: 0.3), value: hasAnyResult)
    }

    /// 加载状态视图
    @ViewBuilder
    private var loadingView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if viewModel.isExtractingTodos {
                    LoadingBadge(text: "提取待办中...", color: Color(hex: "#34C759"))
                }
                if viewModel.isSummarizing {
                    LoadingBadge(text: "生成摘要中...", color: Color(hex: "#FF9500"))
                }
                if viewModel.isTranslating {
                    LoadingBadge(text: "翻译中...", color: Color(hex: "#AF52DE"))
                }
            }

            ProgressView()
                .scaleEffect(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 加载状态小标签
struct LoadingBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            ProgressView()
                .scaleEffect(0.6)
            Text(text)
                .font(.caption)
                .foregroundColor(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.1))
        .clipShape(Capsule())
    }
}

// MARK: - 语气选择器

struct ToneBadge: View {
    let tone: SmartReplyTone
    let isSelected: Bool
    let onTap: () -> Void

    var toneColor: Color {
        switch tone {
        case .formal: return Color(hex: "#5856D6")
        case .friendly: return Color(hex: "#34C759")
        case .brief: return Color(hex: "#007AFF")
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Image(systemName: tone.icon)
                    .font(.caption2)
                Text(tone.displayName)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? toneColor : toneColor.opacity(0.15))
            .foregroundColor(isSelected ? .white : toneColor)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 智能回复行

struct SmartReplyRow: View {
    let reply: SmartReply
    let onTap: () -> Void
    @State private var showCopied = false

    var toneColor: Color {
        switch reply.tone {
        case .formal: return Color(hex: "#5856D6")
        case .friendly: return Color(hex: "#34C759")
        case .brief: return Color(hex: "#007AFF")
        }
    }

    var body: some View {
        Button(action: {
            UIPasteboard.general.string = reply.text
            showCopied = true
            onTap()

            // 2秒后重置
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                showCopied = false
            }
        }) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(reply.text)
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 8) {
                        // 语气标签
                        HStack(spacing: 4) {
                            Image(systemName: reply.tone.icon)
                                .font(.caption2)
                            Text(reply.tone.displayName)
                                .font(.caption2)
                        }
                        .foregroundColor(toneColor)

                        // 模板回复明确标注，不再显示无意义的置信度数字
                        if reply.isTemplate {
                            Text("模板")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()

                Image(systemName: showCopied ? "checkmark" : "arrowshape.turn.up.left")
                    .font(.caption)
                    .foregroundColor(showCopied ? .green : toneColor)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 邮件正文视图

struct EmailBodyView: View {
    let emailContent: String
    @Environment(\.colorScheme) private var colorScheme
    // HTML 内容高度，由 WKWebView 加载完成后回传，用于在 ScrollView 中撑开 frame
    @State private var htmlContentHeight: CGFloat = 100

    var body: some View {
        if emailContent.contains("<") && emailContent.contains(">") {
            // 尝试检测是否是 HTML 内容
            let trimmed = emailContent.trimmingCharacters(in: .whitespacesAndNewlines)
            let isHTML = trimmed.hasPrefix("<") ||
                        trimmed.contains("<html") ||
                        trimmed.contains("<body") ||
                        trimmed.contains("<div") ||
                        trimmed.contains("<p>") ||
                        trimmed.contains("<br")

            if isHTML {
                // 使用 WKWebView 渲染 HTML，支持超链接点击
                HTMLContentView(html: emailContent, isDarkMode: colorScheme == .dark, contentHeight: $htmlContentHeight)
                    .frame(height: htmlContentHeight)
            } else {
                // 纯文本（但可能包含特殊字符）
                TextWithLinksView(text: emailContent)
            }
        } else {
            // 纯文本
            TextWithLinksView(text: emailContent)
        }
    }
}

// MARK: - 支持超链接的纯文本视图

struct TextWithLinksView: View {
    let text: String

    var body: some View {
        // 检测文本中的 URL 并转换为可点击链接
        Text(parseTextWithLinks())
            .font(.body)
            .textSelection(.enabled)
    }

    private func parseTextWithLinks() -> AttributedString {
        var attributedString = AttributedString(text)

        // URL 正则表达式
        let urlPattern = #"https?://[^\s<>\[\]()\"']+"#

        guard let regex = try? NSRegularExpression(pattern: urlPattern) else {
            return attributedString
        }

        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: nsRange)

        for match in matches.reversed() {
            guard let range = Range(match.range, in: text),
                  let attrRange = Range(range, in: attributedString) else {
                continue
            }

            // 设置链接样式
            attributedString[attrRange].foregroundColor = .accentColor
            attributedString[attrRange].underlineStyle = .single
        }

        return attributedString
    }
}

// MARK: - HTML 内容视图

struct HTMLContentView: UIViewRepresentable {
    let html: String
    var isDarkMode: Bool = false
    // 内容高度回传：嵌在 ScrollView 中时由外层撑开 frame，避免高度塌陷
    @Binding var contentHeight: CGFloat

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true

        // 添加消息处理器，用于接收 JavaScript 发送的链接点击事件
        config.userContentController.add(context.coordinator, name: "linkHandler")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        // 嵌在 ScrollView 中由外层统一滚动，禁用 WebView 自身滚动
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .clear
        webView.navigationDelegate = context.coordinator
        webView.allowsLinkPreview = false

        // 将 WebView 传递给 Coordinator
        context.coordinator.webView = webView

        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // 预处理 HTML：处理内嵌图片、移除危险内容等
        let processedHTML = preprocessHTML(html)

        // 构造完整的 HTML 文档
        let fullHTML = buildFullHTML(processedHTML, isDarkMode: isDarkMode)

        // 内容未变化时不重复加载，避免每次 SwiftUI 刷新都触发 loadHTMLString 导致闪烁
        let htmlHash = fullHTML.hashValue
        guard context.coordinator.lastLoadedHTMLHash != htmlHash else { return }
        context.coordinator.lastLoadedHTMLHash = htmlHash

        webView.loadHTMLString(fullHTML, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(contentHeight: $contentHeight)
    }

    /// 预处理 HTML 内容 - 清理和优化
    /// 注意：不要对整段 HTML 源码做实体解码——WebView 渲染时会自行解码，
    /// 预先解码会把正文中的字面 &lt; &amp; 等吞掉
    private func preprocessHTML(_ html: String) -> String {
        var processed = html

        // 1. 移除危险的脚本和事件处理器
        let dangerousPatterns = [
            "<script[^>]*>.*?</script>",
            "<iframe[^>]*>.*?</iframe>",
            "<object[^>]*>.*?</object>",
            "<embed[^>]*>",
            "on\\w+\\s*=\\s*[\"'][^\"']*[\"']",
            "on\\w+\\s*=\\s*[^\\s>]+"
        ]
        for pattern in dangerousPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) {
                processed = regex.stringByReplacingMatches(
                    in: processed,
                    range: NSRange(processed.startIndex..., in: processed),
                    withTemplate: ""
                )
            }
        }

        // 2. 移除外部样式表引用
        let stylePattern = #"<link[^>]*href=["'][^"']*\.css["'][^>]*>"#
        if let regex = try? NSRegularExpression(pattern: stylePattern, options: .caseInsensitive) {
            processed = regex.stringByReplacingMatches(
                in: processed,
                range: NSRange(processed.startIndex..., in: processed),
                withTemplate: ""
            )
        }

        // 3. 移除 style 标签（保留内联样式）
        let styleTagPattern = #"<style[^>]*>.*?</style>"#
        if let regex = try? NSRegularExpression(pattern: styleTagPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            processed = regex.stringByReplacingMatches(
                in: processed,
                range: NSRange(processed.startIndex..., in: processed),
                withTemplate: ""
            )
        }

        // 4. 处理内嵌图片 (cid:) - IMAP 内嵌资源下载未实现，
        // 替换为 1x1 透明像素 data URI 占位，不请求任何第三方外链
        processed = processed.replacingOccurrences(
            of: "src=\"cid:",
            with: "src=\"data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7\" data-cid=\""
        )

        // 5. 清理多余的空白和换行
        processed = processed.replacingOccurrences(
            of: #"\n\s*\n\s*\n"#,
            with: "\n\n",
            options: .regularExpression
        )

        return processed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 构建完整的 HTML 文档 - 包含优化的 CSS
    private func buildFullHTML(_ html: String, isDarkMode: Bool) -> String {
        // 根据深色/浅色模式设置颜色
        let backgroundColor = isDarkMode ? "#1c1c1e" : "#ffffff"
        let textColor = isDarkMode ? "#f5f5f5" : "#222222"
        let linkColor = isDarkMode ? "#64b5f6" : "#0066cc"
        let borderColor = isDarkMode ? "#3a3a3c" : "#dddddd"
        let mutedColor = isDarkMode ? "#8e8e93" : "#888888"
        let codeBg = isDarkMode ? "#2d2d2d" : "#f5f5f5"

        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes">
            <style>
                /* ===== 基础重置 ===== */
                * {
                    margin: 0;
                    padding: 0;
                    box-sizing: border-box;
                }

                html {
                    -webkit-text-size-adjust: 100%;
                    -ms-text-size-adjust: 100%;
                }

                /* ===== 容器样式 ===== */
                body {
                    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Helvetica, Arial, "PingFang SC", "Microsoft YaHei", sans-serif;
                    font-size: 17px;
                    line-height: 1.65;
                    color: \(textColor);
                    padding: 16px;
                    margin: 0;
                    background-color: \(backgroundColor);
                    word-wrap: break-word;
                    overflow-wrap: break-word;
                    -webkit-font-smoothing: antialiased;
                }

                /* ===== 段落和文本 ===== */
                p {
                    margin: 12px 0;
                    line-height: 1.7;
                }

                h1, h2, h3, h4, h5, h6 {
                    margin: 16px 0 8px 0;
                    font-weight: 600;
                    line-height: 1.3;
                }

                h1 { font-size: 1.5em; }
                h2 { font-size: 1.3em; }
                h3 { font-size: 1.15em; }
                h4, h5, h6 { font-size: 1em; }

                /* ===== 图片自适应（核心修复） ===== */
                img {
                    max-width: 100% !important;
                    width: auto !important;
                    height: auto !important;
                    display: block;
                    margin: 12px 0;
                    border: none;
                }

                /* 图片容器 - 防止图片撑破布局 */
                td img, div img, p img {
                    max-width: 100% !important;
                }

                /* Gmail/Outlook 图片样式 */
                img[src*="google"], img[src*="gmail"], img[src*="outlook"] {
                    max-width: 100% !important;
                }

                /* 外链图片 */
                img[src^="http"] {
                    max-width: 100% !important;
                }

                /* 内嵌图片 (cid:) */
                img[data-cid] {
                    background-color: \(codeBg);
                    padding: 8px;
                    border-radius: 4px;
                    min-width: 100px;
                    min-height: 60px;
                }

                /* ===== 超链接 ===== */
                a {
                    color: \(linkColor);
                    text-decoration: none;
                    cursor: pointer;
                }

                a:hover, a:active {
                    text-decoration: underline;
                }

                a[href^="tel:"] {
                    color: \(linkColor);
                }

                /* ===== 表格自适应 ===== */
                table {
                    max-width: 100% !important;
                    width: auto !important;
                    border-collapse: collapse;
                    margin: 12px 0;
                    overflow-x: auto;
                    display: block;
                }

                td, th {
                    border: 1px solid \(borderColor);
                    padding: 8px 12px;
                    text-align: left;
                    vertical-align: top;
                    min-width: 50px;
                    max-width: 600px;
                }

                th {
                    background-color: \(codeBg);
                    font-weight: 600;
                }

                /* Outlook 表格修复 */
                table[width], td[width] {
                    width: auto !important;
                }

                /* ===== 引用块 ===== */
                blockquote {
                    border-left: 4px solid \(linkColor);
                    margin: 12px 0;
                    padding: 8px 16px;
                    background-color: \(codeBg);
                    color: \(mutedColor);
                }

                blockquote > *:first-child {
                    margin-top: 0;
                }

                blockquote > *:last-child {
                    margin-bottom: 0;
                }

                /* ===== 代码块 ===== */
                pre, code {
                    font-family: "SF Mono", Menlo, Monaco, "Courier New", monospace;
                    font-size: 0.9em;
                    background-color: \(codeBg);
                    border-radius: 4px;
                }

                code {
                    padding: 2px 6px;
                }

                pre {
                    padding: 12px;
                    margin: 12px 0;
                    overflow-x: auto;
                    white-space: pre-wrap;
                    word-wrap: break-word;
                }

                pre code {
                    padding: 0;
                    background: none;
                }

                /* ===== 列表 ===== */
                ul, ol {
                    padding-left: 24px;
                    margin: 12px 0;
                }

                li {
                    margin: 4px 0;
                    line-height: 1.6;
                }

                /* ===== 分隔线 ===== */
                hr {
                    border: none;
                    border-top: 1px solid \(borderColor);
                    margin: 16px 0;
                }

                /* ===== 隐藏追踪像素和可疑图片 ===== */
                img[src*="tracking"],
                img[src*="pixel"],
                img[src*="beacon"],
                img[src*="spacer"],
                img[height="1"][width="1"],
                img[height="0"][width="0"],
                img[style*="display:none"],
                img[style*="display: none"] {
                    position: absolute !important;
                    width: 1px !important;
                    height: 1px !important;
                    opacity: 0 !important;
                    pointer-events: none !important;
                }

                /* ===== 特殊邮件样式 ===== */
                .gmail_quote {
                    border-left: 4px solid \(borderColor);
                    margin: 12px 0;
                    padding-left: 12px;
                    color: \(mutedColor);
                }

                /* Yahoo Mail */
                .yiv-bar-text {
                    white-space: pre-wrap !important;
                }

                /* ===== 打印样式 ===== */
                @media print {
                    body {
                        background-color: white !important;
                        color: black !important;
                    }
                    a {
                        color: #0066cc !important;
                        text-decoration: underline !important;
                    }
                    img {
                        max-width: 100% !important;
                        page-break-inside: avoid;
                    }
                }
            </style>
        </head>
        <body>
            \(html)
            <script>
                (function() {
                    // 注意：不要在这里对文本节点做二次实体解码，
                    // 浏览器解析 HTML 时已完成解码，重复解码会吞掉正文中的字面 < & 等字符

                    // 处理所有链接点击事件
                    document.addEventListener('click', function(e) {
                        var link = e.target.closest('a');
                        if (link) {
                            e.preventDefault();
                            var href = link.href;
                            if (href && href !== '#') {
                                window.webkit.messageHandlers.linkHandler.postMessage(href);
                            }
                        }
                    });

                    // 处理长按图片保存
                    document.addEventListener('contextmenu', function(e) {
                        var img = e.target.closest('img');
                        if (img && img.src && !img.src.startsWith('data:')) {
                            e.preventDefault();
                            window.webkit.messageHandlers.linkHandler.postMessage('image:' + img.src);
                        }
                    });

                    // 图片加载失败时显示占位符
                    document.querySelectorAll('img').forEach(function(img) {
                        img.onerror = function() {
                            this.style.display = 'none';
                            var placeholder = document.createElement('div');
                            placeholder.style.cssText = 'background:#f0f0f0;padding:20px;text-align:center;color:#888;font-size:14px;margin:8px 0;border-radius:4px;';
                            placeholder.textContent = '[图片加载失败]';
                            this.parentNode.insertBefore(placeholder, this);
                        };
                    });
                })();
            </script>
        </body>
        </html>
        """
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        // 上次加载的 HTML 哈希，内容未变时跳过重新加载
        var lastLoadedHTMLHash: Int?
        // 内容高度回传给 SwiftUI
        private let contentHeight: Binding<CGFloat>

        init(contentHeight: Binding<CGFloat>) {
            self.contentHeight = contentHeight
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // 阻止 webView 内部导航，只允许首次加载
            if navigationAction.navigationType == .linkActivated {
                // 点击链接：在外部浏览器打开
                if let url = navigationAction.request.url {
                    openURL(url)
                }
                decisionHandler(.cancel)
                return
            }

            // 允许页面加载
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 页面加载完成后读取内容高度，回传给 SwiftUI 撑开 frame
            webView.evaluateJavaScript("document.body.scrollHeight") { [weak self] result, _ in
                guard let self = self,
                      let height = (result as? NSNumber).map({ CGFloat(truncating: $0) }),
                      height > 0 else { return }
                DispatchQueue.main.async {
                    // 高度变化超过 1pt 才更新，避免反复触发布局
                    if abs(self.contentHeight.wrappedValue - height) > 1 {
                        self.contentHeight.wrappedValue = height
                    }
                }
            }
        }

        // WKScriptMessageHandler - 接收 JavaScript 消息
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let urlString = message.body as? String else { return }

            // 处理图片长按保存
            if urlString.hasPrefix("image:") {
                let imageUrl = String(urlString.dropFirst(7))
                if let url = URL(string: imageUrl) {
                    downloadImage(url)
                }
                return
            }

            // 处理链接点击
            if let url = URL(string: urlString) {
                openURL(url)
            }
        }

        // 在外部打开 URL
        private func openURL(_ url: URL) {
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }

        // 下载图片到相册
        private func downloadImage(_ url: URL) {
            URLSession.shared.dataTask(with: url) { data, _, error in
                guard let data = data, let image = UIImage(data: data), error == nil else {
                    return
                }
                DispatchQueue.main.async {
                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                }
            }.resume()
        }
    }
}

// MARK: - 附件部分

struct AttachmentsSection: View {
    let attachments: [Attachment]
    @ObservedObject var ocrService: OCRService
    @Binding var ocrLoadingAttachment: String?
    @Binding var selectedAttachmentForOCR: Attachment?
    let onOCRSelect: (Attachment) -> Void

    private var isOCRSupported: Bool {
        !attachments.isEmpty && attachments.contains { attachment in
            attachment.mimeType.hasPrefix("image/") ||
            attachment.mimeType == "application/pdf"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "paperclip")
                Text("附件")
                    .font(.headline)

                Spacer()

                if isOCRSupported {
                    Text("支持 OCR")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.1))
                        .clipShape(Capsule())
                }
            }

            ForEach(attachments) { attachment in
                AttachmentRow(
                    name: attachment.filename,
                    size: attachment.sizeFormatted,
                    type: ocrType(for: attachment),
                    isOCRSupported: isOCRAvailable(for: attachment),
                    isOCRLoading: ocrLoadingAttachment == attachment.id
                ) {
                    onOCRSelect(attachment)
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func ocrType(for attachment: Attachment) -> String {
        if attachment.mimeType.hasPrefix("image/") {
            return "image"
        } else if attachment.mimeType == "application/pdf" {
            return "pdf"
        } else if attachment.mimeType.contains("word") || attachment.mimeType.contains("document") {
            return "doc"
        }
        return "file"
    }

    private func isOCRAvailable(for attachment: Attachment) -> Bool {
        attachment.mimeType.hasPrefix("image/") || attachment.mimeType == "application/pdf"
    }
}

struct AttachmentRow: View {
    let name: String
    let size: String
    let type: String
    let isOCRSupported: Bool
    let isOCRLoading: Bool
    let onOCRTap: () -> Void

    var icon: String {
        switch type {
        case "pdf": return "doc.fill"
        case "image": return "photo.fill"
        case "doc": return "doc.text.fill"
        default: return "doc.fill"
        }
    }

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading) {
                Text(name)
                    .font(.subheadline)
                Text(size)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if isOCRSupported {
                Button(action: onOCRTap) {
                    if isOCRLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "text.viewfinder")
                            .foregroundColor(Color(hex: "#5856D6"))
                    }
                }
                .buttonStyle(.plain)
            }

            // IMAP 附件下载尚未实现，展示禁用态说明而非假装可用的按钮
            Text("暂不支持下载")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}

#Preview {
    NavigationStack {
        EmailDetailView(email: Email(
            subject: "会议安排",
            senderName: "张三",
            senderEmail: "zhangsan@example.com",
            recipientEmail: "me@example.com",
            body: "你好，\n\n请在本周五下午3点参加项目评审会议。\n\n会议议程：\n1. 项目进度汇报\n2. 问题讨论\n3. 下一步计划\n\n请提前准备相关材料。\n\n谢谢！",
            date: Date(),
            isRead: true,
            hasAttachments: true
        ))
    }
}

// MARK: - OCR 结果视图

struct OCRResultView: View {
    @Environment(\.dismiss) private var dismiss
    let attachment: Attachment
    @ObservedObject var ocrService: OCRService

    @State private var recognizedText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showCopyConfirmation = false
    @State private var detectedLanguages: [String] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 文件信息头
                VStack(spacing: 8) {
                    Image(systemName: iconForMimeType(attachment.mimeType))
                        .font(.system(size: 40))
                        .foregroundColor(.accentColor)

                    Text(attachment.filename)
                        .font(.headline)

                    Text(attachment.sizeFormatted)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemBackground))

                if isLoading {
                    // 加载状态
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)

                        Text("正在识别文字...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        Text("请稍候，这可能需要几秒钟")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = errorMessage {
                    // 错误状态
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 50))
                            .foregroundColor(.orange)

                        Text("识别失败")
                            .font(.headline)

                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)

                        Button("重试") {
                            Task {
                                await performOCR()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if recognizedText.isEmpty {
                    // 无文字状态
                    VStack(spacing: 16) {
                        Image(systemName: "text.slash")
                            .font(.system(size: 50))
                            .foregroundColor(.secondary)

                        Text("未识别到文字")
                            .font(.headline)

                        Text("此图片中可能没有可识别的文字内容")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // 结果展示
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // 语言检测结果
                            if !detectedLanguages.isEmpty {
                                HStack {
                                    Image(systemName: "globe")
                                        .foregroundColor(.secondary)
                                    Text("检测语言: \(detectedLanguages.joined(separator: ", "))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }

                            // 识别结果文本框
                            Text(recognizedText)
                                .font(.body)
                                .textSelection(.enabled)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("文字识别")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }

                if !recognizedText.isEmpty && errorMessage == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 16) {
                            Button(action: shareText) {
                                Image(systemName: "square.and.arrow.up")
                            }

                            Button(action: copyText) {
                                Image(systemName: "doc.on.doc")
                            }
                        }
                    }
                }
            }
            .alert("已复制", isPresented: $showCopyConfirmation) {
                Button("好", role: .cancel) { }
            } message: {
                Text("识别结果已复制到剪贴板")
            }
            .task {
                await performOCR()
            }
        }
    }

    private func performOCR() async {
        isLoading = true
        errorMessage = nil
        recognizedText = ""

        // IMAP 附件下载尚未实现，拿不到附件内容就无法做真实 OCR，
        // 如实提示用户，而不是返回写死的假识别结果
        await MainActor.run {
            errorMessage = "附件内容下载功能尚未实现，暂时无法进行文字识别"
            isLoading = false
        }
    }

    private func copyText() {
        UIPasteboard.general.string = recognizedText
        showCopyConfirmation = true
    }

    private func shareText() {
        let activityVC = UIActivityViewController(
            activityItems: [recognizedText],
            applicationActivities: nil
        )

        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootVC = windowScene.windows.first?.rootViewController {
            rootVC.present(activityVC, animated: true)
        }
    }

    private func iconForMimeType(_ mimeType: String) -> String {
        if mimeType.hasPrefix("image/") {
            return "photo.fill"
        } else if mimeType == "application/pdf" {
            return "doc.fill"
        } else if mimeType.contains("word") || mimeType.contains("document") {
            return "doc.text.fill"
        }
        return "doc.fill"
    }
}
