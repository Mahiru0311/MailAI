import Foundation

enum AIProviderSelection: String {
    case openai
    case anthropic
    case local
}

struct AIProviderConfiguration {
    let provider: AIProviderSelection
    let openAIAPIKey: String?
    let openAIModel: String
    let anthropicAPIKey: String?

    static func current() -> AIProviderConfiguration {
        SecureStore.shared.migrateLegacyValues()

        let defaults = UserDefaults.standard
        let provider = AIProviderSelection(rawValue: defaults.string(forKey: "aiProvider")?.lowercased() ?? "openai") ?? .local
        let openAIModel = defaults.string(forKey: "openaiModel")?.trimmedNonEmpty ?? "gpt-4.1-mini"

        return AIProviderConfiguration(
            provider: provider,
            openAIAPIKey: SecureStore.shared.string(for: .openAIAPIKey)?.trimmedNonEmpty,
            openAIModel: openAIModel,
            anthropicAPIKey: SecureStore.shared.string(for: .anthropicAPIKey)?.trimmedNonEmpty
        )
    }

    var canUseOpenAI: Bool {
        provider == .openai && openAIAPIKey != nil
    }
}

enum OpenAIClientError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case invalidResponse
    case missingOutputText
    case invalidStructuredOutput
    case truncated
    case requestFailed(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "未配置 OpenAI API Key。"
        case .invalidURL:
            return "OpenAI 接口地址无效。"
        case .invalidResponse:
            return "OpenAI 返回了无法解析的响应。"
        case .missingOutputText:
            return "OpenAI 未返回可用文本。"
        case .invalidStructuredOutput:
            return "OpenAI 返回的数据结构不符合预期。"
        case .truncated:
            return "邮件内容过长，AI 输出被截断，请缩短内容后重试。"
        case .requestFailed(let statusCode, let message):
            return "OpenAI 请求失败（\(statusCode)）：\(message)"
        }
    }
}

final class OpenAIClient {
    private let session: URLSession
    private let apiKey: String
    private let model: String
    private let endpoint = URL(string: "https://api.openai.com/v1/responses")

