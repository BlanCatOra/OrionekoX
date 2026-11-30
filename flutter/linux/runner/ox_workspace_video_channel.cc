#include "ox_workspace_video_channel.h"

#include <cstring>

#ifdef OX_HAVE_MPV

#include <dlfcn.h>
#include <fcntl.h>
#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/stream_cb.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <tuple>
#include <utility>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;
using namespace std::chrono_literals;
constexpr int64_t kFileLimit = 128ll * 1024 * 1024;
constexpr int kTextureSide = 1280;
constexpr int kTexturePixels = 1280 * 720;
constexpr int64_t kStartLimitMs = 0x7fffffff;
constexpr char kManagedDirectory[] = "oxworkspace-documents";
constexpr char kVerifiedUri[] = "oxworkspace://verified";

#define OX_MPV_FUNCTIONS(X)                                                    \
  X(mpv_client_api_version)                                                    \
  X(mpv_create)                                                                \
  X(mpv_initialize)                                                            \
  X(mpv_terminate_destroy)                                                     \
  X(mpv_set_option_string)                                                     \
  X(mpv_set_option)                                                            \
  X(mpv_set_wakeup_callback)                                                   \
  X(mpv_stream_cb_add_ro)                                                      \
  X(mpv_observe_property)                                                      \
  X(mpv_command_async)                                                         \
  X(mpv_wait_event)                                                            \
  X(mpv_render_context_create)                                                 \
  X(mpv_render_context_set_update_callback)                                    \
  X(mpv_render_context_update)                                                 \
  X(mpv_render_context_get_info)                                               \
  X(mpv_render_context_render)                                                 \
  X(mpv_render_context_free)

struct MpvApi {
  ~MpvApi() {
    if (library)
      dlclose(library);
  }

