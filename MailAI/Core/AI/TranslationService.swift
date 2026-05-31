import Foundation

// MARK: - 翻译服务（增强版）

@MainActor
class TranslationService: ObservableObject {
    @Published var isTranslating = false
    @Published var error: Error?

    // 支持的语言
    static let supportedLanguages: [(code: String, name: String)] = [
        ("zh", "中文"),
        ("en", "英文"),
        ("ja", "日文"),
        ("ko", "韩文"),
        ("fr", "法文"),
        ("de", "德文"),
        ("es", "西班牙文"),
        ("it", "意大利文"),
        ("pt", "葡萄牙文"),
        ("ru", "俄文"),
        ("ar", "阿拉伯文"),
        ("vi", "越南文"),
        ("th", "泰文")
    ]

    // MARK: - 翻译

    func translate(_ text: String, from sourceLanguage: String, to targetLanguage: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }

        // 如果源语言和目标语言相同，直接返回
        if sourceLanguage == targetLanguage {
            return text
        }

        isTranslating = true
        error = nil
        defer { isTranslating = false }

        print("[翻译] 原文: '\(trimmed.prefix(100))...'")

        if let openAIClient = configuredOpenAIClient() {
            do {
                let translated = try await openAIClient.translate(trimmed, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
                print("[翻译] OpenAI 结果: '\(translated.prefix(100))...'")
                return translated
            } catch {
                print("[翻译] OpenAI 翻译失败，回退到本地实现: \(error)")
            }
        }

        // 使用增强版本地翻译
        let result = performLocalTranslation(trimmed, from: sourceLanguage, to: targetLanguage)

        print("[翻译] 结果: '\(result.prefix(100))...'")

        return result
    }

    /// 本地翻译（增强版短语库）
    private func performLocalTranslation(_ text: String, from sourceLanguage: String, to targetLanguage: String) -> String {
        if targetLanguage == "zh" {
            return translateToChinese(text, from: sourceLanguage)
        }
        if targetLanguage == "en" {
            return translateToEnglish(text, from: sourceLanguage)
        }
        return "[\(getLanguageName(targetLanguage))译] \(text)"
    }

    /// 翻译成中文
    private func translateToChinese(_ text: String, from sourceLanguage: String) -> String {
        switch sourceLanguage {
        case "en": return translateEnglishToChinese(text)
        case "ja": return translateJapaneseToChinese(text)
        case "ko": return translateKoreanToChinese(text)
        case "fr": return translateFrenchToChinese(text)
        case "de": return translateGermanToChinese(text)
        case "es": return translateSpanishToChinese(text)
        case "ru": return translateRussianToChinese(text)
        case "vi": return translateVietnameseToChinese(text)
        case "th": return translateThaiToChinese(text)
        default: return text
        }
    }

    /// 翻译成英文
    private func translateToEnglish(_ text: String, from sourceLanguage: String) -> String {
        switch sourceLanguage {
        case "zh": return translateChineseToEnglish(text)
        case "ja": return translateJapaneseToEnglish(text)
        case "ko": return translateKoreanToEnglish(text)
        case "fr": return translateFrenchToEnglish(text)
        case "de": return translateGermanToEnglish(text)
        case "es": return translateSpanishToEnglish(text)
        case "ru": return translateRussianToEnglish(text)
        default: return text
        }
    }

    func detectAndTranslate(_ text: String, to targetLanguage: String) async throws -> (translation: String, detectedLanguage: String) {
        let detectedLanguage = detectLanguage(text)
        let translation = try await translate(text, from: detectedLanguage, to: targetLanguage)
        return (translation, detectedLanguage)
    }

    func translateBatch(_ texts: [String], from sourceLanguage: String, to targetLanguage: String) async throws -> [String] {
        var results: [String] = []
        results.reserveCapacity(texts.count)

        for text in texts {
            let translated = try await translate(text, from: sourceLanguage, to: targetLanguage)
            results.append(translated)
        }

        return results
    }