    init(apiKey: String, model: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    func summarizeEmail(_ text: String) async throws -> EnhancedSummary {
        let instructions = """
        You are an email copilot.
        Analyze the email body and return JSON only.
        Required schema:
        {
          "summary": "string",
          "keyPoints": ["string"],
          "keywords": ["string"],
          "sentiment": "positive|negative|neutral",
          "emailType": "general|reply|forward|meetingInvite|notification|invoice|advertisement"
        }
        Rules:
        - summary must be concise and high signal, under 160 Chinese characters or equivalent.
        - keyPoints must contain at most 5 items.
        - keywords must contain at most 8 items.
        - If the text is empty or not informative, return a cautious minimal result instead of hallucinating.
        """

        let responseText = try await generateText(
            instructions: instructions,
            input: text,
            maxOutputTokens: 700
        )

        let payload = try decodeJSON(OpenAISummaryPayload.self, from: responseText)
        return EnhancedSummary(
            summary: payload.summary.trimmedNonEmpty ?? "无法生成摘要",
            keyPoints: Array((payload.keyPoints ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(5)),
            keywords: Array((payload.keywords ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(8)),
            sentiment: Sentiment(rawValue: payload.sentiment?.lowercased() ?? "") ?? .neutral,
            emailType: mapEmailType(payload.emailType)
        )
    }

    func translate(_ text: String, sourceLanguage: String, targetLanguage: String) async throws -> String {
        let targetLanguageName = displayName(for: targetLanguage)
        let sourceLanguageName = displayName(for: sourceLanguage)
        let instructions = """
        You are a professional email translator.
        Translate the user's text from \(sourceLanguageName) to \(targetLanguageName).
        Preserve formatting, line breaks, numbered lists, bullet points, URLs, email addresses, names, code, dates, and signatures.
        Return only the translated text with no explanations, notes, or markdown fences.
        """

        let responseText = try await generateText(
            instructions: instructions,
            input: text,
            maxOutputTokens: max(700, min(text.count * 2, 8000))
        )

        return responseText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 根据邮件正文生成候选回复（3 条：正式 / 友好 / 简短）
    func generateReplies(emailBody: String) async throws -> [String] {
        let instructions = """
        You are an email copilot generating reply suggestions.
        Read the email body and return JSON only.
        Required schema:
        {"replies":["string"]}
        Rules:
        - Return exactly 3 candidate replies written from the recipient's perspective.
        - The 1st reply must be formal, the 2nd friendly, the 3rd brief.
        - Write each reply in the same language as the email.
        - Each reply must be self-contained, polite, and at most 2 sentences.
        - Do not invent facts that are not in the email.
        """

        let responseText = try await generateText(
            instructions: instructions,
            input: emailBody,
            maxOutputTokens: 600
        )

        let payload = try decodeJSON(OpenAIRepliesPayload.self, from: responseText)
        let replies = payload.replies.compactMap { $0.trimmedNonEmpty }
        guard !replies.isEmpty else {
            throw OpenAIClientError.invalidStructuredOutput
        }
        return Array(replies.prefix(3))
    }

    func extractTodos(from text: String) async throws -> [ExtractedTodo] {
        let nowFormatter = ISO8601DateFormatter()
        nowFormatter.formatOptions = [.withInternetDateTime]

        let instructions = """
        You are extracting actionable todos from emails.
        Return JSON only in this schema:
        {
          "todos": [
            {
              "title": "string",
              "description": "string or null",
              "dueDate": "ISO8601 string or null",
              "priority": "LOW|MEDIUM|HIGH",
              "confidence": 0.0
            }
          ]
        }
        Rules:
        - Extract only actionable tasks for the recipient.
        - Deduplicate overlapping items.
        - Limit to 10 items.
        - Resolve relative dates against current time \(nowFormatter.string(from: Date())) in timezone \(TimeZone.current.identifier).
        - If there is no actionable task, return {"todos":[]}.
        """

        let responseText = try await generateText(
            instructions: instructions,
            input: text,
            maxOutputTokens: 900
        )

        let payload = try decodeJSON(OpenAITodoPayload.self, from: responseText)
        return Array(payload.todos.prefix(10)).map { item in
            ExtractedTodo(
                title: item.title.trimmingCharacters(in: .whitespacesAndNewlines),
                description: item.description?.trimmedNonEmpty,
                dueDate: parseISO8601Date(item.dueDate),
                priority: mapPriority(item.priority),
                confidence: min(max(item.confidence ?? 0.75, 0), 1)
            )
        }.filter { !$0.title.isEmpty }
    }

    private func generateText(instructions: String, input: String, maxOutputTokens: Int) async throws -> String {
        guard let endpoint else {
            throw OpenAIClientError.invalidURL
        }

        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload = OpenAIResponsesRequest(
            model: model,
            instructions: instructions,
            input: input,
            maxOutputTokens: maxOutputTokens
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let errorMessage = decodeErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw OpenAIClientError.requestFailed(statusCode: httpResponse.statusCode, message: errorMessage)
        }

        let decoded = try JSONDecoder().decode(OpenAIResponsesResponse.self, from: data)

        // 输出因超出 max_output_tokens 被截断时，明确报错而不是静默返回半截结果
        if decoded.status == "incomplete" {
            throw OpenAIClientError.truncated
        }

        let outputText = decoded.output.compactMap { message in
            message.content?.compactMap { contentItem in
                contentItem.type == "output_text" ? contentItem.text : nil
            }.joined(separator: "\n")
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !outputText.isEmpty else {
            throw OpenAIClientError.missingOutputText
        }

        return outputText
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        let decoder = JSONDecoder()
        let candidates = [
            text,
            stripMarkdownFence(from: text),
            balancedJSONSnippet(in: text)
        ].compactMap { $0?.trimmedNonEmpty }

        for candidate in candidates {
            if let data = candidate.data(using: .utf8),
               let decoded = try? decoder.decode(T.self, from: data) {
                return decoded
            }
        }

        throw OpenAIClientError.invalidStructuredOutput
    }

    private func decodeErrorMessage(from data: Data) -> String? {
        if let errorPayload = try? JSONDecoder().decode(OpenAIErrorPayload.self, from: data) {
            return errorPayload.error.message
        }
        return String(data: data, encoding: .utf8)?.trimmedNonEmpty
    }

    private func stripMarkdownFence(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return nil }

        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count >= 3 else { return nil }

        return lines.dropFirst().dropLast().joined(separator: "\n")
    }

    private func balancedJSONSnippet(in text: String) -> String? {
        guard let startIndex = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else {
            return nil
        }

        let openingCharacter = text[startIndex]
        let closingCharacter: Character = openingCharacter == "{" ? "}" : "]"
        var depth = 0
        var inString = false
        var isEscaped = false

        for index in text[startIndex...].indices {
            let character = text[index]

            if inString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }

            if character == "\"" {
                inString = true
                continue
            }

            if character == openingCharacter {
                depth += 1
            } else if character == closingCharacter {
                depth -= 1
                if depth == 0 {
                    return String(text[startIndex...index])
                }
            }
        }

        return nil
    }

    private func displayName(for languageCode: String) -> String {
        let mapping: [String: String] = [
            "zh": "Chinese",
            "en": "English",
            "ja": "Japanese",
            "ko": "Korean",
            "fr": "French",
            "de": "German",
            "es": "Spanish",
            "it": "Italian",
            "pt": "Portuguese",
            "ru": "Russian",
            "ar": "Arabic",
            "vi": "Vietnamese",
            "th": "Thai",
            "auto": "the detected language"
        ]
        return mapping[languageCode.lowercased()] ?? languageCode
    }

    private func mapPriority(_ value: String?) -> TodoPriority {
        switch value?.uppercased() {
        case "HIGH":
            return .high
        case "LOW":
            return .low
        default:
            return .medium
        }
    }

    private func mapEmailType(_ value: String?) -> EmailType {
        switch value?.lowercased() {
        case "reply":
            return .reply
        case "forward":
            return .forward
        case "meetinginvite", "meeting_invite", "meeting-invite":
            return .meetingInvite
        case "notification":
            return .notification
        case "invoice":
            return .invoice
        case "advertisement", "promotion":
            return .advertisement
        default:
            return .general
        }
    }

    private func parseISO8601Date(_ value: String?) -> Date? {
        guard let value = value?.trimmedNonEmpty else { return nil }

        let internetDateFormatter = ISO8601DateFormatter()
        internetDateFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = internetDateFormatter.date(from: value) {
            return date
        }

        internetDateFormatter.formatOptions = [.withInternetDateTime]
        if let date = internetDateFormatter.date(from: value) {
            return date
        }

        let fallbackFormatter = DateFormatter()
        fallbackFormatter.locale = Locale(identifier: "en_US_POSIX")
        fallbackFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return fallbackFormatter.date(from: value)
    }
}

private struct OpenAIResponsesRequest: Encodable {
    let model: String
    let instructions: String
    let input: String
    let maxOutputTokens: Int

    enum CodingKeys: String, CodingKey {
        case model
        case instructions
        case input
        case maxOutputTokens = "max_output_tokens"
    }
}

private struct OpenAIResponsesResponse: Decodable {
    let output: [OpenAIOutputMessage]
    let status: String?
    let incompleteDetails: OpenAIIncompleteDetails?

    enum CodingKeys: String, CodingKey {
        case output
        case status
        case incompleteDetails = "incomplete_details"
    }
}

private struct OpenAIIncompleteDetails: Decodable {
    let reason: String?
}

private struct OpenAIOutputMessage: Decodable {
    let content: [OpenAIOutputContent]?
}

private struct OpenAIOutputContent: Decodable {
    let type: String
    let text: String?
}

private struct OpenAIErrorPayload: Decodable {
    let error: OpenAIErrorDetail
}

private struct OpenAIErrorDetail: Decodable {
    let message: String
}

private struct OpenAISummaryPayload: Decodable {
    let summary: String
    let keyPoints: [String]?
    let keywords: [String]?
    let sentiment: String?
    let emailType: String?
}

private struct OpenAITodoPayload: Decodable {
    let todos: [OpenAITodoItem]
}

private struct OpenAITodoItem: Decodable {
    let title: String
    let description: String?
    let dueDate: String?
    let priority: String?
    let confidence: Double?
}

private struct OpenAIRepliesPayload: Decodable {
    let replies: [String]
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
