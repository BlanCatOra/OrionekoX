#include "ox_terminal_channel.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <chrono>
#include <filesystem>

#include "ox_pty_session.h"
#include "ox_windows.h"

namespace ox {
namespace {
int Number(const Value *args, const char *name, int fallback, int minimum,
           int maximum) {
  if (const auto *value = Field<int32_t>(args, name)) {
    return std::clamp(*value, minimum, maximum);
  }
  return fallback;
}

bool Flag(const Value *args, const char *name) {
  const auto *value = Field<bool>(args, name);
  return value && *value;
}

Value History(PtySession &session) {
  bool truncated = false;
  auto output = session.screen.historyText(24000, &truncated);
  if (output.empty())
    return Value();
  const auto now = std::chrono::duration_cast<std::chrono::milliseconds>(
      std::chrono::system_clock::now().time_since_epoch());
  return Value(Map{
      {Value("sessionId"), Value(session.id)},
      {Value("name"), Value(session.name)},
      {Value("output"), Value(std::move(output))},
      {Value("outputTruncated"), Value(truncated)},
      {Value("exitCode"), Value(session.alive() ? -1 : session.exit_code)},
      {Value("atMs"), Value(static_cast<int64_t>(now.count()))},
  });
}

Value Frame(PtySession &session, int scroll) {
  auto cells = session.screen.frame(scroll);
  return Value(Map{
      {Value("sessionId"), Value(session.id)},
      {Value("type"), Value("frame")},
      {Value("rows"), Value(cells[0])},
      {Value("columns"), Value(cells[1])},
      {Value("cursorRow"), Value(cells[2])},
      {Value("cursorColumn"), Value(cells[3])},
      {Value("cursorVisible"), Value(cells[4] != 0 && session.alive())},
      {Value("history"), Value(cells[5])},
      {Value("scrollTotal"), Value(cells[6])},
      {Value("alternate"), Value(cells[7] != 0)},
      {Value("cells"), Value(std::move(cells))},
  });
}

Value Metadata(const PtySession &session) {
  return Value(Map{
      {Value("sessionId"), Value(session.id)},
      {Value("pid"), Value(static_cast<int64_t>(session.pid))},
      {Value("shell"), Value(session.shell)},
      {Value("cwd"), Value(session.cwd)},
      {Value("name"), Value(session.name)},
      {Value("selected"), Value(session.selected)},
      {Value("agent"), session.agent.empty() ? Value() : Value(session.agent)},
      {Value("alive"), Value(session.alive())},
      {Value("exitCode"), session.alive() ? Value() : Value(session.exit_code)},
  });
}
} // namespace

struct TerminalChannel::State {
  State(flutter::BinaryMessenger *messenger, HWND owner)
      : window(owner), messenger(messenger),
        methods(messenger, "orionekox/terminal",
                &flutter::StandardMethodCodec::GetInstance()),
        events(messenger, "orionekox/terminal_events",
               &flutter::StandardMethodCodec::GetInstance()) {
    methods.SetMethodCallHandler(
        [this](const auto &call, auto reply) { Handle(call, *reply); });
    events.SetMethodCallHandler([this](const auto &call, auto reply) {
      if (call.method_name() != "listen" && call.method_name() != "cancel") {
        reply->NotImplemented();
        return;
      }
      listening = call.method_name() == "listen";
      reply->Success();
    });
  }

  ~State() {
    KillTimer(window, timer_id);
    events.SetMethodCallHandler(nullptr);
    methods.SetMethodCallHandler(nullptr);
  }

  void Emit(const Value &value) {
    const auto message =
        flutter::StandardMethodCodec::GetInstance().EncodeSuccessEnvelope(
            &value);
    messenger->Send("orionekox/terminal_events", message->data(),
                    message->size());
  }

  void Create(const Value *args, const std::string &id,
              flutter::MethodResult<Value> &result) {
    if (id.empty() || sessions.count(id) || sessions.size() >= 24 ||
        Text(args, "shell") != "login-shell") {
      result.Error("INVALID_ARGS", u8"无法创建此终端会话。");
      return;
    }
    const auto program = FindPowerShell();
    if (program.empty()) {
      result.Error("PWSH_REQUIRED", u8"安装 PowerShell 7 后重新打开终端。");
      return;
    }
    auto directory = Text(args, "cwd");
    if (directory.empty()) {
      wchar_t home[32768];
      const auto size =
          GetEnvironmentVariableW(L"USERPROFILE", home, ARRAYSIZE(home));
      if (size > 0 && size < ARRAYSIZE(home))
        directory = Utf8(home);
    }
    const auto path = Wide(directory);
    const auto attributes = GetFileAttributesW(path.c_str());
    if (path.empty() || !std::filesystem::path(path).is_absolute() ||
        attributes == INVALID_FILE_ATTRIBUTES ||
        !(attributes & FILE_ATTRIBUTE_DIRECTORY)) {
      result.Error("PTY_DIRECTORY", u8"请选择可访问的本机文件夹。");
      return;
    }
    auto session = std::make_unique<PtySession>(
        Number(args, "rows", 24, 2, 300), Number(args, "columns", 80, 2, 512),
        Number(args, "history", 5000, 500, 50000));
    if (!session->Start(program, path) ||
        !SetTimer(window, timer_id, 24, nullptr)) {
      result.Error("SPAWN_FAILED", u8"无法启动 PowerShell 7。");
      return;
    }
    session->id = id;
    session->name = id;
    session->cwd = directory;
    session->shell = "pwsh";
    const auto metadata = Metadata(*session);
    sessions.emplace(id, std::move(session));
    result.Success(metadata);
  }

