# 📚 MailAI 开发文档索引

## 🚀 快速导航

| 文档 | 用途 | 何时查看 |
|------|------|----------|
| [QUICK_START.md](QUICK_START.md) | ⭐ 快速恢复开发 | 每次开始开发时 |
| [CURRENT_STATUS.md](CURRENT_STATUS.md) | 📊 当前项目状态 | 了解最新进展 |
| [SUMMARY.md](SUMMARY.md) | 📝 本次会话摘要 | 快速了解上次做了什么 |
| [SESSION.md](SESSION.md) | 📚 完整开发历史 | 查看详细历史记录 |
| [INDEX.md](INDEX.md) | 📑 本文档 | 找到需要的文档 |

---

## 📖 文档说明

### QUICK_START.md
**作用**: 30秒内恢复开发上下文
**包含内容**:
- 快速开始步骤
- 常用命令
- 当前重点任务
- 快速诊断指南

**何时使用**: 每次唤醒开发时先看这个

---

### CURRENT_STATUS.md
**作用**: 项目当前状态的快照
**包含内容**:
- 最新完成的工作
- 应用功能状态表
- 关键技术点说明
- 下次开发优先级
- 测试信息和开发命令

**何时使用**: 需要了解项目当前状态时

---

### SUMMARY.md
**作用**: 第四十次会话的摘要
**包含内容**:
- 用户反馈的问题
- 完成的修复
- 代码变更统计
- 关键技术改进
- 下次计划

**何时使用**: 快速了解上次会话做了什么

---

### SESSION.md
**作用**: 完整的开发历史记录
**包含内容**:
- 从第1次到第40次会话的完整记录
- 每次修复的问题和改进
- 技术债务和已知问题
- 测试邮箱信息

**何时使用**: 需要查看详细历史时

**注意**: 文件很大（26815+ tokens），建议搜索而非完整阅读

---

## 🎯 使用场景

### 场景1: 刚唤醒，想快速开始
```bash
1. 阅读 QUICK_START.md
2. 查看 CURRENT_STATUS.md 中的"下次开发优先级"
3. 开始工作
```

### 场景2: 想了解上次做了什么
```bash
1. 阅读 SUMMARY.md
2. 如需详细信息，再查看 SESSION.md
```

### 场景3: 遇到问题需要诊断
```bash
1. 查看 QUICK_START.md 中的"快速诊断"
2. 查看相关代码
3. 查看 SESSION.md 中的历史修复记录
```

### 场景4: 需要编译和运行
```bash
1. 查看 QUICK_START.md 中的"常用命令"
2. 复制粘贴命令即可
```

---

## 🔍 快速搜索

### 在 SESSION.md 中搜索
```bash
# 搜索特定功能
grep -n "邮件正文" SESSION.md
grep -n "排序" SESSION.md
grep -n "IMAP" SESSION.md

# 搜索特定日期
grep -n "2026-04-09" SESSION.md

# 搜索修复记录
grep -n "修复\|Fix" SESSION.md
```

### 在代码中搜索
```bash
# 查找关键函数
cd ~/projects/MailAI
grep -rn "extractTextFromHTML" MailAI/
grep -rn "parseEmailBody" MailAI/

# 查找TODO
grep -rn "TODO\|FIXME" MailAI/

# 查找最近的修改
git log --oneline -10
```

---

## 📝 文档更新规则

### 每次会话结束时更新
1. **SESSION.md** - 追加新的会话记录
2. **MEMORY.md** - 更新记忆索引
3. **CURRENT_STATUS.md** - 更新当前状态
4. **SUMMARY.md** - 创建新的会话摘要
5. **QUICK_START.md** - 更新重点任务（如需要）
6. **INDEX.md** - 无需频繁更新

### 文档优先级
1. ⭐ **QUICK_START.md** - 最重要，每次都看
2. 📊 **CURRENT_STATUS.md** - 次重要，了解现状
3. 📝 **SUMMARY.md** - 参考，了解上次工作
4. 📚 **SESSION.md** - 查阅，详细信息
5. 📑 **INDEX.md** - 导航，找到文档

---

## 💡 使用技巧

### 技巧1: 快速跳转
```bash
# 创建别名（添加到 ~/.zshrc）
alias mailai='cd ~/projects/MailAI && vim QUICK_START.md'
alias mailai-status='cd ~/projects/MailAI && cat CURRENT_STATUS.md'
alias mailai-build='cd ~/projects/MailAI && xcodebuild -project MailAI.xcodeproj -scheme MailAI -configuration Debug -destination "platform=iOS Simulator,name=iPhone 17 Pro" build'
```

### 技巧2: 快速搜索
```bash
# 搜索所有文档
cd ~/projects/MailAI
grep -r "HTML内容提取" *.md
```

### 技巧3: 生成清单
```bash
# 查看所有待办任务
cd ~/projects/MailAI
grep -r "\[ \]" CURRENT_STATUS.md
```

---

## 📞 唤醒开发者

### 推荐方式
> "继续开发 MailAI，查看 QUICK_START.md"

### 其他方式
> "MailAI 状态报告"
> "继续修复 MailAI 问题"
> "MailAI 代码审查"

---

## 🎉 项目亮点

- ✅ 42个Swift文件，代码质量优秀
- ✅ 10个功能模块全部正常
- ✅ 50+个Bug已修复
- ✅ 完善的文档系统
- ✅ 支持多种邮箱服务商

---

**文档版本**: v1.0
**最后更新**: 2026-04-09
**维护者**: Claude Sonnet 4.6

---

**祝开发愉快！🚀**
