import Foundation
import SwiftData
import simd

// MARK: - 向量存储服务

@MainActor
class VectorStore: ObservableObject {
    @Published var isIndexing = false
    @Published var indexedCount = 0

    private var vectors: [VectorEntry] = []
    private let embeddingDimension = 384  // 默认嵌入维度
    private let maxVectorsInMemory = 10000
    private var hasUnsavedChanges = false

    // MARK: - 索引管理

    /// 索引邮件内容
    func indexEmail(_ email: Email) async {
        isIndexing = true
        defer { isIndexing = false }

        // 检查是否已索引
        if vectors.contains(where: { $0.id == email.id }) {
            return
        }

        // 生成嵌入向量
        let textToIndex = "\(email.subject) \(email.senderName) \(email.body)"
        let embedding = await generateEmbedding(for: textToIndex)

        let entry = VectorEntry(
            id: email.id,
            vector: embedding,
            metadata: [
                "subject": email.subject,
                "sender": email.senderName,
                "date": email.date.timeIntervalSince1970,
                "snippet": email.snippet
            ]
        )

        vectors.append(entry)
        indexedCount = vectors.count
        hasUnsavedChanges = true

        // 持久化到本地存储
        await saveIndex()
    }

    /// 批量索引邮件（优化版，减少保存次数）
    func indexEmails(_ emails: [Email]) async {
        isIndexing = true
        defer {
            isIndexing = false
            // 确保最后保存一次
            Task { await saveIndex() }
        }

        print("[VectorStore] 开始批量索引 \(emails.count) 封邮件")

        // 获取已索引的 ID 集合
        let existingIds = Set(vectors.map { $0.id })

        var newVectors: [VectorEntry] = []

        for (index, email) in emails.enumerated() {
            // 跳过已索引的邮件
            if existingIds.contains(email.id) {
                continue
            }

            // 生成嵌入向量
            let textToIndex = "\(email.subject) \(email.senderName) \(email.body)"
            let embedding = await generateEmbedding(for: textToIndex)

            let entry = VectorEntry(
                id: email.id,
                vector: embedding,
                metadata: [
                    "subject": email.subject,
                    "sender": email.senderName,
                    "date": email.date.timeIntervalSince1970,
                    "snippet": email.snippet
                ]
            )

            newVectors.append(entry)

            // 每 20 封邮件保存一次，减少 I/O
            if newVectors.count % 20 == 0 {
                vectors.append(contentsOf: newVectors)
                indexedCount = vectors.count
                await saveIndex()
                print("[VectorStore] 已索引 \(index + 1)/\(emails.count) 封邮件")
            }
        }

        // 添加剩余的向量
        if !newVectors.isEmpty {
            vectors.append(contentsOf: newVectors)
            indexedCount = vectors.count
        }

        hasUnsavedChanges = true
        await saveIndex()
        print("[VectorStore] 批量索引完成，共 \(vectors.count) 封邮件")
    }

    /// 删除邮件索引
    func removeIndex(for emailId: String) {
        vectors.removeAll { $0.id == emailId }
        indexedCount = vectors.count
        hasUnsavedChanges = true
    }

    /// 清空所有索引
    func clearIndex() {
        vectors.removeAll()
        indexedCount = 0
        hasUnsavedChanges = false
        UserDefaults.standard.removeObject(forKey: "vector_index_data")
        UserDefaults.standard.removeObject(forKey: "vector_index_version")
    }

    // MARK: - 语义搜索

    /// 语义搜索邮件
    func search(query: String, limit: Int = 10) async -> [SearchResult] {
        print("[VectorStore] 开始搜索: \(query)")

        // 如果没有索引，返回空结果
        if vectors.isEmpty {
            print("[VectorStore] 索引为空，返回空结果")
            return []
        }

        let queryEmbedding = await generateEmbedding(for: query)

        // 计算余弦相似度
        var results: [(id: String, score: Float, metadata: [String: Any])] = []

        for entry in vectors {
            let similarity = cosineSimilarity(queryEmbedding, entry.vector)
            results.append((entry.id, similarity, entry.metadata))
        }

        // 按相似度排序
        results.sort { $0.score > $1.score }

        let searchResults = Array(results.prefix(limit)).map { result in
            SearchResult(
                emailId: result.id,
                score: result.score,
                subject: result.metadata["subject"] as? String ?? "",
                sender: result.metadata["sender"] as? String ?? "",
                snippet: result.metadata["snippet"] as? String ?? ""
            )
        }

        print("[VectorStore] 搜索完成，找到 \(searchResults.count) 个结果")
        return searchResults
    }

