import Foundation

// MARK: - AI 服务

@MainActor
class AIService: ObservableObject {
    @Published var isProcessing = false
    @Published var isLocalMode = false

    private let textClassifier = TextClassifier()
    private let summarizer = Summarizer()
    private let todoExtractor = TodoExtractor()
    private let translationService = TranslationService()

    // Core ML 相关服务
    private let coreMLManager = CoreMLModelManager.shared
    let embeddingService = EmbeddingService()
    let vectorStore = VectorStore()
    let classificationRuleEngine = ClassificationRuleEngine()

    // AI 提供商
    enum AIProvider {
        case openai
        case anthropic
        case local
    }

    @Published var currentProvider: AIProvider = .local

    // MARK: - 模型管理

    func initializeLocalModels() async {
        isProcessing = true
        defer { isProcessing = false }

        do {
            try await coreMLManager.loadModel(.textClassifier)
            try await coreMLManager.loadModel(.embedder)
            isLocalMode = true
            currentProvider = .local
        } catch {
            print("本地模型加载失败，使用后备实现: \(error)")
            isLocalMode = false
        }
    }

    func getModelStatus() -> [String: Bool] {
        return [
            "textClassifier": coreMLManager.loadedModels.contains("TextClassifier"),
            "embedder": coreMLManager.loadedModels.contains("Embedder"),
            "summarizer": coreMLManager.loadedModels.contains("Summarizer"),
            "translator": coreMLManager.loadedModels.contains("Translator")
        ]
    }

    // MARK: - 待办提取

    func extractTodos(from text: String) async throws -> [ExtractedTodo] {
        if let openAIClient = configuredOpenAIClient() {
            do {
                let todos = try await openAIClient.extractTodos(from: text)
                currentProvider = .openai
                isLocalMode = false
                return todos
            } catch {
                print("OpenAI 待办提取失败，回退到本地实现: \(error)")
            }
        }

        currentProvider = .local
        isLocalMode = true
        return try await todoExtractor.extract(text: text)
    }

    // MARK: - 摘要生成

    func summarize(_ text: String) async throws -> String {
        if let openAIClient = configuredOpenAIClient() {
            do {
                let summary = try await openAIClient.summarizeEmail(text).summary
                currentProvider = .openai
                isLocalMode = false
                return summary
            } catch {
                print("OpenAI 摘要生成失败，回退到本地实现: \(error)")
            }
        }

        currentProvider = .local
        isLocalMode = true
        return try await summarizer.summarize(text: text)
    }

    func enhancedSummarize(_ text: String) async throws -> EnhancedSummary {
        if let openAIClient = configuredOpenAIClient() {
            do {
                let summary = try await openAIClient.summarizeEmail(text)
                currentProvider = .openai
                isLocalMode = false
                return summary
            } catch {
                print("OpenAI 增强摘要失败，回退到本地实现: \(error)")
            }
        }

        currentProvider = .local
        isLocalMode = true
        return try await summarizer.enhancedSummarize(text: text)
    }

    // MARK: - 翻译

    func translate(_ text: String, targetLanguage: String) async throws -> String {
        let sourceLanguage = translationService.detectLanguage(text)
        return try await translationService.translate(text, from: sourceLanguage, to: targetLanguage)
    }

    func detectAndTranslate(_ text: String, to targetLanguage: String) async throws -> (translation: String, detectedLanguage: String) {
        return try await translationService.detectAndTranslate(text, to: targetLanguage)
    }

    // MARK: - 文本分类

    func classify(_ email: Email) async throws -> EmailCategory {
        let matchedCategory = await classificationRuleEngine.evaluate(email: email)
        if matchedCategory != .general {
            return matchedCategory
        }
        let combinedText = "\(email.subject) \(email.body)"
        return try await textClassifier.classify(text: combinedText)
    }

    func classifyText(_ text: String) async throws -> EmailCategory {
        return try await textClassifier.classify(text: text)
    }

    func classifyWithML(_ text: String) async throws -> TextClassificationResult {
        return try await coreMLManager.classifyText(text)
    }

    func classifyBatch(_ emails: [Email]) async -> [String: EmailCategory] {
        return await classificationRuleEngine.batchEvaluate(emails: emails)
    }

    func getMatchingRules(for email: Email) async -> [ClassificationRule] {
        return await classificationRuleEngine.evaluateWithRules(email: email)
    }

    // MARK: - 语义搜索

    func indexEmailForSearch(_ email: Email) async {
        await vectorStore.indexEmail(email)
    }

    func indexEmailsForSearch(_ emails: [Email]) async {
        await vectorStore.indexEmails(emails)
    }

    func semanticSearch(query: String, limit: Int = 10) async -> [SearchResult] {
        return await vectorStore.search(query: query, limit: limit)
    }

    func generateEmbedding(_ text: String) async throws -> [Float] {
        return try await embeddingService.embed(text)
    }

    func detectLanguage(_ text: String) async -> String {
        return translationService.detectLanguage(text)
    }

    func detectLanguageWithNL(_ text: String) async -> String {
        return translationService.detectLanguage(text)
    }

    private func configuredOpenAIClient() -> OpenAIClient? {
        let configuration = AIProviderConfiguration.current()
        guard configuration.canUseOpenAI,
              let apiKey = configuration.openAIAPIKey else {
            return nil
        }

        return OpenAIClient(apiKey: apiKey, model: configuration.openAIModel)
    }
}

// MARK: - 文本分类器

