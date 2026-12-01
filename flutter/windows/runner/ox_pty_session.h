#ifndef RUNNER_OX_PTY_SESSION_H_
#define RUNNER_OX_PTY_SESSION_H_

#include <windows.h>

#include <memory>
#include <string>
#include <thread>

#pragma push_macro("small")
#undef small
#include "ox_terminal_screen.h"
#pragma pop_macro("small")

namespace ox {
std::wstring FindPowerShell();

class PtySession {
public:
  PtySession(int rows, int columns, int history);
  ~PtySession();

  bool Start(const std::wstring &program, const std::wstring &directory);
  bool Write(const std::string &text);
  bool Flush();
  bool Resize(int rows, int columns);
  bool Poll();
  void Stop();
  bool alive() const { return process_ != nullptr; }

  Terminal screen;
  std::string id, name, cwd, shell, agent;
  DWORD pid = 0;
  int exit_code = -1;
  bool selected = false;

private:
  void Close();

  HANDLE input_ = nullptr, output_ = nullptr, process_ = nullptr,
         job_ = nullptr;
  HPCON console_ = nullptr;
  std::string pending_;
  std::thread closing_console_;
};
} // namespace ox
#endif // RUNNER_OX_PTY_SESSION_H_
