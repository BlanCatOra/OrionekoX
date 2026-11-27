# OrionekoX

[简体中文](README.md) · [Download](https://github.com/BlanCatOra/OrionekoX/releases/latest) · [Changelog](CHANGELOG.md)

OrionekoX is a local-first AI agent app for Android. Use your model provider or chat with a CLI running on your computer or in Ubuntu on your phone. Manage conversations, files, and memories on your device.

## Get started

These steps describe the current source build. For changes in published APKs, see the [changelog](CHANGELOG.md).

1. Download the release APK ending in `arm64-v8a.apk` for most Android phones. Use the dual-architecture package for an x86_64 emulator. [Latest release](https://github.com/BlanCatOra/OrionekoX/releases/latest)
2. Choose how your agent connects. For an API, open **Provider**, enter the endpoint and API key, and select a model. Supported protocols include OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, and Gemini. For a CLI you already use, open **Harness**, choose your remote host or local Ubuntu, load the installed CLIs, test the connection, and save. [CLI setup](docs/HARNESS.md)
3. Start a chat and send a message. Expand a tool call to inspect its inputs and result.

## What you can do

- **Work with agents.** Configure a model, prompts, and a workspace for each agent, or [import one from a character card](docs/character-cards.md). Inspect tool calls, quote messages, and save a conversation or selected messages as Markdown or JSON. Import a JSON conversation from the session list to continue it with the current agent.
- **Keep your records on-device.** Conversations, settings, and memories are stored locally. Memories use Markdown and can be searched in the app. Model requests go to your configured provider, and tools may contact services you connect.
- **Use a terminal and tools.** Run commands and install software in Ubuntu on your phone. Use the system file picker to move files into Ubuntu and save results back to the phone. In chat, use MCP tools and prompt templates from the servers connected to the current agent. [MCP setup](docs/MCP.md)
- **Make the workspace yours.** Adjust themes, wallpapers, and text size, and add a calendar, countdown, to-do list, or note to the apps desk. You can also bind a desktop pet to an API-backed agent. Turn on interaction sharing to see the agent’s replies in a dedicated conversation.

## Documentation

[Connect a CLI agent](docs/HARNESS.md) · [Review memories](docs/memory.md) · [Build from source](docs/DEVELOPMENT.md) · [Debug packages](docs/debug-build.md) · [Releasing](docs/RELEASING.md) (Chinese)

OrionekoX is licensed under [AGPL-3.0-or-later](LICENSE). See [NOTICE](NOTICE) and [Licensing](docs/LICENSING.md) for third-party components.
