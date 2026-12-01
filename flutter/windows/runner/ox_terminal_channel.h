#ifndef RUNNER_OX_TERMINAL_CHANNEL_H_
#define RUNNER_OX_TERMINAL_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

namespace ox {
class TerminalChannel {
public:
  static constexpr UINT_PTR timer_id = 0x4f58;

  TerminalChannel(flutter::BinaryMessenger *messenger, HWND window);
  ~TerminalChannel();
  void Poll();

private:
  struct State;
  std::unique_ptr<State> state_;
};
} // namespace ox
#endif // RUNNER_OX_TERMINAL_CHANNEL_H_
