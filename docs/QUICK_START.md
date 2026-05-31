# 🚀 MailAI 快速恢复开发指南

## ⚡ 快速开始（30秒内恢复）

### 第一步：查看当前状态
```bash
cd ~/projects/MailAI
cat CURRENT_STATUS.md
```

### 第二步：了解上次做了什么
```bash
cat SUMMARY.md
```

### 第三步：继续开发
根据 CURRENT_STATUS.md 中的"下次开发优先级"开始工作

---

## 📂 关键文件位置

```
~/projects/MailAI/
├── CURRENT_STATUS.md     # ⭐ 当前状态（必读）
├── SUMMARY.md            # 📝 本次会话摘要
├── SESSION.md            # 📚 完整开发历史
├── MailAI.xcodeproj      # Xcode项目文件
├── MailAI/
│   ├── Core/Network/
│   │   ├── IMAPEmailService.swift      # IMAP核心（刚修复）
│   │   └── SMTPEmailService.swift      # SMTP核心
│   ├── Features/Mail/Views/
│   │   ├── MailboxView.swift           # 邮件列表（刚优化）
│   │   └── EmailDetailView.swift       # 邮件详情
│   └── App/
│       └── MainTabView.swift           # 主界面
```

---

## 🛠️ 常用命令

### 编译和运行
```bash
# 编译
xcodebuild -project MailAI.xcodeproj -scheme MailAI \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  build

# 快速安装并启动
xcrun simctl install booted \
  ~/Library/Developer/Xcode/DerivedData/MailAI-*/Build/Products/Debug-iphonesimulator/MailAI.app && \
xcrun simctl launch booted com.mailai.app

# 查看日志
xcrun simctl spawn booted log stream \
  --predicate 'process == "MailAI"' \
  --level debug
```

### 代码审查
```bash
# 查找 TODO/FIXME
grep -r "TODO\|FIXME\|BUG\|HACK" MailAI/

# 查看编译警告
xcodebuild -project MailAI.xcodeproj -scheme MailAI build 2>&1 | grep "warning:"

# 查看关键函数
grep -n "func.*HTML\|func.*parseBody" MailAI/Core/Network/IMAPEmailService.swift
```

---

## 🎯 当前重点任务

### P0 - 高优先级
- [ ] 在模拟器中实际测试邮件收发
- [ ] 验证HTML邮件正文是否正确显示
- [ ] 测试中文编码邮件
- [ ] 验证邮件列表排序（最新在最上）
- [ ] 调查"掉线"问题

### P1 - 中优先级
- [ ] AI智能分类测试
- [ ] 待办提取效果测试
- [ ] 语义搜索准确性测试

### P2 - 低优先级
- [ ] UI/UX优化
- [ ] 性能优化
- [ ] Swift 6并发重构

---

## 🔍 快速诊断

### 邮件正文乱码？
检查位置：`IMAPEmailService.swift` 的 `extractTextFromHTML()` 函数

### 邮件排序错误？
检查位置：`MailboxView.swift` 的 `filteredEmails` 计算属性

### SMTP连接失败？
**正常现象**：后台连接失败不影响IMAP登录

### AI任务取消？
**正常现象**：页面切换时的清理操作

---

## 💡 开发提示

### 修改代码后
1. 先编译检查：`xcodebuild ... build`
2. 确认 BUILD SUCCEEDED
3. 再安装到模拟器测试

### 添加新功能
1. 先更新任务列表（TaskCreate）
2. 实现功能
3. 编译测试
4. 标记完成（TaskUpdate）

### 遇到问题
1. 查看日志：`log stream --predicate 'process == "MailAI"'`
2. 检查相关代码
3. 使用 Grep 工具搜索

---

## 📊 项目统计

- **Swift 文件**: 42 个
- **测试文件**: 4 个
- **支持邮箱**: QQ、163、Outlook、iCloud、Yahoo、Gmail
- **已修复Bug**: 50+ 个
- **功能模块**: 10 个

---

## 🎓 技术栈

- **语言**: Swift 5.x
- **框架**: SwiftUI + SwiftData
- **AI**: Core ML + 本地模型
- **网络**: IMAP/SMTP
- **最低版本**: iOS 17.0

---

## 📞 下次唤醒模板

### 模板1：继续开发
> "继续开发 MailAI，查看 CURRENT_STATUS.md"

### 模板2：修复问题
> "MailAI 出现了 [具体问题]，请帮我修复"

### 模板3：功能测试
> "请对 MailAI 进行功能测试，生成测试报告"

### 模板4：代码审查
> "请审查 MailAI 的 [具体模块] 代码"

---

## 🎉 最近完成

✅ 邮件正文乱码修复（HTML内容提取）
✅ 邮件列表排序优化（最新在最上）
✅ 编译警告清理（10个）
✅ 代码质量提升

**最后更新**: 2026-04-09
**会话次数**: 40次
**项目状态**: 🟢 健康

---

**祝开发顺利！🚀**
