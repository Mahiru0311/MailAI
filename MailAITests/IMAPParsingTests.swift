import XCTest
@testable import MailAI

/// 直接针对生产代码 IMAPEmailService 的解析/解码测试。
/// 注意：不要在测试里重新实现解析逻辑——那只会测试测试自己。
@MainActor
final class IMAPParsingTests: XCTestCase {

    private var service: IMAPEmailService!

    override func setUp() {
        super.setUp()
        service = IMAPEmailService()
    }

    // MARK: - Quoted-Printable 解码（历史乱码根因：按字节而非码点解码）

    func testQuotedPrintableASCII() {
        XCTAssertEqual(service.decodeQuotedPrintable("Hello=20World"), "Hello World")
        XCTAssertEqual(service.decodeQuotedPrintable("lang=3D\"zh-CN\""), "lang=\"zh-CN\"")
        XCTAssertEqual(service.decodeQuotedPrintable("Hello World"), "Hello World")
    }

    func testQuotedPrintableUTF8Chinese() {
        // "你好" 的 UTF-8 QP 编码，必须按字节累积后整体解码
        let decoded = service.decodeQuotedPrintable("=E4=BD=A0=E5=A5=BD", charset: "utf-8")
        XCTAssertEqual(decoded, "你好")
    }

    func testQuotedPrintableGBK() {
        // "中文" 的 GBK 编码字节: D6 D0 CE C4
        let decoded = service.decodeQuotedPrintable("=D6=D0=CE=C4", charset: "gbk")
        XCTAssertEqual(decoded, "中文")
    }

    func testQuotedPrintableSoftLineBreak() {
        XCTAssertEqual(service.decodeQuotedPrintable("Hello=\r\nWorld"), "HelloWorld")
        XCTAssertEqual(service.decodeQuotedPrintable("Hello=\nWorld"), "HelloWorld")
    }

    // MARK: - RFC 2047 编码字（主题解码）

    func testEncodedWordBase64UTF8() {
        // "你好" UTF-8 Base64
        let decoded = service.decodeIMAPEncodedWord("=?UTF-8?B?5L2g5aW9?=")
        XCTAssertEqual(decoded, "你好")
    }

    func testEncodedWordBase64GB2312() {
        // "中文" GBK/GB2312 字节 D6D0 CEC4 的 base64
        let gbkBytes = Data([0xD6, 0xD0, 0xCE, 0xC4]).base64EncodedString()
        let decoded = service.decodeIMAPEncodedWord("=?GB2312?B?\(gbkBytes)?=")
        XCTAssertEqual(decoded, "中文")
    }

    func testEncodedWordQWithUnderscore() {
        // RFC 2047 Q 编码中 '_' 表示空格
        let decoded = service.decodeIMAPEncodedWord("=?UTF-8?Q?Hello_World?=")
        XCTAssertEqual(decoded, "Hello World")
    }

    func testMultipleEncodedWords() {
        // 相邻编码字之间的空白按规范忽略；长中文主题常被拆成多个编码字
        let decoded = service.decodeIMAPEncodedWord("=?UTF-8?B?5L2g5aW9?= =?UTF-8?B?5LiW55WM?=")
        XCTAssertEqual(decoded, "你好世界")
    }

    func testEncodedWordMixedWithPlainText() {
        let decoded = service.decodeIMAPEncodedWord("Re: =?UTF-8?B?5L2g5aW9?=")
        XCTAssertEqual(decoded, "Re: 你好")
    }

    // MARK: - Content-Type 提取（boundary 参数必须保留）

    func testExtractContentTypeKeepsParameters() {
        let response = "Content-Type: multipart/alternative; boundary=\"----=_Part_123\"\r\n\r\nbody"
        let contentType = service.extractContentType(from: response)
        XCTAssertTrue(contentType.contains("multipart/alternative"))
        XCTAssertTrue(contentType.contains("boundary"), "boundary 参数被截断会导致 multipart 永不拆分: \(contentType)")
        XCTAssertEqual(service.extractBoundary(from: contentType), "----=_Part_123")
    }

    func testExtractContentTypeFoldedHeader() {
        // 折行头：boundary 在续行上
        let response = "Content-Type: multipart/mixed;\r\n\tboundary=\"XYZ\"\r\n\r\nbody"
        let contentType = service.extractContentType(from: response)
        XCTAssertEqual(service.extractBoundary(from: contentType), "XYZ")
    }

    // MARK: - multipart 解析

    func testMultipartPrefersPlainTextResult() {
        let boundary = "----=_Part_1"
        let body = """
        --\(boundary)\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        =E4=BD=A0=E5=A5=BD\r
        --\(boundary)\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><body><p>你好 HTML</p></body></html>\r
        --\(boundary)--\r
        """
        let result = service.parseMultipartBody(body, contentType: "multipart/alternative; boundary=\"\(boundary)\"")
        XCTAssertTrue(result.contains("你好"), "multipart 解析结果应包含解码后的中文正文: \(result)")
        XCTAssertFalse(result.contains("--\(boundary)"), "结果不应包含 boundary 残渣")
    }

    // MARK: - literal 字节截取（{N} 是字节数不是字符数）

