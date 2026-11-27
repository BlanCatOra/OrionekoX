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

void ox_open_files_enqueue(OxOpenFiles *inbox, GFile **files, gint count) {
  if (count <= 0)
    return;
  g_autofree gchar *id = g_uuid_string_random();
  FileBatch batch{id, {}, false};
  for (gint i = 0; i < count; ++i) {
    g_autofree gchar *path = g_file_get_path(files[i]);
    if (!path || !g_utf8_validate(path, -1, nullptr)) {
      batch.invalid = true;
      break;
    }
    batch.paths.emplace_back(path);
  }
  for (const auto &queued : inbox->pending)
    if (queued.invalid == batch.invalid && queued.paths == batch.paths)
      return;
  inbox->pending.emplace_back(std::move(batch));
  if (inbox->channel)
    fl_method_channel_invoke_method(inbox->channel, "available", nullptr,
                                    nullptr, nullptr, nullptr);
}
