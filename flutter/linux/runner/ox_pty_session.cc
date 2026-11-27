#include "ox_pty_session.h"

#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <fcntl.h>
#include <glib-unix.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

namespace {
void remove_source(guint &id) {
  if (id != 0) {
    g_source_remove(id);
    id = 0;
  }
}

// GLib has installed the slave on stdin/stdout/stderr before this child hook.
void attach_terminal(gpointer) {
  sigset_t mask;
  sigemptyset(&mask);
  sigprocmask(SIG_SETMASK, &mask, nullptr);
  for (int sig : {SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGTERM, SIGTSTP, SIGTTIN,
                  SIGTTOU, SIGCHLD, SIGWINCH})
    signal(sig, SIG_DFL);
  if (setsid() < 0 || ioctl(STDIN_FILENO, TIOCSCTTY, 0) < 0)
    _exit(125);
}
} // namespace

OxPtySession::OxPtySession(int rows, int columns, int history)
    : screen(rows, columns, history) {}

OxPtySession::~OxPtySession() {
  remove_source(frame_);
  remove_source(input_);
  remove_source(writable_);
  remove_source(child_);
  if (alive()) {
    cleanup_jobs(true);
    // Reap asynchronously if the kernel is still delivering SIGKILL.
    if (waitpid(pid, nullptr, WNOHANG) == 0) {
      g_child_watch_add(pid, [](GPid, gint, gpointer) {}, nullptr);
    }
  }
  if (master_ >= 0)
    close(master_);
  if (child_fd_ >= 0)
    close(child_fd_);
}

bool OxPtySession::start(const std::string &program,
                         const std::string &directory, GError **error) {
  int rows, columns, slave;
  vterm_get_size(screen.vt, &rows, &columns);
  winsize grid{};
  grid.ws_row = rows;
  grid.ws_col = columns;
  master_ = posix_openpt(O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
  char path[128];
  if (master_ < 0 || grantpt(master_) < 0 || unlockpt(master_) < 0) {
    g_set_error_literal(error, G_SPAWN_ERROR, G_SPAWN_ERROR_FAILED,
                        g_strerror(errno));
    return false;
  }
  const int lookup_error = ptsname_r(master_, path, sizeof(path));
  if (lookup_error != 0 ||
      (slave = open(path, O_RDWR | O_NOCTTY | O_CLOEXEC)) < 0) {
    g_set_error_literal(error, G_SPAWN_ERROR, G_SPAWN_ERROR_FAILED,
                        g_strerror(lookup_error ? lookup_error : errno));
    return false;
  }
  termios settings{};
  if (tcgetattr(slave, &settings) < 0 || ioctl(slave, TIOCSWINSZ, &grid) < 0) {
    g_set_error_literal(error, G_SPAWN_ERROR, G_SPAWN_ERROR_FAILED,
                        g_strerror(errno));
    close(slave);
    return false;
  }
  settings.c_iflag |= IUTF8;
  if (tcsetattr(slave, TCSANOW, &settings) < 0) {
    g_set_error_literal(error, G_SPAWN_ERROR, G_SPAWN_ERROR_FAILED,
                        g_strerror(errno));
    close(slave);
    return false;
  }
  shell = program;
  initial_cwd = directory;
  gchar *argv[] = {const_cast<char *>(shell.c_str()), const_cast<char *>("-i"),
                   nullptr};
  g_auto(GStrv) env = g_get_environ();
  env = g_environ_setenv(env, "TERM", "xterm-256color", TRUE);
  env = g_environ_setenv(env, "COLORTERM", "truecolor", TRUE);
  GPid child;
  gboolean started = g_spawn_async_with_fds(
      directory.c_str(), argv, env, G_SPAWN_DO_NOT_REAP_CHILD, attach_terminal,
      nullptr, &child, slave, slave, slave, error);
  close(slave);
  if (!started)
    return false;
  pid = child;
  input_ = g_unix_fd_add(
      master_, GIOCondition(G_IO_IN | G_IO_HUP | G_IO_ERR),
      [](gint, GIOCondition, gpointer data) -> gboolean {
        auto *self = static_cast<OxPtySession *>(data);
        const bool open = self->drain(64 * 1024);
        if (!self->frame_) {
          self->frame_ = g_timeout_add(
              16,
              [](gpointer data) -> gboolean {
                auto *self = static_cast<OxPtySession *>(data);
                self->frame_ = 0;
                self->notify(false);
                return G_SOURCE_REMOVE;
              },
              self);
        }
        if (!open)
          self->input_ = 0;
        return open;
      },
      this);
  // The UI thread owns waitpid; the session leader's ID stays reserved until
  // its remaining PTY jobs have been collected. Older kernels use the timer.
#if defined(SYS_pidfd_open)
  child_fd_ = syscall(SYS_pidfd_open, pid, 0);
#endif
  if (child_fd_ >= 0) {
    child_ = g_unix_fd_add(
        child_fd_, GIOCondition(G_IO_IN | G_IO_HUP | G_IO_ERR),
        [](gint, GIOCondition, gpointer data) -> gboolean {
          return static_cast<OxPtySession *>(data)->watch_exit();
        },
        this);
  } else {
    child_ = g_timeout_add(
        80,
        [](gpointer data) -> gboolean {
          return static_cast<OxPtySession *>(data)->watch_exit();
        },
        this);
  }
  return true;
}

bool OxPtySession::watch_exit() {
  siginfo_t info{};
  int observed = waitid(P_PID, pid, &info, WEXITED | WNOHANG | WNOWAIT);
  if ((observed == 0 && info.si_pid == 0) || (observed < 0 && errno != ECHILD))
    return true;
  child_ = 0;
  if (observed == 0) {
    cleanup_jobs(false);
    int status;
    pid_t reaped;
    do {
      reaped = waitpid(pid, &status, 0);
    } while (reaped < 0 && errno == EINTR);
    if (reaped == pid)
      exit_code =
          WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
  }
  // Drain the kernel PTY backlog. A writer holding a duplicated slave must
  // never keep the GTK main loop inside this callback.
  drain(256 * 1024);
  remove_source(input_);
  remove_source(writable_);
  remove_source(frame_);
  close(master_);
  master_ = -1;
  if (child_fd_ >= 0) {
    close(child_fd_);
    child_fd_ = -1;
  }
  notify(false);
  notify(true);
  return false;
}

bool OxPtySession::drain(size_t budget) {
  char buffer[8192];
  while (budget > 0) {
    ssize_t n = read(master_, buffer, std::min(budget, sizeof(buffer)));
    if (n > 0) {
      vterm_input_write(screen.vt, buffer, n);
      vterm_screen_flush_damage(screen.screen);
      if (!screen.output.empty())
        flush_terminal();
      budget -= n;
    } else if (n < 0 && errno == EINTR) {
      continue;
    } else {
      return n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK);
    }
  }
  return true;
}

