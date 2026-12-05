<p align="center"><img src="flutter/assets/orionekox.png" width="72" height="72" alt="OrionekoX logo"></p>
<h1 align="center">OrionekoX</h1>
<p align="center"><strong>A local-first agent workspace across devices</strong></p>
<p align="center">Connect your model API or an installed CLI to start conversations, run terminal tasks, and organize files on Android, Windows, and Linux.</p>
<p align="center"><strong><a href="#download">Download</a></strong> · <a href="docs/getting-started.md">Getting started</a> · <a href="README.md">简体中文</a></p>

![OrionekoX desktop with a weekend reading conversation beside a checklist in the browser](docs/media/orionekox-desktop.webp)

## Download

[Android 5.1.5 / Desktop 1.3.5](https://github.com/BlanCatOra/OrionekoX/releases/tag/v5.1.5) · [Changelog](CHANGELOG.md)

| Platform | Installer or archive |
| --- | --- |
| Android | [ARM64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-5.1.5-arm64-v8a.apk) · [ARM64 + x86_64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-5.1.5-arm64-v8a_x86_64.apk) |
| Windows 11 | [x64 ZIP](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-Desktop-1.3.5-windows-x64.zip) · [ARM64 ZIP](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-Desktop-1.3.5-windows-arm64.zip) |
| Linux | [x86_64 tar.gz](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-Desktop-1.3.5-linux-x86_64.tar.gz) · [ARM64 tar.gz](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.5/OrionekoX-Desktop-1.3.5-linux-arm64.tar.gz) |

**We recommend against installing any previous version older than the latest release.**

> Built-in community prompt frameworks and indexes under "Network Resources" retain original author and repository attribution; copyright remains with their respective authors. If any author or rights holder wishes to update attribution or request removal, please open an issue in this repository.

On Windows, extract the entire archive and open `orionekox.exe`. Install PowerShell 7 to use the terminal. On Linux, extract the archive and run `./orionekox`, or run `./install-desktop.sh` to add it to the application menu. [Desktop setup](docs/desktop.md)

## Connect your models and CLIs

- **Model APIs.** Set a base URL and key in Provider settings, test the connection, and choose a model. OrionekoX supports OpenAI Responses, Chat Completions, Anthropic Messages, and Gemini, with per-model input capabilities, reasoning effort, and output limits. [First-time setup](docs/getting-started.md#3-连接模型)
- **CLI agents.** Use Codex, Claude Code, OpenCode, or another supported CLI on your computer, in Ubuntu on Android, or on a paired host. Follow replies and tool events in the conversation. [CLI and device setup](docs/HARNESS.md)
- **Agent profiles.** Give each agent its own prompt modules, skills, and MCP access. Handle tool requests, questionnaires, and published files in the conversation. Open the agent's Today view to see its current activity. [Prompt modules](docs/prompt-profiles.md) · [MCP](docs/MCP.md) · [Assessments](docs/assessments.md)

### Start in the terminal and continue on your phone

Run `ox` in a project directory to choose an installed CLI and model. The terminal and desktop app share the same project Host. [Register the ox command](docs/desktop.md#从项目目录运行-ox)

Run `ox route set reading --backend codex --default` to save a route named `reading` with Codex and make it the project default. [Manage project routes](docs/desktop.md#项目路由)

![The project terminal adds the reading route and marks it as the default](docs/media/orionekox-cli-route.gif)

Enable sharing on the computer and pair your phone, then open the remote sessions list on Android to continue the desktop conversation. [Continue on your phone](docs/HARNESS.md#从电脑开始在手机继续)

## Conversations, browser, and files

- **Browse and run commands.** Open a browser beside the desktop conversation. Share a page or selected application window with the agent, and take over when needed. The built-in terminal keeps each session's scrollback. [Desktop browser and window sharing](docs/desktop.md)
- **Find and edit files.** Preview and edit documents in the workspace or open a matching passage from search. Search covers document text, text in images, audio transcripts, video subtitles, and archived files. [File search](docs/getting-started.md#找工作区文件)
- **Memories and backups.** Find and edit local Markdown memories, follow their sources, or save conversations as Markdown or JSON. [Memory](docs/memory.md) · [Migration and backups](docs/getting-started.md#从备份迁入)

## Conversations and Companion on Android

Read replies, quote messages, and send attachments from your phone. You can also set Ox as the Android system assistant and choose how its agent handles approvals for system actions. The Apps page includes a calendar, countdowns, to-dos, and Companion. Adjust the wallpaper, type, and colors in Appearance. [Android voice assistant](docs/VOICE.md) · [Secondary display](docs/phone-display.md)

<p align="center">
  <img src="docs/media/orionekox-android.webp" width="264" alt="An Android conversation with a reading plan and the message composer">
  <img src="docs/media/orionekox-companion.webp" width="264" alt="The Android full-screen Companion with an orange cat">
</p>

## Project

[Build from source](docs/DEVELOPMENT.md) · [Releases and checksums](docs/RELEASING.md) · [Report an issue](https://github.com/BlanCatOra/OrionekoX/issues)

OrionekoX is licensed under AGPL-3.0-or-later. Conversations, settings, and memories are stored on your device. The model provider or Host you configure receives the selected inputs and context when you send a request. [License](LICENSE) · [Third-party notices](NOTICE)