  bool open() {
    library = dlopen("libmpv.so.2", RTLD_NOW | RTLD_LOCAL);
    if (!library)
      return false;
#define LOAD_MPV(name)                                                         \
  name = reinterpret_cast<decltype(name)>(dlsym(library, #name));              \
  if (!name)                                                                   \
    return false;
    OX_MPV_FUNCTIONS(LOAD_MPV)
#undef LOAD_MPV
    return (mpv_client_api_version() >> 16) == 2;
  }

  void *library = nullptr;
#define DECLARE_MPV(name) decltype(&::name) name = nullptr;
  OX_MPV_FUNCTIONS(DECLARE_MPV)
#undef DECLARE_MPV
};

#undef OX_MPV_FUNCTIONS

class Fd {
public:
  explicit Fd(int fd = -1) : fd_(fd) {}
  ~Fd() { reset(-1); }
  Fd(const Fd &) = delete;
  Fd &operator=(const Fd &) = delete;
  int get() const { return fd_; }
  void reset(int fd) {
    if (fd_ >= 0)
      close(fd_);
    fd_ = fd;
  }

private:
  int fd_;
};

struct Source {
  Fd file;
  struct stat version{};
  std::atomic<bool> *cancelled;
};

bool exact_hex(const std::string &value) {
  return value.size() == 64 &&
         value.find_first_not_of("0123456789abcdef") == std::string::npos;
}

bool same_file(Source *source) {
  struct stat current{};
  const auto &initial = source->version;
  return fstat(source->file.get(), &current) == 0 && S_ISREG(current.st_mode) &&
         current.st_dev == initial.st_dev && current.st_ino == initial.st_ino &&
         current.st_size == initial.st_size &&
         current.st_mtim.tv_sec == initial.st_mtim.tv_sec &&
         current.st_mtim.tv_nsec == initial.st_mtim.tv_nsec &&
         current.st_ctim.tv_sec == initial.st_ctim.tv_sec &&
         current.st_ctim.tv_nsec == initial.st_ctim.tv_nsec;
}

bool verify_file(Source *source, const std::string &path,
                 const std::string &digest, int64_t size) {
  if (path.empty() || path.front() != '/' || path.size() > 4096)
    return false;
  const std::string suffix =
      std::string("/") + kManagedDirectory + "/" + digest;
  if (path.size() <= suffix.size() ||
      path.compare(path.size() - suffix.size(), suffix.size(), suffix) != 0) {
    return false;
  }

  // Dart 提供实际状态目录下的原件路径。逐层打开目录，拒绝符号链接和路径跳转。
  Fd directory(open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC));
  size_t start = 1;
  while (true) {
    if (source->cancelled->load() || directory.get() < 0)
      return false;
    const auto slash = path.find('/', start);
    if (slash == std::string::npos)
      break;
    const auto component = path.substr(start, slash - start);
    if (component.empty() || component == "." || component == "..")
      return false;
    const int next = openat(directory.get(), component.c_str(),
                            O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    directory.reset(next);
    start = slash + 1;
  }
  struct stat root{};
  if (fstat(directory.get(), &root) != 0 || root.st_uid != geteuid() ||
      (root.st_mode & (S_IWGRP | S_IWOTH)) != 0) {
    return false;
  }
  source->file.reset(openat(directory.get(), digest.c_str(),
                            O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC));
  if (fstat(source->file.get(), &source->version) != 0 ||
      !S_ISREG(source->version.st_mode) || source->version.st_size != size ||
      source->version.st_uid != geteuid()) {
    return false;
  }

  g_autoptr(GChecksum) hash = g_checksum_new(G_CHECKSUM_SHA256);
  guint8 buffer[128 * 1024];
  for (int64_t at = 0; at < size;) {
    if (source->cancelled->load())
      return false;
    const size_t remaining = std::min<int64_t>(size - at, sizeof(buffer));
    const ssize_t length = pread(source->file.get(), buffer, remaining, at);
    if (length < 0 && errno == EINTR)
      continue;
    if (length <= 0)
      return false;
    g_checksum_update(hash, buffer, length);
    at += length;
  }
  return same_file(source) && digest == g_checksum_get_string(hash);
}

struct Cursor {
  Source *source;
  int64_t offset = 0;
};

int64_t read_source(void *data, char *buffer, uint64_t length) {
  auto *cursor = static_cast<Cursor *>(data);
  auto *source = cursor->source;
  if (source->cancelled->load() || !same_file(source))
    return -1;
  const int64_t available = source->version.st_size - cursor->offset;
  length = std::min<uint64_t>(length, available);
  ssize_t count;
  do {
    count = pread(source->file.get(), buffer, length, cursor->offset);
  } while (count < 0 && errno == EINTR && !source->cancelled->load());
  if (count > 0)
    cursor->offset += count;
  return count;
}

int64_t seek_source(void *data, int64_t offset) {
  auto *cursor = static_cast<Cursor *>(data);
  if (cursor->source->cancelled->load() || offset < 0 ||
      offset > cursor->source->version.st_size) {
    return MPV_ERROR_GENERIC;
  }
  return cursor->offset = offset;
}

int64_t size_source(void *data) {
  return static_cast<Cursor *>(data)->source->version.st_size;
}

int open_source(void *data, char *uri, mpv_stream_cb_info *info) {
  auto *source = static_cast<Source *>(data);
  if (std::strcmp(uri, kVerifiedUri) != 0 || source->cancelled->load()) {
    return MPV_ERROR_LOADING_FAILED;
  }
  *info = {};
  info->cookie = new Cursor{source};
  info->read_fn = read_source;
  info->seek_fn = seek_source;
  info->size_fn = size_source;
  info->close_fn = +[](void *cursor) { delete static_cast<Cursor *>(cursor); };
  return 0;
}

struct Frame {
  int width;
  int height;
  std::vector<uint8_t> rgba;
};

struct TextureData {
  std::mutex lock;
  std::shared_ptr<const Frame> frame;
  // upload 由 Flutter 的渲染线程使用，在纹理解注册前保持同一地址。
  std::unique_ptr<uint8_t[]> upload =
      std::make_unique<uint8_t[]>(4 * kTexturePixels);
};

struct OxWorkspaceTexture {
  FlPixelBufferTexture parent;
  TextureData *data;
};
using OxWorkspaceTextureClass = FlPixelBufferTextureClass;

G_DEFINE_TYPE(OxWorkspaceTexture, ox_workspace_texture,
              fl_pixel_buffer_texture_get_type())

gboolean copy_pixels(FlPixelBufferTexture *texture, const uint8_t **pixels,
                     uint32_t *width, uint32_t *height, GError **) {
  auto *data = reinterpret_cast<OxWorkspaceTexture *>(texture)->data;
  std::shared_ptr<const Frame> frame;
  {
    std::lock_guard guard(data->lock);
    frame = data->frame;
  }
  if (!frame)
    return FALSE;
  std::memcpy(data->upload.get(), frame->rgba.data(), frame->rgba.size());
  *pixels = data->upload.get();
  *width = frame->width;
  *height = frame->height;
  return TRUE;
}

void ox_workspace_texture_init(OxWorkspaceTexture *self) {
  self->data = new TextureData();
}

void ox_workspace_texture_class_init(OxWorkspaceTextureClass *klass) {
  klass->copy_pixels = copy_pixels;
  G_OBJECT_CLASS(klass)->finalize = +[](GObject *object) {
    delete reinterpret_cast<OxWorkspaceTexture *>(object)->data;
    G_OBJECT_CLASS(ox_workspace_texture_parent_class)->finalize(object);
  };
}

struct Status {
  int64_t position = 0;
  int64_t duration = 0;
  bool playing = false;
  bool ready = false;
  bool done = false;
  const char *error = nullptr;
  uint64_t frame_serial = 0;
  uint64_t pause_serial = 0;
  int width = 0;
  int height = 0;
};

bool configure(MpvApi &api, mpv_handle *handle, int64_t start_ms) {
  constexpr const char *options[][2] = {
      {"config", "no"},
      {"terminal", "no"},
      {"load-scripts", "no"},
      {"ytdl", "no"},
      {"osc", "no"},
      {"osd-level", "0"},
      {"pause", "yes"},
      {"input-default-bindings", "no"},
      {"input-terminal", "no"},
      {"access-references", "no"},
      {"load-unsafe-playlists", "no"},
      {"ordered-chapters", "no"},
      {"audio-file-auto", "no"},
      {"sub-auto", "no"},
      {"cover-art-auto", "no"},
      {"sid", "no"},
      {"audio-display", "no"},
      {"vo", "libmpv"},
      {"hwdec", "no"},
      {"vd-lavc-threads", "2"},
      {"demuxer", "lavf"},
      {"hr-seek", "always"},
      {"keep-open", "yes"},
      {"idle", "yes"},
  };
  for (const auto &option : options) {
    if (api.mpv_set_option_string(handle, option[0], option[1]) < 0)
      return false;
  }
  // 内置 Lua 脚本各自有开关。旧版 libmpv 缺少其中部分脚本与选项。
  for (const char *script : {"load-auto-profiles", "load-stats-overlay",
                             "load-console", "load-osd-console", "load-select",
                             "load-positioning", "load-commands",
                             "load-context-menu"}) {
    api.mpv_set_option_string(handle, script, "no");
  }

  // AVIO 从已校验的自定义流读取，禁用容器引用打开其他协议或文件。
  char *keys[] = {const_cast<char *>("protocol_whitelist"),
                  const_cast<char *>("format_whitelist")};
  mpv_node values[2] = {};
  values[0].format = MPV_FORMAT_STRING;
  values[0].u.string = const_cast<char *>("oxworkspace");
  values[1].format = MPV_FORMAT_STRING;
  values[1].u.string = const_cast<char *>(
      "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,mpegts,mpeg,flv,asf,ogg");
  mpv_node_list list{2, values, keys};
  mpv_node map{};
  map.format = MPV_FORMAT_NODE_MAP;
  map.u.list = &list;
  if (api.mpv_set_option(handle, "demuxer-lavf-o", MPV_FORMAT_NODE, &map) < 0 ||
      api.mpv_set_option_string(handle, "vd-lavc-o", "max_pixels=16777216") <
          0) {
    return false;
  }
  // 使用当前 Pulse/PipeWire 音频输出。无 Pulse 支持时让 mpv 选择可用组件。
  if (api.mpv_set_option_string(handle, "ao", "pulse,") < 0)
    return false;
  char start[40];
  g_snprintf(start, sizeof(start), "%lld.%03lld",
             static_cast<long long>(start_ms / 1000),
             static_cast<long long>(start_ms % 1000));
  return api.mpv_set_option_string(handle, "start", start) >= 0;
}

enum Property : uint64_t {
  kDuration = 1,
  kPosition,
  kWidth,
  kHeight,
  kPaused,
  kEof,
};

class Player {
public:
  Player(MpvApi *api, TextureData *texture, std::string path,
         std::string digest, int64_t length, int64_t start_ms)
      : api_(api), texture_(texture), path_(std::move(path)),
        digest_(std::move(digest)), length_(length), start_ms_(start_ms) {
    worker_ = std::thread([this] { run(); });
  }

  ~Player() {
    cancel();
    worker_.join();
  }

  void cancel() {
    cancelled_.store(true);
    wake();
  }

  Status status() {
    std::lock_guard guard(lock_);
    return status_;
  }

  uint64_t pause(bool paused) {
    std::lock_guard guard(lock_);
    requested_pause_ = paused;
    wake();
    return ++request_;
  }

private:
  void wake() {
    pending_.store(true);
    changed_.notify_one();
  }

  static void wake_cb(void *data) { static_cast<Player *>(data)->wake(); }

  void finish(const char *error, bool reached_end) {
    std::lock_guard guard(lock_);
    status_.done = true;
    status_.error = error;
    status_.playing = false;
    if (reached_end && status_.duration > 0)
      status_.position = status_.duration;
  }

  void render(mpv_render_context *context, int64_t w, int64_t h,
              bool publish) {
    if (w <= 0 || h <= 0 || w > 16384 || h > 16384)
      return;
    const double scale =
        std::min({1.0, double(kTextureSide) / std::max(w, h),
                  std::sqrt(double(kTexturePixels) / (w * h))});
    int size[] = {std::max(1, static_cast<int>(w * scale)),
                  std::max(1, static_cast<int>(h * scale))};
    size_t stride = (size[0] * 4 + 63) & ~size_t{63};
    const size_t needed = stride * size[1];
    if (needed > pixels_capacity_) {
      void *buffer = nullptr;
      if (posix_memalign(&buffer, 64, needed) != 0)
        return;
      pixels_.reset(static_cast<uint8_t *>(buffer));
      pixels_capacity_ = needed;
    }
    char format[] = "rgb0";
    int block = 0;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size},
        {MPV_RENDER_PARAM_SW_FORMAT, format},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride},
        {MPV_RENDER_PARAM_SW_POINTER, pixels_.get()},
        {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    if (api_->mpv_render_context_render(context, params) < 0 || !publish)
      return;

    auto frame = std::make_shared<Frame>();
    frame->width = size[0];
    frame->height = size[1];
    const size_t row = size[0] * 4;
    frame->rgba.resize(row * size[1]);
    for (int y = 0; y < size[1]; ++y) {
      uint8_t *target = frame->rgba.data() + y * row;
      std::memcpy(target, pixels_.get() + y * stride, row);
      for (size_t x = 3; x < row; x += 4)
        target[x] = 255;
    }
    {
      std::lock_guard guard(texture_->lock);
      texture_->frame = std::move(frame);
    }
    std::lock_guard guard(lock_);
    status_.width = size[0];
    status_.height = size[1];
    ++status_.frame_serial;
  }

  void run() {
    Source source{Fd(), {}, &cancelled_};
    if (!verify_file(&source, path_, digest_, length_)) {
      finish("无法验证工作区视频原件。", false);
      return;
    }
    if (cancelled_.load()) {
      finish(nullptr, false);
      return;
    }

    auto *handle = api_->mpv_create();
    if (!handle) {
      finish("无法创建本机视频播放器。", false);
      return;
    }
    const char *error = "无法初始化 libmpv 视频播放。";
    bool ended = false;
    if (configure(*api_, handle, start_ms_) &&
        api_->mpv_initialize(handle) >= 0 &&
        api_->mpv_stream_cb_add_ro(handle, "oxworkspace", &source,
                                   open_source) >= 0) {
      mpv_render_context *context = nullptr;
      char renderer[] = MPV_RENDER_API_TYPE_SW;
      mpv_render_param params[] = {
          {MPV_RENDER_PARAM_API_TYPE, renderer},
          {MPV_RENDER_PARAM_INVALID, nullptr},
      };
      if (api_->mpv_render_context_create(&context, handle, params) >= 0) {
        api_->mpv_set_wakeup_callback(handle, wake_cb, this);
        api_->mpv_render_context_set_update_callback(context, wake_cb, this);
        std::tie(error, ended) = play(handle, context);
        api_->mpv_render_context_set_update_callback(context, nullptr, nullptr);
        api_->mpv_set_wakeup_callback(handle, nullptr, nullptr);
        api_->mpv_render_context_free(context);
      }
    }
    api_->mpv_terminate_destroy(handle);
    finish(error, ended);
  }

  std::pair<const char *, bool> play(mpv_handle *handle,
                                     mpv_render_context *context) {
    api_->mpv_observe_property(handle, kDuration, "duration",
                               MPV_FORMAT_DOUBLE);
    api_->mpv_observe_property(handle, kPosition, "time-pos",
                               MPV_FORMAT_DOUBLE);
    api_->mpv_observe_property(handle, kWidth, "dwidth", MPV_FORMAT_INT64);
    api_->mpv_observe_property(handle, kHeight, "dheight", MPV_FORMAT_INT64);
    api_->mpv_observe_property(handle, kPaused, "pause", MPV_FORMAT_FLAG);
    api_->mpv_observe_property(handle, kEof, "eof-reached", MPV_FORMAT_FLAG);
    const char *load[] = {"loadfile", kVerifiedUri, "replace", nullptr};
    if (api_->mpv_command_async(handle, 1, load) < 0) {
      return {"无法打开工作区视频。", false};
    }

    int64_t width = 0, height = 0, duration = 0, position = 0;
    uint64_t sent = 0, acknowledged = 0;
    bool paused = true, pause_value = false, restarted = false,
         frame_pending = false;
    bool opening_audio = false, started = false;
    bool position_known = false;
    const auto deadline = Clock::now() + 12s;
    while (!cancelled_.load()) {
      pending_.store(false);
      while (!cancelled_.load()) {
        mpv_event *event = api_->mpv_wait_event(handle, 0);
        if (event->event_id == MPV_EVENT_NONE)
          break;
        if (event->event_id == MPV_EVENT_SHUTDOWN)
          return {nullptr, false};
        if (event->event_id == MPV_EVENT_PLAYBACK_RESTART)
          restarted = true;
        if (event->event_id == MPV_EVENT_END_FILE) {
          auto *end = static_cast<mpv_event_end_file *>(event->data);
          if (end && end->reason == MPV_END_FILE_REASON_EOF)
            return {nullptr, true};
          return {"本机视频解码中断。", false};
        }
        if (event->event_id == MPV_EVENT_PROPERTY_CHANGE) {
          auto *property = static_cast<mpv_event_property *>(event->data);
          if (property == nullptr || property->data == nullptr)
            continue;
          switch (event->reply_userdata) {
          case kDuration:
          case kPosition: {
            if (property->format != MPV_FORMAT_DOUBLE)
              break;
            const double seconds = *static_cast<double *>(property->data);
            if (!std::isfinite(seconds) || seconds < 0 ||
                seconds > kStartLimitMs / 1000.0)
              break;
            const int64_t millis = std::llround(seconds * 1000);
            if (event->reply_userdata == kDuration) {
              duration = millis;
              if (duration > 0 && start_ms_ >= duration) {
                return {"播放位置超出视频时长。", false};
              }
            } else {
              position = millis;
              position_known = true;
            }
            break;
          }
          case kWidth:
          case kHeight:
            if (property->format == MPV_FORMAT_INT64) {
              (event->reply_userdata == kWidth ? width : height) =
                  *static_cast<int64_t *>(property->data);
            }
            break;
          case kPaused:
            if (property->format == MPV_FORMAT_FLAG) {
              paused = *static_cast<int *>(property->data) != 0;
            }
            break;
          case kEof:
            if (property->format == MPV_FORMAT_FLAG &&
                *static_cast<int *>(property->data) != 0) {
              return {nullptr, true};
            }
            break;
          }
        }
        if (event->event_id == MPV_EVENT_COMMAND_REPLY) {
          if (event->error < 0)
            return {"本机视频播放命令失败。", false};
          if (event->reply_userdata == 2) {
            started = true;
            paused = false;
          }
          if (event->reply_userdata >= 10 &&
              event->reply_userdata - 10 == sent) {
            acknowledged = sent;
            paused = pause_value;
          }
        }
      }

      if (api_->mpv_render_context_update(context) & MPV_RENDER_UPDATE_FRAME) {
        frame_pending = true;
      }
      if (frame_pending && width > 0 && height > 0) {
        mpv_render_frame_info info{};
        const mpv_render_param query{MPV_RENDER_PARAM_NEXT_FRAME_INFO, &info};
        const bool fresh =
            api_->mpv_render_context_get_info(context, query) >= 0 &&
            (info.flags & MPV_RENDER_FRAME_INFO_PRESENT) &&
            !(info.flags & MPV_RENDER_FRAME_INFO_REDRAW);
        render(context, width, height, fresh);
        frame_pending = false;
      }
      uint64_t requested;
      bool pause_request;
      bool primed, ready;
      {
        std::lock_guard guard(lock_);
        if (duration > 0)
          status_.duration = duration;
        if (position_known)
          status_.position = std::min(position, status_.duration);
        primed = restarted && duration > 0 && position_known &&
                 status_.frame_serial > 0;
        if (primed && started) {
          status_.ready = true;
        }
        ready = status_.ready;
        status_.playing = ready && !paused;
        status_.pause_serial = acknowledged;
        requested = request_;
        pause_request = requested_pause_;
      }
      if (primed && !opening_audio) {
        // 播放音轨前先确认已经解码到真实视频帧。
        const char *command[] = {"set", "pause", "no", nullptr};
        opening_audio = true;
        if (api_->mpv_command_async(handle, 2, command) < 0) {
          return {"无法开始本机视频播放。", false};
        }
      }
      if (sent != requested && sent == acknowledged) {
        pause_value = pause_request;
        const char *command[] = {"set", "pause", pause_value ? "yes" : "no",
                                 nullptr};
        sent = requested;
        if (api_->mpv_command_async(handle, sent + 10, command) < 0) {
          return {"无法切换本机播放状态。", false};
        }
      }
      if (!ready && Clock::now() >= deadline) {
        return {"本机视频未在等待时间内输出画面。", false};
      }
      std::unique_lock guard(lock_);
      changed_.wait_for(guard, ready ? 15ms : 8ms, [this] {
        return pending_.load() || cancelled_.load();
      });
    }
    return {nullptr, false};
  }

  MpvApi *api_;
  TextureData *texture_;
  std::string path_, digest_;
  int64_t length_, start_ms_;
  std::mutex lock_;
  std::condition_variable changed_;
  std::atomic<bool> cancelled_{false}, pending_{false};
  std::thread worker_;
  Status status_;
  uint64_t request_ = 0;
  bool requested_pause_ = false;
  std::unique_ptr<uint8_t, decltype(&std::free)> pixels_{nullptr, &std::free};
  size_t pixels_capacity_ = 0;
};

struct Session {
  std::string ticket;
  OxWorkspaceTexture *texture = nullptr;
  std::unique_ptr<Player> player;
  FlMethodCall *play = nullptr;
  FlMethodCall *pause = nullptr;
  FlMethodCall *stop = nullptr;
  uint64_t pause_serial = 0;
  uint64_t frame_serial = 0;

