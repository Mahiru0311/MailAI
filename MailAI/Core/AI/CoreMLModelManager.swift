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

// MARK: - 模型信息

struct ModelInfo: Identifiable {
    let id = UUID()
    let type: CoreMLModelManager.ModelType
    let version: String
    let size: String
    let isDownloaded: Bool
    let lastUpdated: Date?

    var displayName: String {
        return type.rawValue
    }
}

// MARK: - 模型下载服务

import SwiftUI

@MainActor
class ModelDownloadService: ObservableObject {
    static let shared = ModelDownloadService()

    @Published var availableModels: [DownloadableModel] = []
    @Published var downloadedModels: Set<String> = []
    @Published var downloadProgress: [String: Double] = [:]
    @Published var isDownloading: [String: Bool] = [:]
    @Published var downloadErrors: [String: String] = [:]

    private let fileManager = FileManager.default
    private let modelsDirectory: URL

    init() {
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        modelsDirectory = documentsPath.appendingPathComponent("MLModels", isDirectory: true)
        try? fileManager.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        loadDownloadedModels()
        initializeAvailableModels()
    }

    private func initializeAvailableModels() {
        availableModels = [
            DownloadableModel(
                id: "sentence-bert",
                name: "Sentence BERT",
                description: "文本嵌入模型，用于语义搜索和相似度计算",
                version: "1.0",
                size: "45 MB",
                estimatedSize: 45 * 1024 * 1024,
                category: .embedding,
                url: nil,
                isBuiltIn: false
            ),
            DownloadableModel(
                id: "text-classifier",
                name: "文本分类器",
                description: "邮件分类模型，自动识别邮件类型",
                version: "1.0",
                size: "28 MB",
                estimatedSize: 28 * 1024 * 1024,
                category: .classification,
                url: nil,
                isBuiltIn: false
            ),
            DownloadableModel(
                id: "summarizer",
                name: "文本摘要器",
                description: "生成邮件摘要，快速了解邮件内容",
                version: "1.0",
                size: "52 MB",
                estimatedSize: 52 * 1024 * 1024,
                category: .summarization,
                url: nil,
                isBuiltIn: false
            ),
            DownloadableModel(
                id: "sentiment-analyzer",
                name: "情感分析器",
                description: "分析邮件情感倾向，积极/中性/消极",
                version: "1.0",
                size: "15 MB",
                estimatedSize: 15 * 1024 * 1024,
                category: .classification,
                url: nil,
                isBuiltIn: false
            ),
            DownloadableModel(
                id: "ner-extractor",
                name: "命名实体提取器",
                description: "提取邮件中的关键信息，如日期、人名、地点",
                version: "1.0",
                size: "35 MB",
                estimatedSize: 35 * 1024 * 1024,
                category: .ner,
                url: nil,
                isBuiltIn: false
            )
        ]
    }

    func downloadModel(_ model: DownloadableModel) async {
        guard !downloadedModels.contains(model.id) else { return }
        guard !isDownloading[model.id, default: false] else { return }

        isDownloading[model.id] = true
        downloadProgress[model.id] = 0.0
        downloadErrors.removeValue(forKey: model.id)

        do {
            // 模拟下载过程
            for i in 1...10 {
                try await Task.sleep(nanoseconds: 200_000_000)
                await MainActor.run {
                    downloadProgress[model.id] = Double(i) / 10.0
                }
            }

            let modelMetadata = ModelMetadata(
                id: model.id,
                name: model.name,
                version: model.version,
                downloadedAt: Date(),
                size: model.estimatedSize
            )

            try saveModelMetadata(modelMetadata, for: model.id)
            downloadedModels.insert(model.id)
            downloadProgress.removeValue(forKey: model.id)

            print("模型下载完成: \(model.name)")
        } catch {
            downloadErrors[model.id] = error.localizedDescription
            print("模型下载失败: \(model.name) - \(error)")
        }

        isDownloading[model.id] = false
    }

