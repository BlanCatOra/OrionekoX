#include "ox_chat_notifications.h"

#include <gio/gio.h>

#include <memory>
#include <string>

namespace {
constexpr char kService[] = "org.freedesktop.Notifications";
constexpr char kPath[] = "/org/freedesktop/Notifications";
constexpr char kChannel[] = "orionekox/chat_notifications";
constexpr int kTimeoutMs = 3000;
constexpr const char *kFields[] = {"agent", "session", "message", "turn"};

const char *string_field(FlValue *map, const char *key) {
  if (!map || fl_value_get_type(map) != FL_VALUE_TYPE_MAP)
    return nullptr;
  FlValue *field = fl_value_lookup_string(map, key);
  return field && fl_value_get_type(field) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(field)
             : nullptr;
}

void respond_bool(FlMethodCall *call, bool value) {
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  fl_method_call_respond_success(call, result, nullptr);
}

void permission(FlMethodCall *call, bool available) {
  g_autoptr(FlValue) result =
      fl_value_new_string(available ? "allowed" : "unavailable");
  fl_method_call_respond_success(call, result, nullptr);
}

void close_notification(GDBusConnection *bus, const char *daemon, guint32 id) {
  if (!bus || !id || !daemon || !*daemon)
    return;
  g_dbus_connection_call(bus, daemon, kPath, kService, "CloseNotification",
                         g_variant_new("(u)", id), G_VARIANT_TYPE_UNIT,
                         G_DBUS_CALL_FLAGS_NONE, kTimeoutMs, nullptr, nullptr,
                         nullptr);
}

bool active_window(GtkWindow *window) {
  return gtk_widget_get_mapped(GTK_WIDGET(window)) &&
         gtk_window_is_active(window);
}

bool foreground(GtkWindow *owner) {
  g_autoptr(GList) windows = gtk_window_list_toplevels();
  for (GList *p = windows; p; p = p->next) {
    auto *window = GTK_WINDOW(p->data);
    if (!active_window(window))
      continue;
    for (auto *current = window; current;
         current = gtk_window_get_transient_for(current)) {
      if (current == owner)
        return true;
    }
  }
  return false;
}

struct Notices {
  GWeakRef window, channel;
  GDBusConnection *bus = nullptr;
  guint subscription = 0;
  gulong focus_signal = 0;
  guint64 generation = 0;
  guint32 id = 0;
  std::string daemon, activation;
  FlValue *task = nullptr;
  FlValue *pending = nullptr;
  bool attached = true;
  bool actions = false;
  bool save_pending = false;

  Notices(GtkWindow *target, FlMethodChannel *method_channel) {
    g_weak_ref_init(&window, target);
    g_weak_ref_init(&channel, method_channel);
    auto *app = gtk_window_get_application(target);
    auto *connection =
        app ? g_application_get_dbus_connection(G_APPLICATION(app)) : nullptr;
    if (connection)
      bus = G_DBUS_CONNECTION(g_object_ref(connection));
  }

  void forget() {
    id = 0;
    actions = false;
    daemon.clear();
    activation.clear();
    g_clear_pointer(&task, fl_value_unref);
  }

  void clear() {
    ++generation;
    close_notification(bus, daemon.c_str(), id);
    forget();
  }

  ~Notices() {
    g_clear_pointer(&pending, fl_value_unref);
    g_weak_ref_clear(&window);
    g_weak_ref_clear(&channel);
    g_clear_object(&bus);
  }
};
using State = std::shared_ptr<Notices>;

struct Request {
  State state;
  FlMethodCall *call;
  FlValue *task; // Only routing identifiers, kept in this process.
  guint64 generation;
  std::string daemon;
  bool actions = false;
  const bool save_pending;
  Request(State state, FlMethodCall *method, FlValue *owner, bool save_pending)
      : state(state), call(FL_METHOD_CALL(g_object_ref(method))), task(owner),
        generation(state->generation), save_pending(save_pending) {}
  ~Request() {
    g_clear_pointer(&task, fl_value_unref);
    g_object_unref(call);
  }
  bool can_post() const {
    if (!state->attached || state->generation != generation)
      return false;
    g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&state->window));
    return window && !gtk_widget_in_destruction(GTK_WIDGET(window)) &&
           !foreground(GTK_WINDOW(window));
  }
};