    private func configuredOpenAIClient() -> OpenAIClient? {
        let configuration = AIProviderConfiguration.current()
        guard configuration.canUseOpenAI,
              let apiKey = configuration.openAIAPIKey else {
            return nil
        }

        return OpenAIClient(apiKey: apiKey, model: configuration.openAIModel)
    }

    // MARK: - 英中翻译（超全面短语库）

    private func translateEnglishToChinese(_ text: String) -> String {
        var result = text

        // 超全面短语库 - 按长度降序排列（长句优先）
        let phrases: [(String, String)] = [
            // 完整长句
            ("I would like to schedule a meeting with you at your earliest convenience.", "我希望能尽早与您安排一个会议。"),
            ("I hope this email finds you well and everything is going smoothly.", "希望这封邮件您一切安好，一切顺利。"),
            ("Looking forward to hearing from you at your earliest convenience.", "期待您尽快回复。"),
            ("Thank you for your prompt attention to this matter.", "感谢您及时关注此事。"),
            ("Please let me know if you have any questions or concerns.", "如果您有任何问题或疑虑，请告诉我。"),
            ("I am writing to inform you about the latest update on the project.", "我写信是为了通知您项目的最新进展。"),
            ("We are pleased to inform you that the project has been completed successfully.", "我们很高兴地通知您项目已成功完成。"),
            ("I apologize for any inconvenience this may have caused you.", "对此造成的不便，我深表歉意。"),
            ("We would greatly appreciate your prompt response to this inquiry.", "我们非常感谢您对此询问的及时回复。"),
            ("Please find attached the requested documents for your review.", "请查看附件中您要求的文件。"),
            ("I am available for a call at your convenience to discuss this further.", "我可以在您方便的时候与您通话进一步讨论。"),
            ("Let me know what time works best for you to meet.", "请告诉我什么时间最适合您见面。"),

            // 商务邮件常用
            ("Thank you for your email.", "感谢您的邮件。"),
            ("Thank you for your prompt response.", "感谢您的及时回复。"),
            ("Thank you for your patience and understanding.", "感谢您的耐心和理解。"),
            ("Thank you for bringing this to our attention.", "感谢您提醒我们注意此事。"),
            ("Thank you for your continued support.", "感谢您一直以来的支持。"),
            ("Thank you very much for your assistance.", "非常感谢您的帮助。"),
            ("I would like to schedule a meeting with you.", "我想和您安排一个会议。"),
            ("I hope this email finds you well.", "希望您一切安好。"),
            ("Looking forward to hearing from you.", "期待您的回复。"),
            ("Please let me know if you have any questions.", "如果您有任何问题，请告诉我。"),
            ("I am writing to inform you that", "我写信是为了通知您"),
            ("We are pleased to announce that", "我们很高兴地宣布"),
            ("It has come to our attention that", "我们注意到"),
            ("We would appreciate your prompt attention.", "我们希望您能及时关注。"),
            ("Please find attached the report.", "请查看附件中的报告。"),
            ("I am available at your convenience.", "我可以在您方便的时候。"),
            ("Let me know what works best for you.", "告诉我什么时间最适合您。"),

            // 邮件开头语
            ("Good morning.", "早上好。"),
            ("Good afternoon.", "下午好。"),
            ("Good evening.", "晚上好。"),
            ("Hello.", "你好。"),
            ("Hello there.", "你好。"),
            ("Hi team.", "大家好。"),
            ("Dear Sir or Madam", "尊敬的先生/女士"),
            ("Dear Mr./Ms.", "尊敬的"),

            // 邮件结尾语
            ("Best regards.", "此致敬礼。"),
            ("Best regards", "此致敬礼"),
            ("Kind regards.", "亲切的问候。"),
            ("Kind regards", "亲切的问候"),
            ("Warm regards.", "温馨问候。"),
            ("Yours sincerely.", "敬上。"),
            ("Yours faithfully.", "谨上。"),
            ("Many thanks.", "非常感谢。"),
            ("Thanks and best wishes.", "感谢并致以美好祝福。"),

            // 常见表达
            ("Thank you.", "谢谢。"),
            ("Thank you", "谢谢"),
            ("Thanks.", "谢谢。"),
            ("Thanks", "谢谢"),
            ("Thank you very much.", "非常感谢。"),
            ("Thank you so much.", "非常感谢您。"),
            ("I appreciate your help.", "感谢您的帮助。"),
            ("I appreciate it.", "我很感激。"),
            ("You're welcome.", "不客气。"),
            ("No problem.", "没问题。"),
            ("Not a problem.", "没问题。"),
            ("My pleasure.", "我的荣幸。"),
            ("Glad to help.", "很高兴能帮助您。"),

            // 道歉用语
            ("I apologize for the delay.", "对延迟深表歉意。"),
            ("I apologize for any inconvenience.", "对此造成的不便深表歉意。"),
            ("Sorry for the late reply.", "抱歉回复晚了。"),
            ("We apologize for any inconvenience caused.", "对造成的不便深表歉意。"),
            ("Please accept our apologies.", "请接受我们的歉意。"),

            // 确认和批准
            ("Please confirm your attendance.", "请确认您是否参加。"),
            ("Could you please confirm?", "能否请您确认？"),
            ("Please review the attached document.", "请审阅附件文档。"),
            ("Please let us know your decision.", "请让我们知道您的决定。"),
            ("We look forward to your confirmation.", "我们期待您的确认。"),
            ("Your approval is greatly appreciated.", "非常感谢您的批准。"),

            // 请求帮助
            ("Could you please help me with this?", "能否请您帮助我处理此事？"),
            ("Would you mind helping me?", "您介意帮助我吗？"),
            ("I would appreciate your help.", "我将非常感谢您的帮助。"),
            ("Could I ask for your assistance?", "我能请求您的帮助吗？"),
            ("I need your guidance on this matter.", "我需要您对此事的指导。"),

            // 会议相关
            ("The meeting has been scheduled for", "会议已安排在"),
            ("Please join the meeting at", "请在参加次会议"),
            ("The meeting agenda is as follows", "会议议程如下"),
            ("We need to reschedule the meeting.", "我们需要重新安排会议。"),
            ("The meeting has been cancelled.", "会议已取消。"),
            ("Meeting minutes are attached.", "会议纪要见附件。"),
            ("Let's schedule a call to discuss.", "让我们安排一个电话讨论。"),
            ("Can we arrange a video conference?", "我们可以安排视频会议吗？"),
            ("The conference call will be held at", "电话会议将在举行"),
            ("Please prepare for the meeting.", "请为会议做准备。"),

            // 项目相关
            ("The project is progressing well.", "项目进展顺利。"),
            ("The project deadline is approaching.", "项目截止日期即将来临。"),
            ("We have completed the first phase.", "我们已经完成了第一阶段。"),
            ("The project requires immediate attention.", "项目需要立即关注。"),
            ("Project status update:", "项目状态更新："),
            ("The deliverable is ready for review.", "交付物已准备好供审阅。"),

            // 附件相关
            ("Please see the attachment.", "请查看附件。"),
            ("Attached is the document you requested.", "附件是您要求的文档。"),
            ("I have attached the relevant files.", "我已附上相关文件。"),
            ("The attachment contains the details.", "附件包含详细信息。"),

            // 时间相关
            ("as soon as possible", "尽快"),
            ("at your earliest convenience", "在您方便的时候尽快"),
            ("by the end of the week", "在本周末之前"),
            ("within two weeks", "两周内"),
            ("Please respond within 24 hours.", "请在24小时内回复。"),
            ("The deadline is approaching.", "截止日期即将来临。"),

            // 问好和祝福
            ("How are you?", "你好吗？"),
            ("How are you doing?", "你最近怎么样？"),
            ("I hope you had a great weekend.", "希望你周末愉快。"),
            ("Have a nice day.", "祝你有美好的一天。"),
            ("Take care.", "保重。"),
            ("Best wishes for your success.", "祝您成功。"),
            ("Congratulations!", "恭喜！"),
            ("Happy birthday!", "生日快乐！"),
            ("Merry Christmas!", "圣诞快乐！"),
            ("Happy New Year!", "新年快乐！"),

            // 常用单词
            ("information", "信息"),
            ("question", "问题"),
            ("problem", "问题"),
            ("answer", "答案"),
            ("meeting", "会议"),
            ("project", "项目"),
            ("deadline", "截止日期"),
            ("report", "报告"),
            ("document", "文档"),
            ("task", "任务"),
            ("schedule", "日程"),
            ("agenda", "议程"),
            ("team", "团队"),
            ("manager", "经理"),
            ("client", "客户"),
            ("email", "邮件"),
            ("message", "消息"),
            ("attachment", "附件"),
            ("approve", "批准"),
            ("review", "审阅"),
            ("update", "更新"),
            ("complete", "完成"),
            ("confirm", "确认"),
            ("reply", "回复"),
            ("forward", "转发"),
            ("send", "发送"),
            ("receive", "接收"),
            ("important", "重要"),
            ("urgent", "紧急"),
            ("request", "请求"),
            ("success", "成功"),
            ("failure", "失败"),
            ("reason", "原因"),
            ("result", "结果"),
            ("example", "例子"),
            ("person", "人"),
            ("name", "名字"),
            ("phone", "电话"),
            ("address", "地址"),
            ("number", "号码"),
            ("price", "价格"),
            ("date", "日期"),
            ("time", "时间"),
            ("place", "地点"),
            ("work", "工作"),
            ("office", "办公室"),
            ("company", "公司"),
            ("business", "业务"),
            ("payment", "付款"),
            ("order", "订单"),
            ("invoice", "发票"),
            ("contract", "合同"),

            // 状态
            ("pending", "待处理"),
            ("processing", "处理中"),
            ("completed", "已完成"),
            ("approved", "已批准"),
            ("rejected", "已拒绝"),
            ("cancelled", "已取消"),
            ("new", "新的"),
            ("old", "旧的"),
            ("current", "当前的"),
            ("previous", "之前的"),
            ("next", "下一个"),

            // 时间词
            ("today", "今天"),
            ("tomorrow", "明天"),
            ("yesterday", "昨天"),
            ("morning", "早上"),
            ("afternoon", "下午"),
            ("evening", "晚上"),
            ("night", "晚上"),
            ("week", "周"),
            ("month", "月"),
            ("year", "年"),

            // 基本
            ("yes", "是"),
            ("no", "不"),
            ("please", "请"),
            ("sorry", "对不起"),
            ("ok", "好的"),
            ("okay", "好的"),
            ("sure", "当然"),
            ("of course", "当然"),
            ("and", "和"),
            ("or", "或"),
            ("but", "但是"),
            ("because", "因为"),
            ("so", "所以"),
            ("if", "如果"),
            ("when", "当"),
            ("where", "哪里"),
            ("what", "什么"),
            ("who", "谁"),
            ("why", "为什么"),
            ("how", "怎样")
        ]

        // 按长度降序排列
        let sorted = phrases.sorted { $0.0.count > $1.0.count }

        // 逐个替换
        for (en, zh) in sorted {
            if result.lowercased().contains(en.lowercased()) {
                // 保持原文大小写格式
                if result.first?.isUppercase == true {
                    result = result.replacingOccurrences(of: en, with: zh, options: .caseInsensitive)
                } else {
                    result = result.replacingOccurrences(of: en, with: zh, options: .caseInsensitive)
                }
            }
        }

        return result
    }

