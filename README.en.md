<div align="center">

<img src="MailAI/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024@1x.png" width="120" alt="MailAI App Icon" />

# 📬 MailAI

**An LLM-powered intelligent email client for iOS 17+**

Send & receive mail over IMAP/SMTP, and let an LLM handle _smart to-do extraction · email summaries · multi-language translation · time-capsule recaps · semantic search_.

[![CI](https://github.com/xiaweiyi713/MailAI/actions/workflows/ci.yml/badge.svg)](https://github.com/xiaweiyi713/MailAI/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-1575F9)
![Xcode](https://img.shields.io/badge/Xcode-15%2B-147EFB)
![License](https://img.shields.io/badge/license-MIT-green)

**English** · [简体中文](README.md)

</div>

---

## 📑 Table of Contents

- [Highlights](#-highlights)
- [Features](#-features)
- [Multi-LLM Support](#-multi-llm-support)
- [Tech Stack](#-tech-stack)
- [Project Structure](#-project-structure)
- [Build & Run](#-build--run)
- [Privacy](#-privacy)
- [Testing](#-testing)
- [License](#-license)

## 💡 Highlights

- **Pluggable multi-LLM architecture** — OpenAI / Anthropic / a local rule engine all plug in behind a unified `Provider` abstraction. Switch in one place, reuse everywhere.
- **Hand-rolled IMAP/SMTP client** — the TLS/STARTTLS protocol stack is implemented directly on `Network.framework`, with no third-party mail library; concurrent callbacks are handled by a thread-safe continuation guard.
- **Privacy-first, on-device AI** — classification, semantic retrieval and attachment OCR run locally by default; email data stays on device, and text is only sent to a cloud provider when the user explicitly opts in.
- **Zero compiler warnings + unit-test coverage** — passes Swift 6 concurrency checks; core models and parsing logic are covered by tests.

## ✨ Features

| Module | Description |
|--------|-------------|
| 📥 **Mail send/receive** | Native IMAP/SMTP built on `Network.framework`; supports QQ, 163, iCloud, Outlook, Yahoo and more via app-password login |
| ✅ **Smart to-do extraction** | LLM + rule engine scans email bodies for action items and writes them into system calendar reminders (EventKit) |
| 📝 **Email summaries** | Generates summaries and key points via an LLM, automatically chunking long emails |
| 🌐 **Multi-language translation** | Auto-detects language, one-tap translation, results cached locally for offline viewing |
| ⏳ **Time capsule** | Auto-summarizes the past 7 / 30 days into recap cards and a key-event timeline |
| 🔎 **Semantic search** | Local vector store + embedding retrieval — search by meaning, not just keywords |
| 🏷️ **Smart classification** | Customizable rules (combine sender / subject / body / domain conditions) |
| 🖼️ **Attachment OCR** | Recognizes text in image attachments via the Vision framework |
| 🧩 **Home-screen widget** | A WidgetKit widget showing an unread overview |
| 🌙 **Dark mode / themes** | Built-in light/dark themes and multiple color palettes |

## 🤖 Multi-LLM Support

AI capabilities are wired through a single `Provider` abstraction and switchable in **Settings**:

| Provider | Used for | Configuration |
|----------|----------|---------------|
| **OpenAI** | Summary / to-do / translation | API key + model name (default `gpt-4.1-mini`), calls the `/v1/responses` endpoint |
| **Anthropic** | Summary / to-do / translation | API key |
| **Local** | Offline rule engine + on-device processing, no key required | None |

> 🔐 All secrets (mail app-passwords, API keys, OAuth tokens) are stored in the **iOS Keychain** (see `Core/Security/SecureStore.swift`) — never written in plaintext, never uploaded to a server.

## 🛠️ Tech Stack

- **UI**: SwiftUI + WidgetKit
- **Persistence**: SwiftData (`@Model`)
- **Networking**: `Network.framework` (custom IMAP / SMTP client, TLS / STARTTLS)
- **On-device AI**: Core ML, Vision (OCR), local vector retrieval
- **System integration**: EventKit (calendar), UserNotifications (push), Keychain (secrets)
- **Project management**: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (declarative project generation from `project.yml`)

## 📂 Project Structure

```
MailAI/
├── App/                    # App entry, root view, navigation, global state
├── Core/
│   ├── AI/                 # LLM client, summary/translation/classification/embedding/vector store/OCR
│   ├── Network/            # IMAP / SMTP / Gmail auth / EmailService
│   ├── Notification/       # New-mail notifications
│   ├── Reminder/           # EventKit calendar reminders
│   └── Security/           # Keychain wrapper SecureStore
├── Features/
│   ├── Mail/               # Mail list, detail, compose, login, semantic search
│   ├── Todo/               # To-do list and service
│   ├── TimeCapsule/        # Time capsule
│   ├── Translation/        # Translation list
│   └── Settings/           # Settings, classification rules, model management, themes, widget
├── Shared/                 # Data models, extensions, shared components, theme
└── Resources/              # Assets, Info.plist, entitlements

MailAIWidgets/              # Home-screen widget extension
MailAITests/                # Unit tests
docs/                       # Spec and development notes
```

## 🚀 Build & Run

### Requirements

- macOS + Xcode 15 or later (verified on Xcode 26 / iOS 17 simulator)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

### Steps

```bash
# 1. Generate the Xcode project (project.yml → MailAI.xcodeproj)
xcodegen generate

# 2. Open in Xcode
open MailAI.xcodeproj

# …or build for a simulator from the command line
xcodebuild -project MailAI.xcodeproj -scheme MailAI \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  build
```

### First launch

1. Launch the app and pick a mail provider (e.g. QQ Mail).
2. Enter your email address and **app-password** (not your login password — generate it after enabling IMAP/SMTP in your mailbox's web settings).
3. For AI features, go to **Settings → AI Service**, choose a provider and enter the matching API key.

## 🔒 Privacy

- Email data is processed locally; on-device AI (classification / vector retrieval / OCR) does not leave the device by default.
- Email text is only sent to a cloud provider (OpenAI / Anthropic) when the user actively selects that provider and supplies a key, for summary/translation.
- All credentials are encrypted in the Keychain.

## 🧪 Testing

```bash
xcodebuild test -project MailAI.xcodeproj -scheme MailAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Unit tests cover data models, IMAP parsing, the translation service, the AI service and more (see `MailAITests/`).

## 📄 License

Released under the [MIT License](LICENSE).

---

<div align="center">
<sub>Built with ❤️ and SwiftUI</sub>
</div>