  ~Session() {
    player.reset();
    g_clear_object(&play);
    g_clear_object(&pause);
    g_clear_object(&stop);
    g_clear_object(&texture);
  }
};

FlValue *option(FlValue *value, const char *key, FlValueType type) {
  if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_MAP)
    return nullptr;
  auto *result = fl_value_lookup_string(value, key);
  return result && fl_value_get_type(result) == type ? result : nullptr;
}

void null_response(FlMethodCall *&call) {
  g_autoptr(FlMethodCall) pending = g_steal_pointer(&call);
  if (pending)
    fl_method_call_respond_success(pending, nullptr, nullptr);
}

void error_response(FlMethodCall *&call, const char *code,
                    const char *message) {
  g_autoptr(FlMethodCall) pending = g_steal_pointer(&call);
  if (pending)
    fl_method_call_respond_error(pending, code, message, nullptr, nullptr);
}

void respond(FlMethodCall *call, const Status &status,
             FlTexture *texture = nullptr) {
  g_autoptr(FlValue) value = fl_value_new_map();
  fl_value_set_string_take(value, "positionMs",
                           fl_value_new_int(status.position));
  fl_value_set_string_take(value, "durationMs",
                           fl_value_new_int(status.duration));
  fl_value_set_string_take(value, "playing", fl_value_new_bool(status.playing));
  if (texture) {
    fl_value_set_string_take(value, "textureId",
                             fl_value_new_int(fl_texture_get_id(texture)));
    fl_value_set_string_take(value, "width", fl_value_new_int(status.width));
    fl_value_set_string_take(value, "height", fl_value_new_int(status.height));
  }
  fl_method_call_respond_success(call, value, nullptr);
}

