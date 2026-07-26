import SwiftUI
import SwiftData

struct TranslationListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TranslationCache.createdAt, order: .reverse) private var translations: [TranslationCache]
    @State private var showingNewTranslation = false

    var body: some View {
        NavigationStack {
            Group {
                if translations.isEmpty {
                    EmptyTranslationView(onNewTranslation: { showingNewTranslation = true })
                } else {
                    List {
                        ForEach(translations, id: \.id) { translation in
                            TranslationRowView(translation: translation)
                        }
                        .onDelete(perform: deleteTranslations)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("翻译历史")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showingNewTranslation = true }) {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingNewTranslation) {
                NewTranslationView()
            }
        }
    }

    private func deleteTranslations(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(translations[index])
        }
        try? modelContext.save()
    }
}

// MARK: - 翻译行视图

struct TranslationRowView: View {
    @Environment(\.modelContext) private var modelContext
    let translation: TranslationCache

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 语言标签
            HStack {
                LanguageBadge(language: translation.sourceLanguage, isSource: true)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                LanguageBadge(language: translation.targetLanguage, isSource: false)

                Spacer()

                Text(translation.createdAt.relativeFormatted)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // 原文
            VStack(alignment: .leading, spacing: 4) {
                Text("原文")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(translation.originalText)
                    .font(.subheadline)
                    .lineLimit(3)
            }

            Divider()

            // 译文
            VStack(alignment: .leading, spacing: 4) {
                Text("译文")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(translation.translatedText)
                    .font(.subheadline)
                    .foregroundColor(Color(hex: "#AF52DE"))
                    .lineLimit(3)
            }

            // AI 摘要
            if let summary = translation.summary, !summary.isEmpty {
                Divider()

                HStack(alignment: .top) {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundColor(Color(hex: "#FF9500"))
                    Text(summary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 8)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                modelContext.delete(translation)
                try? modelContext.save()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                UIPasteboard.general.string = translation.translatedText
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            .tint(.accentColor)
        }
    }
}

// MARK: - 语言标签

struct LanguageBadge: View {
    let language: String
    let isSource: Bool

    var languageDisplay: String {
        switch language.lowercased() {
        case "zh", "zh-hans", "chinese": return "中文"
        case "en", "english": return "英文"
        case "ja", "japanese": return "日文"
        case "ko", "korean": return "韩文"
        case "fr", "french": return "法文"
        case "de", "german": return "德文"
        case "es", "spanish": return "西班牙文"
        case "ru", "russian": return "俄文"
        case "auto": return "自动检测"
        default: return language.uppercased()
        }
    }

    var body: some View {
        Text(languageDisplay)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSource ? Color.gray.opacity(0.2) : Color(hex: "#AF52DE").opacity(0.2))
            .foregroundColor(isSource ? .secondary : Color(hex: "#AF52DE"))
            .clipShape(Capsule())
    }
}

// MARK: - 空翻译视图

struct EmptyTranslationView: View {
    let onNewTranslation: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "character.bubble")
                .font(.system(size: 60))
                .foregroundColor(Color(hex: "#AF52DE"))

            Text("暂无翻译记录")
                .font(.title2)
                .fontWeight(.semibold)

            Text("翻译后的内容会保存在这里，方便离线查看")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Button(action: onNewTranslation) {
                Label("开始翻译", systemImage: "plus.circle")
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color(hex: "#AF52DE"))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 新建翻译视图