  void Handle(const flutter::MethodCall<Value> &call,
              flutter::MethodResult<Value> &result) {
    const auto *args = call.arguments();
    const auto &method = call.method_name();
    if (Text(args, "owner") != "main") {
      result.Error("UNSUPPORTED_OWNER", u8"请选择本机终端。");
      return;
    }
    if (method == "resolvePowerShell") {
      result.Success(Value(Utf8(FindPowerShell())));
      return;
    }
    if (method == "runningSessions" || method == "readHistory") {
      List rows;
      for (const auto &item : sessions) {
        auto &session = *item.second;
        if (method == "runningSessions") {
          rows.push_back(Metadata(session));
        } else if (session.alive()) {
          auto history = History(session);
          if (!history.IsNull())
            rows.push_back(std::move(history));
        }
      }
      result.Success(Value(std::move(rows)));
      return;
    }
    const auto id = Text(args, "sessionId");
    if (method == "createSession") {
      Create(args, id, result);
      return;
    }
    auto found = sessions.find(id);
    if (method == "isAlive") {
      result.Success(Value(found != sessions.end() && found->second->alive()));
      return;
    }
    if (method == "closeSession") {
      const auto history =
          found == sessions.end() ? Value() : History(*found->second);
      const bool closed = sessions.erase(id) != 0;
      result.Success(Flag(args, "captureHistory")
                         ? Value(Map{{Value("closed"), Value(closed)},
                                     {Value("history"), history}})
                         : Value(closed));
      return;
    }
    if (found == sessions.end()) {
      result.Error("SESSION_NOT_FOUND", u8"终端会话已关闭。");
      return;
    }
    auto &session = *found->second;
    Value reply;
    bool delivered = true;
    if (method == "getFrame") {
      reply = Frame(session, Number(args, "scroll", 0, 0, 50000));
    } else if (method == "getCwd") {
      reply = Value(session.cwd);
    } else if (method == "updateSession") {
      session.name = Text(args, "name");
      session.agent = Text(args, "agent");
      session.selected = Flag(args, "selected");
      if (session.selected) {
        for (auto &[key, value] : sessions)
          value->selected = key == id;
      }
    } else if (method == "stopSession") {
      reply = Value(session.alive());
      session.Stop();
    } else if (method == "writeText") {
      delivered = session.Write(Text(args, "text"));
    } else if (method == "pasteText") {
      vterm_keyboard_start_paste(session.screen.vt);
      session.screen.output += Text(args, "text");
      vterm_keyboard_end_paste(session.screen.vt);
      delivered = session.Flush();
    } else if (method == "sendKey") {
      const auto key = Number(args, "key", 0, 0, 0x10ffff);
      const auto mods =
          static_cast<VTermModifier>(Number(args, "modifiers", 0, 0, 7));
      if (Flag(args, "unicode")) {
        vterm_keyboard_unichar(session.screen.vt, key, mods);
      } else {
        vterm_keyboard_key(session.screen.vt, static_cast<VTermKey>(key), mods);
      }
      delivered = session.Flush();
    } else if (method == "resize") {
      delivered = session.Resize(Number(args, "rows", 24, 2, 300),
                                 Number(args, "columns", 80, 2, 512));
    } else {
      result.NotImplemented();
      return;
    }
    if (delivered) {
      result.Success(reply);
    } else {
      result.Error("PTY_UNAVAILABLE", u8"终端暂时无法接收输入。");
    }
  }

  HWND window;
  flutter::BinaryMessenger *messenger;
  flutter::MethodChannel<Value> methods;
  flutter::MethodChannel<Value> events;
  bool listening = false;
  std::map<std::string, std::unique_ptr<PtySession>> sessions;
};

TerminalChannel::TerminalChannel(flutter::BinaryMessenger *messenger,
                                 HWND window)
    : state_(std::make_unique<State>(messenger, window)) {}
TerminalChannel::~TerminalChannel() = default;

void TerminalChannel::Poll() {
  bool running = false;
  for (const auto &item : state_->sessions) {
    auto &session = *item.second;
    if (!session.alive())
      continue;
    const bool changed = session.Poll();
    running |= session.alive();
    if (!state_->listening || !changed)
      continue;
    if (session.selected || !session.alive())
      state_->Emit(Frame(session, 0));
    if (!session.alive()) {
      state_->Emit(Value(Map{
          {Value("type"), Value("exit")},
          {Value("sessionId"), Value(session.id)},
          {Value("status"), Value(session.exit_code)},
          {Value("history"), History(session)},
      }));
    }
  }
  if (!running)
    KillTimer(state_->window, timer_id);
}
} // namespace ox