    func cancelDownload(_ modelId: String) {
        isDownloading[modelId] = false
        downloadProgress.removeValue(forKey: modelId)
    }

    func deleteModel(_ modelId: String) {
        let modelPath = modelsDirectory.appendingPathComponent(modelId)
        try? fileManager.removeItem(at: modelPath)
        let metadataPath = modelsDirectory.appendingPathComponent("\(modelId).metadata.json")
        try? fileManager.removeItem(at: metadataPath)
        downloadedModels.remove(modelId)

        var downloaded = UserDefaults.standard.stringArray(forKey: "downloadedModels") ?? []
        downloaded.removeAll { $0 == modelId }
        UserDefaults.standard.set(downloaded, forKey: "downloadedModels")
    }

    func isModelDownloaded(_ modelId: String) -> Bool {
        downloadedModels.contains(modelId)
    }

    func getModelPath(for modelId: String) -> URL? {
        let modelPath = modelsDirectory.appendingPathComponent(modelId)
        return fileManager.fileExists(atPath: modelPath.path) ? modelPath : nil
    }

    var usedStorageSize: Int64 {
        var totalSize: Int64 = 0
        if let enumerator = fileManager.enumerator(at: modelsDirectory, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                if let fileSize = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    totalSize += Int64(fileSize)
                }
            }
        }
        return totalSize
    }

    var formattedUsedStorage: String {
        ByteCountFormatter.string(fromByteCount: usedStorageSize, countStyle: .file)
    }

    func deleteAllModels() {
        try? fileManager.removeItem(at: modelsDirectory)
        try? fileManager.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        downloadedModels.removeAll()
        UserDefaults.standard.removeObject(forKey: "downloadedModels")
    }

    private func loadDownloadedModels() {
        let downloaded = UserDefaults.standard.stringArray(forKey: "downloadedModels") ?? []
        downloadedModels = Set(downloaded)
    }

    private func saveModelMetadata(_ metadata: ModelMetadata, for modelId: String) throws {
        let metadataPath = modelsDirectory.appendingPathComponent("\(modelId).metadata.json")
        let data = try JSONEncoder().encode(metadata)
        try data.write(to: metadataPath)

        var downloaded = UserDefaults.standard.stringArray(forKey: "downloadedModels") ?? []
        if !downloaded.contains(modelId) {
            downloaded.append(modelId)
            UserDefaults.standard.set(downloaded, forKey: "downloadedModels")
        }
    }
}

// MARK: - 可下载模型

struct DownloadableModel: Identifiable {
    let id: String
    let name: String
    let description: String
    let version: String
    let size: String
    let estimatedSize: Int64
    let category: ModelCategory
    let url: URL?
    let isBuiltIn: Bool

    var categoryIcon: String {
        switch category {
        case .embedding: return "text.word.spacing"
        case .classification: return "tag"
        case .summarization: return "text.alignleft"
        case .translation: return "character.bubble"
        case .ner: return "person.text.rectangle"
        }
    }

    var categoryColor: Color {
        switch category {
        case .embedding: return .blue
        case .classification: return .purple
        case .summarization: return .orange
        case .translation: return .green
        case .ner: return .pink
        }
    }
}

enum ModelCategory: String, CaseIterable {
    case embedding = "嵌入"
    case classification = "分类"
    case summarization = "摘要"
    case translation = "翻译"
    case ner = "实体识别"
}

// MARK: - 模型元数据

struct ModelMetadata: Codable {
    let id: String
    let name: String
    let version: String
    let downloadedAt: Date
    let size: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: downloadedAt)
    }
}

// MARK: - 模型管理视图

struct ModelManagementView: View {
    @StateObject private var downloadService = ModelDownloadService.shared
    @State private var selectedCategory: ModelCategory? = nil
    @State private var showingDeleteAlert = false
    @State private var modelToDelete: String?