void notified(GObject *source, GAsyncResult *result, gpointer data) {
  std::unique_ptr<Request> req(static_cast<Request *>(data));
  g_autoptr(GVariant) reply =
      g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, nullptr);
  guint32 id = 0;
  if (reply)
    g_variant_get(reply, "(u)", &id);
  if (id && req->can_post()) {
    req->state->id = id;
    req->state->actions = req->actions;
    req->state->save_pending = req->save_pending;
    req->state->daemon = req->daemon;
    req->state->task = fl_value_ref(req->task);
    respond_bool(req->call, true);
    return;
  }
  close_notification(req->state->bus, req->daemon.c_str(), id);
  respond_bool(req->call, false);
}

void capabilities(GObject *source, GAsyncResult *result, gpointer data) {
  std::unique_ptr<Request> req(static_cast<Request *>(data));
  g_autoptr(GDBusMessage) reply =
      g_dbus_connection_send_message_with_reply_finish(
          G_DBUS_CONNECTION(source), result, nullptr);
  GVariant *caps = reply ? g_dbus_message_get_body(reply) : nullptr;
  const char *sender = reply ? g_dbus_message_get_sender(reply) : nullptr;
  bool available = reply &&
                   g_dbus_message_get_message_type(reply) ==
                       G_DBUS_MESSAGE_TYPE_METHOD_RETURN &&
                   sender && g_dbus_is_unique_name(sender) && caps &&
                   g_variant_is_of_type(caps, G_VARIANT_TYPE("(as)"));
  if (!req->task) {
    permission(req->call, available);
    return;
  }
  if (!available || !req->can_post()) {
    respond_bool(req->call, false);
    return;
  }
  req->daemon = sender;
  g_autoptr(GVariant) names = g_variant_get_child_value(caps, 0);
  GVariantIter iter;
  g_variant_iter_init(&iter, names);
  const char *capability = nullptr;
  while (g_variant_iter_next(&iter, "&s", &capability)) {
    if (g_str_equal(capability, "actions"))
      req->actions = true;
  }
  const char *open[] = {"default", "打开对话", nullptr};
  const char *none[] = {nullptr};
  GVariantBuilder hints;
  g_variant_builder_init(&hints, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&hints, "{sv}", "desktop-entry",
                        g_variant_new_string("io.github.blancatora.orionekox"));
  auto *args = g_variant_new(
      "(susss^asa{sv}i)", "OrionekoX", 0u, "io.github.blancatora.orionekox",
      req->save_pending ? "回复待保存" : "回复已完成",
      req->actions ? "点击返回所属对话" : "可在「通知与语言」的最近任务中查看",
      req->actions ? open : none, &hints, -1);
  auto *bus = req->state->bus;
  const std::string daemon = req->daemon;
  g_dbus_connection_call(bus, daemon.c_str(), kPath, kService, "Notify", args,
                         G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE,
                         kTimeoutMs, nullptr, notified, req.release());
}

void signal_received(GDBusConnection *, const gchar *sender, const gchar *,
                     const gchar *, const gchar *signal, GVariant *args,
                     gpointer data) {
  const auto state = *static_cast<State *>(data);
  if (!state->attached || !state->id || !state->task || !sender ||
      state->daemon != sender)
    return;
  guint32 id;
  if (g_str_equal(signal, "NotificationClosed") &&
      g_variant_is_of_type(args, G_VARIANT_TYPE("(uu)"))) {
    guint32 reason;
    g_variant_get(args, "(uu)", &id, &reason);
    if (id == state->id)
      state->forget();
    return;
  }
  if (!g_variant_is_of_type(args, G_VARIANT_TYPE("(us)")))
    return;
  const char *value;
  g_variant_get(args, "(u&s)", &id, &value);
  if (id != state->id || !state->actions)
    return;
  if (g_str_equal(signal, "ActivationToken")) {
    state->activation = value;
    return;
  }
  if (!g_str_equal(signal, "ActionInvoked") || !g_str_equal(value, "default"))
    return;
  g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&state->window));
  g_autoptr(GObject) channel = G_OBJECT(g_weak_ref_get(&state->channel));
  if (!window || !channel || gtk_widget_in_destruction(GTK_WIDGET(window)))
    return;
  const std::string activation = state->activation;
  g_clear_pointer(&state->pending, fl_value_unref);
  state->pending = fl_value_ref(state->task);
  g_autofree char *token = g_uuid_string_random();
  fl_value_set_string_take(state->pending, "action",
                           fl_value_new_string("open"));
  fl_value_set_string_take(state->pending, "id", fl_value_new_string(token));
  state->clear();
  if (!activation.empty())
    gtk_window_set_startup_id(GTK_WINDOW(window), activation.c_str());
  gtk_window_deiconify(GTK_WINDOW(window));
  gtk_window_present(GTK_WINDOW(window));
  fl_method_channel_invoke_method(FL_METHOD_CHANNEL(channel), "actionAvailable",
                                  nullptr, nullptr, nullptr, nullptr);
}

