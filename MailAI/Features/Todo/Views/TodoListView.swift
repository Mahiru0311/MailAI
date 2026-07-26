import SwiftUI
import SwiftData
import EventKit

struct TodoListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TodoItem.createdAt, order: .reverse) private var todos: [TodoItem]
    @State private var selectedFilter: TodoFilter = .all
    @State private var showingAddTodo = false

    // 日历服务
    @StateObject private var reminderService = ReminderService()

    // 状态管理
    @State private var isAddingToCalendar = false
    @State private var showingAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var isRequestingPermission = false

    var filteredTodos: [TodoItem] {
        switch selectedFilter {
        case .all:
            return todos
        case .pending:
            return todos.filter { !$0.isCompleted }
        case .completed:
            return todos.filter { $0.isCompleted }
        case .overdue:
            return todos.filter { todo in
                guard let dueDate = todo.dueDate else { return false }
                return dueDate < Date() && !todo.isCompleted
            }
        }
    }

    var groupedTodos: [String: [TodoItem]] {
        Dictionary(grouping: filteredTodos) { todo in
            if let sourceSubject = todo.sourceEmailSubject {
                return "来自: \(sourceSubject)"
            }
            return "其他"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 筛选器
                TodoFilterBar(selectedFilter: $selectedFilter)

                if todos.isEmpty {
                    EmptyTodoView()
                } else {
                    List {
                        ForEach(groupedTodos.keys.sorted(), id: \.self) { group in
                            Section(header: Text(group)) {
                                ForEach(groupedTodos[group] ?? [], id: \.id) { todo in
                                    TodoRowView(todo: todo)
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) {
                                                deleteTodo(todo)
                                            } label: {
                                                Label("删除", systemImage: "trash")
                                            }
                                        }
                                        .swipeActions(edge: .leading) {
                                            // 添加到日历按钮
                                            Button {
                                                addToCalendar(todo)
                                            } label: {
                                                Label(
                                                    todo.calendarEventId != nil ? "更新日历" : "添加日历",
                                                    systemImage: todo.calendarEventId != nil ? "calendar.badge.clock" : "calendar.badge.plus"
                                                )
                                            }
                                            .tint(.orange)
                                            .disabled(todo.dueDate == nil)

                                            Button {
                                                toggleComplete(todo)
                                            } label: {
                                                Label(
                                                    todo.isCompleted ? "标记未完成" : "标记完成",
                                                    systemImage: todo.isCompleted ? "arrow.uturn.backward" : "checkmark"
                                                )
                                            }
                                            .tint(.green)
                                        }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("待办事项")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showingAddTodo = true }) {
                        Image(systemName: "plus")
                    }
                }

                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(action: { addAllToCalendar() }) {
                            Label("全部添加到日历", systemImage: "calendar.badge.plus")
                        }
                    } label: {
                        Image(systemName: "calendar")
                    }
                }
            }
            .sheet(isPresented: $showingAddTodo) {
                AddTodoView()
            }
            .alert(alertTitle, isPresented: $showingAlert) {
                Button("确定", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
            .task {
                // 检查日历权限
                await checkCalendarPermission()
            }
        }
    }

    // MARK: - 日历权限

    private func checkCalendarPermission() async {
        if !reminderService.checkAuthorizationStatus() {
            isRequestingPermission = true
            do {
                let granted = try await reminderService.requestCalendarAccess()
                reminderService.isAuthorized = granted
                if !granted {
                    alertTitle = "日历权限"
                    alertMessage = "MailAI 需要访问日历才能将待办事项添加到日历。请在设置中授权。"
                    showingAlert = true
                }
            } catch {
                alertTitle = "权限请求失败"
                alertMessage = error.localizedDescription
                showingAlert = true
            }
            isRequestingPermission = false
        } else {
            reminderService.isAuthorized = true
        }
    }

    // MARK: - 添加到日历

    /// 添加单个待办到日历
    private func addToCalendar(_ todo: TodoItem) {
        guard let dueDate = todo.dueDate else {
            alertTitle = "无法添加"
            alertMessage = "此待办事项没有设置截止日期，无法添加到日历。"
            showingAlert = true
            return
        }

        isAddingToCalendar = true

        Task {
            do {
                let extractedTodo = ExtractedTodo(
                    title: todo.title,
                    description: todo.descriptionText,
                    dueDate: dueDate,
                    priority: todo.priority,
                    confidence: 1.0
                )

                if let existingEventId = todo.calendarEventId {
                    // 更新现有事件
                    try reminderService.updateCalendarEvent(
                        eventId: existingEventId,
                        title: todo.title,
                        dueDate: dueDate
                    )
                    alertTitle = "日历已更新"
                    alertMessage = "待办事项已更新到日历事件。"
                } else {
                    // 创建新事件
                    let eventId = try await reminderService.createCalendarEvent(for: extractedTodo)
                    todo.calendarEventId = eventId

                    // 安排通知提醒
                    try await reminderService.scheduleReminderNotification(
                        title: todo.title,
                        body: todo.descriptionText ?? "待办事项提醒",
                        date: dueDate,
                        minutesBefore: 60,
                        identifier: "todo_\(todo.id)"
                    )

                    alertTitle = "添加成功"
                    alertMessage = "待办事项已添加到日历，并将在截止前 1 小时提醒您。"
                }

                try? modelContext.save()
            } catch {
                alertTitle = "添加失败"
                alertMessage = "无法将待办添加到日历：\(error.localizedDescription)"
            }

            isAddingToCalendar = false
            showingAlert = true
        }
    }

    /// 添加所有待办到日历
    private func addAllToCalendar() {
        let pendingTodos = todos.filter { !$0.isCompleted && $0.dueDate != nil && $0.calendarEventId == nil }

        if pendingTodos.isEmpty {
            alertTitle = "无需添加"
            alertMessage = "所有待办事项都已添加到日历，或没有带截止日期的待办。"
            showingAlert = true
            return
        }

        isAddingToCalendar = true
        var successCount = 0
        var failCount = 0

        Task {
            for todo in pendingTodos {
                guard let dueDate = todo.dueDate else { continue }

                do {
                    let extractedTodo = ExtractedTodo(
                        title: todo.title,
                        description: todo.descriptionText,
                        dueDate: dueDate,
                        priority: todo.priority,
                        confidence: 1.0
                    )

                    let eventId = try await reminderService.createCalendarEvent(for: extractedTodo)
                    todo.calendarEventId = eventId

                    try await reminderService.scheduleReminderNotification(
                        title: todo.title,
                        body: todo.descriptionText ?? "待办事项提醒",
                        date: dueDate,
                        minutesBefore: 60,
                        identifier: "todo_\(todo.id)"
                    )

                    successCount += 1
                } catch {
                    failCount += 1
                    print("添加待办 \(todo.title) 到日历失败: \(error)")
                }
            }

            try? modelContext.save()

            if failCount == 0 {
                alertTitle = "添加成功"
                alertMessage = "已成功将 \(successCount) 个待办事项添加到日历。"
            } else {
                alertTitle = "部分成功"
                alertMessage = "成功添加 \(successCount) 个，失败 \(failCount) 个。"
            }

            isAddingToCalendar = false
            showingAlert = true
        }
    }

    // MARK: - 待办操作

    private func toggleComplete(_ todo: TodoItem) {
        todo.isCompleted.toggle()
        todo.completedAt = todo.isCompleted ? Date() : nil
    }

    private func deleteTodo(_ todo: TodoItem) {
        modelContext.delete(todo)
    }
}

