# OrionekoX

[简体中文](README.md)

OrionekoX is a local-first Android AI agent client with a Java-based OxUI interface, conversations, tools, memory, workspaces and a container terminal.

## Features

- Multiple agents with configurable profiles, models, tools and conversations.
- Model provider and external Harness connections with text, reasoning and tool events.
- Local memory, attachments, documents and per-agent workspaces.
- MCP tools, Skills and workflows.
- Multiple terminal sessions and an OxLinux/PRoot container.
- Wallpaper, material, typography and message appearance settings.
- Android integrations for files, notifications, media and accessibility.

## Download

Packages and version notes are available in [Releases](https://github.com/BlanCatOra/OrionekoX/releases).

## Build

Requires JDK 17, Android SDK 36, NDK 27.2.12479018 and CMake 3.22.1.

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
./gradlew :TMessagesProj_AppStandalone:assembleAfatDebug
```

See [development documentation](docs/DEVELOPMENT.md) for build variants, signing and tests.

## Documentation

- [Debug packages](docs/debug-build.md)
- [Operit import](docs/operit-import.md)
- [Version history](CHANGELOG.md)
- [Development entry](AGENTS.md)

## License

Licensed under [AGPL-3.0-or-later](LICENSE). Third-party attribution and license information are available in [NOTICE](NOTICE) and [Licensing](docs/LICENSING.md).
