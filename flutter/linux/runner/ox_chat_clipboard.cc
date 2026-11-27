#include "ox_chat_clipboard.h"

#include <cstring>
#include <gtk/gtk.h>
#include <initializer_list>
#include <memory>

namespace {
struct Read {
  FlMethodCall *call;
  gint64 image_limit;
  GdkAtom target = GDK_NONE;
  ~Read() { g_object_unref(call); }
};
void fail(Read *read, const char *message) {
  fl_method_call_respond_error(read->call, "clipboard", message, nullptr,
                               nullptr);
}
void text_received(GtkClipboard *, const gchar *text, gpointer data) {
  std::unique_ptr<Read> read(static_cast<Read *>(data));
  g_autoptr(FlValue) reply = fl_value_new_map();
  if (text)
    fl_value_set_string_take(reply, "text", fl_value_new_string(text));
  fl_method_call_respond_success(read->call, reply, nullptr);
}
void contents_received(GtkClipboard *, GtkSelectionData *selection,
                       gpointer data) {
  std::unique_ptr<Read> read(static_cast<Read *>(data));
  gint length = gtk_selection_data_get_length(selection);
  const guchar *bytes = gtk_selection_data_get_data(selection);
  if (!bytes || length <= 0) {
    fail(read.get(), "剪贴板内容已更改，请重新复制。");
    return;
  }
  g_autoptr(FlValue) reply = fl_value_new_map();
  GdkAtom target = gtk_selection_data_get_target(selection);
  if (target == gdk_atom_intern_static_string("image/png")) {
    if (length > read->image_limit) {
      fail(read.get(), "剪贴板图片超过附件大小上限。");
      return;
    }
    fl_value_set_string_take(reply, "png",
                             fl_value_new_uint8_list(bytes, length));
  } else {
    constexpr gint max_uri_list_bytes = 256 * 1024;
    if (length > max_uri_list_bytes || std::memchr(bytes, 0, length) ||
        !g_utf8_validate(reinterpret_cast<const char *>(bytes), length,
                         nullptr)) {
      fail(read.get(), "剪贴板中的文件列表无法读取。");
      return;
    }
    g_autofree gchar *list =
        g_strndup(reinterpret_cast<const char *>(bytes), length);
    gchar *uris = list;
    if (target ==
        gdk_atom_intern_static_string("x-special/gnome-copied-files")) {
      gchar *end = std::strchr(list, '\n');
      if (!end) {
        fail(read.get(), "剪贴板中的文件列表无法读取。");
        return;
      }
      *end = '\0';
      g_strchomp(list);
      if (!(g_str_equal(list, "copy") || g_str_equal(list, "cut"))) {
        fail(read.get(), "剪贴板中的文件列表无法读取。");
        return;
      }
      uris = end + 1;
    }
    g_auto(GStrv) items = g_uri_list_extract_uris(uris);
    if (target == gdk_atom_intern_static_string("text/uri-list") && items &&
        items[0]) {
      bool links = true;
      for (gchar **uri = items; *uri; ++uri) {
        const gchar *scheme = g_uri_peek_scheme(*uri);
        if (!scheme || (g_ascii_strcasecmp(scheme, "https") != 0 &&
                        g_ascii_strcasecmp(scheme, "http") != 0)) {
          links = false;
          break;
        }
      }
      if (links) {
        g_autofree gchar *text = g_strjoinv("\n", items);
        fl_value_set_string_take(reply, "text", fl_value_new_string(text));
        fl_method_call_respond_success(read->call, reply, nullptr);
        return;
      }
    }
    g_autoptr(FlValue) paths = fl_value_new_list();
    for (gchar **uri = items; uri && *uri; ++uri) {
      g_autofree gchar *host = nullptr;
      g_autofree gchar *path = g_filename_from_uri(*uri, &host, nullptr);
      if (!path || !g_utf8_validate(path, -1, nullptr) ||
          (host && *host && g_ascii_strcasecmp(host, "localhost") != 0)) {
        fail(read.get(), "请选择剪贴板中的本机文件。");
        return;
      }
      fl_value_append_take(paths, fl_value_new_string(path));
    }
    if (!fl_value_get_length(paths)) {
      fail(read.get(), "剪贴板中没有可加入草稿的文件。");
      return;
    }
    fl_value_set_string(reply, "paths", paths);
  }
  fl_method_call_respond_success(read->call, reply, nullptr);
}
gboolean request_content(gpointer data) {
  auto *read = static_cast<Read *>(data);
  auto *clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (read->target == GDK_NONE)
    gtk_clipboard_request_text(clipboard, text_received, read);
  else
    gtk_clipboard_request_contents(clipboard, read->target, contents_received,
                                   read);
  return G_SOURCE_REMOVE;
}
void targets_received(GtkClipboard *, GdkAtom *atoms, gint count,
                      gpointer data) {
  auto *read = static_cast<Read *>(data);
  // 文件管理器也可能为选中的图片提供缩略图。优先保留原件路径。
  for (const char *name :
       {"text/uri-list", "x-special/gnome-copied-files", "image/png"}) {
    GdkAtom candidate = gdk_atom_intern_static_string(name);
    for (gint i = 0; i < count; ++i) {
      if (atoms[i] == candidate) {
        read->target = candidate;
        break;
      }
    }
    if (read->target != GDK_NONE)
      break;
  }
  // X11 完成 TARGETS 转换后才可在同一接收窗口发起下一次转换。
  g_idle_add(request_content, read);
}
} // namespace

void ox_chat_clipboard_read(FlMethodCall *call) {
  FlValue *limit = fl_method_call_get_args(call);
  if (!limit || fl_value_get_type(limit) != FL_VALUE_TYPE_INT ||
      fl_value_get_int(limit) <= 0) {
    fl_method_call_respond_error(call, "argument", "附件大小上限无效。",
                                 nullptr, nullptr);
    return;
  }
  auto *read =
      new Read{FL_METHOD_CALL(g_object_ref(call)), fl_value_get_int(limit)};
  gtk_clipboard_request_targets(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD),
                                targets_received, read);
}