struct Channel {
  FlMethodChannel *methods;
  FlTextureRegistrar *registrar;
  std::unique_ptr<MpvApi> api;
  std::unique_ptr<Session> active;
  std::vector<std::unique_ptr<Session>> retired;
  guint timer = 0;

  ~Channel() {
    fl_method_channel_set_method_call_handler(methods, nullptr, nullptr,
                                              nullptr);
    if (timer != 0)
      g_source_remove(timer);
    detach();
    for (auto &session : retired) {
      session->player.reset();
      null_response(session->stop);
    }
    retired.clear();
    g_object_unref(methods);
    g_object_unref(registrar);
  }

  bool load() {
    if (api)
      return true;
    auto candidate = std::make_unique<MpvApi>();
    if (!candidate->open())
      return false;
    api = std::move(candidate);
    return true;
  }

  void detach() {
    if (!active)
      return;
    active->player->cancel();
    error_response(active->play, "workspace_video_cancelled",
                   "视频播放已取消。");
    null_response(active->pause);
    fl_texture_registrar_unregister_texture(registrar,
                                            FL_TEXTURE(active->texture));
    retired.emplace_back(std::move(active));
  }

  void ensure_timer() {
    if (timer != 0)
      return;
    timer = g_timeout_add(
        16,
        +[](gpointer opaque) -> gboolean {
          return static_cast<Channel *>(opaque)->tick();
        },
        this);
  }