actor TextClassifier {
    /// 对邮件进行分类
    func classify(text: String) async throws -> EmailCategory {
        let lowercasedText = text.lowercased()

        // 分类评分
        var scores: [EmailCategory: Double] = [
            .personal: 0, .meeting: 0, .notification: 0, .work: 0,
            .shopping: 0, .social: 0, .spam: 0, .general: 0
        ]

        // 个人相关关键词（高权重）
        let personalKeywords: [(String, Double)] = [
            ("朋友", 2.0), ("家人", 2.5), ("生日", 2.5), ("聚会", 2.0), ("周末", 1.5),
            ("祝福", 2.0), ("祝贺", 2.0), ("派对", 2.0), ("婚礼", 2.5), ("纪念日", 2.5),
            ("度假", 2.0), ("旅行", 1.5), ("问候", 1.5), ("祝福语", 1.5), ("问候语", 1.5),
            ("同学", 2.0), ("同事", 1.0), ("老友", 2.0), ("闺蜜", 2.5), ("兄弟", 2.0),
            ("朋友", 2.0), ("亲爱的", 1.5), ("想你", 1.5), ("好久不见", 2.0),
            ("friend", 2.0), ("family", 2.5), ("birthday", 2.5), ("party", 2.0),
            ("wedding", 2.5), ("weekend", 1.5), ("vacation", 2.0), ("travel", 1.5),
            ("greeting", 1.5), ("congratulations", 2.0), ("celebrate", 1.5), ("miss you", 2.0)
        ]

        // 会议相关关键词
        let meetingKeywords: [(String, Double)] = [
            ("会议", 3.0), ("meeting", 3.0), ("conference", 2.5), ("日程", 2.5),
            ("schedule", 1.5), ("calendar", 2.5), ("standup", 3.0), ("会议邀请", 3.0), ("参会", 2.5),
            ("研讨会", 2.5), ("webinar", 2.5), ("线上会议", 2.5), ("视频会议", 2.5),
            ("会议室", 2.0), ("议程", 2.5), ("agenda", 2.5), ("邀请", 1.5),
            ("参加", 1.5), ("出席", 2.0), ("时间", 1.0), ("地点", 1.5),
            ("推迟", 1.5), ("取消", 1.5), ("改期", 2.0), ("预约", 1.5),
            ("zoom", 2.0), ("teams", 2.0), ("腾讯会议", 2.5), ("钉钉", 1.5)
        ]

        // 通知相关关键词
        let notificationKeywords: [(String, Double)] = [
            ("通知", 2.5), ("提醒", 2.0), ("alert", 2.5), ("notification", 2.5),
            ("系统", 1.5), ("system", 1.5), ("公告", 2.5), ("提醒您", 2.5),
            ("重要", 2.0), ("通知您", 2.5), ("温馨提示", 2.0), ("系统消息", 2.5),
            ("账号", 2.0), ("安全", 1.5), ("更新", 1.5), ("版本", 1.5),
            ("认证", 1.5), ("验证", 1.5), ("激活", 1.5), ("确认码", 2.0),
            ("login", 1.5), ("detected", 1.0), ("account", 1.5),
            ("验证码", 2.5), ("密码", 1.5), ("登录", 1.5), ("异常", 1.5)
        ]

        // 工作相关关键词
        let workKeywords: [(String, Double)] = [
            ("项目", 3.0), ("project", 2.5), ("任务", 2.5), ("task", 2.0),
            ("报告", 2.5), ("report", 2.0), ("文档", 2.0), ("document", 1.5),
            ("工作", 2.5), ("方案", 2.0), ("计划", 1.5), ("进度", 2.0),
            ("汇报", 2.5), ("评审", 2.5), ("审批", 2.5), ("提交", 2.0),
            ("deadline", 2.5), ("assignment", 2.0), ("milestone", 2.5),
            ("代码", 2.0), ("review", 2.0), ("pr", 1.5), ("commit", 1.5),
            ("需求", 2.0), ("设计", 1.5), ("开发", 1.5), ("测试", 1.5),
            ("上线", 2.0), ("发布", 1.5), ("bug", 2.0), ("issue", 1.5),
            ("proposal", 2.0), ("briefing", 2.0), ("presentation", 1.5)
        ]

        // 购物相关关键词
        let shoppingKeywords: [(String, Double)] = [
            ("订单", 3.0), ("购买", 2.5), ("支付", 2.5), ("优惠", 2.0),
            ("促销", 2.0), ("打折", 2.0), ("购物", 2.5), ("商品", 2.0),
            ("购物车", 2.5), ("配送", 2.0), ("发货", 2.0), ("收货", 2.0),
            ("order", 3.0), ("purchase", 2.5), ("payment", 2.0), ("discount", 2.0),
            ("sale", 2.0), ("shipping", 2.0), ("delivery", 2.0), ("coupon", 2.5),
            ("订单号", 3.0), ("快递", 2.0), ("包邮", 2.5), ("退款", 2.0),
            ("退货", 2.0), ("取消订单", 2.5), ("确认收货", 2.0), ("待付款", 2.5),
            ("双十一", 2.5), ("618", 2.5), ("年货节", 2.5), ("秒杀", 2.0)
        ]

        // 社交相关关键词
        let socialKeywords: [(String, Double)] = [
            ("微信", 2.0), ("社交", 2.5), ("群聊", 2.0), ("朋友圈", 2.5),
            ("linkedin", 2.5), ("twitter", 2.0), ("facebook", 2.0), ("微博", 2.0),
            ("关注", 1.5), ("点赞", 2.0), ("分享", 1.5), ("粉丝", 2.0),
            ("社交媒体", 2.5), ("community", 2.0), ("network", 1.5), ("动态", 1.5),
            ("更新", 1.0), ("发帖", 2.0), ("评论", 1.5), ("转发", 1.5),
            ("知乎", 2.0), ("小红书", 2.0), ("抖音", 1.5), ("快手", 1.5)
        ]

        // 垃圾邮件特征
        let spamKeywords: [(String, Double)] = [
            ("免费", 2.5), ("赢取", 3.0), ("中奖", 3.0), ("点击", 2.0),
            ("立即", 2.0), ("限时", 2.5), ("抢购", 2.5), ("返现", 2.5),
            ("恭喜", 2.5), ("大奖", 3.0), ("佣金", 2.5), ("兼职", 2.5),
            ("free", 2.5), ("win", 3.0), ("prize", 2.5), ("click", 2.0),
            ("limited", 2.0), ("buy now", 2.5), ("act now", 3.0), ("congratulations", 2.5),
            ("百万", 2.5), ("亿万", 3.0), ("发财", 2.5), ("特惠", 1.5),
            ("博彩", 3.0), ("赌博", 3.0), ("赌场", 3.0), ("性感", 2.5),
            ("成人", 2.5), ("诱惑", 2.5), ("裸聊", 3.0), ("药品", 2.5),
            ("代开", 2.5), ("发票", 2.0), ("黑客", 2.5), ("破解", 2.5)
        ]

        // 计算各类别分数
        for (keyword, weight) in personalKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.personal]! += weight }
        }
        for (keyword, weight) in meetingKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.meeting]! += weight }
        }
        for (keyword, weight) in notificationKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.notification]! += weight }
        }
        for (keyword, weight) in workKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.work]! += weight }
        }
        for (keyword, weight) in shoppingKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.shopping]! += weight }
        }
        for (keyword, weight) in socialKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.social]! += weight }
        }
        for (keyword, weight) in spamKeywords {
            if lowercasedText.contains(keyword.lowercased()) { scores[.spam]! += weight }
        }

        // 上下文增强：根据周围词汇调整分数
        if lowercasedText.contains("时间") || lowercasedText.contains("地点") {
            scores[.meeting]! *= 1.3
        }
        if (lowercasedText.contains("calendar") || lowercasedText.contains("standup")) &&
            (lowercasedText.contains("am") || lowercasedText.contains("pm") || lowercasedText.contains("tomorrow")) {
            scores[.meeting]! += 1.5
        }
        if lowercasedText.contains("请") && lowercasedText.contains("完成") {
            scores[.work]! *= 1.3
        }
        if lowercasedText.contains("您的") || lowercasedText.contains("账号") {
            scores[.notification]! *= 1.2
        }
        if lowercasedText.contains("alert:") || lowercasedText.contains("login detected") {
            scores[.notification]! += 1.5
        }

        // 找出最高分的类别（但需要超过阈值）
        let threshold = 2.5
        if let maxCategory = scores.max(by: { $0.value < $1.value }), maxCategory.value >= threshold {
            return maxCategory.key
        }

        return .general
    }
}

