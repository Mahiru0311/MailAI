import SwiftUI

// MARK: - 分类规则视图

struct ClassificationRulesView: View {
    @State private var rules: [ClassificationRule] = []
    @State private var showingAddRule = false
    @State private var editingRule: ClassificationRule?
    @State private var showingDeleteAlert = false
    @State private var ruleToDelete: ClassificationRule?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let ruleEngine = ClassificationRuleEngine()

    var body: some View {
        List {
            if isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if rules.isEmpty {
                ContentUnavailableView {
                    Label("暂无规则", systemImage: "rule")
                } description: {
                    Text("点击右上角按钮添加分类规则")
                } actions: {
                    Button("添加规则") {
                        showingAddRule = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Section {
                    ForEach(rules) { rule in
                        RuleRow(
                            rule: rule,
                            onToggle: { toggleRule(rule) },
                            onEdit: { editingRule = rule },
                            onDelete: {
                                ruleToDelete = rule
                                showingDeleteAlert = true
                            }
                        )
                    }
                    .onMove(perform: moveRule)
                } header: {
                    Text("规则列表")
                } footer: {
                    Text("规则按优先级从高到低执行。拖动可调整顺序。")
                }

                Section {
                    Button(action: createDefaultRules) {
                        Label("创建示例规则", systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("创建一些常用的分类规则作为参考。")
                }
            }

            if let error = errorMessage {
                Section {
                    Text(error)
                        .foregroundColor(.red)
                        .font(.caption)
                }
            }
        }
        .navigationTitle("分类规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: { showingAddRule = true }) {
                    Image(systemName: "plus")
                }
            }

            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
        }
        .sheet(isPresented: $showingAddRule) {
            RuleEditorView(
                rule: nil,
                onSave: { newRule in
                    Task {
                        await saveRule(newRule)
                    }
                }
            )
        }
        .sheet(item: $editingRule) { rule in
            RuleEditorView(
                rule: rule,
                onSave: { updatedRule in
                    Task {
                        await updateRule(updatedRule)
                    }
                }
            )
        }
        .alert("删除规则", isPresented: $showingDeleteAlert) {
            Button("取消", role: .cancel) {
                ruleToDelete = nil
            }
            Button("删除", role: .destructive) {
                if let rule = ruleToDelete {
                    Task {
                        await deleteRule(rule)
                    }
                }
            }
        } message: {
            Text("确定要删除规则「\(ruleToDelete?.name ?? "")」吗？")
        }
        .task {
            await loadRules()
        }
    }

    private func loadRules() async {
        isLoading = true
        rules = await ruleEngine.loadRules()
        isLoading = false
    }

    private func saveRule(_ rule: ClassificationRule) async {
        do {
            try await ruleEngine.addRule(rule)
            await loadRules()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateRule(_ rule: ClassificationRule) async {
        do {
            try await ruleEngine.updateRule(rule)
            await loadRules()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteRule(_ rule: ClassificationRule) async {
        do {
            try await ruleEngine.deleteRule(id: rule.id)
            await loadRules()
        } catch {
            errorMessage = error.localizedDescription
        }
        ruleToDelete = nil
    }

    private func toggleRule(_ rule: ClassificationRule) {
        Task {
            do {
                try await ruleEngine.toggleRule(id: rule.id)
                await loadRules()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func moveRule(from source: IndexSet, to destination: Int) {
        rules.move(fromOffsets: source, toOffset: destination)

        // 更新优先级
        for (index, var rule) in rules.enumerated() {
            rule.priority = rules.count - index
            rules[index] = rule
        }

        Task {
            do {
                try await ruleEngine.saveRules(rules)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func createDefaultRules() {
        Task {
            do {
                try await ruleEngine.createDefaultRules()
                await loadRules()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - 规则行

struct RuleRow: View {
    let rule: ClassificationRule
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // 启用开关
                Toggle("", isOn: Binding(
                    get: { rule.isEnabled },
                    set: { _ in onToggle() }
                ))
                .labelsHidden()
                .scaleEffect(0.8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.name)
                        .font(.headline)
                        .foregroundColor(rule.isEnabled ? .primary : .secondary)

                    HStack(spacing: 4) {
                        // 目标分类
                        HStack(spacing: 4) {
                            Image(systemName: rule.targetCategory.icon)
                                .font(.caption2)
                            Text(rule.targetCategory.displayName)
                                .font(.caption)
                        }
                        .foregroundColor(Color(hex: rule.targetCategory.color))

                        Text("•")
                            .foregroundColor(.secondary)

                        // 优先级
                        Text("优先级 \(rule.priority)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()
            }

            // 条件描述
            Text(rule.conditionsDescription)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            Button(action: onEdit) {
                Label("编辑", systemImage: "pencil")
            }

            Button(role: .destructive, action: onDelete) {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("删除", systemImage: "trash")
            }

            Button(action: onEdit) {
                Label("编辑", systemImage: "pencil")
            }
            .tint(.orange)
        }
    }
}

// MARK: - 规则编辑器视图

struct RuleEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let rule: ClassificationRule?
    let onSave: (ClassificationRule) -> Void

    @State private var name: String = ""
    @State private var conditions: [RuleCondition] = []
    @State private var targetCategory: EmailCategory = .work
    @State private var isEnabled: Bool = true
    @State private var showingAddCondition = false
    @State private var editingConditionIndex: Int?
    @State private var validationErrors: [String] = []

    private let ruleEngine = ClassificationRuleEngine()

    var body: some View {
        NavigationStack {
            Form {
                Section("规则名称") {
                    TextField("输入规则名称", text: $name)
                }

                Section("匹配条件") {
                    if conditions.isEmpty {
                        Text("暂无条件，点击下方添加")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    } else {
                        ForEach(Array(conditions.enumerated()), id: \.offset) { index, condition in
                            ConditionRow(condition: condition) {
                                editingConditionIndex = index
                            }
                        }
                        .onDelete(perform: deleteCondition)
                    }

                    Button(action: { showingAddCondition = true }) {
                        Label("添加条件", systemImage: "plus.circle")
                    }
                }

                Section("目标分类") {
                    Picker("分类", selection: $targetCategory) {
                        ForEach(EmailCategory.allCases, id: \.self) { category in
                            HStack {
                                Image(systemName: category.icon)
                                Text(category.displayName)
                            }
                            .tag(category)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("设置") {
                    Toggle("启用规则", isOn: $isEnabled)
                }

                if !validationErrors.isEmpty {
                    Section("错误") {
                        ForEach(validationErrors, id: \.self) { error in
                            Text(error)
                                .foregroundColor(.red)
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle(rule == nil ? "添加规则" : "编辑规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveRule()
                    }
                    .disabled(name.isEmpty || conditions.isEmpty)
                }
            }
            .sheet(isPresented: $showingAddCondition) {
                ConditionEditorView(
                    condition: nil,
                    onSave: { newCondition in
                        conditions.append(newCondition)
                    }
                )
            }
            .sheet(item: Binding(
                get: { editingConditionIndex.wrapper },
                set: { editingConditionIndex = $0?.index }
            )) { wrapper in
                ConditionEditorView(
                    condition: conditions[wrapper.index],
                    onSave: { updatedCondition in
                        conditions[wrapper.index] = updatedCondition
                    }
                )
            }
            .onAppear {
                if let rule = rule {
                    name = rule.name
                    conditions = rule.conditions
                    targetCategory = rule.targetCategory
                    isEnabled = rule.isEnabled
                }
            }
        }
    }

    private func deleteCondition(at offsets: IndexSet) {
        conditions.remove(atOffsets: offsets)
    }

    private func saveRule() {
        validationErrors = []

        let newRule = ClassificationRule(
            id: rule?.id ?? UUID(),
            name: name,
            conditions: conditions,
            targetCategory: targetCategory,
            isEnabled: isEnabled,
            createdAt: rule?.createdAt ?? Date(),
            priority: rule?.priority ?? 0
        )

        // 验证规则
        Task {
            validationErrors = await ruleEngine.validateRule(newRule)
            if validationErrors.isEmpty {
                onSave(newRule)
                dismiss()
            }
        }
    }
}

// MARK: - 条件行

struct ConditionRow: View {
    let condition: RuleCondition
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            HStack {
                Image(systemName: iconForCondition(condition))
                    .foregroundColor(.accentColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(condition.typeName)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text(condition.value)
                        .font(.subheadline)
                        .foregroundColor(.primary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func iconForCondition(_ condition: RuleCondition) -> String {
        switch condition {
        case .senderContains, .senderDomain:
            return "person"
        case .subjectContains, .subjectContainsAny:
            return "text.alignleft"
        case .bodyContains, .bodyContainsAny:
            return "doc.text"
        }
    }
}

// MARK: - 条件编辑器视图

struct ConditionEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let condition: RuleCondition?
    let onSave: (RuleCondition) -> Void

    @State private var conditionType: ConditionType = .subjectContains
    @State private var keyword: String = ""
    @State private var validationError: String?

    /// 支持逗号分隔的条件类型（主题/正文有对应的 *ContainsAny 条件）
    private var supportsMultipleKeywords: Bool {
        conditionType == .subjectContains || conditionType == .bodyContains
    }

    /// 按英文/中文逗号拆分关键词，去除空白与空项
    private var keywordList: [String] {
        keyword
            .split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    enum ConditionType: String, CaseIterable {
        case senderContains = "发件人"
        case subjectContains = "主题"
        case bodyContains = "正文"
        case senderDomain = "发件人域名"

        var condition: RuleCondition {
            switch self {
            case .senderContains:
                return .senderContains("")
            case .subjectContains:
                return .subjectContains("")
            case .bodyContains:
                return .bodyContains("")
            case .senderDomain:
                return .senderDomain("")
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("条件类型") {
                    Picker("类型", selection: $conditionType) {
                        ForEach(ConditionType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("关键词") {
                    TextField("输入关键词", text: $keyword)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()

                    if supportsMultipleKeywords {
                        Text("提示：可输入多个关键词，用逗号分隔，任一匹配即生效")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("提示：仅支持单个关键词")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if let error = validationError {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Text("示例：")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("发件人：boss")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("主题：会议, meeting, 邀请")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("域名：company.com")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(condition == nil ? "添加条件" : "编辑条件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveCondition()
                    }
                    .disabled(keyword.isEmpty)
                }
            }
            .onAppear {
                if let condition = condition {
                    keyword = condition.value
                    switch condition {
                    case .senderContains:
                        conditionType = .senderContains
                    case .subjectContains:
                        conditionType = .subjectContains
                    case .bodyContains:
                        conditionType = .bodyContains
                    case .senderDomain:
                        conditionType = .senderDomain
                    case .subjectContainsAny:
                        conditionType = .subjectContains
                    case .bodyContainsAny:
                        conditionType = .bodyContains
                    }
                }
            }
        }
    }

    private func saveCondition() {
        validationError = nil

        // 按逗号（含中文逗号）拆分关键词
        let keywords = keywordList
        guard let firstKeyword = keywords.first else {
            validationError = "请输入有效的关键词"
            return
        }

        let newCondition: RuleCondition
        switch conditionType {
        case .senderContains:
            guard keywords.count == 1 else {
                validationError = "发件人条件仅支持单个关键词"
                return
            }
            newCondition = .senderContains(firstKeyword)
        case .subjectContains:
            // 多个关键词使用「任一匹配」条件，避免整串关键词永远匹配不上
            newCondition = keywords.count > 1
                ? .subjectContainsAny(keywords)
                : .subjectContains(firstKeyword)
        case .bodyContains:
            newCondition = keywords.count > 1
                ? .bodyContainsAny(keywords)
                : .bodyContains(firstKeyword)
        case .senderDomain:
            guard keywords.count == 1 else {
                validationError = "域名条件仅支持单个关键词"
                return
            }
            newCondition = .senderDomain(firstKeyword)
        }

        onSave(newCondition)
        dismiss()
    }
}

// MARK: - Extension for optional Int

struct IndexWrapper: Identifiable {
    let index: Int
    var id: Int { index }
}

extension Int? {
    var wrapper: IndexWrapper? {
        guard let value = self else { return nil }
        return IndexWrapper(index: value)
    }
}

#Preview {
    NavigationStack {
        ClassificationRulesView()
    }
}