  gboolean tick() {
    for (auto it = retired.begin(); it != retired.end();) {
      if (!(*it)->player->status().done) {
        ++it;
        continue;
      }
      (*it)->player.reset();
      null_response((*it)->stop);
      it = retired.erase(it);
    }
    if (active) {
      const auto state = active->player->status();
      if (state.frame_serial != active->frame_serial) {
        active->frame_serial = state.frame_serial;
        fl_texture_registrar_mark_texture_frame_available(
            registrar, FL_TEXTURE(active->texture));
      }
      if (active->play && state.ready) {
        g_autoptr(FlMethodCall) call = g_steal_pointer(&active->play);
        respond(call, state, FL_TEXTURE(active->texture));
      } else if (active->play && state.done) {
        error_response(active->play, "workspace_video_failed",
                       state.error ? state.error : "视频没有可播放的画面。");
        detach();
      }
      if (active && active->pause &&
          (state.done || state.pause_serial >= active->pause_serial)) {
        g_autoptr(FlMethodCall) call = g_steal_pointer(&active->pause);
        respond(call, state);
      }
      if (active && !state.done)
        return G_SOURCE_CONTINUE;
    }
    if (!retired.empty())
      return G_SOURCE_CONTINUE;
    timer = 0;
    return G_SOURCE_REMOVE;
  }
};

