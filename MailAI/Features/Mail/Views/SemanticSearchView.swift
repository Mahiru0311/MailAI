import SwiftUI
import SwiftData

// MARK: - 语义搜索视图

struct SemanticSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var emails: [Email]
    @StateObject private var vectorStore = VectorStore()
    @State private var searchText = ""
    @State private var searchResults: [SearchResult] = []
    @State private var isSearching = false
    @State private var recentSearches: [String] = []
    @State private var showRecentSearches = true
    @State private var isIndexing = false
    @State private var showIndexingProgress = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 搜索输入框
                searchInputSection

                // 索引状态栏
                indexingStatusBar

                // 内容区域
                if showRecentSearches && recentSearches.isEmpty {
                    recentSearchesPlaceholder
                } else if showRecentSearches && !recentSearches.isEmpty {
                    recentSearchesList
                } else if searchResults.isEmpty && !searchText.isEmpty && !isSearching {
                    noResultsView
                } else if !searchResults.isEmpty {
                    searchResultsList
                }

                // 索引入度指示器
                if showIndexingProgress {
                    indexingProgressView
                }
            }
            .navigationTitle("智能搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(action: startIndexing) {
                            Label("重建索引", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(isIndexing || emails.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .task {
                await vectorStore.loadIndex()
                loadRecentSearches()

                // 如果没有索引，自动开始索引
                if vectorStore.indexedCount == 0 && !emails.isEmpty {
                    startIndexing()
                }
            }
        }
    }

    // MARK: - 索引状态栏

    private var indexingStatusBar: some View {
        HStack {
            Image(systemName: "doc.text.magnifyingglass")
                .foregroundColor(.secondary)

            if vectorStore.indexedCount > 0 {
                Text("已索引 \(vectorStore.indexedCount) 封邮件")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("尚未建立索引")
                    .font(.caption)
                    .foregroundColor(.orange)

                Spacer()

                Button("立即索引") {
                    startIndexing()
                }
                .font(.caption)
                .foregroundColor(.accentColor)
                .disabled(isIndexing || emails.isEmpty)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
    }

    // MARK: - 索引入度视图

    private var indexingProgressView: some View {
        VStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.8)

            Text("正在建立索引... \(vectorStore.indexedCount)/\(emails.count)")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemBackground))
    }

    // MARK: - 搜索输入框

    private var searchInputSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)

                TextField("输入自然语言搜索，如'关于会议的邮件'", text: $searchText)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .onSubmit {
                        performSearch()
                    }

                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }

                if isSearching {
                    ProgressView()
                        .scaleEffect(0.8)
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // 搜索提示
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(searchSuggestions, id: \.self) { suggestion in
                        Button(action: {
                            searchText = suggestion
                            performSearch()
                        }) {
                            Text(suggestion)
                                .font(.caption)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.1))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding()
    }

    // MARK: - 搜索建议

    private var searchSuggestions: [String] {
        [
            "关于会议的邮件",
            "来自客户的邮件",
            "未读的邮件",
            "带附件的邮件",
            "最近一周的邮件",
            "项目相关的邮件"
        ]
    }

    // MARK: - 最近搜索占位符

    private var recentSearchesPlaceholder: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "text.magnifyingglass")
                .font(.system(size: 50))
                .foregroundColor(.secondary)

            Text("智能语义搜索")
                .font(.headline)

            Text("使用自然语言描述您想找的邮件\n系统会理解您的意图进行搜索")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Spacer()
        }
        .padding()
    }

    // MARK: - 最近搜索列表

    private var recentSearchesList: some View {
        List {
            Section {
                ForEach(recentSearches, id: \.self) { search in
                    Button(action: {
                        searchText = search
                        performSearch()
                    }) {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundColor(.secondary)
                            Text(search)
                                .foregroundColor(.primary)
                            Spacer()
                        }
                    }
                }
                .onDelete(perform: deleteRecentSearch)
            } header: {
                HStack {
                    Text("最近搜索")
                    Spacer()
                    Button("清除") {
                        clearRecentSearches()
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 无结果视图

    private var noResultsView: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 50))
                .foregroundColor(.secondary)

            Text("没有找到相关邮件")
                .font(.headline)

            Text("尝试使用不同的关键词搜索")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Spacer()
        }
        .padding()
    }

    // MARK: - 搜索结果列表

    private var searchResultsList: some View {
        List {
            Section {
                ForEach(searchResults) { result in
                    if let email = emails.first(where: { $0.id == result.emailId }) {
                        NavigationLink(destination: EmailDetailView(email: email)) {
                            SemanticSearchResultRow(result: result, email: email)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("找到 \(searchResults.count) 封相关邮件")
                    Spacer()
                    // 相关度图例
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: "#34C759"))
                            .frame(width: 8, height: 8)
                        Text("高度相关")
                            .font(.caption2)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 索引导入

    private func startIndexing() {
        guard !emails.isEmpty else { return }

        isIndexing = true
        showIndexingProgress = true

        Task {
            // 清空旧索引
            vectorStore.clearIndex()

            // 批量索引所有邮件
            await vectorStore.indexEmails(emails)

            await MainActor.run {
                isIndexing = false
                showIndexingProgress = false
            }
        }
    }

    // MARK: - 搜索操作

    private func performSearch() {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        isSearching = true
        showRecentSearches = false
        saveSearch(searchText)

        Task {
            // 补齐尚未索引的新邮件（indexEmails 内部按 id 去重，已索引的不会重复计算）
            await vectorStore.indexEmails(emails)

            // 执行语义搜索
            let results = await vectorStore.search(query: searchText, limit: 20)

            await MainActor.run {
                // 过滤掉本地已不存在的索引残留（例如主键格式迁移前的旧 id）
                let validIds = Set(emails.map { $0.id })
                searchResults = results.filter { validIds.contains($0.emailId) }
                isSearching = false
            }
        }
    }

    // MARK: - 最近搜索管理

    private func loadRecentSearches() {
        if let saved = UserDefaults.standard.stringArray(forKey: "recent_semantic_searches") {
            recentSearches = saved
        }
    }

    private func saveSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        recentSearches.removeAll { $0 == trimmed }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 10 {
            recentSearches = Array(recentSearches.prefix(10))
        }
        UserDefaults.standard.set(recentSearches, forKey: "recent_semantic_searches")
    }

    private func deleteRecentSearch(at offsets: IndexSet) {
        recentSearches.remove(atOffsets: offsets)
        UserDefaults.standard.set(recentSearches, forKey: "recent_semantic_searches")
    }

    private func clearRecentSearches() {
        recentSearches.removeAll()
        UserDefaults.standard.removeObject(forKey: "recent_semantic_searches")
    }
}

// MARK: - 语义搜索结果行

struct SemanticSearchResultRow: View {
    let result: SearchResult
    let email: Email

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AvatarView(name: email.senderName, size: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(email.senderName)
                        .font(.subheadline)
                        .fontWeight(.medium)

                    Text(email.date.relativeFormatted)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                // 相关度指示器
                RelevanceIndicator(score: result.score)
            }

            Text(email.subject)
                .font(.headline)
                .lineLimit(1)

            Text(result.snippet)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)

            // 匹配标签
            HStack(spacing: 6) {
                RelevanceTag(text: result.relevanceLabel, color: Color(hex: result.relevanceColor))

                ForEach(email.labels.prefix(2), id: \.self) { label in
                    Text(label)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.gray.opacity(0.1))
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 相关度指示器

struct RelevanceIndicator: View {
    let score: Float

    var body: some View {
        HStack(spacing: 2) {
            Text("\(Int(score * 100))%")
                .font(.caption2)
                .fontWeight(.medium)
                .foregroundColor(relevanceColor)

            Image(systemName: "chart.bar.fill")
                .font(.caption2)
                .foregroundColor(relevanceColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(relevanceColor.opacity(0.1))
        .clipShape(Capsule())
    }

    private var relevanceColor: Color {
        switch score {
        case 0.8...1.0: return Color(hex: "#34C759")
        case 0.5..<0.8: return Color(hex: "#007AFF")
        case 0.3..<0.5: return Color(hex: "#FF9500")
        default: return Color(hex: "#8E8E93")
        }
    }
}

// MARK: - 相关度标签

struct RelevanceTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.medium)
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }
}

// MARK: - 预览

#Preview {
    SemanticSearchView()
}
