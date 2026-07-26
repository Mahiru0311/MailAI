<div align="center">

<img src="MailAI/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024@1x.png" width="120" alt="MailAI App Icon" />

# 📬 MailAI

**接入大模型的智能邮件管理 App（iOS 17+）**

支持 IMAP/SMTP 收发邮件，并用 LLM 完成 _智能待办提取 · 邮件摘要 · 多语言翻译 · 时间胶囊回顾 · 语义搜索_。

[![CI](https://github.com/xiaweiyi713/MailAI/actions/workflows/ci.yml/badge.svg)](https://github.com/xiaweiyi713/MailAI/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-1575F9)
![Xcode](https://img.shields.io/badge/Xcode-15%2B-147EFB)
![License](https://img.shields.io/badge/license-MIT-green)

[English](README.en.md) · **简体中文**

</div>

---

## 📑 目录

- [项目亮点](#-项目亮点)
- [功能特性](#-功能特性)
- [多 LLM 接入](#-多-llm-接入)
- [技术栈](#-技术栈)
- [项目结构](#-项目结构)
- [构建与运行](#-构建与运行)
- [隐私设计](#-隐私设计)
- [测试](#-测试)
- [许可证](#-许可证)

## 💡 项目亮点

- **自研 IMAP/SMTP 客户端** —— 直接基于 `Network.framework` 实现隐式 TLS 协议栈（465/993 端口），无第三方邮件库依赖；字节级响应解析支持 IMAP literal 与 GB18030/GBK 等中文编码，命令严格串行化。
- **LLM 可插拔** —— OpenAI（`/v1/responses`）与本地规则引擎双通道：配置 API Key 走大模型，未配置时摘要/待办走本地算法，翻译等强 AI 功能明确提示需要 Key，不做假降级。
- **隐私优先** —— 智能分类、本地检索、附件 OCR 在设备本地完成；仅在用户主动配置 OpenAI Key 后，摘要/翻译等功能才会把邮件文本发送至 OpenAI。
- **单元测试直测生产代码** —— IMAP 解析、RFC 2047 主题解码、Quoted-Printable/GB 系编码、modified UTF-7 文件夹名等核心逻辑均有针对生产实现的测试。

## ✨ 功能特性

| 模块 | 说明 |
|------|------|
| 📥 **邮件收发** | 原生 IMAP/SMTP 实现（基于 `Network.framework`），支持 QQ、163、iCloud、Outlook、Yahoo 等邮箱，授权码登录 |
| ✅ **智能待办提取** | LLM + 规则引擎扫描邮件正文，提取 action items，一键写入系统日历提醒（EventKit） |
| 📝 **邮件摘要** | 调用大模型生成中文摘要与关键要点，长邮件自动分段 |
| 🌐 **多语言翻译** | 自动检测语言（NaturalLanguage），配置 OpenAI Key 后一键翻译，结果本地缓存 |
| ⏳ **时间胶囊** | 自动归纳过去 7 / 30 天邮件，生成摘要卡片与关键事件时间线 |
| 🔎 **智能搜索** | 本地打分检索（词项 + 中文 bigram 加权），支持中文；配置模型后可用嵌入检索 |
| 🏷️ **智能分类** | 可自定义分类规则（发件人 / 主题 / 正文 / 域名等条件组合） |
| 🖼️ **附件 OCR** | 基于 Vision 框架识别图片附件中的文字 |
| 🧩 **桌面小组件** | WidgetKit 小组件展示未读概览 |
| 🌙 **深色模式 / 主题** | 内置明暗主题与多套配色 |

## 🤖 多 LLM 接入

AI 能力通过统一的 Provider 抽象接入，可在「设置」中切换：

| Provider | 用途 | 配置项 |
|----------|------|--------|
| **OpenAI** | 摘要 / 待办 / 翻译 / 智能回复 | API Key + 模型名（默认 `gpt-4.1-mini`），调用 `/v1/responses` 接口 |
| **本地 (local)** | 离线规则引擎 + 端侧处理（摘要/待办/分类；翻译需 OpenAI） | 无 |

> 🔐 所有密钥（邮箱授权码、API Key、OAuth Token）均存储于 **iOS Keychain**（见 `Core/Security/SecureStore.swift`），不写入明文、不上传服务器。

## 🛠️ 技术栈

- **UI**：SwiftUI + WidgetKit
- **数据持久化**：SwiftData（`@Model`）
- **网络**：`Network.framework`（自研 IMAP / SMTP 客户端，隐式 TLS；993/465 端口）
- **端侧 AI**：Core ML、Vision（OCR）、本地向量检索
- **系统集成**：EventKit（日历）、UserNotifications（推送）、Keychain（密钥）
- **工程管理**：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`project.yml` 声明式生成工程）

## 📂 项目结构

```
MailAI/
├── App/                    # 应用入口、根视图、导航、全局状态
├── Core/
│   ├── AI/                 # LLM 客户端、摘要/翻译/分类/嵌入/向量库/OCR
│   ├── Network/            # IMAP / SMTP / Gmail 认证 / EmailService
│   ├── Notification/       # 新邮件通知
│   ├── Reminder/           # EventKit 日历提醒
│   └── Security/           # Keychain 封装 SecureStore
├── Features/
│   ├── Mail/               # 邮件列表、详情、撰写、登录、智能搜索
│   ├── Todo/               # 待办列表与服务
│   ├── TimeCapsule/        # 时间胶囊
│   ├── Translation/        # 翻译列表
│   └── Settings/           # 设置、分类规则、主题、小组件
├── Shared/                 # 数据模型、扩展、通用组件、主题
└── Resources/              # Assets、Info.plist、entitlements

MailAIWidgets/              # 桌面小组件扩展
MailAITests/                # 单元测试
docs/                       # 设计规格书与开发记录
```

## 🚀 构建与运行

### 环境要求

- macOS + Xcode 15 及以上（已在 Xcode 26 / iOS 17 模拟器验证）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`

### 步骤

```bash
# 1. 生成 Xcode 工程（project.yml → MailAI.xcodeproj）
xcodegen generate

# 2. 用 Xcode 打开
open MailAI.xcodeproj

# 或命令行编译到模拟器
xcodebuild -project MailAI.xcodeproj -scheme MailAI \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  build
```

### 首次使用

1. 启动 App，选择邮箱服务商（如 QQ 邮箱）。
2. 输入邮箱地址与 **授权码**（注意：不是登录密码，需在邮箱网页端开启 IMAP/SMTP 服务后生成）。
3. 如需 AI 能力，进入「设置 → AI 服务」，选择 Provider 并填入对应 API Key。

> 💡 各邮箱授权码的获取方式见 [`docs/TEST_GUIDE.md`](docs/TEST_GUIDE.md)。

## 🔒 隐私设计

- 邮件数据在本地处理，端侧 AI（分类 / 向量检索 / OCR）默认不出设备。
- 仅当用户主动选择 OpenAI 并填写 Key 时，相关邮件文本才会发送至对应服务用于摘要/翻译。
- 所有凭据通过 Keychain 加密存储。

## 🧪 测试

```bash
xcodebuild test -project MailAI.xcodeproj -scheme MailAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

单元测试覆盖数据模型、IMAP 解析、翻译服务、AI 服务等（见 `MailAITests/`）。

## 📄 许可证

本项目基于 [MIT License](LICENSE) 开源。

---

<div align="center">
<sub>用 ❤️ 与 SwiftUI 构建</sub>
</div>