void handle_call(FlMethodChannel *, FlMethodCall *call, gpointer data) {
  auto *channel = static_cast<Channel *>(data);
  const char *method = fl_method_call_get_name(call);
  FlValue *args = fl_method_call_get_args(call);
  auto *ticket_value = option(args, "ticket", FL_VALUE_TYPE_STRING);
  const std::string ticket =
      ticket_value ? fl_value_get_string(ticket_value) : "";
  if (ticket.empty() || ticket.size() > 128) {
    fl_method_call_respond_error(call, "workspace_video_arguments",
                                 "视频播放请求无效。", nullptr, nullptr);
    return;
  }
  if (std::strcmp(method, "play") == 0) {
    auto *path = option(args, "path", FL_VALUE_TYPE_STRING);
    auto *digest = option(args, "digest", FL_VALUE_TYPE_STRING);
    auto *bytes = option(args, "byteCount", FL_VALUE_TYPE_INT);
    auto *start = option(args, "startMs", FL_VALUE_TYPE_INT);
    if (!path || !digest || !bytes || !start ||
        !exact_hex(fl_value_get_string(digest)) ||
        fl_value_get_int(bytes) <= 0 || fl_value_get_int(bytes) > kFileLimit ||
        fl_value_get_int(start) < 0 ||
        fl_value_get_int(start) > kStartLimitMs ||
        (channel->active && channel->active->ticket == ticket) ||
        std::any_of(channel->retired.begin(), channel->retired.end(),
                    [&](const auto &item) { return item->ticket == ticket; })) {
      fl_method_call_respond_error(call, "workspace_video_arguments",
                                   "视频原件或播放位置无效。", nullptr,
                                   nullptr);
      return;
    }
    if (!channel->load()) {
      fl_method_call_respond_error(call, "workspace_video_unavailable",
                                   "本机缺少可用的 libmpv 视频运行库。",
                                   nullptr, nullptr);
      return;
    }
    channel->detach();
    channel->ensure_timer();
    auto next = std::make_unique<Session>();
    next->ticket = ticket;
    next->texture = static_cast<OxWorkspaceTexture *>(
        g_object_new(ox_workspace_texture_get_type(), nullptr));
    if (!fl_texture_registrar_register_texture(channel->registrar,
                                               FL_TEXTURE(next->texture))) {
      fl_method_call_respond_error(call, "workspace_video_texture",
                                   "无法创建视频画面纹理。", nullptr, nullptr);
      return;
    }
    next->play = FL_METHOD_CALL(g_object_ref(call));
    next->player = std::make_unique<Player>(
        channel->api.get(), next->texture->data, fl_value_get_string(path),
        fl_value_get_string(digest), fl_value_get_int(bytes),
        fl_value_get_int(start));
    channel->active = std::move(next);
    return;
  }

  const bool stop = std::strcmp(method, "stop") == 0;
  const bool status = std::strcmp(method, "status") == 0;
  const bool pause = std::strcmp(method, "setPaused") == 0;
  if (!stop && !status && !pause) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  auto &active = channel->active;
  if (!active || active->ticket != ticket) {
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (stop) {
    active->stop = FL_METHOD_CALL(g_object_ref(call));
    channel->detach();
    channel->ensure_timer();
  } else if (status) {
    const auto current = active->player->status();
    if (current.ready)
      respond(call, current);
    else
      fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    auto *flag = option(args, "paused", FL_VALUE_TYPE_BOOL);
    if (!flag) {
      fl_method_call_respond_error(call, "workspace_video_arguments",
                                   "视频暂停请求无效。", nullptr, nullptr);
      return;
    }
    const auto state = active->player->status();
    if (!state.ready) {
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }
    if (state.done) {
      respond(call, state);
      return;
    }
    null_response(active->pause);
    active->pause = FL_METHOD_CALL(g_object_ref(call));
    active->pause_serial = active->player->pause(fl_value_get_bool(flag));
    channel->ensure_timer();
  }
}

} // namespace

