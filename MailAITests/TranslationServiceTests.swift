import XCTest
@testable import MailAI

@MainActor
final class TranslationServiceTests: XCTestCase {

    // MARK: - 语言检测测试

    func testDetectLanguageChinese() {
        let service = TranslationService()

        let chineseTexts = [
            "这是一段中文文本",
            "你好，今天天气怎么样？",
            "邮件内容：会议通知"
        ]

        for text in chineseTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "zh", "应检测为中文: \(text)")
        }
    }

    func testDetectLanguageEnglish() {
        let service = TranslationService()

        let englishTexts = [
            "This is an English text",
            "Hello, how are you today?",
            "Email content: Meeting notification"
        ]

        for text in englishTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "en", "应检测为英文: \(text)")
        }
    }

    func testDetectLanguageJapanese() {
        let service = TranslationService()

        let japaneseTexts = [
            "これは日本語のテキストです",
            "こんにちは、今日の天気は怎么样ですか",
            "会議のお知らせ"
        ]

        for text in japaneseTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "ja", "应检测为日文: \(text)")
        }
    }

    func testDetectLanguageKorean() {
        let service = TranslationService()

        let koreanTexts = [
            "이것은 한국어 텍스트입니다",
            "안녕하세요, 오늘 날씨가怎么样ですか"
        ]

        for text in koreanTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "ko", "应检测为韩文: \(text)")
        }
    }

    // MARK: - 翻译功能测试

    func testTranslateChineseToEnglish() async throws {
        let service = TranslationService()

        let text = "你好，世界"
        let result = try await service.translate(text, from: "zh", to: "en")

        XCTAssertFalse(result.isEmpty)
        XCTAssertNotEqual(result, text, "翻译结果应与原文不同")
    }

    func testTranslateEnglishToChinese() async throws {
        let service = TranslationService()

        let text = "Hello, world"
        let result = try await service.translate(text, from: "en", to: "zh")

        XCTAssertFalse(result.isEmpty)
        XCTAssertNotEqual(result, text, "翻译结果应与原文不同")
    }

    func testTranslateJapaneseToChinese() async throws {
        let service = TranslationService()

        let text = "こんにちは"
        let result = try await service.translate(text, from: "ja", to: "zh")

        XCTAssertFalse(result.isEmpty)
    }

    func testTranslateEmptyText() async throws {
        let service = TranslationService()

        let result = try await service.translate("", from: "en", to: "zh")
        XCTAssertEqual(result, "", "空文本应返回空字符串")
    }

    func testTranslateSameLanguage() async throws {
        let service = TranslationService()

        let text = "测试文本"
        let result = try await service.translate(text, from: "zh", to: "zh")

        XCTAssertFalse(result.isEmpty)
    }

    // MARK: - 检测并翻译测试

    func testDetectAndTranslate() async throws {
        let service = TranslationService()

        let result = try await service.detectAndTranslate("Hello", to: "zh")

        XCTAssertEqual(result.detectedLanguage, "en", "应检测为英文")
        XCTAssertFalse(result.translation.isEmpty, "应有翻译结果")
    }

    func testDetectAndTranslateJapanese() async throws {
        let service = TranslationService()

        let result = try await service.detectAndTranslate("こんにちは", to: "zh")

        XCTAssertEqual(result.detectedLanguage, "ja", "应检测为日文")
        XCTAssertFalse(result.translation.isEmpty, "应有翻译结果")
    }

    // MARK: - 批量翻译测试

    func testTranslateBatch() async throws {
        let service = TranslationService()

        let texts = ["Hello", "World", "Test"]
        let results = try await service.translateBatch(texts, from: "en", to: "zh")

        XCTAssertEqual(results.count, texts.count, "结果数量应与输入数量一致")
        for result in results {
            XCTAssertFalse(result.isEmpty, "每个翻译结果都不应为空")
        }
    }

    func testTranslateBatchEmpty() async throws {
        let service = TranslationService()

        let results = try await service.translateBatch([], from: "en", to: "zh")
        XCTAssertTrue(results.isEmpty, "空输入应返回空结果")
    }

    // MARK: - 支持的语言测试

    func testSupportedLanguages() {
        let languages = TranslationService.supportedLanguages

        XCTAssertFalse(languages.isEmpty, "应支持多种语言")

        let hasChinese = languages.contains { $0.code == "zh" }
        let hasEnglish = languages.contains { $0.code == "en" }
        let hasJapanese = languages.contains { $0.code == "ja" }

        XCTAssertTrue(hasChinese, "应支持中文")
        XCTAssertTrue(hasEnglish, "应支持英文")
        XCTAssertTrue(hasJapanese, "应支持日文")
    }

    // MARK: - 性能测试

    func testPerformanceOfLanguageDetection() {
        let service = TranslationService()
        let testText = "这是一段用于测试的较长的中文文本内容，用于测试语言检测的性能。"

        self.measure {
            for _ in 0..<1000 {
                _ = service.detectLanguage(testText)
            }
        }
    }

    func testPerformanceOfTranslation() async throws {
        let service = TranslationService()
        let testText = "Performance testing text for translation service."

        try await measureAsync {
            for _ in 0..<10 {
                _ = try await service.translate(testText, from: "en", to: "zh")
            }
        }
    }

    private func measureAsync(_ operation: () async throws -> Void) async throws {
        let start = Date()
        try await operation()
        let end = Date()
        print("Async operation took: \(end.timeIntervalSince(start)) seconds")
    }
}
