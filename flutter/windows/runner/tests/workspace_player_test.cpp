#include "ox_workspace_player.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <iostream>
#include <string>
#include <string_view>
#include <thread>

namespace {
using namespace std::chrono_literals;

template <typename Predicate>
bool Wait(Predicate predicate, std::chrono::milliseconds timeout) {
  const auto end = std::chrono::steady_clock::now() + timeout;
  while (std::chrono::steady_clock::now() < end) {
    if (predicate())
      return true;
    std::this_thread::sleep_for(25ms);
  }
  return predicate();
}

int Fail(const char *message, const ox::WorkspaceMediaState &state) {
  std::cerr << message << ": " << state.error << " at " << state.position_ms
            << '\n';
  return 1;
}
} // namespace

int wmain(int argc, wchar_t **argv) {
  if (argc != 4)
    return 2;
  const std::wstring_view wide_digest(argv[2]);
  std::string digest;
  digest.reserve(wide_digest.size());
  for (const wchar_t digit : wide_digest) {
    if ((digit < L'0' || digit > L'9') && (digit < L'a' || digit > L'f'))
      return 2;
    digest.push_back(static_cast<char>(digit));
  }
  ox::WorkspaceMediaInput input{argv[1], digest, "mp4", _wtoi64(argv[3]),
                                400,     4000,   true};
  std::atomic<int> displayed{0};
  ox::WorkspacePlayer player(input, [&displayed](const auto &frame) {
    if (frame->width != 160 || frame->height != 96 ||
        frame->pixels.size() != 160 * 96 * 4)
      return;
    const size_t center = (48 * 160 + 80) * 4;
    if (std::max({frame->pixels[center], frame->pixels[center + 1],
                  frame->pixels[center + 2]}) > 70 &&
        frame->pixels[center + 3] == 255) {
      ++displayed;
    }
  });
  if (!Wait([&] { return player.finished() || displayed > 1; }, 12s) ||
      displayed <= 1) {
    return Fail("Workspace player did not decode frames", player.state());
  }
  const auto playing = player.state();
  if (!playing.ready || !playing.playing || playing.duration_ms < 3900 ||
      playing.position_ms < 350 || playing.position_ms > 3000) {
    return Fail("Workspace player did not seek and start", playing);
  }
  player.SetPaused(true);
  if (!Wait([&] { return player.state().paused; }, 600ms)) {
    return Fail("Workspace player did not pause", player.state());
  }
  const auto paused = player.state();
  std::this_thread::sleep_for(200ms);
  if (player.state().position_ms - paused.position_ms > 80 ||
      player.state().playing) {
    return Fail("Paused position advanced", player.state());
  }
  player.SetPaused(false);
  if (!Wait(
          [&] { return player.state().position_ms > paused.position_ms + 180; },
          1s)) {
    return Fail("Workspace player did not resume", player.state());
  }
  player.Stop();
  if (!Wait([&] { return player.finished(); }, 2s) || player.state().playing) {
    return Fail("Workspace player did not stop", player.state());
  }

  ++input.byte_count;
  ox::WorkspacePlayer changed(input, [](const auto &) {});
  if (!Wait([&] { return changed.finished(); }, 2s) || changed.state().ready ||
      changed.state().error.empty()) {
    return Fail("Changed document was accepted", changed.state());
  }
  std::cout << "Windows Media Foundation verified decoded frames, seek, pause, "
               "resume and stop\n";
  return 0;
}
