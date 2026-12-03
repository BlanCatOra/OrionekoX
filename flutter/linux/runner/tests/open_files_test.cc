#include "../ox_open_files.cc"

namespace {
const char *local = "file:///tmp/%E6%B5%8B%20%23%25.md";
const char *host = "file://LOCALHOST/tmp/%E6%B5%8B%20%23%25.md";
const char *remote = "file://example.invalid/tmp/%E6%B5%8B%20%23%25.md";

void check_paths(OxOpenFiles &inbox, const std::vector<std::string> &paths) {
  g_assert_cmpuint(inbox.pending.size(), ==, 1);
  g_assert_true(inbox.pending.front().invalid == paths.empty());
  g_assert_true(inbox.pending.front().paths == paths);
  inbox.pending.clear();
}

int check_args(GApplication *, GApplicationCommandLine *command, gpointer) {
  OxOpenFiles inbox;
  const char *args[] = {"测 #%.md", host, nullptr};
  g_autofree gchar *path = g_build_filename(
      g_application_command_line_get_cwd(command), args[0], nullptr);
  ox_open_files_receive(&inbox, args, command);
  check_paths(inbox, {path, "/tmp/测 #%.md"});
  args[1] = remote;
  ox_open_files_receive(&inbox, args, command);
  check_paths(inbox, {});
  return 0;
}

bool accepted(const char *uri, const char *interface, const char *path = "/app",
              const char *method = "Open", bool incoming = true) {
  const char *uris[] = {local, uri, nullptr};
  auto *message =
      g_dbus_message_new_method_call(nullptr, path, interface, method);
  g_dbus_message_set_flags(message, G_DBUS_MESSAGE_FLAGS_NO_REPLY_EXPECTED);
  g_dbus_message_set_body(message, g_variant_new("(^as)", uris));
  char app_path[] = "/app";
  g_autoptr(GDBusMessage) result =
      check_open(nullptr, message, incoming, app_path);
  return result != nullptr;
}
} // namespace

int main(int argc, char **argv) {
  OxOpenFiles inbox;
  const char *drop[] = {local, nullptr};
  ox_open_files_receive(&inbox, drop);
  drop[0] = host;
  ox_open_files_receive(&inbox, drop);
  check_paths(inbox, {"/tmp/测 #%.md"});
  for (const auto bad :
       {remote, "file://localhost:80/tmp/a", "sftp://example.invalid/tmp/a",
        "file:///tmp/%00", "relative.md"}) {
    const char *mixed[] = {local, bad, nullptr};
    ox_open_files_receive(&inbox, mixed);
    check_paths(inbox, {});
  }

  // A desktop Open method still has the authority in its string array.
  for (const char *interface :
       {"org.freedesktop.Application", "org.gtk.Application"}) {
    g_assert_true(accepted(host, interface));
    g_assert_false(accepted(remote, interface));
    g_assert_true(accepted(remote, interface, "/another_app"));
    g_assert_true(accepted(remote, interface, "/app", "Activate"));
    g_assert_true(accepted(remote, interface, "/app", "Open", false));
  }
  g_assert_true(accepted(remote, "org.example.Other"));

  g_autoptr(GApplication) app =
      g_application_new(nullptr, G_APPLICATION_HANDLES_COMMAND_LINE);
  g_signal_connect(app, "command-line", G_CALLBACK(check_args), nullptr);
  return g_application_run(app, argc, argv);
}