    func testExtractLiteralByteCount() {
        // "你好AB"：你好 = 6 字节，A、B 各 1 字节
        let text = "你好ABCD"
        let extracted = service.extractLiteral(from: text, startingAt: text.startIndex, byteCount: 8)
        XCTAssertEqual(extracted, "你好AB")
    }

    func testExtractLiteralClampsToCharacterBoundary() {
        // 7 字节落在 'A' 之后、'B' 之前？6字节你好+1字节A = 7 → "你好A"
        let text = "你好ABCD"
        let extracted = service.extractLiteral(from: text, startingAt: text.startIndex, byteCount: 7)
        XCTAssertEqual(extracted, "你好A")
    }

    // MARK: - modified UTF-7 文件夹名（163 中文文件夹）

    func testModifiedUTF7RoundTrip() {
        for name in ["已发送", "草稿箱", "垃圾邮件", "INBOX", "Sent Messages", "收件箱&测试"] {
            let encoded = IMAPEmailService.encodeModifiedUTF7(name)
            let decoded = IMAPEmailService.decodeModifiedUTF7(encoded)
            XCTAssertEqual(decoded, name, "round-trip 失败: \(name) -> \(encoded) -> \(decoded)")
        }
    }

    func testModifiedUTF7KnownVector() {
        // "&-" 是字面量 &；纯 ASCII 原样
        XCTAssertEqual(IMAPEmailService.encodeModifiedUTF7("A&B"), "A&-B")
        XCTAssertEqual(IMAPEmailService.decodeModifiedUTF7("A&-B"), "A&B")
    }

    // MARK: - LIST 响应解析（邮箱名是最后一个引号串，不是分隔符 "/"）

    func testParseFolderListTakesLastQuotedString() {
        let response = """
        * LIST (\\HasNoChildren) "/" "INBOX"\r
        * LIST (\\HasNoChildren) "/" "Sent Messages"\r
        * LIST (\\HasNoChildren \\Noselect) "/" "Drafts"\r
        A001 OK LIST completed\r
        """
        let folders = service.parseFolderList(response)
        XCTAssertTrue(folders.contains(.inbox))
        XCTAssertTrue(folders.contains(.sent))
    }

    // MARK: - 批量 FETCH 解析

    func testParseBatchEmailResponse() {
        let response = """
        * 1 FETCH (UID 101 FLAGS (\\Seen) INTERNALDATE "05-Jul-2026 10:30:00 +0800" ENVELOPE ("Sat, 05 Jul 2026 10:30:00 +0800" "=?UTF-8?B?5L2g5aW9?=" (("Zhang San" NIL "zhangsan" "example.com")) NIL NIL ((NIL NIL "me" "example.com")) NIL NIL NIL "<msg1@example.com>"))\r
        * 2 FETCH (UID 102 FLAGS () INTERNALDATE "06-Jul-2026 11:00:00 +0800" ENVELOPE ("Sun, 06 Jul 2026 11:00:00 +0800" "Plain subject :)" (("Li Si" NIL "lisi" "example.com")) NIL NIL ((NIL NIL "me" "example.com")) NIL NIL NIL "<msg2@example.com>"))\r
        A002 OK FETCH completed\r
        """
        let emails = service.parseBatchEmailResponse(response, folder: .inbox, account: "me@example.com")
        XCTAssertEqual(emails.count, 2)

        let first = emails.first { $0.messageId == "101" }
        XCTAssertNotNil(first)
        XCTAssertEqual(first?.subject, "你好")
        XCTAssertEqual(first?.isRead, true)
        // 主键必须带文件夹前缀：跨文件夹 UID 会重复，纯 UID 当全局主键会互相覆盖
        XCTAssertEqual(first?.id, "INBOX#101")

        let second = emails.first { $0.messageId == "102" }
        XCTAssertNotNil(second)
        XCTAssertEqual(second?.isRead, false)
    }

    // MARK: - decodeEmailBody 8bit 恢复路径

    func testDecodeEmailBodyBase64UTF8() {
        let base64 = Data("你好，世界".utf8).base64EncodedString()
        let decoded = service.decodeEmailBody(base64, contentTransferEncoding: "base64", defaultCharset: "utf-8")
        XCTAssertEqual(decoded, "你好，世界")
    }

    func testDecodeEmailBodyLatin1PreservedUTF8() {
        // 模拟 socket 层对非 UTF-8 响应做 Latin-1 无损保留后的字符串：
        // UTF-8 "你好" 的 6 个字节被逐字节映射为 Latin-1 字符
        let utf8Bytes = Data("你好".utf8)
        let latin1Preserved = String(data: utf8Bytes, encoding: .isoLatin1)!
        let decoded = service.decodeEmailBody(latin1Preserved, contentTransferEncoding: "8bit", defaultCharset: "utf-8")
        XCTAssertEqual(decoded, "你好")
    }

    // MARK: - HTML 提取

    func testExtractTextFromHTML() {
        let html = "<html><body><p>第一段</p><br><div>第二段</div></body></html>"
        let text = service.extractTextFromHTML(html)
        XCTAssertTrue(text.contains("第一段"))
        XCTAssertTrue(text.contains("第二段"))
        XCTAssertFalse(text.contains("<"))
    }
}
