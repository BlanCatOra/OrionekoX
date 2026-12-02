<p align="center"><img src="flutter/assets/orionekox.png" width="76" height="76" alt="OrionekoX"></p>
<h1 align="center">OrionekoX</h1>
<p align="center">A local-first agent app for conversations, terminals, and files.</p>
<p align="center"><a href="https://github.com/BlanCatOra/OrionekoX/releases/tag/v5.1.0">Android 5.1.0</a> · <a href="https://github.com/BlanCatOra/OrionekoX/releases/tag/desktop-v0.9.0">Desktop 0.9.0</a> · <a href="README.md">简体中文</a></p>

![OrionekoX desktop showing a conversation next to the browser](docs/media/orionekox-desktop.webp)

## Download

| Platform | Release files |
| --- | --- |
| Android | [ARM64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.0/OrionekoX-5.1.0-arm64-v8a.apk) · [ARM64 + x86_64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.0/OrionekoX-5.1.0-arm64-v8a_x86_64.apk) |
| Windows 11 | [x64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-windows-x64.zip) · [ARM64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-windows-arm64.zip) |
| Linux | [x86_64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-linux-x86_64.tar.gz) · [ARM64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-linux-arm64.tar.gz) |

Run `ox` in a project directory to start or resume a CLI conversation. [Register the command](docs/desktop.md#从项目目录运行-ox)

**Use Android 5.1.0 or later. We recommend against installing any version older than 5.1.0.**

On Windows, extract the entire archive and open `orionekox.exe`. Install PowerShell 7 to use the terminal. On Linux, run `./orionekox` after extracting the archive, or run `./install-desktop.sh` to add it to the application menu. [Desktop setup](docs/desktop.md) · [Changelog](CHANGELOG.md)

## Connect your models and tools

- **Model APIs.** Add a base URL and key, then test the connection to discover models. Configure input capabilities, reasoning effort, and output limits for each model. Supports OpenAI Responses, Chat Completions, Anthropic Messages, and Gemini. [Getting started](docs/getting-started.md)
- **CLI agents.** Connect Codex, Claude Code, OpenCode, and other supported CLIs running on your computer, an Android Ubuntu container, or a paired host. Follow streamed replies and tool events in the chat. A paired phone can continue an existing desktop CLI conversation. [CLI and device setup](docs/HARNESS.md)
- **Agent profiles.** Give agents their own prompt modules, tools, skills, and MCP access. Respond to tool requests, answer questionnaires, and open documents shared by the agent inside the conversation. [Prompt modules](docs/prompt-profiles.md) · [MCP setup](docs/MCP.md)

## Read and work in one place

Open a browser beside the desktop chat. Share a page or a selected application window with the agent, and take over when you need to. The terminal keeps each session's scrollback. [Desktop browser and window sharing](docs/desktop.md)

Search document text, text detected in images, audio transcripts, subtitles, and archived files. Open a matching passage in the workspace or use the timeline to review local Markdown memories and their sources. [File search](docs/getting-started.md#找工作区文件) · [Memory](docs/memory.md)

On Android, set Ox as the system assistant and choose approval rules for the agent's system actions. The Apps page has a calendar, countdowns, to-dos, and a full-screen companion. Adjust the wallpaper, type, and colors from Appearance. [Android voice assistant](docs/VOICE.md) · [Secondary display](docs/phone-display.md)

<p align="center"><img src="docs/media/orionekox-android.webp" width="265" alt="Chat and message composer on Android">&nbsp;&nbsp;&nbsp;<img src="docs/media/orionekox-companion.webp" width="265" alt="Full-screen companion on Android"></p>

## Project

[Build from source](docs/DEVELOPMENT.md) · [Releases and checksums](docs/RELEASING.md) · [Report an issue](https://github.com/BlanCatOra/OrionekoX/issues)

OrionekoX is licensed under AGPL-3.0-or-later. Conversations, settings, and memories are stored on your device. The model provider or host you configure receives the selected inputs and context when you send a request. [License](LICENSE) · [Third-party notices](NOTICE)