struct NewTranslationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var translationService = TranslationService()
    @State private var inputText = ""
    @State private var sourceLanguage = "auto"
    @State private var targetLanguage = "zh"
    @State private var translatedText = ""
    @State private var summary = ""
    @State private var isTranslating = false
    @State private var detectedLanguage = ""

    let languages = [
        ("auto", "自动检测"),
        ("zh", "中文"),
        ("en", "英文"),
        ("ja", "日文"),
        ("ko", "韩文"),
        ("fr", "法文"),
        ("de", "德文"),
        ("es", "西班牙文"),
        ("ru", "俄文")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        // 语言选择器
                        HStack {
                            LanguagePicker(
                                title: "源语言",
                                selection: $sourceLanguage,
                                languages: languages,
                                isSource: true,
                                detectedLanguage: detectedLanguage
                            )

                            Button(action: swapLanguages) {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.title3)
                                    .foregroundColor(.secondary)
                            }

                            LanguagePicker(
                                title: "目标语言",
                                selection: $targetLanguage,
                                languages: languages.filter { $0.0 != "auto" },
                                isSource: false,
                                detectedLanguage: nil
                            )
                        }
                        .padding()
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        // 输入框
                        VStack(alignment: .leading, spacing: 8) {
                            Text("输入文本")
                                .font(.headline)

                            TextEditor(text: $inputText)
                                .frame(minHeight: 150)
                                .padding(8)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(Color(.separator), lineWidth: 0.5)
                                )

                            HStack {
                                Text("\(inputText.count) 字符")
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                Spacer()

                                Button("清除") {
                                    inputText = ""
                                }
                                .font(.caption)
                            }
                        }

                        // 翻译按钮
                        Button(action: performTranslation) {
                            HStack {
                                if isTranslating {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Image(systemName: "character.bubble")
                                }
                                Text(isTranslating ? "翻译中..." : "翻译")
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(inputText.isEmpty ? Color.gray : Color(hex: "#AF52DE"))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(inputText.isEmpty || isTranslating)

                        // 翻译结果
                        if !translatedText.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("翻译结果")
                                        .font(.headline)

                                    Spacer()

                                    Button(action: copyTranslation) {
                                        Label("复制", systemImage: "doc.on.doc")
                                            .font(.caption)
                                    }
                                }

                                Text(translatedText)
                                    .font(.body)
                                    .foregroundColor(Color(hex: "#AF52DE"))
                                    .textSelection(.enabled)
                            }
                            .padding()
                            .background(Color(hex: "#AF52DE").opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                            // AI 摘要
                            if !summary.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: "sparkles")
                                            .foregroundColor(Color(hex: "#FF9500"))
                                        Text("AI 摘要")
                                            .font(.headline)
                                    }

                                    Text(summary)
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                }
                                .padding()
                                .background(Color(hex: "#FF9500").opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("翻译")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    if !translatedText.isEmpty {
                        Button("保存") {
                            saveTranslation()
                        }
                    }
                }
            }
        }
    }

    private func swapLanguages() {
        if sourceLanguage != "auto" {
            let temp = sourceLanguage
            sourceLanguage = targetLanguage
            targetLanguage = temp
        }
    }

    private func performTranslation() {
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        isTranslating = true
        detectedLanguage = ""

        Task {
            do {
                // 检测源语言
                let detected = translationService.detectLanguage(inputText)
                detectedLanguage = languages.first { $0.0 == detected }?.1 ?? detected

                // 确定源语言
                let source = sourceLanguage == "auto" ? detected : sourceLanguage

                // 执行翻译
                let result = try await translationService.translate(
                    inputText,
                    from: source,
                    to: targetLanguage
                )

                await MainActor.run {
                    translatedText = result

                    // 生成摘要
                    let targetLangName = languages.first { $0.0 == targetLanguage }?.1 ?? "目标语言"
                    summary = "这是一段\(targetLangName)翻译文本，已完成翻译。"
                    isTranslating = false
                }
            } catch {
                await MainActor.run {
                    translatedText = "翻译失败: \(error.localizedDescription)"
                    isTranslating = false
                }
            }
        }
    }

    private func copyTranslation() {
        UIPasteboard.general.string = translatedText
    }

    private func saveTranslation() {
        let cache = TranslationCache(
            originalText: inputText,
            translatedText: translatedText,
            sourceLanguage: detectedLanguage.isEmpty ? sourceLanguage : detectedLanguage,
            targetLanguage: targetLanguage,
            summary: summary.isEmpty ? nil : summary
        )
        modelContext.insert(cache)
        dismiss()
    }
}

// MARK: - 语言选择器

struct LanguagePicker: View {
    let title: String
    @Binding var selection: String
    let languages: [(String, String)]
    let isSource: Bool
    let detectedLanguage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)

            if isSource, let detected = detectedLanguage, !detected.isEmpty {
                Text(detected)
                    .font(.caption2)
                    .foregroundColor(.green)
            }

            Picker(title, selection: $selection) {
                ForEach(languages, id: \.0) { lang in
                    Text(lang.1).tag(lang.0)
                }
            }
            .pickerStyle(.menu)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    TranslationListView()
}