bool OxPtySession::write(const std::string &text) {
  if (master_ < 0 || exit_code >= 0)
    return false;
  if (sent_ > 0) {
    pending_.erase(0, sent_);
    sent_ = 0;
  }
  if (text.size() + pending_.size() > 8 * 1024 * 1024)
    return false;
  pending_ += text;
  if (!flush())
    return false;
  if (!pending_.empty() && !writable_) {
    writable_ = g_unix_fd_add(
        master_, GIOCondition(G_IO_OUT | G_IO_HUP | G_IO_ERR),
        [](gint, GIOCondition, gpointer data) -> gboolean {
          auto *self = static_cast<OxPtySession *>(data);
          if (self->flush() && !self->pending_.empty())
            return G_SOURCE_CONTINUE;
          self->writable_ = 0;
          return G_SOURCE_REMOVE;
        },
        this);
  }
  return true;
}

bool OxPtySession::flush() {
  while (sent_ < pending_.size()) {
    ssize_t n =
        ::write(master_, pending_.data() + sent_, pending_.size() - sent_);
    if (n > 0) {
      sent_ += n;
      continue;
    }
    if (n < 0 && errno == EINTR)
      continue;
    if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
      return true;
    pending_.clear();
    sent_ = 0;
    return false;
  }
  pending_.clear();
  sent_ = 0;
  return true;
}

bool OxPtySession::flush_terminal() {
  std::string bytes;
  bytes.swap(screen.output);
  return write(bytes);
}

bool OxPtySession::resize(int rows, int columns) {
  winsize grid{};
  grid.ws_row = rows;
  grid.ws_col = columns;
  if (master_ < 0 || ioctl(master_, TIOCSWINSZ, &grid) < 0)
    return false;
  screen.resize(rows, columns);
  return true;
}

void OxPtySession::cleanup_jobs(bool leader_running) {
  // Background jobs can have their own process group within our PTY session.
  if (pid <= 1)
    return;
  siginfo_t info{};
  int observed;
  do {
    observed = waitid(P_PID, pid, &info, WEXITED | WNOHANG | WNOWAIT);
  } while (observed < 0 && errno == EINTR);
  if (observed < 0)
    return;
  if (leader_running && info.si_pid == 0) {
#if defined(SYS_pidfd_send_signal)
    if (child_fd_ >= 0)
      syscall(SYS_pidfd_send_signal, child_fd_, SIGKILL, nullptr, 0);
    else
#endif
      kill(pid, SIGKILL);
  }
  g_autoptr(GDir) processes = g_dir_open("/proc", 0, nullptr);
  if (!processes)
    return;
  while (const char *name = g_dir_read_name(processes)) {
    char *end;
    long child = strtol(name, &end, 10);
    if (*end || child <= 1 || child > G_MAXINT || child == pid ||
        getsid(child) != pid)
      continue;
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
    int child_fd = syscall(SYS_pidfd_open, child, 0);
    if (child_fd >= 0) {
      if (getsid(child) == pid)
        syscall(SYS_pidfd_send_signal, child_fd, SIGKILL, nullptr, 0);
      close(child_fd);
      continue;
    }
    if (errno != ENOSYS)
      continue;
#endif
    if (getsid(child) == pid)
      kill(child, SIGKILL);
  }
}

void OxPtySession::stop() {
  if (alive())
    cleanup_jobs(true);
}

std::string OxPtySession::cwd() const {
  if (!alive())
    return {};
  const std::string link = "/proc/" + std::to_string(pid) + "/cwd";
  g_autofree gchar *target = g_file_read_link(link.c_str(), nullptr);
  return target ? target : "";
}
