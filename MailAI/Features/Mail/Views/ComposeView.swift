import SwiftUI

struct ComposeView: View {
    @Environment(\.dismiss) private var dismiss
    // 使用共享的 EmailService 实例，确保 SMTP 连接状态正确
    @ObservedObject private var emailService = EmailService.shared
    @StateObject private var authViewModel = AuthViewModel.shared

    @State private var recipient = ""
    @State private var cc = ""
    @State private var bcc = ""
    @State private var subject = ""
    @State private var emailBody = ""
    @State private var isSending = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showCC = false
    @FocusState private var focusedField: ComposeField?

    enum ComposeField {
        case recipient
        case cc
        case bcc
        case subject
        case emailContent
    }

    var isValidEmail: Bool {
        let emailRegex = #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#
        return recipient.range(of: emailRegex, options: .regularExpression) != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 收件人
                HStack {
                    Text("收件人")
                        .foregroundColor(.secondary)
                        .frame(width: 60, alignment: .leading)

                    TextField("输入邮箱地址", text: $recipient)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .focused($focusedField, equals: .recipient)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground))

                Divider()

                // CC/BCC 行
                if showCC {
                    HStack {
                        Text("抄送")
                            .foregroundColor(.secondary)
                            .frame(width: 60, alignment: .leading)

                        TextField("输入抄送地址", text: $cc)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .focused($focusedField, equals: .cc)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground))

                    Divider()