// MARK: - 摘要生成器

actor Summarizer {
    /// 生成文本摘要
    func summarize(text: String) async throws -> String {
        let sentences = splitIntoSentences(text)
        if sentences.isEmpty { return "无法生成摘要" }

        // 使用 TextRank 算法选择最重要的句子
        let importantSentences = textRankSentences(sentences, topN: 3)
        var summary = importantSentences.joined(separator: " ")

        // 清理摘要
        summary = cleanSummary(summary)

        // 限制摘要长度
        if summary.count > 250 {
            let endIndex = summary.index(summary.startIndex, offsetBy: 250)
            summary = String(summary[..<endIndex]) + "..."
        }

        return summary
    }

    /// 生成增强摘要
    func enhancedSummarize(text: String) async throws -> EnhancedSummary {
        let sentences = splitIntoSentences(text)
        if sentences.isEmpty {
            return EnhancedSummary(summary: "无法生成摘要", keyPoints: [], keywords: [], sentiment: .neutral)
        }

        // 使用 TextRank 生成主摘要
        let importantSentences = textRankSentences(sentences, topN: 3)
        var summary = importantSentences.joined(separator: " ")
        summary = cleanSummary(summary)

        if summary.count > 250 {
            let endIndex = summary.index(summary.startIndex, offsetBy: 250)
            summary = String(summary[..<endIndex]) + "..."
        }

        // 提取关键点
        let keyPoints = extractKeyPoints(from: sentences)

        // 提取关键词
        let keywords = extractKeywords(from: text)

        // 分析情感
        let sentiment = analyzeSentiment(text: text)

        // 识别邮件类型
        let emailType = detectEmailType(text: text)

        return EnhancedSummary(
            summary: summary,
            keyPoints: keyPoints,
            keywords: keywords,
            sentiment: sentiment,
            emailType: emailType
        )
    }

    /// 清理摘要
    private func cleanSummary(_ text: String) -> String {
        var result = text

        // 移除多余空白
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        // 移除开头的连接词
        let prefixes = ["并且，", "并且，", "同时，", "此外，", "另外，", "还有，"]
        for prefix in prefixes {
            if result.hasPrefix(prefix) {
                result = String(result.dropFirst(prefix.count))
            }
        }

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 将文本分割成句子
    private func splitIntoSentences(_ text: String) -> [String] {
        var sentences: [String] = []

        // 预处理：统一换行符
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // 按段落分割
        let paragraphs = normalized.components(separatedBy: "\n\n")

        for paragraph in paragraphs {
            let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // 按多种句末标点分割
            let sentenceEnds: [(String, String)] = [
                ("。", "。"), ("！", "！"), ("？", "？"),
                (". ", "."), ("! ", "!"), ("? ", "?"),
                ("。 ", "。"), ("！ ", "！"), ("？ ", "？")
            ]

            let currentText = trimmed
            var foundSplit = false

            for (pattern, _) in sentenceEnds {
                let parts = currentText.components(separatedBy: pattern)
                if parts.count > 1 {
                    let validParts = parts.map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty && $0.count > 5 }
                    sentences.append(contentsOf: validParts)
                    foundSplit = true
                    break
                }
            }

            if !foundSplit {
                // 如果没有找到句末标点，按换行分割
                let lines = trimmed.components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && $0.count > 5 }
                sentences.append(contentsOf: lines)
            }
        }

        // 去重并清理
        var seen = Set<String>()
        return sentences.compactMap { sentence in
            let cleaned = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = cleaned.prefix(50).lowercased()
            if seen.contains(key) { return nil }
            seen.insert(key)
            return cleaned
        }
    }

    /// TextRank 算法提取关键句子（改进版）
    private func textRankSentences(_ sentences: [String], topN: Int) -> [String] {
        guard sentences.count > 1 else { return sentences }

        // 分词
        let tokenizedSentences = sentences.map { tokenize($0) }

        // 计算句子相似度矩阵
        func similarity(_ s1: Set<String>, _ s2: Set<String>) -> Double {
            let intersection = s1.intersection(s2).count
            let union = s1.union(s2).count
            return union > 0 ? Double(intersection) / Double(union) : 0
        }

        // 计算每句话的得分
        var scores = Array(repeating: 0.0, count: sentences.count)

        for i in 0..<sentences.count {
            var weightedSum = 0.0
            var totalWeight = 0.0

            for j in 0..<sentences.count where i != j {
                let sim = similarity(tokenizedSentences[i], tokenizedSentences[j])
                if sim > 0.1 { // 只考虑相似度超过阈值的句子
                    // 句子长度归一化（偏好中等长度句子）
                    let lenNorm = 1.0 - abs(Double(sentences[j].count) - 50.0) / 100.0
                    weightedSum += sim * max(0.5, lenNorm)
                    totalWeight += 1.0
                }
            }

            if totalWeight > 0 {
                scores[i] = weightedSum / totalWeight
            }
        }

        // 位置权重（开头最重要）
        for i in 0..<sentences.count {
            let positionWeight: Double
            if i == 0 {
                positionWeight = 2.0
            } else if i == 1 {
                positionWeight = 1.5
            } else if i < sentences.count / 3 {
                positionWeight = 1.2
            } else if i >= sentences.count - 1 {
                positionWeight = 1.3
            } else {
                positionWeight = 1.0
            }
            scores[i] *= positionWeight
        }

        // 按分数排序，取前 topN
        let indexedScores = sentences.indices.map { ($0, scores[$0]) }
            .sorted { $0.1 > $1.1 }
        let topIndices = indexedScores.prefix(topN).map { $0.0 }.sorted()
        return topIndices.map { sentences[$0] }
    }

    /// 分词（支持中英文）
    private func tokenize(_ text: String) -> Set<String> {
        let stopWords: Set<String> = [
            "的", "了", "在", "是", "我", "有", "和", "就", "不", "人", "都", "一",
            "上", "也", "很", "到", "说", "要", "去", "你", "会", "着", "没有", "看",
            "好", "这", "那", "他", "她", "它", "们", "这个", "那个", "什么",
            "the", "a", "an", "is", "are", "was", "were", "be", "been",
            "have", "has", "had", "do", "does", "did", "will", "would",
            "and", "or", "but", "in", "on", "at", "to", "for", "of", "with"
        ]

        // 中文分词（简单按字符）
        var chineseWords: [String] = []
        for char in text {
            let charStr = String(char)
            if !stopWords.contains(charStr) && char.unicodeScalars.first?.value ?? 0 >= 0x4E00 {
                chineseWords.append(charStr)
            }
        }

        // 英文分词
        let englishWords = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.lowercased() }
            .filter { !$0.isEmpty && $0.count > 1 && !stopWords.contains($0) }

        return Set(chineseWords + englishWords)
    }

    /// 提取关键点
    private func extractKeyPoints(from sentences: [String]) -> [String] {
        var keyPoints: [(String, Double)] = []

        // 重要性指示词
        let importancePatterns: [(String, Double)] = [
            ("重要", 2.0), ("关键", 2.0), ("必须", 2.0), ("务必", 2.5),
            ("请注意", 2.5), ("提醒", 1.5), ("紧急", 2.5), ("urgent", 2.0),
            ("important", 1.5), ("critical", 2.5), ("must", 2.0), ("请在", 1.5),
            ("截止", 2.0), ("deadline", 2.0), ("必须完成", 2.5), ("请尽快", 2.0),
            ("特别注意", 2.5), ("核心", 1.5), ("首要", 2.0), ("关注", 1.5),
            ("注意", 1.5), ("强调", 1.5), ("建议", 1.5), ("务必完成", 2.5),
            ("required", 2.0), ("mandatory", 2.5), ("essential", 2.0), ("key point", 2.0)
        ]

        // 时间相关词（邮件中的重要信息）
        let timePatterns = ["\\d{1,2}月\\d{1,2}日", "\\d{4}年\\d{1,2}月", "\\d{1,2}日",
                          "今天", "明天", "后天", "本周", "下周", "\\d{2}:\\d{2}",
                          "\\d{1,2}/\\d{1,2}", "\\d{4}-\\d{2}-\\d{2}"]

        for sentence in sentences {
            let lowercased = sentence.lowercased()
            var score = 0.0

            // 重要性词
            for (pattern, weight) in importancePatterns {
                if lowercased.contains(pattern) {
                    score += weight
                }
            }

            // 包含数字
            let hasNumbers = sentence.rangeOfCharacter(from: .decimalDigits) != nil
            if hasNumbers { score += 0.5 }

            // 列表项
            let isListItem = sentence.hasPrefix("•") || sentence.hasPrefix("-") ||
                           sentence.hasPrefix("1.") || sentence.hasPrefix("2.") ||
                           sentence.hasPrefix("3.") || sentence.first?.isNumber == true
            if isListItem { score += 1.0 }

            // 包含时间信息
            for pattern in timePatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: []),
                   regex.firstMatch(in: sentence, options: [], range: NSRange(sentence.startIndex..., in: sentence)) != nil {
                    score += 1.0
                    break
                }
            }

            if score > 1.5 {
                let trimmed = sentence.trimmingCharacters(in: CharacterSet(charactersIn: "。.!?,，、"))
                if !trimmed.isEmpty && trimmed.count > 5 && trimmed.count < 200 {
                    keyPoints.append((trimmed, score))
                }
            }
        }

        // 按分数排序，取前5个
        keyPoints.sort { $0.1 > $1.1 }
        return Array(keyPoints.prefix(5).map { $0.0 })
    }

    /// 提取关键词（使用 TF-IDF）
    private func extractKeywords(from text: String) -> [String] {
        let stopWords: Set<String> = [
            "的", "了", "在", "是", "我", "有", "和", "就", "不", "人", "都", "一", "一个",
            "上", "也", "很", "到", "说", "要", "去", "你", "会", "着", "没有", "看", "好",
            "这", "那", "他", "她", "它", "们", "这个", "那个", "什么", "怎么", "如何",
            "因为", "所以", "但是", "而且", "或者", "如果", "虽然", "只是", "还是", "可以",
            "the", "a", "an", "is", "are", "was", "were", "be", "been", "being",
            "have", "has", "had", "do", "does", "did", "will", "would", "could",
            "should", "may", "might", "must", "shall", "can", "need", "it", "its",
            "and", "or", "but", "in", "on", "at", "to", "for", "of", "with", "by",
            "from", "as", "this", "that", "these", "those", "we", "you", "they",
            "please", "thank", "thanks", "best", "regards", "sincerely", "dear"
        ]

        // 提取 2-4 个字符的中文词组和 2-3 个单词的英文词组
        var ngrams: [String: Int] = [:]

        // 中文 N-gram
        let chineseChars = text.filter {
            $0.unicodeScalars.first?.value ?? 0 >= 0x4E00 &&
            $0.unicodeScalars.first?.value ?? 0 <= 0x9FFF
        }

        for i in 0..<chineseChars.count {
            for len in 2...4 where i + len <= chineseChars.count {
                let ngram = String(chineseChars[chineseChars.index(chineseChars.startIndex, offsetBy: i)..<chineseChars.index(chineseChars.startIndex, offsetBy: i + len)])
                if !stopWords.contains(ngram) {
                    ngrams[ngram, default: 0] += 1
                }
            }
        }

        // 英文 N-gram
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.lowercased() }
            .filter { !$0.isEmpty && $0.count > 2 && !stopWords.contains($0) }

        for i in 0..<words.count {
            let bigram = i + 1 < words.count ? "\(words[i]) \(words[i + 1])" : words[i]
            ngrams[bigram, default: 0] += 1
        }

        // 计算 TF-IDF
        var wordScores: [(String, Double)] = []
        for (word, count) in ngrams {
            let tf = Double(count)
            // 简化 IDF：词长作为额外权重
            let idf = log(Double(text.count) / Double(count + 1))
            let lenBonus = Double(min(word.count, 6)) / 4.0
            let score = tf * idf * lenBonus
            wordScores.append((word, score))
        }

        // 按分数排序
        wordScores.sort { $0.1 > $1.1 }
        return Array(wordScores.prefix(8).map { $0.0 })
    }

    /// 分析文本情感
    private func analyzeSentiment(text: String) -> Sentiment {
        let lowercased = text.lowercased()

        // 强正面词汇
        let strongPositive: [(String, Double)] = [
            ("非常好", 2.5), ("太棒了", 2.5), ("完美", 2.5), ("出色", 2.5), ("卓越", 2.5),
            ("非常感谢", 2.0), ("衷心感谢", 2.0), ("不胜感激", 2.5),
            ("期待", 1.5), ("盼望", 2.0), ("愉快", 1.5), ("开心", 1.5),
            ("great", 2.0), ("excellent", 2.5), ("amazing", 2.5), ("fantastic", 2.5),
            ("wonderful", 2.0), ("awesome", 2.0), ("outstanding", 2.5), ("brilliant", 2.5),
            ("appreciate", 1.5), ("grateful", 2.0), ("delighted", 2.0), ("pleased", 1.5),
            ("congratulations", 2.0), ("celebrate", 1.5), ("success", 1.5)
        ]

        // 中等正面词汇
        let moderatePositive: [(String, Double)] = [
            ("好", 1.0), ("不错", 1.0), ("谢谢", 1.0), ("感谢", 1.5),
            ("满意", 1.5), ("赞成", 1.0), ("同意", 1.0), ("好的", 1.0),
            ("good", 1.0), ("nice", 1.0), ("thanks", 1.0), ("thank you", 1.5),
            ("ok", 0.5), ("fine", 0.5), ("happy", 1.0), ("pleased", 1.0)
        ]

        // 强负面词汇
        let strongNegative: [(String, Double)] = [
            ("非常抱歉", 2.5), ("深感抱歉", 2.5), ("万分抱歉", 2.5),
            ("严重", 2.0), ("重大", 2.0), ("危急", 2.5), ("灾难性", 3.0),
            ("无法", 2.0), ("不可能", 2.0), ("彻底失败", 2.5),
            ("terrible", 2.5), ("awful", 2.5), ("horrible", 2.5), ("disaster", 3.0),
            ("failed", 2.0), ("critical", 2.0), ("urgent", 1.5), ("emergency", 2.5),
            ("apologize", 2.0), ("sorry", 1.5), ("unfortunately", 1.5), ("regret", 2.0)
        ]

        // 中等负面词汇
        let moderateNegative: [(String, Double)] = [
            ("问题", 1.0), ("错误", 1.5), ("失败", 1.5), ("糟糕", 1.5),
            ("紧急", 1.5), ("重要", 1.0), ("请在", 1.0), ("请务必", 2.0),
            ("困难", 1.0), ("压力", 1.0), ("担忧", 1.5),
            ("issue", 1.0), ("problem", 1.5), ("error", 1.5), ("wrong", 1.0),
            ("difficult", 1.0), ("concern", 1.0), ("worry", 1.0), ("concerned", 1.0)
        ]

        var positiveScore = 0.0
        var negativeScore = 0.0

        // 计算正面分数
        for (word, weight) in strongPositive {
            if lowercased.contains(word) { positiveScore += weight }
        }
        for (word, weight) in moderatePositive {
            if lowercased.contains(word) { positiveScore += weight }
        }

        // 计算负面分数
        for (word, weight) in strongNegative {
            if lowercased.contains(word) { negativeScore += weight }
        }
        for (word, weight) in moderateNegative {
            if lowercased.contains(word) { negativeScore += weight }
        }

        // 否定检测
        let negations = ["不", "没", "无", "别", "不是", "并非", "don't", "doesn't", "not", "no", "never", "neither"]
        var hasNegation = false
        for neg in negations {
            if lowercased.contains(neg) && (positiveScore > 0 || negativeScore > 0) {
                hasNegation = true
                break
            }
        }

        if hasNegation {
            let temp = positiveScore
            positiveScore = negativeScore * 0.7
            negativeScore = temp * 0.7
        }

        if lowercased.contains("非常感谢") || lowercased.contains("太棒") || lowercased.contains("完美") {
            positiveScore += 1.5
        }
        if lowercased.contains("严重的问题") || lowercased.contains("尽快修复") {
            negativeScore += 2.0
        }

        if positiveScore > negativeScore + 2.0 { return .positive }
        if negativeScore > positiveScore + 2.0 { return .negative }
        return .neutral
    }

    /// 识别邮件类型
    private func detectEmailType(text: String) -> EmailType {
        let lowercased = text.lowercased()

        if lowercased.contains("回复") || lowercased.contains("re:") || lowercased.contains("reply") {
            return .reply
        }
        if lowercased.contains("转发") || lowercased.contains("fwd:") || lowercased.contains("forward") {
            return .forward
        }
        if lowercased.contains("邀请") || lowercased.contains("meeting") || lowercased.contains("calendar") {
            return .meetingInvite
        }
        if lowercased.contains("通知") || lowercased.contains("alert") || lowercased.contains("系统") {
            return .notification
        }
        if lowercased.contains("发票") || lowercased.contains("账单") || lowercased.contains("invoice") {
            return .invoice
        }
        if lowercased.contains("广告") || lowercased.contains("促销") || lowercased.contains("promotion") {
            return .advertisement
        }

        return .general
    }
}

