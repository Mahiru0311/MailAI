import Foundation

// MARK: - 分类规则引擎

actor ClassificationRuleEngine {

    private let rulesKey = "classification_rules"
    private var cachedRules: [ClassificationRule] = []
    private var isLoaded = false

    // MARK: - 加载规则

    /// 从存储加载所有规则
    func loadRules() async -> [ClassificationRule] {
        if isLoaded {
            return cachedRules
        }

        guard let data = UserDefaults.standard.data(forKey: rulesKey),
              let storage = try? JSONDecoder().decode(RulesStorage.self, from: data) else {
            cachedRules = []
            isLoaded = true
            return cachedRules
        }

        cachedRules = storage.rules.sorted { $0.priority > $1.priority }
        isLoaded = true
        return cachedRules
    }

    // MARK: - 保存规则

    /// 保存规则到存储
    func saveRules(_ rules: [ClassificationRule]) async throws {
        cachedRules = rules.sorted { $0.priority > $1.priority }
        let storage = RulesStorage(rules: cachedRules)
        let data = try JSONEncoder().encode(storage)
        UserDefaults.standard.set(data, forKey: rulesKey)
    }

    // MARK: - 添加规则

    /// 添加新规则
    func addRule(_ rule: ClassificationRule) async throws {
        var rules = await loadRules()
        rules.append(rule)
        try await saveRules(rules)
    }

    // MARK: - 更新规则

    /// 更新现有规则
    func updateRule(_ rule: ClassificationRule) async throws {
        var rules = await loadRules()
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
            try await saveRules(rules)
        }
    }

    // MARK: - 删除规则

    /// 删除规则
    func deleteRule(id: UUID) async throws {
        var rules = await loadRules()
        rules.removeAll { $0.id == id }
        try await saveRules(rules)
    }

    // MARK: - 启用/禁用规则

    /// 切换规则启用状态
    func toggleRule(id: UUID) async throws {
        var rules = await loadRules()
        if let index = rules.firstIndex(where: { $0.id == id }) {
            rules[index].isEnabled.toggle()
            try await saveRules(rules)
        }
    }

    // MARK: - 评估规则

    /// 评估邮件并返回匹配的分类
    /// - Parameters:
    ///   - email: 邮件对象
    ///   - defaultCategory: 默认分类（如果没有任何规则匹配）
    /// - Returns: 匹配的分类
    func evaluate(email: Email, defaultCategory: EmailCategory = .general) async -> EmailCategory {
        let rules = await loadRules()

        // 按优先级从高到低检查规则
        for rule in rules where rule.isEnabled {
            if rule.matches(email: email) {
                return rule.targetCategory
            }
        }

        return defaultCategory
    }

    /// 评估邮件并返回所有匹配的规则
    func evaluateWithRules(email: Email) async -> [ClassificationRule] {
        let rules = await loadRules()
        return rules.filter { $0.isEnabled && $0.matches(email: email) }
    }

    // MARK: - 批量评估

    /// 批量评估多封邮件
    func batchEvaluate(emails: [Email]) async -> [String: EmailCategory] {
        var results: [String: EmailCategory] = [:]

        for email in emails {
            let category = await evaluate(email: email)
            results[email.id] = category
        }

        return results
    }

    // MARK: - 获取启用的规则

    /// 获取所有已启用的规则
    func getEnabledRules() async -> [ClassificationRule] {
        let rules = await loadRules()
        return rules.filter { $0.isEnabled }
    }

    // MARK: - 规则优先级

    /// 调整规则优先级
    func reorderRule(id: UUID, newPriority: Int) async throws {
        var rules = await loadRules()
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }

        rules[index].priority = newPriority
        try await saveRules(rules)
    }

    /// 将规则移到指定位置
    func moveRule(id: UUID, to destination: Int) async throws {
        var rules = await loadRules()
        guard let sourceIndex = rules.firstIndex(where: { $0.id == id }) else { return }

        let rule = rules.remove(at: sourceIndex)
        let targetIndex = max(0, min(destination, rules.count))
        rules.insert(rule, at: targetIndex)

        // 更新所有规则的优先级
        for (index, var rule) in rules.enumerated() {
            rule.priority = rules.count - index
            rules[index] = rule
        }

        try await saveRules(rules)
    }

    // MARK: - 导入/导出规则

    /// 导出规则为 JSON 字符串
    func exportRules() async -> String? {
        let rules = await loadRules()
        guard let data = try? JSONEncoder().encode(rules) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 从 JSON 字符串导入规则
    func importRules(from json: String) async throws {
        guard let data = json.data(using: .utf8),
              let importedRules = try? JSONDecoder().decode([ClassificationRule].self, from: data) else {
            throw ClassificationRuleError.invalidFormat
        }

        // 为导入的规则分配新的 ID
        let newRules = importedRules.map { rule -> ClassificationRule in
            var newRule = rule
            newRule = ClassificationRule(
                id: UUID(),
                name: rule.name,
                conditions: rule.conditions,
                targetCategory: rule.targetCategory,
                isEnabled: false, // 导入的规则默认禁用
                createdAt: Date(),
                priority: rule.priority
            )
            return newRule
        }

        var existingRules = await loadRules()
        existingRules.append(contentsOf: newRules)
        try await saveRules(existingRules)
    }

    // MARK: - 默认规则

    /// 创建默认规则
    func createDefaultRules() async throws {
        let defaultRules: [ClassificationRule] = [
            ClassificationRule(
                name: "来自公司的邮件",
                conditions: [.senderDomain("company.com")],
                targetCategory: .work,
                priority: 10
            ),
            ClassificationRule(
                name: "会议邀请",
                conditions: [.subjectContainsAny(["会议", "meeting", "邀请", "invitation"])],
                targetCategory: .meeting,
                priority: 8
            ),
            ClassificationRule(
                name: "系统通知",
                conditions: [.senderDomain("noreply"), .subjectContainsAny(["通知", "alert", "notification"])],
                targetCategory: .notification,
                priority: 6
            ),
            ClassificationRule(
                name: "个人邮件",
                conditions: [.bodyContainsAny(["朋友", "家人", "周末", "聚会"])],
                targetCategory: .personal,
                priority: 4
            )
        ]

        try await saveRules(defaultRules)
    }

    // MARK: - 验证规则

    /// 验证规则的条件是否有效
    func validateRule(_ rule: ClassificationRule) -> [String] {
        var errors: [String] = []

        if rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("规则名称不能为空")
        }

        if rule.conditions.isEmpty {
            errors.append("规则至少需要一个条件")
        }

        for condition in rule.conditions {
            if condition.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("条件「\(condition.typeName)」的值不能为空")
            }
        }

        return errors
    }
}

// MARK: - 规则引擎错误

enum ClassificationRuleError: Error, LocalizedError {
    case invalidFormat
    case ruleNotFound
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "规则格式无效"
        case .ruleNotFound:
            return "规则不存在"
        case .saveFailed:
            return "保存规则失败"
        }
    }
}
