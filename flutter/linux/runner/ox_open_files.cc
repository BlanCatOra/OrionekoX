#include "ox_open_files.h"
#include "ox_chat_clipboard.h"

#include <deque>
#include <string>
#include <vector>

struct FileBatch {
  std::string id;
  std::vector<std::string> paths;
  bool invalid = false;
};

struct OxOpenFiles {
  std::deque<FileBatch> pending;
  FlMethodChannel *channel = nullptr;
};

OxOpenFiles *ox_open_files_new() { return new OxOpenFiles(); }

static void detach_channel(OxOpenFiles *inbox) {
  if (inbox->channel) {
    fl_method_channel_set_method_call_handler(inbox->channel, nullptr, nullptr,
                                              nullptr);
    g_clear_object(&inbox->channel);
  }
}

void ox_open_files_free(OxOpenFiles *inbox) {
  detach_channel(inbox);
  delete inbox;
}

static void incoming_call(FlMethodChannel *, FlMethodCall *call,
                          gpointer data) {
  auto &queue = static_cast<OxOpenFiles *>(data)->pending;
  const char *method = fl_method_call_get_name(call);
  if (g_str_equal(method, "readChatClipboard")) {
    ox_chat_clipboard_read(call);
  } else if (g_str_equal(method, "next")) {
    g_autoptr(FlValue) value = nullptr;
    if (!queue.empty()) {
      const auto &batch = queue.front();
      value = fl_value_new_map();
      fl_value_set_string_take(value, "id",
                               fl_value_new_string(batch.id.c_str()));
      if (batch.invalid) {
        fl_value_set_string_take(value, "error",
                                 fl_value_new_string("请选择本机文件。"));
      } else {
        FlValue *paths = fl_value_new_list();
        for (const auto &path : batch.paths)
          fl_value_append_take(paths, fl_value_new_string(path.c_str()));
        fl_value_set_string_take(value, "paths", paths);
      }
    }
    fl_method_call_respond_success(call, value, nullptr);
  } else if (g_str_equal(method, "finish")) {
    FlValue *args = fl_method_call_get_args(call);
    FlValue *id = args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                      ? fl_value_lookup_string(args, "id")
                      : nullptr;
    bool matched = !queue.empty() && id &&
                   fl_value_get_type(id) == FL_VALUE_TYPE_STRING &&
                   queue.front().id == fl_value_get_string(id);
    if (matched)
      queue.pop_front();
    g_autoptr(FlValue) result = fl_value_new_bool(matched);
    fl_method_call_respond_success(call, result, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

void ox_open_files_attach(OxOpenFiles *inbox, FlBinaryMessenger *messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  detach_channel(inbox);
  inbox->channel = fl_method_channel_new(messenger, "orionekox/incoming_share",
                                         FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(inbox->channel, incoming_call,
                                            inbox, nullptr);
}

// GLocalFile may discard the authority even for a non-local file URI.
static bool local_uri(const gchar *uri) {
  g_autofree gchar *host = nullptr;
  g_autofree gchar *path = g_filename_from_uri(uri, &host, nullptr);
  return path && (!host || g_ascii_strcasecmp(host, "localhost") == 0);
}

static void enqueue(OxOpenFiles *inbox, FileBatch batch) {
  if (batch.invalid)
    batch.paths.clear();
  for (const auto &queued : inbox->pending)
    if (queued.invalid == batch.invalid && queued.paths == batch.paths)
      return;
  g_autofree gchar *id = g_uuid_string_random();
  batch.id = id;
  inbox->pending.emplace_back(std::move(batch));
  if (inbox->channel)
    fl_method_channel_invoke_method(inbox->channel, "available", nullptr,
                                    nullptr, nullptr, nullptr);
}

void ox_open_files_enqueue(OxOpenFiles *inbox, GFile **files, gint count) {
  if (count <= 0)
    return;
  FileBatch batch;
  for (gint i = 0; i < count; ++i) {
    g_autofree gchar *uri = g_file_get_uri(files[i]);
    g_autofree gchar *path = g_file_get_path(files[i]);
    if (!g_file_is_native(files[i]) || !uri || !local_uri(uri) || !path ||
        !g_utf8_validate(path, -1, nullptr)) {
      batch.invalid = true;
      break;
    }
    batch.paths.emplace_back(path);
  }
  enqueue(inbox, std::move(batch));
}

void ox_open_files_receive(OxOpenFiles *inbox, const gchar *const *sources,
                           GApplicationCommandLine *command_line) {
  g_autoptr(GPtrArray) files = g_ptr_array_new_with_free_func(g_object_unref);
  for (; *sources; ++sources) {
    const gchar *arg = *sources;
    g_autofree gchar *scheme = g_uri_parse_scheme(arg);
    const bool filename = command_line && !scheme;
    const bool local =
        filename ? (*arg && (g_path_is_absolute(arg) ||
                             g_application_command_line_get_cwd(command_line)))
                 : local_uri(arg);
    if (!local) {
      enqueue(inbox, {"", {}, true});
      return;
    }
    // Resolve relative paths against the sender's directory, even in an
    // existing window. A dropped URI is never a relative filename.
    g_ptr_array_add(files, command_line
                               ? g_application_command_line_create_file_for_arg(
                                     command_line, arg)
                               : g_file_new_for_uri(arg));
  }
  ox_open_files_enqueue(inbox, reinterpret_cast<GFile **>(files->pdata),
                        files->len);
}

// GApplication::open gets GFiles after conversion. Reject remote sources
// while the desktop's Open request still contains the original URI list.
static GDBusMessage *check_open(GDBusConnection *connection,
                                GDBusMessage *message, gboolean incoming,
                                gpointer path) {
  if (!incoming ||
      g_dbus_message_get_message_type(message) !=
          G_DBUS_MESSAGE_TYPE_METHOD_CALL ||
      g_strcmp0(g_dbus_message_get_path(message),
                static_cast<const gchar *>(path)) ||
      g_strcmp0(g_dbus_message_get_member(message), "Open"))
    return message;
  const gchar *interface = g_dbus_message_get_interface(message);
  if (g_strcmp0(interface, "org.freedesktop.Application") &&
      g_strcmp0(interface, "org.gtk.Application"))
    return message;
  GVariant *body = g_dbus_message_get_body(message);
  if (!body || !g_variant_n_children(body))
    return message;
  g_autoptr(GVariant) uris = g_variant_get_child_value(body, 0);
  if (!g_variant_is_of_type(uris, G_VARIANT_TYPE_STRING_ARRAY))
    return message;
  GVariantIter iter;
  g_variant_iter_init(&iter, uris);
  const gchar *uri;
  while (g_variant_iter_next(&iter, "&s", &uri)) {
    if (local_uri(uri))
      continue;
    if (!(g_dbus_message_get_flags(message) &
          G_DBUS_MESSAGE_FLAGS_NO_REPLY_EXPECTED)) {
      g_autoptr(GDBusMessage) reply = g_dbus_message_new_method_error_literal(
          message, "org.freedesktop.DBus.Error.InvalidArgs",
          "请选择本机文件。");
      g_dbus_connection_send_message(
          connection, reply, G_DBUS_SEND_MESSAGE_FLAGS_NONE, nullptr, nullptr);
    }
    g_object_unref(message);
    return nullptr;
  }
  return message;
}

guint ox_open_files_guard_bus(GDBusConnection *connection, const gchar *path) {
  return g_dbus_connection_add_filter(connection, check_open, g_strdup(path),
                                      g_free);
}
