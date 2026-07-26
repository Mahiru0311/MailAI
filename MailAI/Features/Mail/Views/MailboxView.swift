import SwiftUI
import SwiftData
import Foundation

struct MailboxView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Email.date, order: .reverse) private var emails: [Email]
    @State private var selectedFolder: EmailFolder = .inbox
    @State private var searchText: String = ""
    @State private var showingCompose = false
    @State private var showingLogin = false
    @State private var showingSemanticSearch = false
    @ObservedObject private var emailService = EmailService.shared
    @ObservedObject private var globalState = GlobalState.shared

    // 直接访问共享实例
    private var authViewModel: AuthViewModel { AuthViewModel.shared }

    // 同步状态
    @State private var isSyncing = false
    @State private var isLoadingMore = false
    @State private var lastSyncDate: Date?
    @State private var syncError: String?
    @State private var totalEmailsInFolder: Int = 0
    @State private var hasMoreEmails: Bool = false
    // 用于强制刷新 @Query 的版本号
    @State private var refreshVersion: Int = 0

    // 未读数
    @State private var unreadCounts: [EmailFolder: Int] = [:]

    // 批量操作相关状态
    @State private var isSelectionMode = false
    @State private var selectedEmails: Set<String> = []
    @State private var showingBatchActions = false

    var filteredEmails: [Email] {
        // 依赖 refreshVersion 触发 UI 刷新
        _ = refreshVersion
        let folderEmails = emails.filter { $0.folder == selectedFolder }

        // 强制按日期倒序排序（最新的在最上面）
        let sortedEmails = folderEmails.sorted { email1, email2 in
            if email1.date != email2.date {
                return email1.date > email2.date
            }
            // 如果日期相同，按ID排序（确保稳定性）
            return email1.id < email2.id
        }

        if searchText.isEmpty {
            return sortedEmails
        }
        // 搜索只匹配主题和发件人，避免每次渲染对所有正文做包含扫描
        return sortedEmails.filter {
            $0.subject.localizedCaseInsensitiveContains(searchText) ||
            $0.senderName.localizedCaseInsensitiveContains(searchText) ||
            $0.senderEmail.localizedCaseInsensitiveContains(searchText)
        }
    }

    var selectedEmailCount: Int {
        selectedEmails.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 文件夹选择器
                FolderPicker(
                    selectedFolder: $selectedFolder,
                    unreadCounts: unreadCounts
                )

                // 同步状态栏
                if isSyncing {
                    HStack {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("正在同步邮件...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(height: 32)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground))
                } else if let lastSync = lastSyncDate {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                        Text("上次同步: \(lastSync, style: .relative)前")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(height: 32)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground))
                }

                // 邮件列表
                if !authViewModel.isAuthenticated {
                    NotLoggedInView(onLogin: { showingLogin = true })
                } else if filteredEmails.isEmpty && !isSyncing {
                    EmptyMailboxView(folder: selectedFolder, onRefresh: syncEmails)
                } else {
                    MailListView(
                        emails: filteredEmails,
                        onToggleRead: toggleRead,
                        onToggleStar: toggleStar,
                        onArchive: archiveEmail,
                        onDelete: deleteEmail,
                        isSelectionMode: $isSelectionMode,
                        selectedEmails: $selectedEmails,
                        onRefresh: syncEmails,
                        onMarkAllAsRead: markAllAsRead,
                        onLoadMore: loadMoreEmails,
                        isLoadingMore: isLoadingMore,
                        hasMoreEmails: hasMoreEmails
                    )
                }
            }
            .navigationTitle(selectedFolder.displayName)
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "搜索邮件")
            .toolbar {
                // 选择模式工具栏
                if isSelectionMode {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("取消") {
                            cancelSelection()
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 16) {
                            Text("\(selectedEmailCount) 封已选")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            Button(action: { showingBatchActions = true }) {
                                Image(systemName: "ellipsis.circle")
                            }
                            .disabled(selectedEmailCount == 0)
                        }
                    }
                } else {
                    // 普通模式工具栏
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: { showingLogin = true }) {
                            Image(systemName: "person.circle")
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 16) {
                            Button(action: syncEmails) {
                                Image(systemName: "arrow.clockwise")
                                    .rotationEffect(.degrees(isSyncing ? 360 : 0))
                                    .animation(isSyncing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isSyncing)
                            }
                            .disabled(isSyncing)

                            Button(action: { showingSemanticSearch = true }) {
                                Image(systemName: "brain.head.profile")
                                    .foregroundColor(.accentColor)
                            }

                            Button(action: { showingCompose = true }) {
                                Image(systemName: "square.and.pencil")
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView(onSuccess: {
                    showingLogin = false
                    // 状态已在 LoginView.saveAccount() 中设置好了
                    // 不要调用 checkAuthStatus()，因为它会重新连接 IMAP 可能失败
                })
            }
            .onChange(of: globalState.showLoginSheet) { _, newValue in
                if newValue {
                    showingLogin = true
                    globalState.showLoginSheet = false
                }
            }
            .onChange(of: selectedFolder) { _, newFolder in
                // 切换文件夹时，自动同步该文件夹的邮件
                // 未读数在同步成功后统一刷新，避免与同步竞争 IMAP 连接
                print("[MailboxView] 文件夹切换到 \(newFolder.displayName)，开始同步...")
                syncEmails()
            }
            .sheet(isPresented: $showingCompose) {
                ComposeView()
            }
            .sheet(isPresented: $showingSemanticSearch) {
                SemanticSearchView()
            }
            .sheet(isPresented: $showingBatchActions) {
                BatchActionSheet(
                    selectedCount: selectedEmailCount,
                    onMarkAsRead: markSelectedAsRead,
                    onMarkAsUnread: markSelectedAsUnread,
                    onMarkAsStarred: markSelectedAsStarred,
                    onArchive: archiveSelected,
                    onDelete: deleteSelected,
                    onCancel: { showingBatchActions = false }
                )
            }
            .alert("同步失败", isPresented: .init(
                get: { syncError != nil },
                set: { if !$0 { syncError = nil } }
            )) {
                Button("确定") { syncError = nil }
                Button("重试") { syncEmails() }
            } message: {
                Text(syncError ?? "无法同步邮件，请稍后重试")
            }
            .onAppear {
                // 如果已认证，直接尝试同步邮件（会内部重新连接）
                // 未读数在同步成功后统一刷新，避免与同步竞争 IMAP 连接
                if authViewModel.isAuthenticated {
                    print("[MailboxView] 已认证，尝试同步邮件...")
                    syncEmails()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .emailLoginSuccess)) { _ in
                // 收到登录成功通知，强制刷新 UI
                print("[MailboxView] 收到登录成功通知，刷新 UI")
                // 重新读取 AuthViewModel 的状态
                let isAuth = UserDefaults.standard.bool(forKey: "isLoggedIn")
                print("[MailboxView] UserDefaults isLoggedIn = \(isAuth)")
                // 强制刷新
                authViewModel.objectWillChange.send()
            }
        }
    }

    // MARK: - 邮件操作

    private func toggleRead(_ email: Email) {
        let wasUnread = !email.isRead
        email.isRead.toggle()

        // 立即更新本地未读数
        if wasUnread {
            // 标记为已读，减少未读数
            unreadCounts[selectedFolder, default: 0] = max(0, (unreadCounts[selectedFolder] ?? 1) - 1)
        } else {
            // 标记为未读，增加未读数
            unreadCounts[selectedFolder, default: 0] += 1
        }

        Task {
            do {
                if wasUnread {
                    try await emailService.markAsRead(email.id)
                } else {
                    try await emailService.markAsUnread(email.id)
                }
            } catch {
                print("[MailboxView] 标记已读/未读失败: \(error)")
                // 回滚本地未读数
                await MainActor.run {
                    if wasUnread {
                        unreadCounts[selectedFolder, default: 0] += 1
                    } else {
                        unreadCounts[selectedFolder, default: 0] = max(0, (unreadCounts[selectedFolder] ?? 1) - 1)
                    }
                }
            }
        }
    }

    private func toggleStar(_ email: Email) {
        let willStar = !email.isStarred
        email.isStarred = willStar
        Task {
            do {
                if willStar {
                    try await emailService.addStar(email.id)
                } else {
                    // 取消星标也必须同步到服务器，否则下次同步星标会"复活"
                    try await emailService.removeStar(email.id)
                }
            } catch {
                print("[MailboxView] 同步星标状态失败: \(error)")
                // 失败时回滚本地状态，保持与服务器一致
                await MainActor.run {
                    email.isStarred = !willStar
                }
            }
        }
    }

    private func archiveEmail(_ email: Email) {
        // 记录原始状态，服务器同步失败时用于回滚
        let previousFolder = email.folder
        let previousArchived = email.isArchived

        // 如果是从收件箱归档，且邮件未读，需要减少未读数
        if email.folder == .inbox && !email.isRead {
            unreadCounts[.inbox, default: 0] = max(0, (unreadCounts[.inbox] ?? 1) - 1)
        }

        email.isArchived = true
        email.folder = .archive
        Task {
            do {
                try await emailService.moveEmail(email.id, to: .archive)
            } catch {
                print("[MailboxView] 归档同步失败: \(error)")
                // 失败时回滚本地状态并提示用户
                await MainActor.run {
                    email.isArchived = previousArchived
                    email.folder = previousFolder
                    if previousFolder == .inbox && !email.isRead {
                        unreadCounts[.inbox, default: 0] += 1
                    }
                    syncError = "归档失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func deleteEmail(_ email: Email) {
        // 记录原始状态，服务器同步失败时用于回滚
        let previousFolder = email.folder

        // 如果是从收件箱删除，且邮件未读，需要减少未读数
        if email.folder == .inbox && !email.isRead {
            unreadCounts[.inbox, default: 0] = max(0, (unreadCounts[.inbox] ?? 1) - 1)
        }

        email.folder = .trash
        Task {
            do {
                try await emailService.deleteEmail(email.id)
            } catch {
                print("[MailboxView] 删除同步失败: \(error)")
                // 失败时回滚本地状态并提示用户
                await MainActor.run {
                    email.folder = previousFolder
                    if previousFolder == .inbox && !email.isRead {
                        unreadCounts[.inbox, default: 0] += 1
                    }
                    syncError = "删除失败：\(error.localizedDescription)"
                }
            }
        }
    }

    /// 全部标记已读：本地立即生效，并对每封未读邮件并发调用服务端标记
    private func markAllAsRead() {
        // "全部已读"作用于整个当前文件夹，不受搜索过滤影响
        // （否则只标记了过滤结果却把整个文件夹的未读数清零）
        let folderEmails = emails.filter { $0.folder == selectedFolder }
        for email in folderEmails where !email.isRead {
            email.isRead = true
            Task {
                do {
                    try await emailService.markAsRead(email.id)
                } catch {
                    print("[MailboxView] 全部已读同步失败: \(email.id), \(error)")
                }
            }
        }
        // 当前文件夹未读数清零
        unreadCounts[selectedFolder] = 0
    }

    // MARK: - 同步功能

    private func syncEmails() {
        print("[MailboxView] syncEmails() 被调用, isSyncing=\(isSyncing)")
        guard !isSyncing else { print("[MailboxView] 已在同步中，跳过"); return }

        isSyncing = true
        syncError = nil
        // 本次会话内的首次同步（用于抑制存量邮件的通知风暴）
        let wasFirstSync = lastSyncDate == nil

        Task {
            print("[MailboxView] emailService.isConnected = \(emailService.isConnected)")
            print("[MailboxView] emailService.currentProvider = \(String(describing: emailService.currentProvider))")
            print("[MailboxView] 开始获取邮件列表...")

            do {
                // 获取邮件列表（首次获取100封）
                let fetchedEmails = try await emailService.fetchEmails(folder: selectedFolder, limit: 100)
                print("[MailboxView] 获取到 \(fetchedEmails.count) 封邮件")

                // 保存到本地数据库
                await MainActor.run {
                    print("[MailboxView] 当前数据库中已有 \(emails.count) 封邮件")
                    let mergeResult = upsertFetchedEmails(fetchedEmails)

                    // 确保数据持久化
                    do {
                        try modelContext.save()
                        print("[MailboxView] 数据保存成功")
                    } catch {
                        print("[MailboxView] 数据保存失败: \(error)")
                    }

                    // 强制刷新 SwiftData 的查询结果
                    modelContext.processPendingChanges()

                    lastSyncDate = Date()
                    syncError = nil

                    // 检查是否还有更多邮件
                    hasMoreEmails = fetchedEmails.count >= 100
                    totalEmailsInFolder = fetchedEmails.count

                    // 触发 UI 刷新
                    refreshVersion += 1
                    print("[MailboxView] 同步完成! 新增: \(mergeResult.insertedCount), 更新: \(mergeResult.updatedCount), 获取: \(fetchedEmails.count), refreshVersion: \(refreshVersion)")

                    // 对新收到的未读邮件按用户的通知规则推送（服务内部会检查开关/免打扰/文件夹等）。
                    // 首次同步/大批量导入（如主键迁移后重建）不推送，避免对存量邮件的通知风暴
                    let isInitialImport = wasFirstSync || mergeResult.insertedCount > 20
                    let newUnread = mergeResult.insertedEmails.filter { !$0.isRead && $0.folder == .inbox }
                    if !newUnread.isEmpty && !isInitialImport {
                        Task {
                            await EmailNotificationService.shared.sendBatchNotification(for: newUnread)
                        }
                    }

                    // 同步完成后再刷新未读数，避免与同步竞争 IMAP 连接
                    loadUnreadCounts()
                }
            } catch {
                print("[MailboxView] 同步失败: \(error)")
                // 静默尝试自动重连，最多重试2次
                var retryCount = 0
                var reconnected = false
                while retryCount < 2 && !reconnected {
                    retryCount += 1
                    print("[MailboxView] 尝试重新连接 (第\(retryCount)次)...")
                    do {
                        try await emailService.reconnect()
                        print("[MailboxView] 重连成功，重新获取邮件...")
                        // 重连后重新同步
                        let fetchedEmails = try await emailService.fetchEmails(folder: selectedFolder, limit: 100)
                        await MainActor.run {
                            _ = upsertFetchedEmails(fetchedEmails)
                            do {
                                try modelContext.save()
                                modelContext.processPendingChanges()
                            } catch {
                                print("[MailboxView] 重连后数据保存失败: \(error)")
                            }
                            lastSyncDate = Date()
                            syncError = nil
                            hasMoreEmails = fetchedEmails.count >= 100
                            totalEmailsInFolder = fetchedEmails.count
                            refreshVersion += 1

                            // 同步完成后再刷新未读数，避免与同步竞争 IMAP 连接
                            loadUnreadCounts()
                        }
                        reconnected = true
                        print("[MailboxView] 重连后同步完成")
                    } catch {
                        print("[MailboxView] 重连失败 (第\(retryCount)次): \(error)")
                        // 如果不是最后一次重试，等待一下再试
                        if retryCount < 2 {
                            try? await Task.sleep(nanoseconds: 2_000_000_000) // 等待2秒
                        }
                    }
                }

                // 只有在所有重连都失败后才显示错误
                if !reconnected {
                    print("[MailboxView] 所有重连尝试都失败了")
                    await MainActor.run {
                        syncError = "连接断开，请检查网络后重试"
                    }
                }
            }

            await MainActor.run {
                isSyncing = false
            }
        }
    }

    /// 加载更多邮件
    private func loadMoreEmails() {
        guard !isLoadingMore && hasMoreEmails else { return }

        isLoadingMore = true

        Task {
            do {
                // 分页 offset 必须用当前文件夹的邮件数，不能用全库总数（含其他文件夹）
                let currentCount = emails.filter { $0.folder == selectedFolder }.count
                print("[MailboxView] 加载更多邮件, 当前文件夹已有: \(currentCount)")

                // 获取更多邮件
                let moreEmails = try await emailService.fetchEmails(folder: selectedFolder, limit: 100, offset: currentCount)
                print("[MailboxView] 新获取到 \(moreEmails.count) 封邮件")

                await MainActor.run {
                    _ = upsertFetchedEmails(moreEmails)
                    try? modelContext.save()

                    hasMoreEmails = moreEmails.count >= 100
                    totalEmailsInFolder = emails.filter { $0.folder == selectedFolder }.count

                    print("[MailboxView] 加载更多完成, 当前文件夹总数: \(totalEmailsInFolder)")
                }
            } catch {
                print("[MailboxView] 加载更多失败: \(error)")
            }

            await MainActor.run {
                isLoadingMore = false
            }
        }
    }

    private func upsertFetchedEmails(_ fetchedEmails: [Email]) -> (insertedCount: Int, updatedCount: Int, insertedEmails: [Email]) {
        let existingEmailsByID = Dictionary(uniqueKeysWithValues: emails.map { ($0.id, $0) })
        var insertedCount = 0
        var updatedCount = 0
        var insertedEmails: [Email] = []

        for fetchedEmail in fetchedEmails {
            if let existingEmail = existingEmailsByID[fetchedEmail.id] {
                if merge(existingEmail, with: fetchedEmail) {
                    updatedCount += 1
                }
            } else {
                modelContext.insert(fetchedEmail)
                insertedCount += 1
                insertedEmails.append(fetchedEmail)
            }
        }

        // 一次性迁移：IMAP 主键已从纯 UID 改为 "文件夹#UID"（纯 UID 跨文件夹会撞主键），
        // 删掉当前文件夹里旧格式的本地记录，避免与新主键的同一封邮件重复显示
        if emailService.currentProvider != .gmail {
            for legacy in emails where legacy.folder == selectedFolder && !legacy.id.contains("#") {
                modelContext.delete(legacy)
            }
        }

        return (insertedCount, updatedCount, insertedEmails)
    }

    private func merge(_ existingEmail: Email, with incomingEmail: Email) -> Bool {
        var didChange = false

        func assign<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<Email, T>, _ newValue: T) {
            if existingEmail[keyPath: keyPath] != newValue {
                existingEmail[keyPath: keyPath] = newValue
                didChange = true
            }
        }

        assign(\.messageId, incomingEmail.messageId)
        assign(\.subject, incomingEmail.subject)
        assign(\.senderName, incomingEmail.senderName)
        assign(\.senderEmail, incomingEmail.senderEmail)
        assign(\.recipientEmail, incomingEmail.recipientEmail)
        // 日期解析失败时的回退值在 1970 附近（相差不到 1 天），
        // 这种值不覆盖已有日期，避免每次刷新排序都变
        if abs(incomingEmail.date.timeIntervalSince1970) >= 86_400 {
            assign(\.date, incomingEmail.date)
        }
        assign(\.isRead, incomingEmail.isRead)
        assign(\.isStarred, incomingEmail.isStarred)
        assign(\.hasAttachments, incomingEmail.hasAttachments)
        assign(\.labels, incomingEmail.labels)
        assign(\.threadId, incomingEmail.threadId)
        assign(\.folder, incomingEmail.folder)

        if let incomingBodyHTML = incomingEmail.bodyHTML, existingEmail.bodyHTML != incomingBodyHTML {
            existingEmail.bodyHTML = incomingBodyHTML
            didChange = true
        }

        if !incomingEmail.body.isEmpty && existingEmail.body != incomingEmail.body {
            existingEmail.body = incomingEmail.body
            didChange = true
        }

        if !incomingEmail.snippet.isEmpty && existingEmail.snippet != incomingEmail.snippet {
            existingEmail.snippet = incomingEmail.snippet
            didChange = true
        }

        if !incomingEmail.attachmentsData.isEmpty && existingEmail.attachmentsData != incomingEmail.attachmentsData {
            existingEmail.attachmentsData = incomingEmail.attachmentsData
            didChange = true
        }

        return didChange
    }

    private func loadUnreadCounts() {
        // 只查询当前文件夹与收件箱，避免对全部文件夹串行发 IMAP STATUS/SELECT
        var foldersToQuery: [EmailFolder] = [selectedFolder]
        if selectedFolder != .inbox {
            foldersToQuery.append(.inbox)
        }

        Task {
            for folder in foldersToQuery {
                do {
                    let count = try await emailService.getUnreadCount(folder: folder)
                    await MainActor.run {
                        unreadCounts[folder] = count
                        print("[MailboxView] \(folder.rawValue) 未读数: \(count)")
                    }
                } catch {
                    print("[MailboxView] 获取 \(folder.rawValue) 未读数失败: \(error)")
                }
            }
        }
    }

    // MARK: - 批量操作

    private func cancelSelection() {
        isSelectionMode = false
        selectedEmails.removeAll()
    }

    private func markSelectedAsRead() {
        for email in filteredEmails where selectedEmails.contains(email.id) {
            email.isRead = true
            Task {
                try? await emailService.markAsRead(email.id)
            }
        }
        cancelSelection()
    }

    private func markSelectedAsUnread() {
        for email in filteredEmails where selectedEmails.contains(email.id) {
            email.isRead = false
            Task {
                try? await emailService.markAsUnread(email.id)
            }
        }
        cancelSelection()
    }

    private func markSelectedAsStarred() {
        for email in filteredEmails where selectedEmails.contains(email.id) {
            email.isStarred.toggle()
            let nowStarred = email.isStarred
            Task {
                do {
                    // 取消星标同样要同步服务器，否则下次同步会被服务器状态回滚
                    if nowStarred {
                        try await emailService.addStar(email.id)
                    } else {
                        try await emailService.removeStar(email.id)
                    }
                } catch {
                    await MainActor.run { email.isStarred = !nowStarred }
                }
            }
        }
        cancelSelection()
    }

    private func archiveSelected() {
        for email in filteredEmails where selectedEmails.contains(email.id) {
            email.isArchived = true
            email.folder = .archive
            Task {
                try? await emailService.moveEmail(email.id, to: .archive)
            }
        }
        cancelSelection()
    }

    private func deleteSelected() {
        for email in filteredEmails where selectedEmails.contains(email.id) {
            email.folder = .trash
            Task {
                try? await emailService.deleteEmail(email.id)
            }
        }
        cancelSelection()
    }
}

// MARK: - 文件夹选择器

struct FolderPicker: View {
    @Binding var selectedFolder: EmailFolder
    var unreadCounts: [EmailFolder: Int] = [:]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(EmailFolder.allCases, id: \.self) { folder in
                    FolderChip(
                        folder: folder,
                        isSelected: selectedFolder == folder,
                        count: unreadCounts[folder] ?? 0
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedFolder = folder
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
    }
}

struct FolderChip: View {
    let folder: EmailFolder
    let isSelected: Bool
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: folder.icon)
                    .font(.caption)
                Text(folder.displayName)
                    .font(.subheadline)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isSelected ? Color.white.opacity(0.3) : Color.gray.opacity(0.2))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground))
            .foregroundColor(isSelected ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 邮件列表视图

struct MailListView: View {
    let emails: [Email]
    let onToggleRead: (Email) -> Void
    let onToggleStar: (Email) -> Void
    let onArchive: (Email) -> Void
    let onDelete: (Email) -> Void
    @Binding var isSelectionMode: Bool
    @Binding var selectedEmails: Set<String>
    var onRefresh: () -> Void
    var onMarkAllAsRead: () -> Void
    var onLoadMore: (() -> Void)?
    var isLoadingMore: Bool = false
    var hasMoreEmails: Bool = true

    var body: some View {
        List {
            ForEach(emails, id: \.id) { email in
                // 选择模式：整个行可点击选择
                if isSelectionMode {
                    HStack(spacing: 0) {
                        Button(action: { toggleSelection(email) }) {
                            Image(systemName: selectedEmails.contains(email.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selectedEmails.contains(email.id) ? .accentColor : .secondary)
                                .font(.title2)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 12)
                        EmailRowView(email: email, isSelected: selectedEmails.contains(email.id))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        toggleSelection(email)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            onToggleStar(email)
                        } label: {
                            Label(email.isStarred ? "取消星标" : "星标",
                                  systemImage: email.isStarred ? "star.slash" : "star")
                        }
                        .tint(.yellow)
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            onToggleRead(email)
                        } label: {
                            Label(email.isRead ? "标记未读" : "标记已读",
                                  systemImage: email.isRead ? "envelope.badge" : "envelope.open")
                        }
                        .tint(.blue)
                        Button {
                            onArchive(email)
                        } label: {
                            Label("归档", systemImage: "archivebox")
                        }
                        .tint(.gray)
                        Button(role: .destructive) {
                            onDelete(email)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                } else {
                    // 普通模式：NavigationLink 导航到详情页
                    NavigationLink {
                        EmailDetailView(email: email)
                    } label: {
                        EmailRowView(email: email, isSelected: false)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            onToggleStar(email)
                        } label: {
                            Label(email.isStarred ? "取消星标" : "星标",
                                  systemImage: email.isStarred ? "star.slash" : "star")
                        }
                        .tint(.yellow)
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            onToggleRead(email)
                        } label: {
                            Label(email.isRead ? "标记未读" : "标记已读",
                                  systemImage: email.isRead ? "envelope.badge" : "envelope.open")
                        }
                        .tint(.blue)
                        Button {
                            onArchive(email)
                        } label: {
                            Label("归档", systemImage: "archivebox")
                        }
                        .tint(.gray)
                        Button(role: .destructive) {
                            onDelete(email)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable {
            onRefresh()
        }
        .safeAreaInset(edge: .bottom) {
            // 加载更多区域
            if hasMoreEmails || isLoadingMore {
                VStack(spacing: 8) {
                    if isLoadingMore {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("加载更多...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Button(action: { onLoadMore?() }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle")
                                Text("加载更多邮件")
                            }
                            .font(.subheadline)
                            .foregroundColor(.accentColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color(.systemBackground))
            }
        }
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                if !isSelectionMode {
                    HStack {
                        Button(action: { isSelectionMode = true }) {
                            Label("选择", systemImage: "checkmark.circle")
                                .font(.subheadline)
                        }

                        Spacer()

                        // 快速操作按钮
                        HStack(spacing: 24) {
                            Button(action: onMarkAllAsRead) {
                                VStack(spacing: 2) {
                                    Image(systemName: "envelope.open")
                                    Text("全部已读")
                                        .font(.caption2)
                                }
                            }

                            Button(action: onRefresh) {
                                VStack(spacing: 2) {
                                    Image(systemName: "arrow.clockwise")
                                    Text("刷新")
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    private func toggleSelection(_ email: Email) {
        if selectedEmails.contains(email.id) {
            selectedEmails.remove(email.id)
        } else {
            selectedEmails.insert(email.id)
        }
    }
}

// MARK: - 邮件行视图

struct EmailRowView: View {
    let email: Email
    var isSelected: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // 发件人头像
            AvatarView(name: email.senderName, size: 44)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(email.senderName)
                        .font(.headline)
                        .fontWeight(email.isRead ? .regular : .semibold)
                        .foregroundColor(email.isRead ? .secondary : .primary)
                        .lineLimit(1)

                    Spacer()

                    Text(email.date.mailboxDisplayFormatted)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Text(email.subject)
                    .font(.subheadline)
                    .fontWeight(email.isRead ? .regular : .medium)
                    .foregroundColor(email.isRead ? .secondary : .primary)
                    .lineLimit(1)

                Text(email.snippet.isEmpty ? String(email.body.prefix(50)) + "..." : email.snippet)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            VStack(spacing: 8) {
                if email.isStarred {
                    Image(systemName: "star.fill")
                        .foregroundColor(.yellow)
                        .font(.caption)
                }

                if email.hasAttachments {
                    Image(systemName: "paperclip")
                        .foregroundColor(.secondary)
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(isSelected ? 0.6 : 1)
    }
}

// MARK: - 空邮箱视图

struct EmptyMailboxView: View {
    let folder: EmailFolder
    var onRefresh: (() -> Void)?

    var body: some View {
        VStack(spacing: 20) {
            // 图标容器
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.1))
                    .frame(width: 100, height: 100)

                Image(systemName: folder.icon)
                    .font(.system(size: 44))
                    .foregroundColor(.accentColor)
            }

            VStack(spacing: 8) {
                Text(emptyTitle)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Text(emptySubtitle)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }

            // 操作按钮
            if folder == .inbox {
                Button(action: { onRefresh?() }) {
                    Label("刷新邮件", systemImage: "arrow.clockwise")
                        .font(.subheadline)
                        .foregroundColor(.accentColor)
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    var emptyTitle: String {
        switch folder {
        case .inbox: return "收件箱为空"
        case .starred: return "没有星标邮件"
        case .sent: return "没有已发送邮件"
        case .draft: return "没有草稿"
        case .archive: return "没有归档邮件"
        case .spam: return "没有垃圾邮件"
        case .trash: return "废纸篓为空"
        }
    }

    var emptySubtitle: String {
        switch folder {
        case .inbox: return "下拉刷新或点击按钮同步邮件"
        case .starred: return "给邮件加星标，方便稍后查找"
        case .sent: return "发送的邮件会显示在这里"
        case .draft: return "开始编写草稿，稍后完成"
        case .archive: return "归档的邮件会显示在这里"
        case .spam: return "垃圾邮件会自动过滤到这里"
        case .trash: return "删除的邮件会在30天后自动清除"
        }
    }
}

// MARK: - 未登录视图

struct NotLoggedInView: View {
    let onLogin: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "envelope.badge.shield.half.filled")
                .font(.system(size: 80))
                .foregroundColor(.accentColor)

            Text("连接您的邮箱")
                .font(.title2)
                .fontWeight(.semibold)

            Text("登录后即可管理您的邮件，使用 AI 智能功能")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Button(action: onLogin) {
                Label("登录邮箱", systemImage: "envelope.badge")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 批量操作表单

struct BatchActionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let selectedCount: Int
    let onMarkAsRead: () -> Void
    let onMarkAsUnread: () -> Void
    let onMarkAsStarred: () -> Void
    let onArchive: () -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("已选择 \(selectedCount) 封邮件")
                        .font(.headline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(Color.clear)
                }

                Section("标记操作") {
                    Button(action: {
                        onMarkAsRead()
                        dismiss()
                    }) {
                        Label("全部标记为已读", systemImage: "envelope.open")
                    }

                    Button(action: {
                        onMarkAsUnread()
                        dismiss()
                    }) {
                        Label("全部标记为未读", systemImage: "envelope.badge")
                    }

                    Button(action: {
                        onMarkAsStarred()
                        dismiss()
                    }) {
                        Label("切换星标状态", systemImage: "star")
                    }
                }

                Section("移动操作") {
                    Button(action: {
                        onArchive()
                        dismiss()
                    }) {
                        Label("移动到归档", systemImage: "archivebox")
                    }
                }

                Section {
                    Button(role: .destructive, action: {
                        onDelete()
                        dismiss()
                    }) {
                        Label("移动到废纸篓", systemImage: "trash")
                    }
                }

                Section {
                    Button("取消", action: onCancel)
                        .frame(maxWidth: .infinity)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("批量操作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview {
    MailboxView()
}
