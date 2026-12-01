#include "ox_pty_session.h"

#include <chrono>
#include <iostream>
#include <thread>

int main() {
  const auto powershell = ox::FindPowerShell();
  wchar_t cwd[32768];
  const DWORD length = GetCurrentDirectoryW(ARRAYSIZE(cwd), cwd);
  if (powershell.empty() || length == 0 || length >= ARRAYSIZE(cwd)) {
    std::cerr << "PowerShell 7 and a working directory are required\n";
    return 1;
  }
  ox::PtySession session(24, 80, 1000);
  if (!session.Start(powershell, cwd)) {
    std::cerr << "ConPTY startup failed\n";
    return 2;
  }
  if (!session.Resize(28, 92) ||
      !session.Write("Write-Output ('OX_PTY_' + 'READY'); exit 7\r")) {
    std::cerr << "ConPTY resize or input failed\n";
    return 3;
  }
  const auto deadline =
      std::chrono::steady_clock::now() + std::chrono::seconds(20);
  while (session.alive() && std::chrono::steady_clock::now() < deadline) {
    session.Poll();
    std::this_thread::sleep_for(std::chrono::milliseconds(15));
  }
  const auto output = session.screen.historyText(24000);
  if (session.alive() || session.exit_code != 7 ||
      output.find("OX_PTY_READY") == std::string::npos) {
    std::cerr << "ConPTY running=" << session.alive() << " exit=" << session.exit_code
              << " textBytes=" << output.size() << " marker="
              << (output.find("OX_PTY_READY") != std::string::npos) << "\n";
    return 4;
  }
  std::cout << "PowerShell 7 input, resize, output and exit verified\n";
}