// MARK: - 增强摘要结构

struct EnhancedSummary {
    let summary: String
    let keyPoints: [String]
    let keywords: [String]
    let sentiment: Sentiment
    var emailType: EmailType = .general

    var formattedSummary: String {
        var result = summary

        if !keyPoints.isEmpty {
            result += "\n\n📌 关键点:\n"
            for point in keyPoints.prefix(5) {
                result += "• \(point)\n"
            }
        }

        if !keywords.isEmpty {
            result += "\n🏷️ 关键词: \(keywords.prefix(8).joined(separator: ", "))"
        }

        return result
    }
}

// MARK: - 邮件类型

enum EmailType: String {
    case general = "一般"
    case reply = "回复"
    case forward = "转发"
    case meetingInvite = "会议邀请"
    case notification = "通知"
    case invoice = "账单"
    case advertisement = "广告"
}

// MARK: - 情感分析

enum Sentiment: String {
    case positive = "positive"
    case negative = "negative"
    case neutral = "neutral"

    var displayName: String {
        switch self {
        case .positive: return "积极"
        case .negative: return "需关注"
        case .neutral: return "中性"
        }
    }

    var emoji: String {
        switch self {
        case .positive: return "😊"
        case .negative: return "⚠️"
        case .neutral: return "📧"
        }
    }
}