                    HStack {
                        Text("密送")
                            .foregroundColor(.secondary)
                            .frame(width: 60, alignment: .leading)

                        TextField("输入密送地址", text: $bcc)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .focused($focusedField, equals: .bcc)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground))

                    Divider()
                }

                // 添加 CC/BCC 按钮
                Button(action: { showCC.toggle() }) {
                    HStack {
                        Image(systemName: showCC ? "chevron.down" : "plus")
                            .font(.caption)
                        Text(showCC ? "隐藏抄送/密送" : "添加抄送/密送")
                            .font(.caption)
                    }
                    .foregroundColor(.accentColor)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground))

                Divider()

                // 主题
                HStack {
                    Text("主题")
                        .foregroundColor(.secondary)
                        .frame(width: 60, alignment: .leading)

                    TextField("输入主题", text: $subject)
                        .focused($focusedField, equals: .subject)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground))

                Divider()

                // 正文
                TextEditor(text: $emailBody)
                    .focused($focusedField, equals: .emailContent)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .scrollContentBackground(.hidden)
                    .background(Color(.secondarySystemBackground))
            }
            .navigationTitle("新邮件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Button("完成") {
                        focusedField = nil
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: sendEmail) {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "paperplane.fill")
                        }
                    }
                    .disabled(recipient.isEmpty || !isValidEmail || isSending)
                }
            }
            .overlay {
                if isSending {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                        VStack(spacing: 16) {
                            ProgressView()
                                .scaleEffect(1.5)
                            Text("正在发送...")
                                .font(.subheadline)
                        }
                        .padding(32)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .alert("发送失败", isPresented: $showError) {
                Button("确定") { }
            } message: {
                Text(errorMessage)
            }
            // 不在 onAppear 调 checkAuthStatus：它会强制重连并可能把登录态打成未登录，
            // 发送时 EmailService.sendEmail 内部已有重连逻辑
        }
    }

    private func sendEmail() {
        guard !recipient.isEmpty else { return }
        guard isValidEmail else {
            errorMessage = "请输入有效的邮箱地址"
            showError = true
            return
        }

        // 检查是否已登录
        guard authViewModel.isAuthenticated else {
            errorMessage = "请先登录邮箱"
            showError = true
            return
        }

        isSending = true

        Task {
            do {
                try await emailService.sendEmail(
                    to: recipient,
                    subject: subject.isEmpty ? "(无主题)" : subject,
                    body: emailBody,
                    cc: cc.isEmpty ? nil : cc,
                    bcc: bcc.isEmpty ? nil : bcc
                )

                await MainActor.run {
                    isSending = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSending = false
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
}

// MARK: - 回复/转发视图

struct ComposeReplyView: View {
    @Environment(\.dismiss) private var dismiss
    // 使用共享的 EmailService 实例，确保 SMTP 连接状态正确
    @ObservedObject private var emailService = EmailService.shared
    @ObservedObject private var authViewModel = AuthViewModel.shared

    let email: Email
    let mode: EmailDetailView.ComposeMode  // reply or forward

    @State private var recipient = ""
    @State private var cc = ""
    @State private var bcc = ""
    @State private var subject = ""
    @State private var emailBody = ""
    @State private var isSending = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showCC = false
    @FocusState private var focusedField: ComposeField?

    enum ComposeField {
        case recipient
        case cc
        case bcc
        case subject
        case emailContent
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 收件人
                HStack {
                    Text(mode == .reply ? "回复" : "转发至")
                        .foregroundColor(.secondary)
                        .frame(width: 60, alignment: .leading)

                    TextField("输入邮箱地址", text: $recipient)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .focused($focusedField, equals: .recipient)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground))

                Divider()

                // CC/BCC 行
                if showCC {
                    HStack {
                        Text("抄送")
                            .foregroundColor(.secondary)
                            .frame(width: 60, alignment: .leading)

                        TextField("输入抄送地址", text: $cc)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .focused($focusedField, equals: .cc)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground))

                    Divider()

                    HStack {
                        Text("密送")
                            .foregroundColor(.secondary)
                            .frame(width: 60, alignment: .leading)

                        TextField("输入密送地址", text: $bcc)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .focused($focusedField, equals: .bcc)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground))

                    Divider()
                }

                // 添加 CC/BCC 按钮
                Button(action: { showCC.toggle() }) {
                    HStack {
                        Image(systemName: showCC ? "chevron.down" : "plus")
                            .font(.caption)
                        Text(showCC ? "隐藏抄送/密送" : "添加抄送/密送")
                            .font(.caption)
                    }
                    .foregroundColor(.accentColor)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground))

                Divider()

                // 主题
                HStack {
                    Text("主题")
                        .foregroundColor(.secondary)
                        .frame(width: 60, alignment: .leading)

                    TextField("输入主题", text: $subject)
                        .focused($focusedField, equals: .subject)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground))

                Divider()

                // 正文
                TextEditor(text: $emailBody)
                    .focused($focusedField, equals: .emailContent)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .scrollContentBackground(.hidden)
                    .background(Color(.secondarySystemBackground))
            }
            .navigationTitle(mode == .reply ? "回复邮件" : "转发邮件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Button("完成") {
                        focusedField = nil
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: sendEmail) {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "paperplane.fill")
                        }
                    }
                    .disabled(recipient.isEmpty || !isValidEmail || isSending)
                }
            }
            .overlay {
                if isSending {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                        VStack(spacing: 16) {
                            ProgressView()
                                .scaleEffect(1.5)
                            Text("正在发送...")
                                .font(.subheadline)
                        }
                        .padding(32)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .alert("发送失败", isPresented: $showError) {
                Button("确定") { }
            } message: {
                Text(errorMessage)
            }
            .onAppear {
                // 不调 checkAuthStatus：它会强制重连并可能把登录态打成未登录，
                // 发送时 EmailService.sendEmail 内部已有重连逻辑
                prepareContent()
            }
        }
    }

    private var isValidEmail: Bool {
        let emailRegex = #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#
        return recipient.range(of: emailRegex, options: .regularExpression) != nil
    }

    private func prepareContent() {
        switch mode {
        case .reply:
            // 回复：收件人为原发件人
            recipient = email.senderEmail
            subject = email.subject.hasPrefix("Re: ") ? email.subject : "Re: \(email.subject)"
            // 添加原始内容引用（引用完整正文，而不是被截断的 snippet）
            emailBody = "\n\n---------- 原始邮件 ----------\n\(email.senderName) 于 \(email.date.formatted()) 写道：\n\(email.body)"

        case .forward:
            // 转发：收件人需要手动填写
            recipient = ""
            subject = email.subject.hasPrefix("Fwd: ") ? email.subject : "Fwd: \(email.subject)"
            // 添加原始内容（转发完整正文，而不是被截断的 snippet）
            emailBody = "\n\n---------- 转发邮件 ----------\n发件人: \(email.senderName) <\(email.senderEmail)>\n主题: \(email.subject)\n日期: \(email.date.formatted())\n\n\(email.body)"
        }
    }

    private func sendEmail() {
        guard !recipient.isEmpty else { return }
        guard isValidEmail else {
            errorMessage = "请输入有效的邮箱地址"
            showError = true
            return
        }

        guard authViewModel.isAuthenticated else {
            errorMessage = "请先登录邮箱"
            showError = true
            return
        }

        isSending = true

        Task {
            do {
                try await emailService.sendEmail(
                    to: recipient,
                    subject: subject.isEmpty ? "(无主题)" : subject,
                    body: emailBody,
                    cc: cc.isEmpty ? nil : cc,
                    bcc: bcc.isEmpty ? nil : bcc
                )

                await MainActor.run {
                    isSending = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSending = false
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
}

// MARK: - 预览

#Preview {
    ComposeView()
}
