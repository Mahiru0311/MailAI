import Foundation
import NaturalLanguage

// MARK: - 嵌入错误

enum EmbeddingError: LocalizedError {
    /// 本地嵌入能力不可用（CoreML 模型未加载，且系统词向量不可用或无法覆盖该文本）
    case notAvailable

    var errorDescription: String? {
        switch self {
        case .notAvailable:
            return "本地嵌入不可用：未加载 CoreML 模型，且当前系统缺少可用的 NLEmbedding 词向量。"
        }
    }
}

// MARK: - 文本嵌入服务

@MainActor
class EmbeddingService: ObservableObject {
    @Published var isGenerating = false

    private let modelManager = CoreMLModelManager.shared
    private let embeddingCache = NSCache<NSString, EmbeddingResult>()

    init() {
        embeddingCache.countLimit = 1000  // 缓存最多 1000 个嵌入
    }

    // MARK: - 嵌入生成

    /// 生成文本嵌入向量
    /// - Parameter text: 输入文本
    /// - Returns: 嵌入向量
    func embed(_ text: String) async throws -> [Float] {
        // 检查缓存
        let cacheKey = text as NSString
        if let cached = embeddingCache.object(forKey: cacheKey) {
            return cached.embedding
        }

        isGenerating = true
        defer { isGenerating = false }

        // 生成嵌入
        let embedding: [Float]

        if modelManager.loadedModels.contains("Embedder") {
            // 使用 Core ML 模型
            embedding = try await modelManager.generateEmbedding(text)
        } else {
            // 使用系统词向量生成本地嵌入（不可用时抛出错误，绝不返回假向量）
            embedding = try generateLocalEmbedding(text)
        }

        // 缓存结果
        embeddingCache.setObject(
            EmbeddingResult(embedding: embedding, generatedAt: Date()),
            forKey: cacheKey
        )

        return embedding
    }

    /// 批量生成嵌入
    func embedBatch(_ texts: [String]) async throws -> [[Float]] {
        var embeddings: [[Float]] = []

        for text in texts {
            let embedding = try await embed(text)
            embeddings.append(embedding)
        }

        return embeddings
    }

    // MARK: - 本地嵌入生成

    /// 使用 NaturalLanguage 框架的系统词向量生成句向量（词向量取平均）
    private func generateLocalEmbedding(_ text: String) throws -> [Float] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw EmbeddingError.notAvailable
        }

        // 按检测语言选择词向量：中文使用简体中文词向量，其余使用英文
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)

        let embeddingLanguage: NLLanguage
        if let dominant = recognizer.dominantLanguage, dominant.rawValue.hasPrefix("zh") {
            embeddingLanguage = .simplifiedChinese
        } else {
            embeddingLanguage = .english
        }

        guard let wordEmbedding = NLEmbedding.wordEmbedding(for: embeddingLanguage) else {
            throw EmbeddingError.notAvailable
        }

        // 分词并对可取到的词向量求平均
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = trimmed

        var sum = [Double](repeating: 0, count: wordEmbedding.dimension)
        var matchedWordCount = 0

        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { range, _ in
            let word = String(trimmed[range]).lowercased()
            if let vector = wordEmbedding.vector(for: word) {
                for index in 0..<min(sum.count, vector.count) {
                    sum[index] += vector[index]
                }
                matchedWordCount += 1
            }
            return true
        }

        // 一个词向量都取不到时说明无法生成有意义的嵌入，明确报错而非返回假向量
        guard matchedWordCount > 0 else {
            throw EmbeddingError.notAvailable
        }

        var embedding = sum.map { Float($0 / Double(matchedWordCount)) }
        normalize(&embedding)

        return embedding
    }

    /// 归一化向量
    private func normalize(_ vector: inout [Float]) {
        let magnitude = sqrt(vector.reduce(0) { $0 + $1 * $1 })
        if magnitude > 0 {
            vector = vector.map { $0 / magnitude }
        }
    }

    // MARK: - 相似度计算

    /// 计算两个向量的余弦相似度
    func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return 0 }

        var dotProduct: Float = 0
        var normA: Float = 0
        var normB: Float = 0

        for i in 0..<a.count {
            dotProduct += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }

        let denominator = sqrt(normA) * sqrt(normB)
        return denominator > 0 ? dotProduct / denominator : 0
    }

    /// 计算欧几里得距离
    func euclideanDistance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return Float.greatestFiniteMagnitude }

        var sum: Float = 0
        for i in 0..<a.count {
            let diff = a[i] - b[i]
            sum += diff * diff
        }

        return sqrt(sum)
    }

    // MARK: - 缓存管理

    /// 清空缓存
    func clearCache() {
        embeddingCache.removeAllObjects()
    }
}

// MARK: - 嵌入结果缓存

class EmbeddingResult: NSObject {
    let embedding: [Float]
    let generatedAt: Date

    init(embedding: [Float], generatedAt: Date) {
        self.embedding = embedding
        self.generatedAt = generatedAt
    }
}

// MARK: - 语义相似度服务

actor SemanticSimilarityService {
    private let embeddingService: EmbeddingService

    init(embeddingService: EmbeddingService) {
        self.embeddingService = embeddingService
    }

    /// 计算两个文本的语义相似度
    func similarity(between text1: String, and text2: String) async throws -> Float {
        let embedding1 = try await embeddingService.embed(text1)
        let embedding2 = try await embeddingService.embed(text2)

        return await embeddingService.cosineSimilarity(embedding1, embedding2)
    }

    /// 找到最相似的文本
    func findMostSimilar(to query: String, in candidates: [String]) async throws -> (index: Int, similarity: Float)? {
        guard !candidates.isEmpty else { return nil }

        let queryEmbedding = try await embeddingService.embed(query)

        var bestIndex = 0
        var bestSimilarity: Float = -1

        for (index, candidate) in candidates.enumerated() {
            let candidateEmbedding = try await embeddingService.embed(candidate)
            let similarity = await embeddingService.cosineSimilarity(queryEmbedding, candidateEmbedding)

            if similarity > bestSimilarity {
                bestSimilarity = similarity
                bestIndex = index
            }
        }

        return (bestIndex, bestSimilarity)
    }
}
