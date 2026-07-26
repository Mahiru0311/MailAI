import Foundation

// MARK: - 智能回复结构

struct SmartReply: Identifiable, Equatable {
    let id: UUID
    let text: String
    let tone: SmartReplyTone
    /// 已废弃语义：仅为保持调用方接口兼容而保留，不再伪造置信度数字，恒为 0
    let confidence: Double
    /// 是否为本地模板回复（未配置 OpenAI 时的诚实降级，非 AI 生成）
    let isTemplate: Bool

    init(
        id: UUID = UUID(),
        text: String,
        tone: SmartReplyTone,
        confidence: Double = 0,
        isTemplate: Bool = false
    ) {
        self.id = id
        self.text = text
        self.tone = tone
        self.confidence = confidence
        self.isTemplate = isTemplate
    }
}

// MARK: - 回复语气

enum SmartReplyTone: String, CaseIterable {
    case formal = "FORMAL"
    case friendly = "FRIENDLY"
    case brief = "BRIEF"

    var displayName: String {
        switch self {
        case .formal: return "正式"
        case .friendly: return "友好"
        case .brief: return "简短"
        }
    }

    var icon: String {
        switch self {
        case .formal: return "briefcase"
        case .friendly: return "face.smiling"
        case .brief: return "bolt"
        }
    }
}

// MARK: - 智能回复服务

/// 智能回复服务：配置 OpenAI 时由 AI 根据邮件内容生成候选回复；
/// 未配置时返回固定的通用礼貌回复模板（isTemplate = true），不伪装成 AI 结果
actor SmartReplyService {

    // MARK: - 固定模板回复（诚实降级，无随机性、无伪造置信度）

    private static let templateReplies: [(tone: SmartReplyTone, text: String)] = [
        (.formal, "您好，来信已收到，我会尽快查看并回复您。"),
        (.friendly, "收到啦，谢谢来信！我看完就回复你～"),
        (.brief, "已收到，稍后回复。")
    ]

    // MARK: - 生成智能回复

    /// 根据邮件内容生成智能回复候选
    /// - Parameter email: 邮件对象
    /// - Returns: 智能回复数组（3 条：正式 / 友好 / 简短）
    func generateSmartReplies(for email: Email) async -> [SmartReply] {
        // 配置了 OpenAI 时使用真实 AI 生成
        if let client = configuredOpenAIClient() {
            let emailContext = buildEmailContext(for: email)
            do {
                let replies = try await client.generateReplies(emailBody: emailContext)
                let tones: [SmartReplyTone] = [.formal, .friendly, .brief]
                return zip(replies, tones).map { text, tone in
                    SmartReply(text: text, tone: tone, isTemplate: false)
                }
            } catch {
                print("[SmartReply] OpenAI 生成回复失败，降级为模板回复: \(error)")
            }
        }

        // 未配置 OpenAI（或请求失败）时返回固定模板回复
        return SmartReplyService.templateReplies.map { template in
            SmartReply(text: template.text, tone: template.tone, isTemplate: true)
        }
    }

    /// 生成指定语气的回复
    /// - 配置 OpenAI 时无法保证单条生成，此方法返回该语气的固定模板文本（供调用方兜底使用）
    func generateCustomReply(for email: Email, tone: SmartReplyTone) -> String {
        let template = SmartReplyService.templateReplies.first { $0.tone == tone }
        return template?.text ?? "已收到，稍后回复。"
    }

    // MARK: - 私有辅助

    /// 拼接供 AI 参考的邮件上下文
    private func buildEmailContext(for email: Email) -> String {
        var parts: [String] = []
        let subject = email.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subject.isEmpty {
            parts.append("Subject: \(subject)")
        }
        parts.append(email.body)
        return parts.joined(separator: "\n\n")
    }

    private func configuredOpenAIClient() -> OpenAIClient? {
        let configuration = AIProviderConfiguration.current()
        guard configuration.canUseOpenAI,
              let apiKey = configuration.openAIAPIKey else {
            return nil
        }

        return OpenAIClient(apiKey: apiKey, model: configuration.openAIModel)
    }
}