    // MARK: - 嵌入生成

    /// 生成文本嵌入向量
    private func generateEmbedding(for text: String) async -> [Float] {
        // 简化的词袋嵌入（实际应用中应使用 Transformer 模型）
        let words = tokenize(text)
        var embedding = [Float](repeating: 0, count: embeddingDimension)

        for (index, word) in words.prefix(embeddingDimension).enumerated() {
            // 使用简单的哈希来分布词向量
            let hash = abs(word.hashValue)
            embedding[index] = Float(hash % 100) / 100.0
        }

        // 归一化
        let magnitude = sqrt(embedding.reduce(0) { $0 + $1 * $1 })
        if magnitude > 0 {
            embedding = embedding.map { $0 / magnitude }
        }

        return embedding
    }

    /// 文本分词
    private func tokenize(_ text: String) -> [String] {
        let cleaned = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && $0.count > 2 }
        return cleaned
    }

    /// 计算余弦相似度
    private func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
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

    // MARK: - 持久化

    /// 保存索引到本地
    private func saveIndex() async {
        guard hasUnsavedChanges || vectors.isEmpty == false else { return }

        do {
            let data = try JSONEncoder().encode(vectors)
            UserDefaults.standard.set(data, forKey: "vector_index_data")
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vector_index_version")
            hasUnsavedChanges = false
            print("[VectorStore] 索引已保存，大小: \(data.count) bytes")
        } catch {
            print("[VectorStore] 保存索引失败: \(error)")
        }
    }

    /// 加载索引
    func loadIndex() async {
        guard let data = UserDefaults.standard.data(forKey: "vector_index_data") else {
            print("[VectorStore] 没有找到保存的索引")
            return
        }

        do {
            vectors = try JSONDecoder().decode([VectorEntry].self, from: data)
            indexedCount = vectors.count
            print("[VectorStore] 成功加载 \(vectors.count) 条索引")
        } catch {
            print("[VectorStore] 加载索引失败: \(error)")
        }
    }
}

// MARK: - 向量条目

struct VectorEntry: Codable {
    let id: String
    let vector: [Float]
    let metadata: [String: Any]

    enum CodingKeys: String, CodingKey {
        case id, vector, metadata
    }

    init(id: String, vector: [Float], metadata: [String: Any]) {
        self.id = id
        self.vector = vector
        self.metadata = metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        vector = try container.decode([Float].self, forKey: .vector)

        let metadataData = try container.decode(Data.self, forKey: .metadata)
        metadata = (try? JSONDecoder().decode([String: String].self, from: metadataData)) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(vector, forKey: .vector)

        let metadataData = try JSONEncoder().encode(metadata.mapValues { "\($0)" })
        try container.encode(metadataData, forKey: .metadata)
    }
}

// MARK: - 搜索结果

struct SearchResult: Identifiable {
    let id = UUID()
    let emailId: String
    let score: Float
    let subject: String
    let sender: String
    let snippet: String

    var relevanceLabel: String {
        switch score {
        case 0.8...1.0: return "高度相关"
        case 0.5..<0.8: return "相关"
        case 0.3..<0.5: return "一般"
        default: return "较低"
        }
    }

    var relevanceColor: String {
        switch score {
        case 0.8...1.0: return "#34C759"
        case 0.5..<0.8: return "#007AFF"
        case 0.3..<0.5: return "#FF9500"
        default: return "#8E8E93"
        }
    }
}

// MARK: - 邮件语义搜索服务

actor SemanticSearchService {
    private let vectorStore: VectorStore

    init(vectorStore: VectorStore) {
        self.vectorStore = vectorStore
    }

    /// 执行语义搜索
    func search(query: String, limit: Int = 10) async -> [SearchResult] {
        return await vectorStore.search(query: query, limit: limit)
    }

    /// 索引邮件
    func indexEmail(_ email: Email) async {
        await vectorStore.indexEmail(email)
    }

    /// 批量索引
    func indexEmails(_ emails: [Email]) async {
        await vectorStore.indexEmails(emails)
    }
}
