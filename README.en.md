# OrionekoX

[简体中文](README.md) · [Download](https://github.com/BlanCatOra/OrionekoX/releases/latest) · [Changelog](CHANGELOG.md)

OrionekoX is a local-first AI agent app for Android. Connect your own model service, chat with agents, keep notes and files on your device, and switch to a terminal when you need it.

## Get started

1. Download the release APK ending in `arm64-v8a.apk` for most Android phones. Use the dual-architecture package for an x86_64 emulator. [Latest release](https://github.com/BlanCatOra/OrionekoX/releases/latest)
2. Open **Provider**, enter your endpoint and API key, then select a model. OrionekoX supports OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, and Gemini.
3. Start a chat. Attach an image or file, inspect tool calls, or open the terminal.

## What you can do

- **Work with agents.** Configure a model, prompts, and a workspace for each agent, or [import one from a character card](docs/character-cards.md). Inspect tool calls, quote messages, and save a conversation or selected messages as Markdown or JSON.
- **Keep your records on-device.** Conversations, settings, and memories are stored locally. Memories use Markdown and can be searched in the app. Model requests go to your configured provider, and tools may contact services you connect.
- **Use a terminal and tools.** Open multiple local PTY sessions, configure keyboard shortcuts, [connect MCP servers](docs/MCP.md), and pair devices over your local network.
- **Make the workspace yours.** Adjust themes, wallpapers, and text size, and add a calendar, countdown, to-do list, or note to the apps desk. You can also bind a desktop pet to an API-backed agent. Turn on interaction sharing to see the agent’s replies in a dedicated conversation.

## Documentation

[Connect a CLI agent](docs/HARNESS.md) · [Review memories](docs/memory.md) · [Build from source](docs/DEVELOPMENT.md) · [Debug packages](docs/debug-build.md) · [Releasing](docs/RELEASING.md) (Chinese)

OrionekoX is licensed under [AGPL-3.0-or-later](LICENSE). See [NOTICE](NOTICE) and [Licensing](docs/LICENSING.md) for third-party components.
