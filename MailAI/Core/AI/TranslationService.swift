import Foundation
import NaturalLanguage

// MARK: - 翻译错误

enum TranslationError: LocalizedError, Equatable {
    /// 未配置 AI，无法进行翻译
    case aiNotConfigured

    var errorDescription: String? {
        switch self {
        case .aiNotConfigured:
            return "翻译需要在设置中配置 OpenAI API Key"
        }
    }
}

// MARK: - 翻译服务

/// 翻译服务：配置 OpenAI 时使用真实 AI 翻译，未配置时明确报错（不提供假翻译）
@MainActor
class TranslationService: ObservableObject {
    @Published var isTranslating = false
    @Published var error: Error?

    // 支持的语言
    static let supportedLanguages: [(code: String, name: String)] = [
        ("zh", "中文"),
        ("en", "英文"),
        ("ja", "日文"),
        ("ko", "韩文"),
        ("fr", "法文"),
        ("de", "德文"),
        ("es", "西班牙文"),
        ("it", "意大利文"),
        ("pt", "葡萄牙文"),
        ("ru", "俄文"),
        ("ar", "阿拉伯文"),
        ("vi", "越南文"),
        ("th", "泰文")
    ]

    /// OpenAI 客户端提供者（默认读取用户配置，测试时可注入替换）
    var openAIClientProvider: () -> OpenAIClient? = TranslationService.defaultOpenAIClient

    // MARK: - 翻译

    func translate(_ text: String, from sourceLanguage: String, to targetLanguage: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }

        // 如果源语言和目标语言相同，直接返回
        if sourceLanguage == targetLanguage {
            return text
        }

        // 未配置 OpenAI 时诚实报错，不输出假翻译
        guard let openAIClient = configuredOpenAIClient() else {
            let notConfigured = TranslationError.aiNotConfigured
            error = notConfigured
            throw notConfigured
        }

        isTranslating = true
        error = nil
        defer { isTranslating = false }

        do {
            let translated = try await openAIClient.translate(trimmed, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
            print("[翻译] OpenAI 结果: '\(translated.prefix(100))...'")
            return translated
        } catch {
            print("[翻译] OpenAI 翻译失败: \(error)")
            self.error = error
            throw error
        }
    }

    func detectAndTranslate(_ text: String, to targetLanguage: String) async throws -> (translation: String, detectedLanguage: String) {
        let detectedLanguage = detectLanguage(text)
        let translation = try await translate(text, from: detectedLanguage, to: targetLanguage)
        return (translation, detectedLanguage)
    }

    func translateBatch(_ texts: [String], from sourceLanguage: String, to targetLanguage: String) async throws -> [String] {
        var results: [String] = []
        results.reserveCapacity(texts.count)

        for text in texts {
            // 任何一条失败都直接抛出，不做静默降级
            let translated = try await translate(text, from: sourceLanguage, to: targetLanguage)
            results.append(translated)
        }

        return results
    }

    private func configuredOpenAIClient() -> OpenAIClient? {
        openAIClientProvider()
    }

    private nonisolated static func defaultOpenAIClient() -> OpenAIClient? {
        let configuration = AIProviderConfiguration.current()
        guard configuration.canUseOpenAI,
              let apiKey = configuration.openAIAPIKey else {
            return nil
        }

        return OpenAIClient(apiKey: apiKey, model: configuration.openAIModel)
    }

    // MARK: - 语言检测

    /// 基于 NaturalLanguage 框架的语言检测
    func detectLanguage(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "unknown" }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)

        guard let dominant = recognizer.dominantLanguage else {
            return "unknown"
        }

        // NLLanguage 的 rawValue 是 BCP-47 标识（如 zh-Hans / en / ja），归一化为本服务使用的语言码
        let rawValue = dominant.rawValue
        if rawValue.hasPrefix("zh") { return "zh" }
        return rawValue.components(separatedBy: "-").first ?? rawValue
    }

    /// 获取语言码对应的中文名称
    func getLanguageName(_ code: String) -> String {
        if let match = TranslationService.supportedLanguages.first(where: { $0.code == code }) {
            return match.name
        }
        return code
    }
}
