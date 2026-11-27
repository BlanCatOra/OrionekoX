#include "ox_pty_session.h"

#include <cstring>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

namespace {
void until(const std::function<bool()> &done) {
  const gint64 deadline = g_get_monotonic_time() + 5 * G_TIME_SPAN_SECOND;
  while (!done() && g_get_monotonic_time() < deadline) {
    g_main_context_iteration(nullptr, false);
    g_usleep(1000);
  }
  g_assert_true(done());
}

void contains(OxPtySession &session, const char *needle) {
  until([&] {
    return session.screen.transcript().find(needle) != std::string::npos;
  });
}

void open_shell(OxPtySession &session) {
  g_autoptr(GError) error = nullptr;
  session.notify = [](bool) {};
  g_assert_true(session.start("/bin/sh", "/tmp", &error));
  g_assert_no_error(error);
  g_assert_true(session.write("stty -echo; printf '\\nREADY\\n'\n"));
  contains(session, "\nREADY\n");
}

void session_lifecycle() {
  g_setenv("ENV", "/dev/null", true);
  g_setenv("PS1", "> ", true);
  OxPtySession first(24, 80, 500), second(25, 90, 500);
  open_shell(first);
  open_shell(second);
  std::vector<std::string> final_events;
  first.notify = [&](bool exited) {
    if (exited)
      final_events.emplace_back("exit");
    else if (!first.alive())
      final_events.emplace_back(first.screen.transcript());
  };
  g_assert_cmpint(getsid(first.pid), ==, first.pid);
  g_assert_cmpint(getpgid(first.pid), ==, first.pid);
  g_assert_true(first.write(
      "test -t 0 && test -t 1 && test -t 2 && printf 'TTY:' && stty size\n"));
  contains(first, "TTY:24 80");
  g_assert_true(first.resize(38, 74));
  g_assert_true(
      first.write("printf 'grid:'; stty size; printf '栖木🌿'; cd /\n"));
  contains(first, "grid:38 74");
  contains(first, "栖木🌿");
  until([&] { return first.cwd() == "/"; });
  g_assert_true(second.write("printf 'other:'; stty size\n"));
  contains(second, "other:25 90");
  g_assert_true(second.screen.transcript().find("栖木") == std::string::npos);
  g_assert_true(first.write("sleep 60\n"));
  until([&] {
    std::string link = "/proc/" + std::to_string(first.pid) + "/stat";
    g_autofree char *stat = nullptr;
    if (!g_file_get_contents(link.c_str(), &stat, nullptr, nullptr))
      return false;
    char *end = strrchr(stat, ')');
    int foreground = 0;
    return end && sscanf(end + 2, "%*c %*d %*d %*d %*d %d", &foreground) == 1 &&
           foreground > 0 && foreground != first.pid;
  });
  vterm_keyboard_unichar(first.screen.vt, 'c', VTERM_MOD_CTRL);
  g_assert_true(first.flush_terminal());
  g_assert_true(first.write("printf 'signal:%s\\n' \"$?\"; exit 23\n"));
  until([&] { return first.exit_code == 23; });
  contains(first, "signal:130");
  g_assert_cmpuint(final_events.size(), ==, 2);
  g_assert_true(final_events[0].find("signal:130") != std::string::npos);
  g_assert_cmpstr(final_events[1].c_str(), ==, "exit");
  g_assert_false(first.write("late"));
  g_assert_true(second.write("printf 'still-here\\n'\n"));
  contains(second, "still-here");
  second.stop();
  until([&] { return second.exit_code == 128 + SIGKILL; });
}

void close_cleans_jobs() {
  g_autofree char *file = nullptr;
  int tmp = g_file_open_tmp("ox-pty-job-XXXXXX", &file, nullptr);
  g_assert_cmpint(tmp, >=, 0);
  close(tmp);
  pid_t shell, job = -1;
  {
    OxPtySession session(8, 36, 500);
    open_shell(session);
    shell = session.pid;
    g_autofree gchar *path = g_shell_quote(file);
    g_assert_true(session.write("sleep 60 & printf '%s' \"$!\" > " +
                                std::string(path) + "\n"));
    until([&] {
      g_autofree char *content = nullptr;
      if (!g_file_get_contents(file, &content, nullptr, nullptr))
        return false;
      job = atoi(content);
      return job > 0 && getsid(job) == shell;
    });
  }
  unlink(file);
  until([&] { return kill(shell, 0) < 0 && errno == ESRCH; });
  until([&] {
    if (kill(job, 0) < 0 && errno == ESRCH)
      return true;
    const auto path = "/proc/" + std::to_string(job) + "/stat";
    g_autofree char *stat = nullptr;
    return g_file_get_contents(path.c_str(), &stat, nullptr, nullptr) &&
           strstr(stat, ") Z ");
  });
}

void close_after_immediate_exit() {
  OxPtySession other(8, 36, 500);
  open_shell(other);
  pid_t ended;
  {
    OxPtySession shell(8, 36, 500);
    open_shell(shell);
    ended = shell.pid;
    g_assert_true(shell.write("exit 19\n"));
    // Let the shell exit before its GTK child callback or window destructor.
    siginfo_t info{};
    int rc;
    do {
      rc = waitid(P_PID, ended, &info, WEXITED | WNOWAIT);
    } while (rc < 0 && errno == EINTR);
    g_assert_cmpint(rc, ==, 0);
    g_assert_cmpint(info.si_status, ==, 19);
  }
  until([&] { return kill(ended, 0) < 0 && errno == ESRCH; });
  g_assert_true(other.write("printf 'still-live\\n'\n"));
  contains(other, "still-live");
}

void spawn_failure() {
  OxPtySession session(24, 80, 500);
  g_autoptr(GError) error = nullptr;
  g_assert_false(session.start("/bin/sh", "/dev/null", &error));
  g_assert_error(error, G_SPAWN_ERROR, G_SPAWN_ERROR_CHDIR);
  g_assert_cmpint(session.pid, ==, -1);
}
} // namespace

int main(int argc, char **argv) {
  g_test_init(&argc, &argv, nullptr);
  g_test_add_func("/terminal/lifecycle", session_lifecycle);
  g_test_add_func("/terminal/close", close_cleans_jobs);
  g_test_add_func("/terminal/close-exited", close_after_immediate_exit);
  g_test_add_func("/terminal/spawn-error", spawn_failure);
  return g_test_run();
}
