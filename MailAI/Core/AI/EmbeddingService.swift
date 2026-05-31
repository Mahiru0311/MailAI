import Foundation
import NaturalLanguage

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
            // 使用本地嵌入生成
            embedding = generateLocalEmbedding(text)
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

    /// 使用自然语言框架生成嵌入
    private func generateLocalEmbedding(_ text: String) -> [Float] {
        // 使用 NLTagger 进行词性标注和实体识别来增强嵌入
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType, .lemma])
        tagger.string = text

        // 收集特征
        var wordCounts: [String: Int] = [:]
        var entityCount = 0
        var nounCount = 0
        var verbCount = 0

        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass) { tag, range in
            let word = String(text[range]).lowercased()

            if word.count > 2 {
                wordCounts[word, default: 0] += 1

                if let tag = tag {
                    switch tag {
                    case .noun: nounCount += 1
                    case .verb: verbCount += 1
                    default: break
                    }
                }
            }

            return true
        }

        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType) { tag, _ in
            if tag != nil {
                entityCount += 1
            }
            return true
        }

        // 生成 384 维嵌入向量
        let dimension = 384
        var embedding = [Float](repeating: 0, count: dimension)

        // 基于词频填充
        let words = Array(wordCounts.keys.sorted())
        for (index, word) in words.prefix(dimension).enumerated() {
            let hash = abs(word.hashValue)
            let count = wordCounts[word] ?? 1
            embedding[index] = Float(hash % 1000) / 1000.0 * Float(count)
        }

        // 添加词性特征
        let posIndex = dimension - 3
        if posIndex >= 0 {
            embedding[posIndex] = Float(nounCount) / Float(max(1, text.components(separatedBy: .whitespaces).count))
            embedding[posIndex + 1] = Float(verbCount) / Float(max(1, text.components(separatedBy: .whitespaces).count))
            embedding[posIndex + 2] = Float(entityCount) / 10.0
        }

        // 归一化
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
