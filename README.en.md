# OrionekoX

[简体中文](README.md)

OrionekoX is a local-first Android AI agent client built with a Flutter front end, native C++ PTY terminal components, and Java system service modules. It provides conversations, tool execution, layered local memory, per-agent workspaces, and a local terminal.

## Features

- **Multi-provider and multi-protocol support**: OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, Google Gemini, and compatible endpoints, with live `/models` probing and protocol parameter guards.
- **Agents and modular personas**: Multiple agents with toggleable system prompt modules, live `OX.md` capability manifests, custom avatars, and per-agent defaults.
- **Conversations and context governance**: Streaming output, reasoning panels, tool call timelines, multimodal image and file attachments, slash commands, quoted replies, branch comparison, global search, Markdown export, and structured context compaction.
- **Layered memory and workspaces**: Local `L0–L3` memory backed by Markdown sources and rebuildable SQLite FTS5 indexes, plus per-agent file workspaces.
- **Tools, MCP, and local terminal**: Built-in tools, MCP and skills management, multi-session native PTY terminal with bidirectional reflow, customizable shortcut bars, and encrypted credential fill.
- **Apps desk and device pairing**: Calendar, countdown/anniversary, todo, note, weather, and custom desk widgets; 6-digit LAN pairing, wireless debugging, and Shizuku channel management.
- **Themes and appearance**: Paper Ink (light and dark), Obsidian Glass, Terminal Mono, and Orrery Astral themes with system and offline sunrise/sunset switching, global wallpapers, typography scaling, and motion controls.

## Download

Packages and release notes are available in [Releases](https://github.com/BlanCatOra/OrionekoX/releases). Debug and release builds use distinct package names and can be installed side by side; see [Debug packages](docs/debug-build.md).

## Build

Requires Flutter 3.50.0 (Dart 3.14.0), JDK 17, Android SDK 36, NDK 27.2.12479018, and CMake 3.22.1.

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
cd flutter
flutter build apk --debug --target-platform android-arm64
```

See [Development](docs/DEVELOPMENT.md) and [Releasing](docs/RELEASING.md) for full build, signing, test, and release instructions.

## Documentation

- [Development](docs/DEVELOPMENT.md)
- [Releasing](docs/RELEASING.md)
- [Debug packages](docs/debug-build.md)
- [Operit import](docs/operit-import.md)
- [Version history](CHANGELOG.md)
- [Development entry](AGENTS.md)

## License

Licensed under [AGPL-3.0-or-later](LICENSE). Third-party attribution and license details are available in [NOTICE](NOTICE) and [Licensing](docs/LICENSING.md).
