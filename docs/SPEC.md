# MailAI - 智能邮件管理 App 技术规格书

## 1. 项目概述

**项目名称**: MailAI
**Bundle Identifier**: com.mailai.app
**核心功能**: 基于大模型的智能邮件管理，支持待办提取、时间胶囊回顾、多语言翻译摘要
**目标用户**: 职场人士、AI/ML 学生
**最低 iOS 版本**: iOS 17.0
**技术栈**: SwiftUI + Core ML + Swift Data + Xcode

---

## 2. 功能模块

### 2.1 邮件管理核心

| 功能 | 描述 | 技术方案 |
|------|------|----------|
| 邮箱登录 | Gmail / IMAP 账户连接 | Google Sign-In + IMAP |
| 邮件列表 | 支持分类、搜索、排序 | SwiftUI + 本地缓存 |
| 邮件详情 | 完整邮件内容查看 | AttributedString 渲染 |
| 附件管理 | 附件预览、下载、OCR | Vision 框架 ✅ 已实现 |

### 2.2 AI 核心功能

#### 功能一：智能待办提取
- 扫描邮件正文，提取 action items（"需要你..."、"请在...之前完成"等模式）
- 自动创建系统待办事项（EventKit 集成）
- 支持一键添加日历提醒
- 待办列表独立视图，支持完成/删除

#### 功能二：邮件时间胶囊
- AI 自动归档/总结过去 7 天/30 天的邮件
- 生成每日/每周邮件摘要卡片
- 关键事件时间线展示
- 支持按主题聚类（会议、通知、个人等）

#### 功能三：多语言即时翻译 + 摘要
- 实时检测邮件语言
- 一键翻译为中文/英文
- AI 生成邮件摘要（中文）
- 支持长邮件分段摘要
- 翻译缓存，离线可查看

### 2.3 端侧 AI 架构

```
邮件数据 → 本地处理（不上云）
```

| 模块 | 技术方案 | 状态 |
|------|----------|------|
| 文本分类 | Core ML (DistilBERT 量化版) | ✅ 框架完成 |
| 语义搜索 | 本地向量数据库 | ✅ 已实现 |
| 翻译模型 | Core ML (NLLB 或 M2M-100 量化版) | ✅ 框架完成 |
| 摘要生成 | Core ML (T5-small 量化版) | ✅ 框架完成 |
| 待办提取 | 正则 + Core ML 命名实体识别 | ✅ 已实现 |

---

## 3. UI/UX 设计

### 3.1 整体风格
- **设计语言**: Apple Human Interface Guidelines
- **风格**: 简洁、现代、商务
- **配色**:
  - 主色: #007AFF (iOS 蓝)
  - 强调色: #34C759 (待办绿)
  - 摘要色: #FF9500 (时间胶囊橙)
  - 翻译色: #AF52DE (翻译紫)
  - 背景: System Background

### 3.2 底部导航栏

```
┌─────────┬─────────┬─────────┬─────────┬─────────┐
│  邮件   │  待办   │  时间   │  翻译   │  设置   │
│  邮箱   │  提取   │  胶囊   │  摘要   │         │
└─────────┴─────────┴─────────┴─────────┴─────────┘
```

### 3.3 主要页面

1. **邮件列表页** (MailboxView)
   - 收件箱/星标/已发送/草稿 分tab
   - 搜索栏
   - 滑动快捷操作（标记已读/星标/归档）

2. **邮件详情页** (EmailDetailView)
   - 发件人头像 + 姓名
   - 主题 + 时间
   - AI 操作栏：[提取待办] [摘要] [翻译]
   - 正文 + 附件

3. **待办列表页** (TodoListView)
   - 按来源邮件分组
   - 完成状态切换
   - 关联日历事件

4. **时间胶囊页** (TimeCapsuleView)
   - 日期选择器（7天/30天/自定义）
   - AI 摘要卡片列表
   - 关键事件时间线

5. **翻译摘要页** (TranslationView)
   - 原文 + 译文对照
   - AI 摘要框
   - 一键复制/分享

---

## 4. 技术架构

### 4.1 项目结构

```
MailAI/
├── App/
│   └── MailAIApp.swift
├── Features/
│   ├── Mail/
│   │   ├── Views/
│   │   ├── ViewModels/
│   │   └── Services/
│   ├── Todo/
│   ├── TimeCapsule/
│   ├── Translation/
│   └── Settings/
├── Core/
│   ├── AI/
│   │   ├── MLModels/
│   │   ├── AIService.swift
│   │   ├── OCRService.swift      # OCR 文字识别
│   │   ├── TextClassifier.swift
│   │   ├── Summarizer.swift
│   │   ├── Translator.swift
│   │   └── TodoExtractor.swift
│   ├── Database/
│   │   └── MailDatabase.swift
│   ├── Network/
│   │   └── EmailService.swift
│   └── Reminder/
│       └── ReminderService.swift
├── Shared/
│   ├── Models/
│   ├── Extensions/
│   └── Components/
└── Resources/
    ├── Assets.xcassets
    └── Localizable.strings
```

### 4.2 依赖管理

| 依赖 | 用途 | 管理方式 |
|------|------|----------|
| Swift Data | 本地数据持久化 | 内置框架 |
| GoogleSignIn | Gmail 登录 | SPM |
| Charts | 数据可视化 | 内置框架 |
| EventKit | 日历集成 | 内置框架 |
| Vision | OCR | 内置框架 |
| Core ML | 端侧 AI | 内置框架 |

### 4.3 AI 模型集成策略

Phase 1: 使用云端 API (OpenAI/Anthropic) 快速验证
Phase 2: 逐步替换为 Core ML 端侧模型

---

## 5. 开发计划

| 阶段 | 内容 | 优先级 |
|------|------|--------|
| Phase 1 | 项目初始化 + 邮件列表 UI + Gmail 登录 | P0 |
| Phase 2 | 邮件详情页 + AI 操作栏 | P0 |
| Phase 3 | 待办提取功能 | P1 |
| Phase 4 | 邮件摘要功能 | P1 |
| Phase 5 | 翻译功能 | P1 |
| Phase 6 | 时间胶囊功能 | P2 |
| Phase 7 | Core ML 模型集成（端侧 AI） | P2 |

---

## 6. 面试亮点设计

在代码中刻意设计以下"面试话题点"：

1. **端侧 AI 架构**: 邮件数据如何做到不上云
2. **模型量化压缩**: T5/DistilBERT 量化方案
3. **RAG 架构**: 本地向量检索增强
4. **性能优化**: 异步处理 + 缓存策略
5. **隐私优先**: 本地处理的安全设计
6. **Event-Driven**: SwiftUI + Combine 数据流

---

*最后更新: 2026-03-25*
