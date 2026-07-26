import Foundation
import SwiftData

// MARK: - 本地检索索引服务

/// 本地邮件检索索引：存储邮件纯文本字段，使用词项匹配 + 中文字符 bigram 匹配打分检索。
/// （不再使用伪向量余弦相似度冒充语义搜索）
@MainActor
class VectorStore: ObservableObject {
    @Published var isIndexing = false
    @Published var indexedCount = 0

    private var vectors: [VectorEntry] = []
    private var hasUnsavedChanges = false

    /// 检索词项缓存（按邮件 ID），避免每次搜索重复分词
    private var termsCache: [String: DocumentTerms] = [:]

    /// 索引正文最大保留长度（避免索引文件无限膨胀）
    private let maxIndexedBodyLength = 4000
    /// 批量索引时每多少封保存一次
    private let saveBatchSize = 20

    // MARK: - 索引管理

    /// 索引邮件内容
    func indexEmail(_ email: Email) async {
        isIndexing = true
        defer { isIndexing = false }

        // 检查是否已索引
        if vectors.contains(where: { $0.id == email.id }) {
            return
        }

        vectors.append(makeEntry(for: email))
        indexedCount = vectors.count
        hasUnsavedChanges = true

        // 持久化到本地存储
        await saveIndex()
    }

    /// 批量索引邮件（分批保存，减少 I/O）
    func indexEmails(_ emails: [Email]) async {
        isIndexing = true
        defer { isIndexing = false }

        print("[VectorStore] 开始批量索引 \(emails.count) 封邮件")

        // 已索引的 ID 集合（含本批次内已处理的，避免批内重复）
        var knownIds = Set(vectors.map { $0.id })
        var pendingEntries: [VectorEntry] = []

        for (index, email) in emails.enumerated() {
            // 跳过已索引的邮件
            if knownIds.contains(email.id) {
                continue
            }
            knownIds.insert(email.id)
            pendingEntries.append(makeEntry(for: email))

            // 每 saveBatchSize 封保存一次；追加后必须清空暂存数组，避免重复追加
            if pendingEntries.count >= saveBatchSize {
                vectors.append(contentsOf: pendingEntries)
                pendingEntries.removeAll()
                indexedCount = vectors.count
                hasUnsavedChanges = true
                await saveIndex()
                print("[VectorStore] 已索引 \(index + 1)/\(emails.count) 封邮件")
            }
        }

        // 添加剩余的条目
        if !pendingEntries.isEmpty {
            vectors.append(contentsOf: pendingEntries)
            indexedCount = vectors.count
            hasUnsavedChanges = true
        }

        await saveIndex()
        print("[VectorStore] 批量索引完成，共 \(vectors.count) 封邮件")
    }

    /// 删除邮件索引
    func removeIndex(for emailId: String) {
        vectors.removeAll { $0.id == emailId }
        termsCache.removeValue(forKey: emailId)
        indexedCount = vectors.count
        hasUnsavedChanges = true
    }

    /// 清空所有索引
    func clearIndex() {
        vectors.removeAll()
        termsCache.removeAll()
        indexedCount = 0
        hasUnsavedChanges = false

        if let url = try? VectorStore.indexFileURL() {
            try? FileManager.default.removeItem(at: url)
        }

        // 清理历史版本遗留在 UserDefaults 中的索引数据
        UserDefaults.standard.removeObject(forKey: "vector_index_data")
        UserDefaults.standard.removeObject(forKey: "vector_index_version")
    }

    // MARK: - 本地检索

    /// 本地打分检索：查询词项与主题/发件人/正文匹配，主题命中加权，得分归一化到 0-1
    func search(query: String, limit: Int = 10) async -> [SearchResult] {
        print("[VectorStore] 开始搜索: \(query)")

        // 如果没有索引，返回空结果
        if vectors.isEmpty {
            print("[VectorStore] 索引为空，返回空结果")
            return []
        }

        let queryTerms = VectorStore.searchTerms(in: query)
        guard !queryTerms.isEmpty else {
            return []
        }

        var scored: [(entry: VectorEntry, score: Float)] = []

        for entry in vectors {
            let score = relevanceScore(queryTerms: queryTerms, entry: entry)
            if score > 0 {
                scored.append((entry, score))
            }
        }

        // 按得分排序
        scored.sort { $0.score > $1.score }

        let searchResults = scored.prefix(limit).map { item in
            SearchResult(
                emailId: item.entry.id,
                score: item.score,
                subject: item.entry.subject,
                sender: item.entry.sender,
                snippet: item.entry.snippet
            )
        }

        print("[VectorStore] 搜索完成，找到 \(searchResults.count) 个结果")
        return Array(searchResults)
    }

    // MARK: - 打分实现

    /// 各字段权重（主题命中权重最高）
    private enum FieldWeight {
        static let subject: Float = 3
        static let sender: Float = 2
        static let body: Float = 1
        static let total: Float = subject + sender + body
    }