void focus_changed(GtkWindow *window, GParamSpec *, gpointer data) {
  auto *state = static_cast<Notices *>(data);
  g_autoptr(GObject) channel = G_OBJECT(g_weak_ref_get(&state->channel));
  if (!channel || !state->attached)
    return;
  g_autoptr(FlValue) active = fl_value_new_bool(active_window(window));
  fl_method_channel_invoke_method(FL_METHOD_CHANNEL(channel),
                                  "windowActivityChanged", active, nullptr,
                                  nullptr, nullptr);
}

void handle(FlMethodChannel *, FlMethodCall *call, gpointer data) {
  const auto state = *static_cast<State *>(data);
  const char *name = fl_method_call_get_name(call);
  FlValue *args = fl_method_call_get_args(call);
  if (g_str_equal(name, "windowActive")) {
    g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&state->window));
    respond_bool(call, window && active_window(GTK_WINDOW(window)));
  } else if (g_str_equal(name, "clear")) {
    state->clear();
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (g_str_equal(name, "pending")) {
    fl_method_call_respond_success(call, state->pending, nullptr);
  } else if (g_str_equal(name, "acknowledge")) {
    const char *id = string_field(args, "id");
    if (id && g_strcmp0(id, string_field(state->pending, "id")) == 0)
      g_clear_pointer(&state->pending, fl_value_unref);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (g_str_equal(name, "permission") ||
             g_str_equal(name, "requestPermission") ||
             g_str_equal(name, "show")) {
    FlValue *owner = nullptr;
    bool save_pending = false;
    if (g_str_equal(name, "show")) {
      const char *status = string_field(args, "status");
      save_pending = g_strcmp0(status, "save_pending") == 0;
      if (!save_pending && g_strcmp0(status, "sent") != 0) {
        respond_bool(call, false);
        return;
      }
      owner = fl_value_new_map();
      for (auto *key : kFields) {
        const char *value = string_field(args, key);
        if (!value || !*value) {
          fl_value_unref(owner);
          fl_method_call_respond_error(call, "INVALID_TASK", "缺少回复任务标识",
                                       nullptr, nullptr);
          return;
        }
        fl_value_set_string_take(owner, key, fl_value_new_string(value));
      }
      if (state->id && state->task && state->save_pending == save_pending &&
          fl_value_equal(state->task, owner)) {
        fl_value_unref(owner);
        respond_bool(call, true);
        return;
      }
      state->clear();
    }
    auto req = std::make_unique<Request>(state, call, owner, save_pending);
    if (!state->bus || (owner && !req->can_post())) {
      if (owner)
        respond_bool(call, false);
      else
        permission(call, false);
      return;
    }
    g_autoptr(GDBusMessage) query = g_dbus_message_new_method_call(
        kService, kPath, kService, "GetCapabilities");
    g_dbus_connection_send_message_with_reply(
        state->bus, query, G_DBUS_SEND_MESSAGE_FLAGS_NONE, kTimeoutMs, nullptr,
        nullptr, capabilities, req.release());
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}
} // namespace

void ox_register_chat_notifications(FlBinaryMessenger *messenger,
                                    GtkWindow *window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel =
      fl_method_channel_new(messenger, kChannel, FL_METHOD_CODEC(codec));
  auto state = std::make_shared<Notices>(window, channel);
  // X11 部分窗口管理器切窗时只更新 GTK 焦点，不更新 Flutter 监听的窗口状态。
  state->focus_signal = g_signal_connect(
      window, "notify::is-active", G_CALLBACK(focus_changed), state.get());
  if (state->bus) {
    state->subscription = g_dbus_connection_signal_subscribe(
        state->bus, kService, kService, nullptr, kPath, nullptr,
        G_DBUS_SIGNAL_FLAGS_NONE, signal_received, new State(state),
        [](gpointer data) { delete static_cast<State *>(data); });
  }
  fl_method_channel_set_method_call_handler(
      channel, handle, new State(state), [](gpointer data) {
        std::unique_ptr<State> ref(static_cast<State *>(data));
        auto &state = **ref;
        state.attached = false;
        g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&state.window));
        if (window && state.focus_signal)
          g_signal_handler_disconnect(window, state.focus_signal);
        if (state.subscription)
          g_dbus_connection_signal_unsubscribe(state.bus, state.subscription);
        state.clear();
      });
}
