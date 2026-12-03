#include "ox_terminal_channel.h"
#include "ox_pty_session.h"

#include <algorithm>
#include <map>
#include <memory>
#include <string>
#include <unistd.h>

namespace {
struct Terminals {
  FlEventChannel *events;
  FlMethodChannel *methods;
  bool listening = false;
  std::map<std::string, std::unique_ptr<OxPtySession>> sessions;

  void emit(FlValue *value) {
    if (listening)
      fl_event_channel_send(events, value, nullptr, nullptr);
  }
  ~Terminals() {
    fl_method_channel_set_method_call_handler(methods, nullptr, nullptr,
                                              nullptr);
    fl_event_channel_set_stream_handlers(events, nullptr, nullptr, nullptr,
                                         nullptr);
    g_object_unref(methods);
    g_object_unref(events);
  }
};

FlValue *field(FlValue *map, const char *key, FlValueType type) {
  FlValue *v = map && fl_value_get_type(map) == FL_VALUE_TYPE_MAP
                   ? fl_value_lookup_string(map, key)
                   : nullptr;
  return v && fl_value_get_type(v) == type ? v : nullptr;
}
std::string text(FlValue *args, const char *key) {
  if (auto *v = field(args, key, FL_VALUE_TYPE_STRING))
    return fl_value_get_string(v);
  return {};
}
int number(FlValue *args, const char *key, int fallback, int min, int max) {
  if (auto *v = field(args, key, FL_VALUE_TYPE_INT))
    return std::clamp<int64_t>(fl_value_get_int(v), min, max);
  return fallback;
}
bool flag(FlValue *args, const char *key) {
  auto *v = field(args, key, FL_VALUE_TYPE_BOOL);
  return v && fl_value_get_bool(v);
}

void put_string(FlValue *map, const char *key, const std::string &val) {
  fl_value_set_string_take(map, key, fl_value_new_string(val.c_str()));
}
void put_int(FlValue *map, const char *key, int value) {
  fl_value_set_string_take(map, key, fl_value_new_int(value));
}
void put_bool(FlValue *map, const char *key, bool value) {
  fl_value_set_string_take(map, key, fl_value_new_bool(value));
}
FlValue *metadata(OxPtySession &session) {
  auto *row = fl_value_new_map();
  put_string(row, "sessionId", session.id);
  put_int(row, "pid", session.pid);
  put_string(row, "shell", session.shell);
  auto cwd = session.cwd();
  put_string(row, "cwd", cwd.empty() ? session.initial_cwd : cwd);
  put_string(row, "name", session.name);
  put_bool(row, "selected", session.selected);
  put_bool(row, "alive", session.alive());
  if (session.agent.empty())
    fl_value_set_string_take(row, "agent", fl_value_new_null());
  else
    put_string(row, "agent", session.agent);
  if (!session.alive())
    put_int(row, "exitCode", session.exit_code);
  return row;
}

FlValue *history(OxPtySession &session, int64_t at) {
  bool truncated = false;
  const auto output = session.screen.historyText(24000, &truncated);
  if (output.empty())
    return fl_value_new_null();
  auto *row = fl_value_new_map();
  put_string(row, "sessionId", session.id);
  put_string(row, "name", session.name);
  put_string(row, "output", output);
  put_bool(row, "outputTruncated", truncated);
  put_int(row, "exitCode", session.alive() ? -1 : session.exit_code);
  fl_value_set_string_take(row, "atMs", fl_value_new_int(at));
  return row;
}

FlValue *frame(OxPtySession &session, int scroll) {
  auto data = session.screen.frame(scroll);
  auto *map = fl_value_new_map();
  put_string(map, "sessionId", session.id);
  put_string(map, "type", "frame");
  put_int(map, "rows", data[0]);
  put_int(map, "columns", data[1]);
  put_int(map, "cursorRow", data[2]);
  put_int(map, "cursorColumn", data[3]);
  put_bool(map, "cursorVisible", data[4] && session.alive());
  put_int(map, "history", data[5]);
  put_int(map, "scrollTotal", data[6]);
  put_bool(map, "alternate", data[7]);
  fl_value_set_string_take(map, "cells",
                           fl_value_new_int32_list(data.data(), data.size()));
  return map;
}

void create(Terminals &terminals, FlMethodCall *call, FlValue *args,
            const std::string &id) {
  if (id.empty() || terminals.sessions.count(id) != 0 ||
      text(args, "shell") != "login-shell") {
    fl_method_call_respond_error(call, "INVALID_ARGS", "本机终端会话参数无效。",
                                 nullptr, nullptr);
    return;
  }
  const char *configured = g_getenv("SHELL");
  std::string shell = configured && g_path_is_absolute(configured) &&
                              access(configured, X_OK) == 0
                          ? configured
                          : "/bin/sh";
  std::string cwd = text(args, "cwd");
  if (cwd.empty())
    cwd = g_get_home_dir();
  auto session = std::make_unique<OxPtySession>(
      number(args, "rows", 24, 2, 300), number(args, "columns", 80, 2, 512),
      number(args, "history", 5000, 500, 50000));
  session->id = id;
  session->name = id;
  session->notify = [&terminals, p = session.get()](bool exited) {
    if (!terminals.listening)
      return;
    g_autoptr(FlValue) event = exited ? fl_value_new_map() : frame(*p, 0);
    if (exited) {
      put_string(event, "type", "exit");
      put_string(event, "sessionId", p->id);
      put_int(event, "status", p->exit_code);
      fl_value_set_string_take(event, "history", history(*p, g_get_real_time() / 1000));
    }
    terminals.emit(event);
  };
  g_autoptr(GError) error = nullptr;
  if (!session->start(shell, cwd, &error)) {
    const bool directory_error =
        g_error_matches(error, G_SPAWN_ERROR, G_SPAWN_ERROR_CHDIR);
    fl_method_call_respond_error(
        call, directory_error ? "PTY_DIRECTORY" : "SPAWN_FAILED",
        error->message, nullptr, nullptr);
    return;
  }
  g_autoptr(FlValue) result = metadata(*session);
  terminals.sessions.emplace(id, std::move(session));
  fl_method_call_respond_success(call, result, nullptr);
}

void handle(FlMethodChannel *, FlMethodCall *call, gpointer user_data) {
  auto &terminals = *static_cast<Terminals *>(user_data);
  FlValue *args = fl_method_call_get_args(call);
  if (text(args, "owner") != "main") {
    fl_method_call_respond_error(call, "UNSUPPORTED_OWNER",
                                 "此终端属于本机用户。", nullptr, nullptr);
    return;
  }
  const std::string method = fl_method_call_get_name(call);
  if (method == "runningSessions") {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (auto &pair : terminals.sessions)
      fl_value_append_take(list, metadata(*pair.second));
    fl_method_call_respond_success(call, list, nullptr);
    return;
  }
  if (method == "readHistory") {
    g_autoptr(FlValue) list = fl_value_new_list();
    const int64_t at = g_get_real_time() / 1000;
    size_t count = 0;
    for (auto it = terminals.sessions.rbegin();
         it != terminals.sessions.rend() && count < 100; ++it) {
      if (!it->second->alive())
        continue;
      g_autoptr(FlValue) row = history(*it->second, at);
      if (fl_value_get_type(row) == FL_VALUE_TYPE_MAP) {
        fl_value_append(list, row);
        count++;
      }
    }
    fl_method_call_respond_success(call, list, nullptr);
    return;
  }
  const auto id = text(args, "sessionId");
  if (method == "createSession")
    return create(terminals, call, args, id);
  auto found = terminals.sessions.find(id);
  g_autoptr(FlValue) reply = nullptr;
  if (method == "closeSession") {
    if (flag(args, "captureHistory") && found != terminals.sessions.end()) {
      reply = fl_value_new_map();
      if (found->second->alive())
        fl_value_set_string_take(
            reply, "history", history(*found->second, g_get_real_time() / 1000));
      terminals.sessions.erase(found);
      put_bool(reply, "closed", true);
    } else {
      reply = fl_value_new_bool(terminals.sessions.erase(id) != 0);
    }
  } else if (method == "isAlive") {
    reply = fl_value_new_bool(found != terminals.sessions.end() &&
                              found->second->alive());
  } else if (found == terminals.sessions.end()) {
    fl_method_call_respond_error(call, "SESSION_NOT_FOUND", "终端会话已关闭。",
                                 nullptr, nullptr);
    return;
  } else {
    auto &session = *found->second;
    bool delivered = true;
    if (method == "getFrame") {
      reply = frame(session, number(args, "scroll", 0, 0, G_MAXINT));
    } else if (method == "getCwd") {
      const auto path = session.cwd();
      if (!path.empty())
        reply = fl_value_new_string(path.c_str());
    } else if (method == "updateSession") {
      session.name = text(args, "name");
      session.agent = text(args, "agent");
      if (flag(args, "selected")) {
        for (auto &pair : terminals.sessions)
          pair.second->selected = pair.first == id;
      } else {
        session.selected = false;
      }
    } else if (method == "stopSession") {
      reply = fl_value_new_bool(session.alive());
      session.stop();
    } else if (method == "writeText") {
      delivered = session.write(text(args, "text"));
    } else if (method == "pasteText") {
      vterm_keyboard_start_paste(session.screen.vt);
      session.screen.output += text(args, "text");
      vterm_keyboard_end_paste(session.screen.vt);
      delivered = session.flush_terminal();
    } else if (method == "sendKey") {
      const int key = number(args, "key", 0, 0, 0x10ffff);
      auto mods =
          static_cast<VTermModifier>(number(args, "modifiers", 0, 0, 7));
      if (flag(args, "unicode"))
        vterm_keyboard_unichar(session.screen.vt, key, mods);
      else
        vterm_keyboard_key(session.screen.vt, static_cast<VTermKey>(key), mods);
      delivered = session.flush_terminal();
    } else if (method == "resize") {
      delivered = session.resize(number(args, "rows", 24, 2, 300),
                                 number(args, "columns", 80, 2, 512));
    } else {
      fl_method_call_respond_not_implemented(call, nullptr);
      return;
    }
    if (!delivered) {
      fl_method_call_respond_error(call, "PTY_UNAVAILABLE",
                                   "此终端当前无法接收操作。", nullptr,
                                   nullptr);
      return;
    }
  }
  fl_method_call_respond_success(call, reply, nullptr);
}
} // namespace

void ox_register_terminal_channel(FlBinaryMessenger *messenger,
                                  GtkWindow *window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  auto *terminals =
      new Terminals{fl_event_channel_new(messenger, "orionekox/terminal_events",
                                         FL_METHOD_CODEC(codec)),
                    fl_method_channel_new(messenger, "orionekox/terminal",
                                          FL_METHOD_CODEC(codec)),
                    false,
                    {}};
  fl_event_channel_set_stream_handlers(
      terminals->events,
      [](FlEventChannel *, FlValue *, gpointer t) -> FlMethodErrorResponse * {
        static_cast<Terminals *>(t)->listening = true;
        return nullptr;
      },
      [](FlEventChannel *, FlValue *, gpointer t) -> FlMethodErrorResponse * {
        static_cast<Terminals *>(t)->listening = false;
        return nullptr;
      },
      terminals, nullptr);
  fl_method_channel_set_method_call_handler(terminals->methods, handle,
                                            terminals, nullptr);
  g_signal_connect(window, "destroy", G_CALLBACK(+[](GtkWidget *, gpointer t) {
                     delete static_cast<Terminals *>(t);
                   }),
                   terminals);
}