#endif // OX_HAVE_MPV

void ox_register_workspace_video_channel(FlBinaryMessenger *messenger,
                                         FlTextureRegistrar *registrar,
                                         GtkWindow *window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  auto *methods = fl_method_channel_new(messenger, "orionekox/workspace-video",
                                        FL_METHOD_CODEC(codec));
#ifdef OX_HAVE_MPV
  auto *channel =
      new Channel{methods, FL_TEXTURE_REGISTRAR(g_object_ref(registrar)),
                  nullptr, nullptr,
                  {},      0};
  fl_method_channel_set_method_call_handler(methods, handle_call, channel,
                                            nullptr);
  g_signal_connect(window, "destroy",
                   G_CALLBACK(+[](GtkWidget *, gpointer data) {
                     delete static_cast<Channel *>(data);
                   }),
                   channel);
#else
  (void)registrar;
  fl_method_channel_set_method_call_handler(
      methods,
      +[](FlMethodChannel *, FlMethodCall *call, gpointer) {
        if (std::strcmp(fl_method_call_get_name(call), "play") == 0) {
          fl_method_call_respond_error(call, "workspace_video_unavailable",
                                       "此 Linux 构建未包含 libmpv 视频组件。",
                                       nullptr, nullptr);
        } else {
          fl_method_call_respond_success(call, nullptr, nullptr);
        }
      },
      nullptr, nullptr);
  g_object_set_data_full(G_OBJECT(window), "ox-workspace-video", methods,
                         g_object_unref);
#endif
}