    /// 计算查询与单封邮件的相关性得分（归一化到 0-1）
    private func relevanceScore(queryTerms: Set<String>, entry: VectorEntry) -> Float {
        let documentTerms = terms(for: entry)

        // 单字段命中比例 = 命中的查询词项数 / 查询词项总数
        func hitRatio(_ fieldTerms: Set<String>) -> Float {
            guard !fieldTerms.isEmpty else { return 0 }
            let hits = queryTerms.intersection(fieldTerms).count
            return Float(hits) / Float(queryTerms.count)
        }

        let weighted = hitRatio(documentTerms.subject) * FieldWeight.subject
            + hitRatio(documentTerms.sender) * FieldWeight.sender
            + hitRatio(documentTerms.body) * FieldWeight.body

        return weighted / FieldWeight.total
    }

    /// 获取（并缓存）单封邮件各字段的检索词项
    private func terms(for entry: VectorEntry) -> DocumentTerms {
        if let cached = termsCache[entry.id] {
            return cached
        }

        let computed = DocumentTerms(
            subject: VectorStore.searchTerms(in: entry.subject),
            sender: VectorStore.searchTerms(in: entry.sender),
            body: VectorStore.searchTerms(in: entry.body)
        )
        termsCache[entry.id] = computed
        return computed
    }

    /// 提取检索词项：拉丁字母/数字按词切分（长度 >= 2），CJK 文本按字符 bigram 切分
    private static func searchTerms(in text: String) -> Set<String> {
        var terms = Set<String>()
        var latinBuffer = ""
        var cjkBuffer: [Character] = []

        func flushLatin() {
            if latinBuffer.count >= 2 {
                terms.insert(latinBuffer)
            }
            latinBuffer = ""
        }

        func flushCJK() {
            if cjkBuffer.count == 1 {
                terms.insert(String(cjkBuffer[0]))
            } else if cjkBuffer.count >= 2 {
                for index in 0..<(cjkBuffer.count - 1) {
                    terms.insert(String(cjkBuffer[index]) + String(cjkBuffer[index + 1]))
                }
            }
            cjkBuffer = []
        }

        for character in text.lowercased() {
            if character.isCJKLike {
                flushLatin()
                cjkBuffer.append(character)
            } else if character.isLetter || character.isNumber {
                flushCJK()
                latinBuffer.append(character)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()

        return terms
    }

    // MARK: - 持久化

    /// 索引文件位置：Application Support/MailAI/semantic-index.json
    /// （索引包含邮件全文，不应存放在 UserDefaults 中）
    private static func indexFileURL() throws -> URL {
        let fileManager = FileManager.default
        let baseURL = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = baseURL.appendingPathComponent("MailAI", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory.appendingPathComponent("semantic-index.json")
    }

    /// 保存索引到本地文件
    private func saveIndex() async {
        guard hasUnsavedChanges else { return }

        do {
            let data = try JSONEncoder().encode(vectors)
            let url = try VectorStore.indexFileURL()
            try data.write(to: url, options: .atomic)
            hasUnsavedChanges = false
            print("[VectorStore] 索引已保存，大小: \(data.count) bytes")
        } catch {
            print("[VectorStore] 保存索引失败: \(error)")
        }
    }

    /// 加载索引
    func loadIndex() async {
        // 清理历史版本遗留在 UserDefaults 中的索引数据（含邮件全文）
        UserDefaults.standard.removeObject(forKey: "vector_index_data")
        UserDefaults.standard.removeObject(forKey: "vector_index_version")

        do {
            let url = try VectorStore.indexFileURL()
            guard FileManager.default.fileExists(atPath: url.path) else {
                print("[VectorStore] 没有找到保存的索引")
                return
            }

            let data = try Data(contentsOf: url)
            vectors = try JSONDecoder().decode([VectorEntry].self, from: data)
            termsCache.removeAll()
            indexedCount = vectors.count
            print("[VectorStore] 成功加载 \(vectors.count) 条索引")
        } catch {
            print("[VectorStore] 加载索引失败: \(error)")
        }
    }

    // MARK: - 私有辅助

    private func makeEntry(for email: Email) -> VectorEntry {
        VectorEntry(
            id: email.id,
            subject: email.subject,
            sender: email.senderName,
            snippet: email.snippet,
            body: String(email.body.prefix(maxIndexedBodyLength)),
            date: email.date.timeIntervalSince1970
        )
    }
}

// MARK: - 文档词项

/// 单封邮件各字段的检索词项（内存缓存，不持久化）
private struct DocumentTerms {
    let subject: Set<String>
    let sender: Set<String>
    let body: Set<String>
}

// MARK: - CJK 字符判断

private extension Character {
    /// 是否为 CJK 类字符（汉字/假名/谚文）。这类文字没有空格分词，按字符 bigram 处理
    var isCJKLike: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF,   // 日文假名
             0x3400...0x4DBF,   // CJK 扩展 A
             0x4E00...0x9FFF,   // CJK 统一汉字
             0xF900...0xFAFF,   // CJK 兼容汉字
             0xAC00...0xD7AF:   // 谚文音节
            return true
        default:
            return false
        }
    }
}

// MARK: - 索引条目

/// 索引条目：存储邮件的纯文本字段供本地检索
struct VectorEntry: Codable {
    let id: String
    let subject: String
    let sender: String
    let snippet: String
    /// 正文纯文本（截断保存，供检索）
    let body: String
    let date: TimeInterval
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
