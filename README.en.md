# OrionekoX

[简体中文](README.md) · [Download](https://github.com/BlanCatOra/OrionekoX/releases/latest) · [Changelog](CHANGELOG.md)

OrionekoX is a local-first AI agent app. Install the Android APK or build the Linux desktop app from source. Use your model provider or chat with a CLI running on your computer or in Ubuntu on your phone. Manage conversations, files, and memories on your device.

## Get started

These steps describe the current source build. For changes in published APKs, see the [changelog](CHANGELOG.md).

1. Download the release APK ending in `arm64-v8a.apk` for most Android phones. Use the dual-architecture package for an x86_64 emulator. [Latest release](https://github.com/BlanCatOra/OrionekoX/releases/latest)
2. Choose how your agent connects. For an API, open **Provider**, enter the endpoint and API key, and select a model. Supported protocols include OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, and Gemini. For a CLI, open **Harness** and choose where it runs. Select local Linux on the Linux desktop, local Ubuntu on Android, or a remote host for another computer. Choose a working directory, load the installed CLIs, test the connection, and save. [CLI setup](docs/HARNESS.md)
3. Start a chat and send a message. Expand a tool call to inspect its inputs and result.

## What you can do

- **Work with agents.** Configure a model, prompts, and a workspace for each agent, or [import one from a character card](docs/character-cards.md). Inspect tool calls, quote messages, and save a conversation or selected messages as Markdown or JSON. Import an Ox, SillyTavern, Operit, OpenCode, Claude Code, Codex, or Pi chat from the session list, choose an agent, and continue the conversation. [Import SillyTavern chats](docs/sillytavern-chat-import.md) · [Import Operit chats](docs/operit-import.md#导入聊天记录) · [Import OpenCode sessions](docs/opencode-import.md) · [Import Claude Code sessions](docs/claude-code-import.md) · [Import Codex sessions](docs/codex-import.md) · [Import Pi sessions](docs/pi-import.md)
- **Keep your records on-device.** Conversations, settings, and memories are stored locally. Search Markdown memories in the app. Search workspace files by name or text and open a matching passage. Edit UTF-8 files and export the current or previous version. Model requests go to your configured provider, and tools may contact services you connect.
- **Use a terminal and tools.** Open independent shell sessions on Linux desktop and keep them running while you chat. On your phone, run commands and install software in Ubuntu. Use the system file picker to move files into Ubuntu, or attach a file from Ubuntu to a chat draft. Open the attachment menu in a chat to preview its files and locate the original messages. Call MCP tools in chat, or add a prompt template or a passage from an MCP resource to your draft. [MCP setup](docs/MCP.md)
- **Make the workspace yours.** Adjust themes, wallpapers, and text size, and add a calendar, countdown, to-do list, or note to the apps desk. You can also bind a desktop pet to an API-backed agent. Turn on interaction sharing to see the agent’s replies in a dedicated conversation.

In an API chat, open context compression from the chat menu to summarize earlier messages. You can read or restore the originals and keep later messages and drafts. A full backup includes the recoverable originals.

### Continue a conversation across devices

| Where you started | How to continue |
| --- | --- |
| A remote chat in Ox | Copy the terminal command from the chat menu. After working on your computer, refresh the chat in Ox to receive those turns. |
| Codex, AGY, or OpenCode on your computer | Open remote conversations under Devices, select the paired agent, and browse sessions in its working directory. Open a session to continue with its original CLI and model. |
| Pi, Claude Code, or Grok Build on your computer | Browse the conversation under Devices and import a copy into the agent you choose. Pi opens the saved branch. Claude Code requires `claude-agent-sdk` on the host. To start a conversation you can continue on both devices, use Ox Host with `--sync`. |

A viewing code lets another device connected to the same host follow a live reply, reasoning summaries, and tool activity. [Terminal handoff](docs/HARNESS.md#把桌面回复接回手机) · [Native sessions](docs/HARNESS.md#接续在电脑终端直接创建的原生会话) · [Viewing codes](docs/HARNESS.md#在另一台设备观看当前回复)

### Run Ox Host from a Linux desktop bundle

With Python 3 installed, open a terminal in the extracted bundle and run `./orionekox-host --help`. To start a host for a project, run `./orionekox-host --workdir "/path/to/project" --allow-root "/path/to/project"`. The default address is `127.0.0.1:8765`. Open a second terminal in the bundle to run the client commands.

```sh
./orionekox-host --pair-device
./orionekox-host --list-models http://127.0.0.1:8765 --harness opencode
./orionekox-host --chat http://127.0.0.1:8765 --resume oxs_SESSION_ID --sync
```

Use the session ID from the chat menu for `--resume`. If you used the desktop installer, the same launcher is available at `$XDG_DATA_HOME/orionekox-desktop/bundle/orionekox-host`, under `~/.local/share` by default. [Phone pairing and network setup](docs/HARNESS.md#远端主机)

## Documentation

[Connect a CLI agent](docs/HARNESS.md) · [Review memories](docs/memory.md) · [Build from source](docs/DEVELOPMENT.md) · [Debug packages](docs/debug-build.md) · [Releasing](docs/RELEASING.md) (Chinese)

## Third-party skills

The catalog in Skills Management lists upstream projects and their requirements. Get skill files from their projects and preview them before importing into Ox. Authors can contact the maintainers through [GitHub Issues](https://github.com/BlanCatOra/OrionekoX/issues/new) to request a correction or removal from the catalog.

OrionekoX is licensed under [AGPL-3.0-or-later](LICENSE). See [NOTICE](NOTICE) and [Licensing](docs/LICENSING.md) for third-party components.
