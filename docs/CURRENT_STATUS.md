# MailAI 当前状态 (2026-07-26)

## ✅ 本轮大修概览（诊断 + 大刀阔斧修复）

全仓诊断共确认 54+ 项真实缺陷（多 agent 审查 + 对抗核实），本轮已全部处理。
构建：✅ BUILD SUCCEEDED；测试：✅ 全部通过（含新增的生产代码级 IMAP 解析测试）。

### 网络层（"掉线/乱码/误删"根因）
- **重写 IMAPSocket**：字节级缓冲 + literal 感知的响应完成判定（按行锚定 `AXXX OK/NO/BAD`，不再要求 untagged 数据）；非 UTF-8 响应退回 Latin-1 无损保留，不再卡死超时；命令串行化（同一时间仅一条在途）；close/超时让挂起调用抛错而非返回空串；超时后主动断连触发重连。
- **UID 修复**：所有单封操作改用 `UID STORE / UID COPY / UID EXPUNGE`（原来用序号寻址会操作错邮件、误删）；删除 = COPY 到废纸篓 + \Deleted + expunge，不再"复活"。
- **主键修复**：IMAP 本地主键改为 `文件夹#UID`（UID 仅文件夹内唯一，纯 UID 跨文件夹互相覆盖）；MailboxView 带一次性旧格式清理。
- **编码修复**：Quoted-Printable 按字节解码（原实现逐字节转 Latin-1 码点，UTF-8 中文必乱码）；RFC 2047 主题解码优先声明 charset、支持多编码字与 Q 编码下划线；**GBK/GB2312/Big5 的 CFStringEncoding 魔法常量全是错的且 iOS 不支持 GBK 转换，统一路由 GB18030**；literal `{N}` 按字节数截取（原按字符数，UTF-8 中文正文尾部混入协议残渣）。
- **multipart**：FETCH 同时带 `BODY.PEEK[HEADER.FIELDS (CONTENT-TYPE ...)]`（PEEK 不误标已读）；extractContentType 保留参数（boundary 原来被分号截断导致 multipart 从不拆分）；part 头支持折行与大小写。
- **文件夹**：LIST 解析取最后一个引号串（原来取到分隔符 "/"）；中文文件夹名做 IMAP modified UTF-7 编解码（163 必需）。
- **SMTP**：QQ/Yahoo 改 465 隐式 TLS（587 需 STARTTLS，Network.framework 不支持，原配置连不上）；DATA 阶段 dot-stuffing + CRLF 规范化；非 ASCII 正文 base64（原来谎称 7bit）；bcc 真正投递；中文主题 RFC 2047。
- **Gmail**：token 过期 401 自动 silentSignIn 刷新重试；空文件夹解码修复（messages 可选）；发信主题/正文编码修复。
- **性能**：批量 FETCH 解析（正则/解码）下放后台线程（原来 @MainActor 主线程卡死）。

### 假功能清理（诚实化）
- 翻译：删除约 700 行硬编码短语词典（假翻译）；OpenAI 翻译 + 未配置时明确报错；语言检测改 NLLanguageRecognizer。
- 语义搜索：删除伪向量（hash 按位置），改为真实本地打分检索（词项 + 中文 bigram，中文可用）；索引移出 UserDefaults 存文件。
- 智能回复：删除随机模板+假置信度；OpenAI 生成，未配置时明示模板回复。
- 删除：假"模型下载"（模拟进度条）、假附件/假 OCR 文本、时间胶囊假"AI 周报"（改真实调用）、设置页假缓存大小/死开关/死按钮、Anthropic 假选项、GIDSignIn 占位类、AppState/NavigationState/AuthManager/MailboxViewModel/MockDataProvider 等死代码、AppIconGeneratorView 开发工具。
- 小组件：主 App 真正写入 App Group 数据（原来从未写入，小组件永远显示假邮件）；深链 onOpenURL 接通；widget 独立 entitlements；主 App 移除未实现的 Sign in with Apple。

### UI/交互修复
- 打开邮件详情同步服务器已读；取消星标同步服务器；"全部已读"真同步；删除/归档失败回滚并提示；同步失败 alert 恢复显示；加载更多分页 offset 修复；未读数改为同步完成后拉取（不再与同步抢连接）。
- WKWebView 高度自适应（原来高度塌陷正文不可见）；HTML 不再双重实体解码（乱码根因之一）；cid 图占位不再请求已停服的第三方。
- 写邮件：回复/转发引用完整正文（原来只引 snippet）；新增密送；删除全部死按钮假附件 UI。
- 主题切换真正生效（@AppStorage in ObservableObject 不发布变更）；分类规则逗号拆分修复；翻译历史可删除；智能设置持久化 + 真实权限状态。
- 新邮件通知接通（同步后按用户规则推送，原服务零调用）。

### 测试
- IMAPParsingTests 重写为直测生产代码（原来测的是测试文件里的私有重实现，零覆盖）：QP 中文/GBK、RFC2047 GB2312/多编码字、literal 字节截取、modified UTF-7、multipart、批量 FETCH、LIST 解析。
- TranslationServiceTests 重写（含未配置 OpenAI 抛错断言）。

## ⚠️ 已知限制（诚实清单）
- Outlook/iCloud SMTP 仍需 STARTTLS（Network.framework 不支持），发信大概率失败；IMAP 993 不受影响。Outlook 基本认证已被微软废弃，需 OAuth（未实现）。
- 附件下载/上传未实现（UI 已明示，不再摆假按钮）。
- 本地无内置 Core ML 模型；翻译/智能回复等强 AI 功能需配置 OpenAI API Key。
- Gmail OAuth 需在 Info.plist 配置真实 GCP_CLIENT_ID；建议后续补 PKCE。

## 🎯 开发命令

```bash
xcodegen generate   # project.yml 变更后需重新生成工程
xcodebuild -project MailAI.xcodeproj -scheme MailAI -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

xcodebuild test -project MailAI.xcodeproj -scheme MailAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## 🚀 下次开发优先级
1. 真机/模拟器实测 QQ/163 收发（重点验证中文正文/主题、删除/星标同步、断线重连）。
2. Outlook/iCloud：实现 SMTP STARTTLS（可考虑引入 SwiftNIO 或自实现升级握手）。
3. 附件下载（IMAP BODYSTRUCTURE + 分段 FETCH）。
4. Gmail OAuth PKCE。