// MARK: - 筛选器

enum TodoFilter: String, CaseIterable {
    case all = "全部"
    case pending = "待完成"
    case completed = "已完成"
    case overdue = "已过期"
}

struct TodoFilterBar: View {
    @Binding var selectedFilter: TodoFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(TodoFilter.allCases, id: \.self) { filter in
                    FilterChip(
                        title: filter.rawValue,
                        isSelected: selectedFilter == filter
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedFilter = filter
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 待办行视图

struct TodoRowView: View {
    @Bindable var todo: TodoItem

    var body: some View {
        HStack(spacing: 12) {
            // 完成状态按钮
            Button(action: { todo.isCompleted.toggle() }) {
                Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(todo.isCompleted ? .green : .secondary)
            }
            .buttonStyle(.plain)

            // 待办内容
            VStack(alignment: .leading, spacing: 4) {
                Text(todo.title)
                    .font(.body)
                    .strikethrough(todo.isCompleted)
                    .foregroundColor(todo.isCompleted ? .secondary : .primary)

                if let description = todo.descriptionText, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    // 优先级标签
                    PriorityBadge(priority: todo.priority)

                    // 截止日期
                    if let dueDate = todo.dueDate {
                        DueDateLabel(date: dueDate, isCompleted: todo.isCompleted)
                    }
                }
            }

            Spacer()

            // 日历事件指示器
            if todo.calendarEventId != nil {
                Image(systemName: "calendar")
                    .foregroundColor(.accentColor)
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 优先级标签

struct PriorityBadge: View {
    let priority: TodoPriority

    var body: some View {
        Text(priority.displayName)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(hex: priority.color).opacity(0.15))
            .foregroundColor(Color(hex: priority.color))
            .clipShape(Capsule())
    }
}

// MARK: - 截止日期标签

struct DueDateLabel: View {
    let date: Date
    let isCompleted: Bool

    var isOverdue: Bool {
        date < Date() && !isCompleted
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: isOverdue ? "exclamationmark.circle" : "calendar")
                .font(.caption2)
            Text(date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2)
        }
        .foregroundColor(isOverdue ? .red : .secondary)
    }
}

// MARK: - 空待办视图

struct EmptyTodoView: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(Color(hex: "#34C759").opacity(0.1))
                    .frame(width: 100, height: 100)

                Image(systemName: "checklist")
                    .font(.system(size: 44))
                    .foregroundColor(Color(hex: "#34C759"))
            }

            VStack(spacing: 8) {
                Text("暂无待办事项")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("从邮件中提取的待办事项会显示在这里\n也可以手动添加新的待办")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            // 提示
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb")
                        .foregroundColor(.orange)
                    Text("提示")
                        .font(.caption)
                        .fontWeight(.medium)
                }

                Text("打开邮件详情，点击「提取待办」按钮\nAI 会自动识别邮件中的待办事项")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - 添加待办视图

struct AddTodoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var title = ""
    @State private var description = ""
    @State private var dueDate: Date?
    @State private var priority: TodoPriority = .medium
    @State private var hasDueDate = false

    var body: some View {
        NavigationStack {
            Form {
                Section("标题") {
                    TextField("输入待办事项", text: $title)
                }

                Section("描述（可选）") {
                    TextField("添加描述", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("截止日期") {
                    Toggle("设置截止日期", isOn: $hasDueDate)
                        .onChange(of: hasDueDate) { _, enabled in
                            // 打开开关即给默认日期，避免用户不拨动选择器时截止日期静默丢失
                            if enabled && dueDate == nil {
                                dueDate = Date()
                            }
                        }
                    if hasDueDate {
                        DatePicker("选择日期", selection: Binding(
                            get: { dueDate ?? Date() },
                            set: { dueDate = $0 }
                        ), displayedComponents: [.date, .hourAndMinute])
                    }
                }

                Section("优先级") {
                    Picker("优先级", selection: $priority) {
                        ForEach(TodoPriority.allCases, id: \.self) { priority in
                            Text(priority.displayName).tag(priority)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("新建待办")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveTodo()
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
    }

    private func saveTodo() {
        let todo = TodoItem(
            title: title,
            descriptionText: description.isEmpty ? nil : description,
            dueDate: hasDueDate ? dueDate : nil,
            priority: priority
        )
        modelContext.insert(todo)
        try? modelContext.save()
        dismiss()
    }
}

#Preview {
    TodoListView()
}
