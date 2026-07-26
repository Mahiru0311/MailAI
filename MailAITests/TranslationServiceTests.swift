import XCTest
@testable import MailAI

@MainActor
final class TranslationServiceTests: XCTestCase {

    /// 创建未配置 OpenAI 的服务实例（避免测试依赖真实网络与本机配置）
    private func makeServiceWithoutOpenAI() -> TranslationService {
        let service = TranslationService()
        service.openAIClientProvider = { nil }
        return service
    }

    // MARK: - 语言检测测试

    func testDetectLanguageChinese() {
        let service = makeServiceWithoutOpenAI()

        let chineseTexts = [
            "这是一段中文文本，用于测试语言检测功能。",
            "你好，今天天气怎么样？",
            "邮件内容：本周五下午三点召开项目会议，请准时参加。"
        ]

        for text in chineseTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "zh", "应检测为中文: \(text)")
        }
    }

    func testDetectLanguageEnglish() {
        let service = makeServiceWithoutOpenAI()

        let englishTexts = [
            "This is an English text for language detection.",
            "Hello, how are you today?",
            "Email content: the meeting is scheduled for Friday afternoon."
        ]

        for text in englishTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "en", "应检测为英文: \(text)")
        }
    }

    func testDetectLanguageJapanese() {
        let service = makeServiceWithoutOpenAI()

        let japaneseTexts = [
            "これは日本語のテキストです。",
            "会議のお知らせをお送りします。ご確認ください。"
        ]

        for text in japaneseTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "ja", "应检测为日文: \(text)")
        }
    }

    func testDetectLanguageKorean() {
        let service = makeServiceWithoutOpenAI()

        let koreanTexts = [
            "이것은 한국어 텍스트입니다.",
            "안녕하세요, 오늘 날씨가 어떻습니까?"
        ]

        for text in koreanTexts {
            let language = service.detectLanguage(text)
            XCTAssertEqual(language, "ko", "应检测为韩文: \(text)")
        }
    }

    func testDetectLanguageEmptyText() {
        let service = makeServiceWithoutOpenAI()

        XCTAssertEqual(service.detectLanguage(""), "unknown", "空文本应返回 unknown")
        XCTAssertEqual(service.detectLanguage("   \n  "), "unknown", "纯空白应返回 unknown")
    }

    // MARK: - 翻译功能测试

    func testTranslateEmptyText() async throws {
        let service = makeServiceWithoutOpenAI()

        let result = try await service.translate("", from: "en", to: "zh")
        XCTAssertEqual(result, "", "空文本应返回空字符串")
    }

    func testTranslateSameLanguage() async throws {
        let service = makeServiceWithoutOpenAI()

        let text = "测试文本"
        let result = try await service.translate(text, from: "zh", to: "zh")

        XCTAssertEqual(result, text, "同语言应直接返回原文")
    }

    func testTranslateWithoutOpenAIThrows() async {
        let service = makeServiceWithoutOpenAI()

        do {
            _ = try await service.translate("Hello, world", from: "en", to: "zh")
            XCTFail("未配置 OpenAI 时翻译应抛出错误")
        } catch let error as TranslationError {
            XCTAssertEqual(error, .aiNotConfigured, "应抛出 aiNotConfigured 错误")
            XCTAssertEqual(error.errorDescription, "翻译需要在设置中配置 OpenAI API Key")
        } catch {
            XCTFail("应抛出 TranslationError.aiNotConfigured，实际为: \(error)")
        }
    }

    // MARK: - 检测并翻译测试

    func testDetectAndTranslateSameLanguage() async throws {
        let service = makeServiceWithoutOpenAI()

        let text = "这是一封中文邮件。"
        let result = try await service.detectAndTranslate(text, to: "zh")

        XCTAssertEqual(result.detectedLanguage, "zh", "应检测为中文")
        XCTAssertEqual(result.translation, text, "同语言应直接返回原文")
    }

    func testDetectAndTranslateWithoutOpenAIThrows() async {
        let service = makeServiceWithoutOpenAI()

        do {
            _ = try await service.detectAndTranslate("Hello, world", to: "zh")
            XCTFail("未配置 OpenAI 时翻译应抛出错误")
        } catch let error as TranslationError {
            XCTAssertEqual(error, .aiNotConfigured)
        } catch {
            XCTFail("应抛出 TranslationError.aiNotConfigured，实际为: \(error)")
        }
    }

    // MARK: - 批量翻译测试

    func testTranslateBatchEmpty() async throws {
        let service = makeServiceWithoutOpenAI()

        let results = try await service.translateBatch([], from: "en", to: "zh")
        XCTAssertTrue(results.isEmpty, "空输入应返回空结果")
    }

    func testTranslateBatchWithoutOpenAIThrows() async {
        let service = makeServiceWithoutOpenAI()

        do {
            _ = try await service.translateBatch(["Hello", "World"], from: "en", to: "zh")
            XCTFail("未配置 OpenAI 时批量翻译应直接抛出错误")
        } catch let error as TranslationError {
            XCTAssertEqual(error, .aiNotConfigured)
        } catch {
            XCTFail("应抛出 TranslationError.aiNotConfigured，实际为: \(error)")
        }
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

    func testGetLanguageName() {
        let service = makeServiceWithoutOpenAI()

        XCTAssertEqual(service.getLanguageName("zh"), "中文")
        XCTAssertEqual(service.getLanguageName("en"), "英文")
        XCTAssertEqual(service.getLanguageName("xx"), "xx", "未知语言码应原样返回")
    }

    // MARK: - 性能测试

    func testPerformanceOfLanguageDetection() {
        let service = makeServiceWithoutOpenAI()
        let testText = "这是一段用于测试的较长的中文文本内容，用于测试语言检测的性能。"

        self.measure {
            for _ in 0..<100 {
                _ = service.detectLanguage(testText)
            }
        }
    }
}