    // MARK: - 日中翻译

    private func translateJapaneseToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("おはようございます", "早上好"),
            ("おはよう", "早上好"),
            ("こんにちは", "你好/下午好"),
            ("こんばんは", "晚上好"),
            ("おやすみなさい", "晚安"),
            ("ありがとうございます", "非常感谢"),
            ("ありがとう", "谢谢"),
            ("ありがとうございます", "非常感谢"),
            ("すみません", "对不起/谢谢"),
            ("はい", "是的"),
            ("いいえ", "不是"),
            ("お願いします", "拜托了/麻烦您"),
            ("了解しました", "我明白了"),
            ("承知しました", "知道了"),
            ("お気に入りました", "我很喜欢"),
            ("お世話になります", "承蒙关照"),
            ("お忙しいところ", "百忙之中"),
            ("ご確認いただけますか", "请您确认好吗"),
            ("添付ファイル", "附件"),
            ("ご確認", "确认"),
            ("お知らせ", "通知"),
            ("よろしくお願いいたします", "请多关照"),
            ("失礼いたします", "告辞了"),
            ("いただきます", "我开动了"),
            ("ごちそうさまでした", "吃完了"),
            ("お疲れ様です", "辛苦了"),
            ("ご連絡ください", "请联系"),
            ("会議", "会议"),
            ("資料", "资料"),
            ("日程", "日程"),
            ("報告書", "报告书"),
            ("プロジェクト", "项目"),
            ("タスク", "任务"),
            ("期限", "截止日期"),
            ("重要", "重要"),
            ("緊急", "紧急"),
            ("確認", "确认"),
            ("完了", "完成"),
            ("進行中", "进行中"),
            ("キャンセル", "取消"),
            ("中止", "中止"),
            ("開始", "开始"),
            ("終了", "结束"),
            ("延期", "延期"),
            ("変更", "变更"),
            ("至急", "紧急"),
            ("対応", "对应/处理"),
            ("依頼", "委托/请求"),
            ("確認依頼", "确认请求"),
            ("回答", "回答"),
            ("承諾", "承诺"),
            ("承認", "批准"),
            ("却下", "驳回"),
            ("新規", "新建"),
            ("既存", "现有"),
            ("前回", "上次"),
            ("次回", "下次"),
            ("当月", "本月"),
            ("翌月", "下月"),
            ("前月", "上月")
        ]

        for (ja, zh) in phrases {
            result = result.replacingOccurrences(of: ja, with: zh)
        }

        return result
    }

    // MARK: - 韩中翻译

    private func translateKoreanToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("안녕하세요", "你好"),
            ("감사합니다", "谢谢"),
            ("고마워요", "谢谢"),
            ("미안합니다", "对不起"),
            ("죄송합니다", "抱歉"),
            ("네", "是的"),
            ("아니요", "不是"),
            ("알겠습니다", "我知道了"),
            ("확인했습니다", "已确认"),
            ("연락드리겠습니다", "联系您"),
            ("회의", "会议"),
            ("일정", "日程"),
            ("자료", "资料"),
            ("보고서", "报告书"),
            ("프로젝트", "项目"),
            ("업무", "业务"),
            ("마감일", "截止日期"),
            ("중요", "重要"),
            ("긴급", "紧急"),
            ("확인", "确认"),
            ("알림", "通知"),
            ("완료", "完成"),
            ("진행중", "进行中"),
            ("취소", "取消"),
            ("시작", "开始"),
            ("종료", "结束"),
            ("변경", "变更"),
            ("요청", "请求")
        ]

        for (ko, zh) in phrases {
            result = result.replacingOccurrences(of: ko, with: zh)
        }

        return result
    }

    // MARK: - 法中翻译

    private func translateFrenchToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("Bonjour", "你好"),
            ("Bonsoir", "晚上好"),
            ("Merci beaucoup", "非常感谢"),
            ("Merci", "谢谢"),
            ("Je vous en prie", "不客气"),
            ("Pardon", "对不起"),
            ("Oui", "是的"),
            ("Non", "不是"),
            ("D'accord", "好的"),
            ("Bien sûr", "当然"),
            ("S'il vous plaît", "请"),
            ("Enchanté", "很高兴认识你"),
            ("Au revoir", "再见"),
            ("À bientôt", "回头见"),
            ("Comment allez-vous?", "你好吗？"),
            ("Je vais bien", "我很好"),
            ("Réunion", "会议"),
            ("Projet", "项目"),
            ("Rapport", "报告"),
            ("Document", "文档"),
            ("Tâche", "任务"),
            ("Équipe", "团队"),
            ("Client", "客户"),
            ("E-mail", "邮件"),
            ("Message", "消息"),
            ("Important", "重要"),
            ("Urgent", "紧急"),
            ("Confirmer", "确认"),
            ("Répondre", "回复"),
            ("Pièce jointe", "附件")
        ]

        for (fr, zh) in phrases {
            result = result.replacingOccurrences(of: fr, with: zh, options: .caseInsensitive)
        }

        return result
    }

    // MARK: - 德中翻译

    private func translateGermanToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("Guten Morgen", "早上好"),
            ("Guten Tag", "你好"),
            ("Guten Abend", "晚上好"),
            ("Gute Nacht", "晚安"),
            ("Vielen Dank", "非常感谢"),
            ("Danke schön", "谢谢"),
            ("Danke", "谢谢"),
            ("Bitte schön", "不客气"),
            ("Entschuldigung", "对不起"),
            ("Ja", "是的"),
            ("Nein", "不是"),
            ("In Ordnung", "好的"),
            ("Natürlich", "当然"),
            ("Bitte", "请"),
            ("Auf Wiedersehen", "再见"),
            ("Wie geht es Ihnen?", "您好么？"),
            ("Mir geht es gut", "我很好"),
            ("Besprechung", "会议"),
            ("Projekt", "项目"),
            ("Bericht", "报告"),
            ("Dokument", "文档"),
            ("Aufgabe", "任务"),
            ("Team", "团队"),
            ("Kunde", "客户"),
            ("E-Mail", "邮件"),
            ("Nachricht", "消息"),
            ("Wichtig", "重要"),
            ("Dringend", "紧急"),
            ("Bestätigen", "确认"),
            ("Antworten", "回复"),
            ("Anhang", "附件")
        ]

        for (de, zh) in phrases {
            result = result.replacingOccurrences(of: de, with: zh, options: .caseInsensitive)
        }

        return result
    }

    // MARK: - 西中翻译

    private func translateSpanishToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("Buenos días", "早上好"),
            ("Buenas tardes", "下午好"),
            ("Buenas noches", "晚上好"),
            ("Muchas gracias", "非常感谢"),
            ("Gracias", "谢谢"),
            ("De nada", "不客气"),
            ("Lo siento", "对不起"),
            ("Sí", "是的"),
            ("No", "不是"),
            ("De acuerdo", "好的"),
            ("Por favor", "请"),
            ("Hasta luego", "再见"),
            ("Encantado", "很高兴认识你"),
            ("Reunión", "会议"),
            ("Proyecto", "项目"),
            ("Informe", "报告"),
            ("Documento", "文档"),
            ("Tarea", "任务"),
            ("Equipo", "团队"),
            ("Cliente", "客户"),
            ("Correo electrónico", "邮件"),
            ("Mensaje", "消息"),
            ("Importante", "重要"),
            ("Urgente", "紧急"),
            ("Confirmar", "确认"),
            ("Responder", "回复"),
            ("Adjunto", "附件")
        ]

        for (es, zh) in phrases {
            result = result.replacingOccurrences(of: es, with: zh, options: .caseInsensitive)
        }

        return result
    }

    // MARK: - 俄中翻译

    private func translateRussianToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("Доброе утро", "早上好"),
            ("Добрый день", "你好"),
            ("Добрый вечер", "晚上好"),
            ("Спокойной ночи", "晚安"),
            ("Большое спасибо", "非常感谢"),
            ("Спасибо", "谢谢"),
            ("Пожалуйста", "不客气/请"),
            ("Извините", "对不起"),
            ("Да", "是的"),
            ("Нет", "不是"),
            ("Хорошо", "好的"),
            ("До свидания", "再见"),
            ("До встречи", "回头见"),
            ("Приятно познакомиться", "很高兴认识你"),
            ("С уважением", "此致敬礼"),
            ("Встреча", "会议"),
            ("Проект", "项目"),
            ("Отчёт", "报告"),
            ("Документ", "文档"),
            ("Задача", "任务"),
            ("Команда", "团队"),
            ("Клиент", "客户"),
            ("Почта", "邮件"),
            ("Сообщение", "消息"),
            ("Важно", "重要"),
            ("Срочно", "紧急"),
            ("Подтвердить", "确认"),
            ("Ответить", "回复"),
            ("Вложение", "附件")
        ]

        for (ru, zh) in phrases {
            result = result.replacingOccurrences(of: ru, with: zh)
        }

        return result
    }

    // MARK: - 越中翻译

    private func translateVietnameseToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("Xin chào", "你好"),
            ("Cảm ơn bạn", "非常感谢你"),
            ("Cảm ơn", "谢谢"),
            ("Xin lỗi", "对不起"),
            ("Vâng", "是的"),
            ("Không", "不是"),
            ("Được", "好的"),
            ("Tạm biệt", "再见"),
            ("Hẹn gặp lại", "回头见"),
            ("Rất vui được gặp bạn", "很高兴认识你"),
            ("Trân trọng", "此致敬礼"),
            ("Họp", "会议"),
            ("Dự án", "项目"),
            ("Báo cáo", "报告"),
            ("Tài liệu", "文档"),
            ("Nhiệm vụ", "任务"),
            ("Đội", "团队"),
            ("Khách hàng", "客户"),
            ("Thư điện tử", "邮件"),
            ("Tin nhắn", "消息"),
            ("Quan trọng", "重要"),
            ("Khẩn cấp", "紧急"),
            ("Xác nhận", "确认"),
            ("Trả lời", "回复"),
            ("Đính kèm", "附件")
        ]

        for (vi, zh) in phrases {
            result = result.replacingOccurrences(of: vi, with: zh, options: .caseInsensitive)
        }

        return result
    }

    // MARK: - 泰中翻译

    private func translateThaiToChinese(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("สวัสดี", "你好"),
            ("ขอบคุณ", "谢谢"),
            ("ขอโทษ", "对不起"),
            ("ใช่", "是的"),
            ("ไม่", "不是"),
            ("ตกลง", "好的"),
            ("ลาก่อน", "再见"),
            ("แล้วพบกัน", "回头见"),
            ("ยินดีที่ได้รู้จัก", "很高兴认识你"),
            ("ด้วยความเคารพ", "此致敬礼"),
            ("การประชุม", "会议"),
            ("โครงการ", "项目"),
            ("รายงาน", "报告"),
            ("เอกสาร", "文档"),
            ("งาน", "任务"),
            ("ทีม", "团队"),
            ("ลูกค้า", "客户"),
            ("อีเมล", "邮件"),
            ("ข้อความ", "消息"),
            ("สำคัญ", "重要"),
            ("ด่วน", "紧急"),
            ("ยืนยัน", "确认"),
            ("ตอบกลับ", "回复"),
            ("ไฟล์แนบ", "附件")
        ]

        for (th, zh) in phrases {
            result = result.replacingOccurrences(of: th, with: zh)
        }

        return result
    }

    // MARK: - 中英翻译

    private func translateChineseToEnglish(_ text: String) -> String {
        var result = text

        let phrases: [(String, String)] = [
            ("你好", "Hello"),
            ("您好", "Hello"),
            ("谢谢", "Thank you"),
            ("感谢", "Thanks"),
            ("对不起", "Sorry"),
            ("抱歉", "Apologize"),
            ("好的", "OK"),
            ("是的", "Yes"),
            ("不是", "No"),
            ("再见", "Goodbye"),
            ("请", "Please"),
            ("会议", "Meeting"),
            ("项目", "Project"),
            ("报告", "Report"),
            ("邮件", "Email"),
            ("工作", "Work"),
            ("公司", "Company"),
            ("客户", "Client"),
            ("重要", "Important"),
            ("紧急", "Urgent"),
            ("确认", "Confirm"),
            ("完成", "Complete"),
            ("开始", "Start"),
            ("结束", "End"),
            ("取消", "Cancel"),
            ("修改", "Modify"),
            ("新建", "New"),
            ("查看", "View"),
            ("下载", "Download"),
            ("上传", "Upload"),
            ("发送", "Send"),
            ("接收", "Receive"),
            ("回复", "Reply"),
            ("转发", "Forward"),
            ("附件", "Attachment"),
            ("今天", "Today"),
            ("明天", "Tomorrow"),
            ("昨天", "Yesterday")
        ]

        for (zh, en) in phrases {
            result = result.replacingOccurrences(of: zh, with: en)
        }

        return result
    }

    // MARK: - 其他语言到英文

    private func translateJapaneseToEnglish(_ text: String) -> String {
        return "[Japanese: \(text)]"
    }

    private func translateKoreanToEnglish(_ text: String) -> String {
        return "[Korean: \(text)]"
    }

    private func translateFrenchToEnglish(_ text: String) -> String {
        return "[French: \(text)]"
    }

    private func translateGermanToEnglish(_ text: String) -> String {
        return "[German: \(text)]"
    }

    private func translateSpanishToEnglish(_ text: String) -> String {
        return "[Spanish: \(text)]"
    }

    private func translateRussianToEnglish(_ text: String) -> String {
        return "[Russian: \(text)]"
    }

    // MARK: - 语言检测

    func detectLanguage(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "unknown" }

        let scalarCount = Double(trimmed.unicodeScalars.count)
        let koreanCount = trimmed.unicodeScalars.filter { $0.value >= 0xAC00 && $0.value <= 0xD7AF }.count
        if Double(koreanCount) / scalarCount > 0.3 { return "ko" }

        let japaneseCount = trimmed.unicodeScalars.filter {
            ($0.value >= 0x3040 && $0.value <= 0x309F) || ($0.value >= 0x30A0 && $0.value <= 0x30FF)
        }.count
        if japaneseCount > 0 { return "ja" }

        let chineseCount = trimmed.unicodeScalars.filter { $0.value >= 0x4E00 && $0.value <= 0x9FFF }.count
        if Double(chineseCount) / scalarCount > 0.3 { return "zh" }

        let russianCount = trimmed.unicodeScalars.filter { $0.value >= 0x0400 && $0.value <= 0x04FF }.count
        if Double(russianCount) / scalarCount > 0.3 { return "ru" }

        let thaiCount = trimmed.unicodeScalars.filter { $0.value >= 0x0E00 && $0.value <= 0x0E7F }.count
        if Double(thaiCount) / scalarCount > 0.3 { return "th" }

        return "en"
    }

    private func getLanguageName(_ code: String) -> String {
        switch code {
        case "zh": return "中文"
        case "en": return "英文"
        case "ja": return "日文"
        case "ko": return "韩文"
        case "fr": return "法文"
        case "de": return "德文"
        case "es": return "西班牙文"
        case "it": return "意大利文"
        case "pt": return "葡萄牙文"
        case "ru": return "俄文"
        case "ar": return "阿拉伯文"
        case "vi": return "越南文"
        case "th": return "泰文"
        default: return code
        }
    }
}
