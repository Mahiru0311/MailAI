import Foundation

// 纯开发调试工具：只在调试构建中编译，避免发布版携带可触发真实发信的入口
#if DEBUG
@MainActor
enum SMTPDebugSmokeRunner {
    static func runIfRequested() async {
        let environment = ProcessInfo.processInfo.environment
        print("[SMTPDebugSmokeRunner] MAILAI_SMTP_DEBUG_SEND=\(environment["MAILAI_SMTP_DEBUG_SEND"] ?? "<nil>")")
        guard environment["MAILAI_SMTP_DEBUG_SEND"] == "1" else {
            return
        }

        let defaults = UserDefaults.standard
        let account = environment["MAILAI_SMTP_TEST_EMAIL_ACCOUNT"]?.trimmedNonEmpty
            ?? defaults.string(forKey: "email_account")?.trimmedNonEmpty
        let providerRawValue = environment["MAILAI_SMTP_TEST_EMAIL_PROVIDER"]?.trimmedNonEmpty
            ?? defaults.string(forKey: "email_provider")?.trimmedNonEmpty
        let recipient = environment["MAILAI_SMTP_TEST_EMAIL_RECIPIENT"]?.trimmedNonEmpty ?? account

        guard let account,
              let recipient,
              let providerRawValue,
              let provider = EmailProvider(rawValue: providerRawValue) else {
            persistResult(status: "failed", detail: "缺少 SMTP 烟雾测试所需的账户配置。")
            return
        }

        guard let password = SecureStore.shared.string(for: .emailPassword)?.trimmedNonEmpty else {
            persistResult(status: "failed", detail: "未找到 SMTP 烟雾测试所需的邮箱密码。")
            return
        }

        guard let config = EmailProviderConfig.configs[provider] else {
            persistResult(status: "failed", detail: "当前邮箱提供商缺少 SMTP/IMAP 配置。")
            return
        }

        let subject = "MailAI SMTP Smoke \(UUID().uuidString.prefix(8))"
        let body = """
        这是一封 MailAI 自动发送的 SMTP 烟雾测试邮件。
        发送时间: \(ISO8601DateFormatter().string(from: Date()))
        """

        persistResult(status: "running", detail: "开始执行 SMTP 烟雾测试。", subject: subject)

        do {
            let smtpService = SMTPEmailService()
            try await smtpService.connect(config: config, email: account, password: password)
            try await smtpService.sendSimpleEmail(to: recipient, subject: subject, body: body)
            await smtpService.disconnect()

            let imapService = IMAPEmailService()
            var delivered = false

            do {
                try await imapService.connect(config: config, email: account, password: password)

                for _ in 1...3 {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                    let sentEmails = try await imapService.fetchEmailList(folder: .sent, limit: 20, offset: 0)
                    if sentEmails.contains(where: { $0.subject.contains(subject) }) {
                        delivered = true
                        break
                    }
                }

                await imapService.disconnect()
            } catch {
                await imapService.disconnect()
                persistResult(
                    status: "partial",
                    detail: "SMTP 发信成功，但 IMAP 无法验证已发送回写：\(error.localizedDescription)",
                    subject: subject
                )
                return
            }

            if delivered {
                persistResult(status: "passed", detail: "SMTP 发信成功，并在已发送邮件中验证通过。", subject: subject)
            } else {
                persistResult(status: "partial", detail: "SMTP 发送已完成，但未能在已发送列表中确认回写。", subject: subject)
            }
        } catch {
            persistResult(status: "failed", detail: error.localizedDescription, subject: subject)
        }
    }

    private static func persistResult(status: String, detail: String, subject: String? = nil) {
        let defaults = UserDefaults.standard
        defaults.set(status, forKey: "smtp_smoke_status")
        defaults.set(detail, forKey: "smtp_smoke_detail")
        defaults.set(subject, forKey: "smtp_smoke_subject")
        defaults.set(Date(), forKey: "smtp_smoke_last_run")
        defaults.synchronize()
        print("[SMTPDebugSmokeRunner] status=\(status) detail=\(detail)")
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
#endif
