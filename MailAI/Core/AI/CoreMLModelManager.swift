import Foundation
import CoreML
import NaturalLanguage

// MARK: - Core ML 模型管理器

@MainActor
class CoreMLModelManager: ObservableObject {
    @Published var isModelLoading = false
    @Published var loadedModels: Set<String> = []
    @Published var lastError: Error?

    static let shared = CoreMLModelManager()

    // 模型缓存
    private var modelCache: [String: MLModel] = [:]

    // MARK: - 模型加载状态

    enum ModelType: String, CaseIterable {
        case textClassifier = "TextClassifier"
        case summarizer = "Summarizer"
        case translator = "Translator"
        case embedder = "Embedder"

        var description: String {
            switch self {
            case .textClassifier: return "文本分类模型"
            case .summarizer: return "摘要生成模型"
            case .translator: return "翻译模型"
            case .embedder: return "文本嵌入模型"
            }
        }

        var modelName: String {
            return rawValue
        }

        var fileExtension: String {
            return "mlmodel"
        }
    }

    // MARK: - 模型加载

    /// 加载指定类型的模型
    func loadModel(_ type: ModelType) async throws {
        guard !loadedModels.contains(type.rawValue) else { return }

        isModelLoading = true
        defer { isModelLoading = false }

        do {
            // 尝试加载模型
            // 注意：实际项目中需要下载实际的 Core ML 模型文件
            let model = try await loadMLModel(named: type.modelName)

            modelCache[type.rawValue] = model
            loadedModels.insert(type.rawValue)

            print("Core ML 模型加载成功: \(type.rawValue)")
        } catch {
            lastError = error
            throw error
        }
    }

    /// 卸载指定模型
    func unloadModel(_ type: ModelType) {
        modelCache.removeValue(forKey: type.rawValue)
        loadedModels.remove(type.rawValue)
    }

    /// 卸载所有模型
    func unloadAllModels() {
        modelCache.removeAll()
        loadedModels.removeAll()
    }

    // MARK: - 模型执行

    /// 执行文本分类
    func classifyText(_ text: String) async throws -> TextClassificationResult {
        // 检查模型是否加载
        guard loadedModels.contains(ModelType.textClassifier.rawValue),
              let model = modelCache[ModelType.textClassifier.rawValue] else {
            // 使用自然语言框架作为后备
            return try await classifyWithNaturalLanguage(text)
        }

        // 使用加载的模型进行分类
        return try await performTextClassification(model: model, text: text)
    }

    /// 生成文本嵌入
    func generateEmbedding(_ text: String) async throws -> [Float] {
        guard loadedModels.contains(ModelType.embedder.rawValue),
              let model = modelCache[ModelType.embedder.rawValue] else {
            // 使用简单的词嵌入作为后备
            return generateSimpleEmbedding(text)
        }

        return try await performEmbedding(model: model, text: text)
    }

    // MARK: - 模型加载实现

