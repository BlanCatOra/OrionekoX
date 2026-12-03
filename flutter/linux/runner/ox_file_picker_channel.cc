#include "ox_file_picker_channel.h"
#include "ox_document_writer.h"

#include <initializer_list>
#include <string>

namespace {
struct Picker {
  GWeakRef window;
  GtkFileChooserNative* dialog = nullptr;
  FlMethodCall* call = nullptr;
  bool saving = false;
};

void finish(Picker* picker, FlValue* value) {
  g_autoptr(FlMethodCall) call = g_steal_pointer(&picker->call);
  if (picker->dialog != nullptr) {
    g_signal_handlers_disconnect_by_data(picker->dialog, picker);
    gtk_native_dialog_destroy(GTK_NATIVE_DIALOG(picker->dialog));
    g_clear_object(&picker->dialog);
  }
  if (call != nullptr) fl_method_call_respond_success(call, value, nullptr);
}

void on_response(GtkNativeDialog* dialog, gint response, gpointer data) {
  auto* picker = static_cast<Picker*>(data);
  if (response != GTK_RESPONSE_ACCEPT) {
    finish(picker, nullptr);
    return;
  }
  auto* chooser = GTK_FILE_CHOOSER(dialog);
  if (picker->saving) {
    g_autofree gchar* path = gtk_file_chooser_get_filename(chooser);
    g_autoptr(FlValue) value = path != nullptr ? fl_value_new_string(path) : nullptr;
    finish(picker, value);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_list();
  GSList* files = gtk_file_chooser_get_filenames(chooser);
  for (GSList* it = files; it != nullptr; it = it->next) {
    fl_value_append_take(result, fl_value_new_string(static_cast<const gchar*>(it->data)));
  }
  g_slist_free_full(files, g_free);
  finish(picker, result);
}

void on_parent_destroy(GtkWidget*, gpointer data) {
  finish(static_cast<Picker*>(data), nullptr);
}

void dispose_picker(gpointer data) {
  auto* picker = static_cast<Picker*>(data);
  g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&picker->window));
  if (window != nullptr) g_signal_handlers_disconnect_by_data(window, picker);
  finish(picker, nullptr);
  g_weak_ref_clear(&picker->window);
  delete picker;
}

FlValue* option(FlValue* args, const char* key, FlValueType type) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return nullptr;
  FlValue* value = fl_value_lookup_string(args, key);
  return value != nullptr && fl_value_get_type(value) == type ? value : nullptr;
}

void add_extension(GtkFileFilter* filter, const char* ext) {
  if (*ext == '\0') return;
  // Keep a single glob per suffix so the same filter can travel to a portal.
  std::string pattern = "*.";
  for (; *ext; ++ext) {
    if (g_ascii_isalpha(*ext)) {
      pattern += '[';
      pattern += g_ascii_tolower(*ext);
      pattern += g_ascii_toupper(*ext);
      pattern += ']';
    } else if (g_ascii_isdigit(*ext)) {
      pattern += *ext;
    } else {
      return;
    }
  }
  gtk_file_filter_add_pattern(filter, pattern.c_str());
}

void add_filter(GtkFileChooser* chooser, bool images, FlValue* extensions) {
  if (!images && extensions == nullptr) return;
  GtkFileFilter* filter = gtk_file_filter_new();
  gtk_file_filter_set_name(filter, images ? "图片" : "支持的文件");
  if (images) {
    for (const auto mime : {"image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp"}) {
      gtk_file_filter_add_mime_type(filter, mime);
    }
    for (const auto ext : {"png", "jpg", "jpeg", "gif", "webp", "bmp"}) {
      add_extension(filter, ext);
    }
  } else {
    for (size_t i = 0; i < fl_value_get_length(extensions); ++i) {
      FlValue* value = fl_value_get_list_value(extensions, i);
      if (fl_value_get_type(value) != FL_VALUE_TYPE_STRING) continue;
      add_extension(filter, fl_value_get_string(value));
    }
  }
  gtk_file_chooser_add_filter(chooser, filter);
}

void handle_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* picker = static_cast<Picker*>(data);
  const char* method = fl_method_call_get_name(call);
  if (g_str_equal(method, "commitPreparedFile")) {
    FlValue* args = fl_method_call_get_args(call);
    FlValue* path = option(args, "path", FL_VALUE_TYPE_STRING);
    FlValue* staged = option(args, "stagedPath", FL_VALUE_TYPE_STRING);
    ox_commit_prepared_file(call, path ? fl_value_get_string(path) : nullptr,
                            staged ? fl_value_get_string(staged) : nullptr);
    return;
  }
  const bool images = g_str_equal(method, "pickImages");
  const bool saving = g_str_equal(method, "saveFile");
  const bool directory = g_str_equal(method, "pickDirectory");
  if (!images && !saving && !directory && !g_str_equal(method, "pickFiles")) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  if (picker->call != nullptr) {
    fl_method_call_respond_error(call, "PICKER_BUSY", "文件选择器已打开。", nullptr, nullptr);
    return;
  }
  g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(&picker->window));
  if (window == nullptr || gtk_widget_in_destruction(GTK_WIDGET(window))) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  GtkFileChooserAction action = GTK_FILE_CHOOSER_ACTION_OPEN;
  const char* title = images ? "选择图片" : "选择文件";
  if (saving) {
    action = GTK_FILE_CHOOSER_ACTION_SAVE;
    title = "保存文件";
  } else if (directory) {
    action = GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER;
    title = "选择文件夹";
  }
  auto* dialog = gtk_file_chooser_native_new(
      title, GTK_WINDOW(window), action, saving ? "保存" : "打开", "取消");
  auto* chooser = GTK_FILE_CHOOSER(dialog);
  auto* args = fl_method_call_get_args(call);
  gtk_native_dialog_set_modal(GTK_NATIVE_DIALOG(dialog), TRUE);
  gtk_file_chooser_set_local_only(chooser, TRUE);
  if (saving) {
    gtk_file_chooser_set_do_overwrite_confirmation(chooser, TRUE);
    FlValue* name = option(args, "suggestedName", FL_VALUE_TYPE_STRING);
    if (name != nullptr) {
      g_autofree gchar* basename = g_path_get_basename(fl_value_get_string(name));
      gtk_file_chooser_set_current_name(chooser, basename);
    }
  } else {
    FlValue* multiple = option(args, "allowMultiple", FL_VALUE_TYPE_BOOL);
    gtk_file_chooser_set_select_multiple(chooser, multiple != nullptr && fl_value_get_bool(multiple));
  }
  add_filter(chooser, images, option(args, "extensions", FL_VALUE_TYPE_LIST));
  picker->call = FL_METHOD_CALL(g_object_ref(call));
  picker->dialog = dialog;
  picker->saving = saving;
  g_signal_connect(dialog, "response", G_CALLBACK(on_response), picker);
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}
}  // namespace

void ox_register_file_picker_channel(FlBinaryMessenger* messenger, GtkWindow* parent) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(messenger, "orionekox/file_picker", FL_METHOD_CODEC(codec));
  auto* picker = new Picker();
  g_weak_ref_init(&picker->window, G_OBJECT(parent));
  g_signal_connect(parent, "destroy", G_CALLBACK(on_parent_destroy), picker);
  fl_method_channel_set_method_call_handler(channel, handle_call, picker, dispose_picker);
}