// MARK: - 待办提取器

actor TodoExtractor {
    // 待办模式（按优先级排序）
    private let todoPatterns: [(pattern: String, priority: TodoPriority, action: String)] = [
        // 明确命令式（高优先级）
        ("请在(.+?)之前完成", .high, "完成"),
        ("请务必(.+)", .high, "执行"),
        ("必须在(.+?)之前", .high, "截止"),
        ("截止(.+?)前完成", .high, "截止"),
        ("请尽快(.+)", .high, "尽快"),
        ("urgent[:\\s]+(.+)", .high, "URGENT"),
        ("截止日期[:\\s]+(.+)", .high, "截止日期"),
        ("截止时间[:\\s]+(.+)", .high, "截止时间"),
        ("action required[:\\s]+(.+)", .high, "需处理"),
        ("asap[:\\s]+(.+)", .high, "尽快"),
        ("immediately[:\\s]+(.+)", .high, "立即"),
        ("必须完成(.+)", .high, "必须完成"),
        ("紧急(.+)", .high, "紧急"),

        // 明确请求式（中优先级）
        ("请(.+?)(?:完成|处理|回复|发送|确认)", .medium, "请"),
        ("需要(.+?)(?:完成|处理)", .medium, "需要"),
        ("麻烦(.+?)(?:帮忙|协助)", .medium, "麻烦"),
        ("希望(.+?)(?:能|够)", .medium, "希望"),
        ("请查收(.+)", .medium, "查收"),
        ("期待(.+?)(?:能|够)", .medium, "期待"),
        ("麻烦您(.+)", .medium, "麻烦您"),
        ("麻烦帮忙(.+)", .medium, "帮忙"),
        ("could you(.+)", .medium, "could"),
        ("please(.+)", .medium, "please"),
        ("kindly(.+)", .medium, "kindly"),
        ("would you(.+)", .medium, "would"),
        ("should(.+)", .medium, "should"),

        // 委婉请求式（低优先级）
        ("可以(.+?)(?:帮忙|协助)", .low, "可以"),
        ("如果方便的话(.+)", .low, "方便时"),
        ("有空的话(.+)", .low, "有空时"),
        ("可以考虑(.+)", .low, "考虑"),
        ("能否(.+?)(?:帮忙|协助)", .low, "能否"),
        ("might consider(.+)", .low, "考虑")
    ]

    // 数字列表模式
    private let numberedListPatterns = [
        "^[1１]\\.?[\\s　]+(.+)",
        "^[2２]\\.?[\\s　]+(.+)",
        "^[3３]\\.?[\\s　]+(.+)",
        "^[4４]\\.?[\\s　]+(.+)",
        "^[5５]\\.?[\\s　]+(.+)"
    ]

    // 符号列表模式
    private let symbolListPatterns = [
        "^[•●○◆▪▸]\\s+(.+)",
        "^[·–—]\\s+(.+)",
        "^[·－]\\s+(.+)"
    ]

    // 日期模式
    private let datePatterns: [String] = [
        // 中文日期
        "\\d{1,2}月\\d{1,2}日",
        "\\d{4}年\\d{1,2}月\\d{1,2}日",
        "本月\\d{1,2}日",
        "本周[一二三四五六日]天?",
        "下周[一二三四五六日]天?",
        "今天",
        "明天",
        "后天",
        "本周[内]?",
        "下周[内]?",
        "本月[内]?",

        // 英文日期
        "\\d{1,2}/\\d{1,2}/\\d{2,4}",
        "\\d{4}-\\d{2}-\\d{2}",
        "\\d{1,2}\\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\\s+\\d{4}",
        "Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday",
        "today",
        "tomorrow",
        "this week",
        "next week",
        "by (?:the end of )?(?:this |next )?(?:week|month)",

        // 相对日期
        "\\d+天后",
        "\\d+天[以里]内",
        "\\d+小时[以里]内"
    ]

    // 动作词
    private let actionVerbs = [
        "完成", "处理", "回复", "发送", "确认", "提交", "审核", "审批",
        "review", "submit", "check", "confirm", "send", "reply", "complete",
        "finish", "approve", "sign", "upload", "download", "pay", "check"
    ]

    /// 从文本中提取待办事项
    func extract(text: String) async throws -> [ExtractedTodo] {
        var todos: [ExtractedTodo] = []
        var seenTitles = Set<String>()

        // 1. 从列表项提取
        let listTodos = extractFromLists(text)
        for todo in listTodos {
            let key = todo.title.prefix(30).lowercased()
            if !seenTitles.contains(key) {
                todos.append(todo)
                seenTitles.insert(key)
            }
        }

        // 2. 从模式匹配提取
        for (pattern, priority, _) in todoPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(text.startIndex..., in: text)
                let matches = regex.matches(in: text, options: [], range: range)

                for match in matches {
                    var title = ""
                    if match.numberOfRanges > 1,
                       let matchRange = Range(match.range(at: 1), in: text) {
                        title = String(text[matchRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    } else if let fullRange = Range(match.range, in: text) {
                        title = String(text[fullRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    title = cleanTodoTitle(title)
                    if title.count >= 3 {
                        let dueDate = extractDate(from: text, near: Range(match.range, in: text)!)
                        let confidence = calculateConfidence(title: title, priority: priority, hasDate: dueDate != nil)

                        let todo = ExtractedTodo(
                            title: title,
                            description: nil,
                            dueDate: dueDate,
                            priority: priority,
                            confidence: confidence
                        )

                        let key = title.prefix(30).lowercased()
                        if !seenTitles.contains(key) {
                            todos.append(todo)
                            seenTitles.insert(key)
                        }
                    }
                }
            }
        }

        // 3. 排序并去重
        todos.sort {
            if $0.priority != $1.priority {
                return $0.priority.rawValue > $1.priority.rawValue
            }
            return $0.confidence > $1.confidence
        }

        return Array(todos.prefix(10))
    }

    /// 从列表中提取待办
    private func extractFromLists(_ text: String) -> [ExtractedTodo] {
        var todos: [ExtractedTodo] = []
        let lines = text.components(separatedBy: CharacterSet.newlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // 检查数字列表
            for (index, pattern) in numberedListPatterns.enumerated() {
                if let regex = try? NSRegularExpression(pattern: pattern, options: []),
                   let match = regex.firstMatch(in: trimmed, options: [], range: NSRange(trimmed.startIndex..., in: trimmed)) {
                    var title = trimmed
                    if let range = Range(match.range(at: 1), in: trimmed) {
                        title = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    if title.count >= 3 && containsActionVerb(title) {
                        let dueDate: Date? = text.range(of: trimmed).flatMap { extractDate(from: text, near: $0) }
                        todos.append(ExtractedTodo(
                            title: title,
                            description: nil,
                            dueDate: dueDate,
                            priority: index < 2 ? .high : (index < 3 ? .medium : .low),
                            confidence: 0.9
                        ))
                    }
                    break
                }
            }

            // 检查符号列表
            for pattern in symbolListPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: []),
                   let match = regex.firstMatch(in: trimmed, options: [], range: NSRange(trimmed.startIndex..., in: trimmed)) {
                    var title = trimmed
                    if let range = Range(match.range(at: 1), in: trimmed) {
                        title = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    if title.count >= 3 && containsActionVerb(title) {
                        let dueDate: Date? = text.range(of: trimmed).flatMap { extractDate(from: text, near: $0) }
                        todos.append(ExtractedTodo(
                            title: title,
                            description: nil,
                            dueDate: dueDate,
                            priority: .medium,
                            confidence: 0.85
                        ))
                    }
                    break
                }
            }
        }

        return todos
    }

    /// 检查是否包含动作词
    private func containsActionVerb(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return actionVerbs.contains { lowercased.contains($0.lowercased()) }
    }

    /// 清理待办标题
    private func cleanTodoTitle(_ title: String) -> String {
        var cleaned = title

        // 移除常见开头
        let prefixes = ["请", "请在", "请务必", "请尽快", "需要", "麻烦", "希望", "可以", "必须", "期待", "麻烦您", "麻烦帮忙"]
        for prefix in prefixes {
            if cleaned.hasPrefix(prefix) {
                cleaned = String(cleaned.dropFirst(prefix.count))
            }
        }

        // 移除结尾标点和多余字符
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "。.，,！!？?、:："))
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        // 移除日期后缀
        let dateSuffixes = ["\\d{1,2}月\\d{1,2}日", "\\d{1,2}日", "\\d{4}[-/]\\d{1,2}[-/]\\d{1,2}", "今天", "明天", "后天"]
        for suffix in dateSuffixes {
            if let regex = try? NSRegularExpression(pattern: suffix + "$", options: []),
               let match = regex.firstMatch(in: cleaned, options: [], range: NSRange(cleaned.startIndex..., in: cleaned)) {
                cleaned = String(cleaned[..<cleaned.index(cleaned.startIndex, offsetBy: match.range.location)])
            }
        }

        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 计算置信度
    private func calculateConfidence(title: String, priority: TodoPriority, hasDate: Bool) -> Double {
        var confidence = 0.5

        // 优先级加成
        switch priority {
        case .high: confidence += 0.3
        case .medium: confidence += 0.2
        case .low: confidence += 0.1
        }

        // 日期加成
        if hasDate { confidence += 0.15 }

        // 包含动作词加成
        if containsActionVerb(title) { confidence += 0.15 }

        // 长度适中加成
        if title.count >= 5 && title.count <= 50 { confidence += 0.1 }

        // 以动词开头加成
        let startsWithVerb = ["完成", "处理", "提交", "回复", "发送", "确认", "审核", "请", "需要", "麻烦"]
        if startsWithVerb.contains(where: { title.hasPrefix($0) }) { confidence += 0.1 }

        return min(max(confidence, 0.3), 1.0)
    }

    /// 从文本中提取日期
    private func extractDate(from text: String, near range: Range<String.Index>) -> Date? {
        let searchStart = text.index(range.lowerBound, offsetBy: -min(150, text.distance(from: text.startIndex, to: range.lowerBound)), limitedBy: text.startIndex) ?? text.startIndex
        let searchEnd = text.index(range.upperBound, offsetBy: min(150, text.distance(from: range.upperBound, to: text.endIndex)), limitedBy: text.endIndex) ?? text.endIndex
        let searchText = String(text[searchStart..<searchEnd])

        for datePattern in datePatterns {
            if let regex = try? NSRegularExpression(pattern: datePattern, options: .caseInsensitive) {
                let range = NSRange(searchText.startIndex..., in: searchText)
                if let match = regex.firstMatch(in: searchText, options: [], range: range),
                   let matchRange = Range(match.range, in: searchText) {
                    if let date = parseDate(String(searchText[matchRange])) {
                        return date
                    }
                }
            }
        }

        return nil
    }

    /// 解析日期字符串
    private func parseDate(_ dateString: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        let now = Date()
        let calendar = Calendar.current

        // 相对日期
        switch dateString.lowercased() {
        case "今天", "today": return now
        case "明天", "tomorrow": return calendar.date(byAdding: .day, value: 1, to: now)
        case "后天": return calendar.date(byAdding: .day, value: 2, to: now)
        case "本周", "this week", "本周内": return now
        case "下周", "next week", "下周内": return calendar.date(byAdding: .weekOfYear, value: 1, to: now)
        default: break
        }

        // 中文日期格式
        let chineseFormats = [
            "yyyy年M月d日", "M月d日", "yyyy-MM-dd", "yyyy/MM/dd", "MM-dd", "MM/dd",
            "M/d/yyyy", "M/d/yy", "yyyy年M月", "M月"
        ]

        for format in chineseFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: dateString) {
                if date < now && !dateString.contains("今天") && !dateString.contains("明天") {
                    if let nextYear = calendar.date(byAdding: .year, value: 1, to: date) {
                        return nextYear
                    }
                }
                return date
            }
        }

        // 英文月份
        let monthPatterns = [
            "January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December",
            "Jan", "Feb", "Mar", "Apr", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
        ]

        for monthName in monthPatterns {
            if dateString.contains(monthName) {
                let pattern = "\(monthName) \\d{1,2}"
                if let regex = try? NSRegularExpression(pattern: pattern, options: []),
                   let match = regex.firstMatch(in: dateString, options: [], range: NSRange(dateString.startIndex..., in: dateString)),
                   let range = Range(match.range, in: dateString) {
                    let datePart = String(dateString[range])
                    formatter.dateFormat = "MMM d"
                    if formatter.date(from: datePart) != nil {
                        let year = calendar.component(.year, from: now)
                        formatter.dateFormat = "MMM d yyyy"
                        if let fullDate = formatter.date(from: "\(datePart) \(year)") {
                            return fullDate
                        }
                    }
                }
            }
        }

        return nil
    }
}

// MARK: - AI 处理结果

struct AIProcessingResult<T> {
    let data: T
    let processingTime: TimeInterval
    let modelVersion: String
}
