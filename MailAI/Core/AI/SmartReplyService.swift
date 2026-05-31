import Foundation

// MARK: - 智能回复结构

struct SmartReply: Identifiable, Equatable {
    let id: UUID
    let text: String
    let tone: SmartReplyTone
    let confidence: Double

    init(
        id: UUID = UUID(),
        text: String,
        tone: SmartReplyTone,
        confidence: Double
    ) {
        self.id = id
        self.text = text
        self.tone = tone
        self.confidence = confidence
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

actor SmartReplyService {

    // MARK: - 回复意图检测

    enum EmailIntent {
        case thanks        // 感谢
        case inquiry       // 询问
        case request       // 请求
        case notification  // 通知
        case meeting       // 会议
        case general       // 一般
    }

    // MARK: - 模板回复库

    private let formalReplies: [EmailIntent: [String]] = [
        .thanks: [
            "感谢您的来信，我会尽快处理。",
            "谢谢您的告知，我会认真考虑。",
            "感谢您的耐心等待，我将尽快回复。",
            "收到，感谢您的通知。"
        ],
        .inquiry: [
            "感谢您的询问，请允许我核实后尽快回复您。",
            "关于您提到的问题，我需要进一步了解详情。",
            "感谢您的提问，我会尽快为您提供准确信息。",
            "您的咨询已收到，我将仔细研究后回复。"
        ],
        .request: [
            "感谢您的请求，我会按流程处理。",
            "收到您的请求，我将尽快安排处理。",
            "您的请求已记录，我们会尽快处理。",
            "感谢您的信任，我会认真对待您的请求。"
        ],
        .notification: [
            "已知悉，感谢通知。",
            "收到通知，我会按要求执行。",
            "感谢提醒，我会注意相关事项。",
            "已收到通知，感谢告知。"
        ],
        .meeting: [
            "感谢会议邀请，我将准时参加。",
            "收到会议邀请，我将确认后回复。",
            "感谢您的会议安排，我会准时参加。",
            "已收到会议邀请，请确认我的参会信息。"
        ],
        .general: [
            "感谢您的来信，我会尽快处理。",
            "收到来信，感谢您的联系。",
            "感谢您的沟通，我将尽快回复。",
            "已收到邮件，感谢您的来信。"
        ]
    ]

    private let friendlyReplies: [EmailIntent: [String]] = [
        .thanks: [
            "太感谢了！收到啦！",
            "谢谢！很高兴收到你的消息！",
            "感谢感谢！我会尽快处理的！",
            "谢谢！有消息我会告诉你的！"
        ],
        .inquiry: [
            "谢谢你的问题！让我看看怎么回答你～",
            "收到！我查一下再告诉你哦～",
            "好问题！我来帮你看看～",
            "谢谢你的询问！我尽快给你回复！"
        ],
        .request: [
            "收到请求！没问题，我来帮你处理～",
            "好的！我会尽快搞定的！",
            "收到！我这就帮你看看！",
            "好的好的，我来处理一下～"
        ],
        .notification: [
            "知道啦！谢谢通知～",
            "收到！感谢提醒！",
            "好的！我记住了！",
            "谢谢告知！"
        ],
        .meeting: [
            "好嘞！会议见！",
            "收到！到时候见～",
            "好的！我会准时到的！",
            "没问题！会议见啦～"
        ],
        .general: [
            "收到！感谢联系～",
            "谢谢！有消息我会告诉你的！",
            "好嘞！收到啦！",
            "感谢！我会尽快处理的！"
        ]
    ]

    private let briefReplies: [EmailIntent: [String]] = [
        .thanks: [
            "谢谢！",
            "收到，感谢！",
            "感谢，已阅。",
            "谢谢告知。"
        ],
        .inquiry: [
            "收到，我会尽快回复。",
            "了解，查收中。",
            "收到，稍后回复。",
            "明白，尽快处理。"
        ],
        .request: [
            "收到，已处理。",
            "好的，收到。",
            "了解，着手处理。",
            "收到，明白。"
        ],
        .notification: [
            "已知悉。",
            "收到。",
            "已阅。",
            "了解。"
        ],
        .meeting: [
            "收到，确认参加。",
            "好的，准时到。",
            "收到，参加。",
            "确认，谢谢。"
        ],
        .general: [
            "收到，谢谢。",
            "好的，了解。",
            "已阅，感谢。",
            "收到。"
        ]
    ]

    // MARK: - 生成智能回复

    /// 根据邮件内容生成智能回复候选
    /// - Parameter email: 邮件对象
    /// - Returns: 智能回复数组
    func generateSmartReplies(for email: Email) -> [SmartReply] {
        let intent = detectIntent(from: email)
        var replies: [SmartReply] = []

        // 生成正式回复
        let formalTemplates = formalReplies[intent] ?? formalReplies[.general]!
        let formalReply = SmartReply(
            text: formalTemplates.randomElement() ?? "感谢您的来信。",
            tone: .formal,
            confidence: calculateConfidence(for: intent, in: email)
        )
        replies.append(formalReply)

        // 生成友好回复
        let friendlyTemplates = friendlyReplies[intent] ?? friendlyReplies[.general]!
        let friendlyReply = SmartReply(
            text: friendlyTemplates.randomElement() ?? "收到！感谢～",
            tone: .friendly,
            confidence: calculateConfidence(for: intent, in: email) * 0.95
        )
        replies.append(friendlyReply)

        // 生成简短回复
        let briefTemplates = briefReplies[intent] ?? briefReplies[.general]!
        let briefReply = SmartReply(
            text: briefTemplates.randomElement() ?? "收到。",
            tone: .brief,
            confidence: calculateConfidence(for: intent, in: email) * 0.9
        )
        replies.append(briefReply)

        return replies
    }

    /// 检测邮件意图
    private func detectIntent(from email: Email) -> EmailIntent {
        let combinedText = "\(email.subject) \(email.body)".lowercased()

        // 感谢意图
        let thanksKeywords = ["感谢", "谢谢", "thank", "thanks", "grateful", "appreciate"]
        if thanksKeywords.contains(where: { combinedText.contains($0) }) {
            return .thanks
        }

        // 询问意图
        let inquiryKeywords = ["请问", "能否", "可以", "是否", "怎样", "如何", "？", "?", "help", "question", "wondering", "clarify"]
        if inquiryKeywords.contains(where: { combinedText.contains($0) }) {
            return .inquiry
        }

        // 请求意图
        let requestKeywords = ["请", "麻烦", "需要", "希望", "期待", "请求", "please", "request", "need", "require", "would like"]
        if requestKeywords.contains(where: { combinedText.contains($0) }) {
            return .request
        }

        // 会议意图
        let meetingKeywords = ["会议", "meeting", "conference", "日程", "邀请", "calendar", "邀请您参加"]
        if meetingKeywords.contains(where: { combinedText.contains($0) }) {
            return .meeting
        }

        // 通知意图
        let notificationKeywords = ["通知", "提醒", "alert", "notification", "系统", "system", "公告"]
        if notificationKeywords.contains(where: { combinedText.contains($0) }) {
            return .notification
        }

        return .general
    }

    /// 计算回复置信度
    private func calculateConfidence(for intent: EmailIntent, in email: Email) -> Double {
        let combinedText = "\(email.subject) \(email.body)".lowercased()
        var confidence = 0.7 // 基础置信度

        // 根据文本长度调整
        if email.body.count > 100 {
            confidence += 0.1
        } else if email.body.count < 20 {
            confidence -= 0.1
        }

        // 根据意图匹配度调整
        switch intent {
        case .thanks:
            let keywords = ["感谢", "谢谢", "thank", "thanks"]
            if keywords.contains(where: { combinedText.contains($0) }) {
                confidence += 0.1
            }
        case .inquiry:
            let keywords = ["请问", "能否", "?", "question"]
            if keywords.contains(where: { combinedText.contains($0) }) {
                confidence += 0.1
            }
        case .request:
            let keywords = ["请", "需要", "please"]
            if keywords.contains(where: { combinedText.contains($0) }) {
                confidence += 0.1
            }
        case .meeting:
            let keywords = ["会议", "meeting", "邀请"]
            if keywords.contains(where: { combinedText.contains($0) }) {
                confidence += 0.1
            }
        case .notification:
            let keywords = ["通知", "提醒", "alert"]
            if keywords.contains(where: { combinedText.contains($0) }) {
                confidence += 0.1
            }
        case .general:
            break
        }

        return min(max(confidence, 0.5), 1.0)
    }

    /// 生成自定义回复（基于模板）
    func generateCustomReply(for email: Email, tone: SmartReplyTone) -> String {
        let intent = detectIntent(from: email)

        let templates: [EmailIntent: [String]]
        switch tone {
        case .formal:
            templates = formalReplies
        case .friendly:
            templates = friendlyReplies
        case .brief:
            templates = briefReplies
        }

        let replyTemplates = templates[intent] ?? templates[.general]!
        return replyTemplates.randomElement() ?? "收到，感谢来信。"
    }
}
