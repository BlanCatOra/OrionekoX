#ifndef OX_WORKSPACE_PLAYER_H_
#define OX_WORKSPACE_PLAYER_H_

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace ox {

struct WorkspaceMediaInput {
  std::wstring path;
  std::string digest;
  std::string extension;
  int64_t byte_count;
  int64_t start_ms;
  int64_t duration_ms;
  bool video;
};

struct WorkspaceMediaFrame {
  unsigned width;
  unsigned height;
  std::vector<uint8_t> pixels;
};

struct WorkspaceMediaState {
  int64_t position_ms = 0;
  int64_t duration_ms = 0;
  unsigned width = 0;
  unsigned height = 0;
  bool ready = false;
  bool playing = false;
  bool paused = false;
  std::string error;
};

class WorkspacePlayer {
public:
  using Publish =
      std::function<void(std::shared_ptr<const WorkspaceMediaFrame>)>;

  WorkspacePlayer(WorkspaceMediaInput input, Publish publish);
  ~WorkspacePlayer();

  WorkspaceMediaState state() const;
  void SetPaused(bool paused);
  void Stop();
  bool finished() const { return finished_.load(); }

private:
  void Work();
  std::string Play();

  WorkspaceMediaInput input_;
  Publish publish_;
  mutable std::mutex mutex_;
  std::condition_variable signal_;
  WorkspaceMediaState state_;
  std::atomic<bool> stopped_{false};
  std::atomic<bool> requested_pause_{false};
  std::atomic<bool> finished_{false};
  std::thread worker_;
};

} // namespace ox

#endif // OX_WORKSPACE_PLAYER_H_