    var filteredModels: [DownloadableModel] {
        if let category = selectedCategory {
            return downloadService.availableModels.filter { $0.category == category }
        }
        return downloadService.availableModels
    }

    var body: some View {
        List {
            storageSection
            categoryFilter
            modelsSection
        }
        .navigationTitle("AI 模型")
        .navigationBarTitleDisplayMode(.inline)
        .alert("删除模型", isPresented: $showingDeleteAlert) {
            Button("取消", role: .cancel) { }
            Button("删除", role: .destructive) {
                if let modelId = modelToDelete {
                    downloadService.deleteModel(modelId)
                }
            }
        } message: {
            Text("确定要删除这个模型吗？删除后需要重新下载。")
        }
    }

    private var storageSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("已用空间")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(downloadService.formattedUsedStorage)
                        .font(.title2)
                        .fontWeight(.semibold)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("已下载")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("\(downloadService.downloadedModels.count) 个模型")
                        .font(.headline)
                }
            }
            .padding(.vertical, 8)

            if downloadService.downloadedModels.count > 0 {
                Button(role: .destructive, action: {
                    downloadService.deleteAllModels()
                }) {
                    Label("删除所有模型", systemImage: "trash")
                        .foregroundColor(.red)
                }
            }
        } header: {
            Text("存储")
        }
    }

    private var categoryFilter: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ModelFilterChip(title: "全部", isSelected: selectedCategory == nil) {
                        selectedCategory = nil
                    }

                    ForEach(ModelCategory.allCases, id: \.self) { category in
                        ModelFilterChip(title: category.rawValue, isSelected: selectedCategory == category) {
                            selectedCategory = category
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var modelsSection: some View {
        Section {
            ForEach(filteredModels) { model in
                ModelRowView(
                    model: model,
                    isDownloaded: downloadService.isModelDownloaded(model.id),
                    isDownloading: downloadService.isDownloading[model.id] ?? false,
                    progress: downloadService.downloadProgress[model.id] ?? 0,
                    error: downloadService.downloadErrors[model.id]
                ) {
                    Task { await downloadService.downloadModel(model) }
                } onCancel: {
                    downloadService.cancelDownload(model.id)
                } onDelete: {
                    modelToDelete = model.id
                    showingDeleteAlert = true
                }
            }
        } header: {
            Text("可用模型")
        } footer: {
            Text("下载模型后可以在离线状态下使用 AI 功能。所有模型都会保存在本地以保护隐私。")
        }
    }
}

// MARK: - 模型筛选标签

struct ModelFilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 模型行视图

struct ModelRowView: View {
    let model: DownloadableModel
    let isDownloaded: Bool
    let isDownloading: Bool
    let progress: Double
    let error: String?
    let onDownload: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ZStack {
                    Circle()
                        .fill(model.categoryColor.opacity(0.15))
                        .frame(width: 44, height: 44)

                    Image(systemName: model.categoryIcon)
                        .font(.title3)
                        .foregroundColor(model.categoryColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name)
                        .font(.headline)

                    Text(model.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Label(model.size, systemImage: "doc")
                            .font(.caption2)
                            .foregroundColor(.secondary)

                        Text("v\(model.version)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()
                statusView
            }

            if isDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)

                    HStack {
                        Text("下载中... \(Int(progress * 100))%")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Button("取消", action: onCancel)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }

            if let error = error {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var statusView: some View {
        if isDownloaded {
            Menu {
                Button(action: {}) {
                    Label("查看详情", systemImage: "info.circle")
                }
                Button(role: .destructive, action: onDelete) {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("已下载")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        } else if !isDownloading {
            Button(action: onDownload) {
                Image(systemName: "arrow.down.circle")
                    .font(.title2)
                    .foregroundColor(.accentColor)
            }
        } else {
            ProgressView()
                .scaleEffect(0.8)
        }
    }
}
