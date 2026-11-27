#pragma once

#include "ox_terminal_screen.h"
#include <functional>
#include <glib.h>
#include <memory>
#include <string>

class OxPtySession {
public:
  OxPtySession(int rows, int columns, int history);
  ~OxPtySession();
  bool start(const std::string &shell, const std::string &directory,
             GError **error);
  bool write(const std::string &text);
  bool flush_terminal();
  bool resize(int rows, int columns);
  void stop();
  std::string cwd() const;
  bool alive() const { return pid > 0 && master_ >= 0; }

  Terminal screen;
  std::string id, name, shell, initial_cwd, agent;
  bool selected = false;
  GPid pid = -1;
  int exit_code = -1;
  std::function<void(bool exited)> notify;

private:
  bool drain(size_t budget);
  bool watch_exit();
  bool flush();
  void cleanup_jobs(bool leader_running);
  int master_ = -1, child_fd_ = -1;
  guint input_ = 0, writable_ = 0, child_ = 0, frame_ = 0;
  std::string pending_;
  size_t sent_ = 0;
};
