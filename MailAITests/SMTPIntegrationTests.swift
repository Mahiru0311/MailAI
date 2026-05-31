import XCTest
@testable import MailAI

@MainActor
final class SMTPIntegrationTests: XCTestCase {

    func testRealSMTPDelivery() async throws {
        let environment = ProcessInfo.processInfo.environment

        guard environment["MAILAI_RUN_REAL_SMTP_TEST"] == "1" else {
            throw XCTSkip("未启用真实 SMTP 集成测试。")
        }

        guard let providerRawValue = environment["MAILAI_TEST_EMAIL_PROVIDER"],
              let provider = EmailProvider(rawValue: providerRawValue),
              let account = environment["MAILAI_TEST_EMAIL_ACCOUNT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !account.isEmpty else {
            throw XCTSkip("缺少真实 SMTP 测试所需的邮箱账户配置。")
        }

        let recipient = environment["MAILAI_TEST_EMAIL_RECIPIENT"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? environment["MAILAI_TEST_EMAIL_RECIPIENT"]!
            : account

        guard let password = SecureStore.shared.string(for: .emailPassword),
              !password.isEmpty else {
            throw XCTSkip("未能从 Keychain 读取到真实 SMTP 测试所需的邮箱密码。")
        }

        await EmailService.shared.signOut()
        try await EmailService.shared.signInWithIMAP(provider: provider, email: account, password: password)

        let uniqueSubject = "MailAI SMTP Integration \(UUID().uuidString.prefix(8))"
        let body = """
        这是一封 MailAI 自动发送的真实 SMTP 集成测试邮件。
        发送时间: \(ISO8601DateFormatter().string(from: Date()))
        """

        try await EmailService.shared.sendEmail(
            to: recipient,
            subject: uniqueSubject,
            body: body
        )

        var deliveryVerified = false

        for attempt in 1...3 {
            try await Task.sleep(nanoseconds: 3_000_000_000)
            let sentEmails = try await EmailService.shared.fetchEmails(folder: .sent, limit: 20)
            if sentEmails.contains(where: { $0.subject.contains(uniqueSubject) }) {
                deliveryVerified = true
                break
            }
            print("[SMTPIntegrationTests] 第\(attempt)次检查未在已发送列表中发现测试邮件。")
        }

        XCTAssertTrue(deliveryVerified, "邮件已发出，但未能在已发送列表中验证到对应邮件。")
    }
}