    private func loadMLModel(named name: String) async throws -> MLModel {
        // 尝试从 Bundle 加载已编译的模型
        if let modelURL = Bundle.main.url(forResource: name, withExtension: "mlmodelc") {
            let config = MLModelConfiguration()
            config.computeUnits = .all  // 使用所有可用计算单元

            return try await MLModel.load(contentsOf: modelURL, configuration: config)
        }

        // 尝试加载未编译的模型并编译
        if let modelURL = Bundle.main.url(forResource: name, withExtension: "mlmodel") {
            let config = MLModelConfiguration()
            config.computeUnits = .all

            // Swift 6 中编译和加载模型是异步的
            let compiledURL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                DispatchQueue.global().async {
                    do {
                        let compiled = try MLModel.compileModel(at: modelURL)
                        continuation.resume(returning: compiled)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            return try await MLModel.load(contentsOf: compiledURL, configuration: config)
        }

        throw CoreMLError.modelNotFound(name)
    }

    // MARK: - 自然语言框架后备实现

    private func classifyWithNaturalLanguage(_ text: String) async throws -> TextClassificationResult {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text

        // 提取实体
        var entities: [String: [String]] = [:]

        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType) { tag, range in
            if let tag = tag {
                let entity = String(text[range])
                let category = tag.rawValue

                if entities[category] == nil {
                    entities[category] = []
                }
                entities[category]?.append(entity)
            }
            return true
        }

        // 使用关键词进行简单分类
        let category = classifyByKeywords(text)

        return TextClassificationResult(
            category: category,
            confidence: 0.75,
            entities: entities,
            language: detectLanguage(text)
        )
    }

    private func classifyByKeywords(_ text: String) -> EmailCategory {
        let lowercased = text.lowercased()

        // 会议分类
        let meetingKeywords = ["会议", "meeting", "conference", "日程", "schedule", "calendar", "邀请", "meeting invitation"]
        if meetingKeywords.contains(where: { lowercased.contains($0) }) {
            return .meeting
        }

        // 通知分类
        let notificationKeywords = ["通知", "提醒", "alert", "notification", "系统", "system", "公告"]
        if notificationKeywords.contains(where: { lowercased.contains($0) }) {
            return .notification
        }

        // 工作分类
        let workKeywords = ["项目", "project", "任务", "task", "报告", "report", "文档", "document", "工作", "job"]
        if workKeywords.contains(where: { lowercased.contains($0) }) {
            return .work
        }

        // 个人分类
        let personalKeywords = ["朋友", "家人", "生日", "聚会", "周末", "个人", "personal", "friend", "family"]
        if personalKeywords.contains(where: { lowercased.contains($0) }) {
            return .personal
        }

        return .general
    }

    private func detectLanguage(_ text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)

        if let language = recognizer.dominantLanguage {
            return language.rawValue
        }

        return "unknown"
    }

    // MARK: - 简单嵌入实现

    private func generateSimpleEmbedding(_ text: String) -> [Float] {
        let dimension = 384
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && $0.count > 2 }

        var embedding = [Float](repeating: 0, count: dimension)

        // 简单的词哈希嵌入
        for (index, word) in words.prefix(dimension).enumerated() {
            let hash = abs(word.hashValue)
            embedding[index] = Float(hash % 1000) / 1000.0
        }

        // 归一化
        let magnitude = sqrt(embedding.reduce(0) { $0 + $1 * $1 })
        if magnitude > 0 {
            embedding = embedding.map { $0 / magnitude }
        }

        return embedding
    }

    // MARK: - 模型执行

    private func performTextClassification(model: MLModel, text: String) async throws -> TextClassificationResult {
        // 使用 PredictionController 进行预测
        // 注意：实际实现需要根据具体模型的输入输出格式进行调整
        // 这里简化处理，使用自然语言框架的结果
        return try await classifyWithNaturalLanguage(text)
    }

    private func performEmbedding(model: MLModel, text: String) async throws -> [Float] {
        // 实际实现需要根据具体模型的输入输出格式
        return generateSimpleEmbedding(text)
    }
}

// MARK: - 文本分类结果

struct TextClassificationResult {
    let category: EmailCategory
    let confidence: Float
    let entities: [String: [String]]
    let language: String

    var confidenceLabel: String {
        switch confidence {
        case 0.8...1.0: return "高置信度"
        case 0.5..<0.8: return "中等置信度"
        default: return "低置信度"
        }
    }
}

// MARK: - Core ML 错误

enum CoreMLError: LocalizedError {
    case modelNotFound(String)
    case modelLoadFailed(String)
    case predictionFailed(String)
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let name):
            return "未找到 Core ML 模型: \(name)"
        case .modelLoadFailed(let name):
            return "模型加载失败: \(name)"
        case .predictionFailed(let message):
            return "预测失败: \(message)"
        case .invalidInput(let message):
            return "无效输入: \(message)"
        }
    }
}

