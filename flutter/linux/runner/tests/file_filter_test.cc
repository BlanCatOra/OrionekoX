// Exercise the runner's private filter on a real chooser (use xvfb-run headless).
#include "../ox_file_picker_channel.cc"

namespace {
void check(GtkFileFilter* filter, const std::string& name, bool expected,
           const char* mime = nullptr) {
  GtkFileFilterInfo info{};
  info.contains = gtk_file_filter_get_needed(filter);
  info.display_name = name.c_str();
  info.mime_type = mime;
  if (gtk_file_filter_filter(filter, &info) != expected) {
    g_error("Unexpected file filter result for %s", name.c_str());
  }
}

void variants(GtkFileFilter* filter, const std::string& ext) {
  for (unsigned mask = 0; mask < (1u << ext.size()); ++mask) {
    std::string name = "资料.";
    for (size_t i = 0; i < ext.size(); ++i) {
      name += (mask & (1u << i)) ? g_ascii_toupper(ext[i]) : ext[i];
    }
    check(filter, name, true);
    check(filter, name + ".txt", false);
  }
}
}  // namespace

int main(int argc, char** argv) {
  gtk_init(&argc, &argv);
  for (bool images : {false, true}) {
    g_autoptr(GtkFileChooserNative) dialog = gtk_file_chooser_native_new(
        nullptr, nullptr, GTK_FILE_CHOOSER_ACTION_OPEN, nullptr, nullptr);
    auto* chooser = GTK_FILE_CHOOSER(dialog);
    g_autoptr(FlValue) extensions = fl_value_new_list();
    for (const auto ext : {"ZiP", "json", "oxagent", "mp3", "", "*", "p?g"}) {
      fl_value_append_take(extensions, fl_value_new_string(ext));
    }
    add_filter(chooser, images, images ? nullptr : extensions);
    auto* filter = gtk_file_chooser_get_filter(chooser);
    g_assert_nonnull(filter);
    if (images) {
      for (const auto ext : {"png", "jpg", "jpeg", "gif", "webp", "bmp"}) {
        variants(filter, ext);
      }
      check(filter, "图片", true, "image/png");
      check(filter, "图片.zip", false);
    } else {
      for (const auto ext : {"zip", "json", "oxagent", "mp3"}) {
        variants(filter, ext);
      }
      for (const auto name : {"foo.", "foozip", "foo.zipp", "foo.png", "foo.mp4"}) {
        check(filter, name, false);
      }
    }
  }
}
