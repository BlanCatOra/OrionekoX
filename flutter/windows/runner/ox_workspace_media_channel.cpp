#include "ox_workspace_media_channel.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <optional>
#include <utility>

#include "ox_workspace_player.h"

namespace ox {
namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Result = flutter::MethodResult<Value>;

const Value *Get(const Map &args, const char *key) {
  const auto value = args.find(Value(key));
  return value == args.end() ? nullptr : &value->second;
}

template <typename T> const T *Get(const Map &args, const char *key) {
  const auto *value = Get(args, key);
  return value ? std::get_if<T>(value) : nullptr;
}

std::optional<int64_t> Number(const Map &args, const char *key) {
  if (const auto *value = Get<int32_t>(args, key))
    return *value;
  if (const auto *value = Get<int64_t>(args, key))
    return *value;
  return std::nullopt;
}

std::wstring Utf16(const std::string &path) {
  if (path.empty() || path.size() > 16384 ||
      path.find('\0') != std::string::npos)
    return {};
  const auto bytes = static_cast<int>(path.size());
  const int units = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                        path.data(), bytes, nullptr, 0);
  if (units <= 0 || units > 4096)
    return {};
  std::wstring converted(static_cast<size_t>(units), L'\0');
  if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.data(), bytes,
                           converted.data(), units))
    return {};
  return converted;
}

class Texture {
public:
  void Register(FlutterDesktopTextureRegistrarRef registrar) {
    if (!registrar)
      return;
    FlutterDesktopTextureInfo info{};
    info.type = kFlutterDesktopPixelBufferTexture;
    info.pixel_buffer_config.callback = [](size_t, size_t, void *texture) {
      return static_cast<Texture *>(texture)->Copy();
    };
    info.pixel_buffer_config.user_data = this;
    id =
        FlutterDesktopTextureRegistrarRegisterExternalTexture(registrar, &info);
  }

  void Publish(std::shared_ptr<const WorkspaceMediaFrame> frame) {
    if (active)
      std::atomic_store_explicit(&frame_, std::move(frame),
                                 std::memory_order_release);
  }

  void Retire() {
    active = false;
    std::atomic_store_explicit(&frame_,
                               std::shared_ptr<const WorkspaceMediaFrame>(),
                               std::memory_order_release);
  }

  std::atomic<bool> active{true};
  int64_t id = -1;

private:
  struct Lease {
    std::shared_ptr<const WorkspaceMediaFrame> frame;
    FlutterDesktopPixelBuffer descriptor;
  };

  const FlutterDesktopPixelBuffer *Copy() const {
    auto frame = std::atomic_load_explicit(&frame_, std::memory_order_acquire);
    if (!active || !frame)
      return nullptr;
    auto *lease = new Lease{std::move(frame), {}};
    lease->descriptor = {
        lease->frame->pixels.data(), lease->frame->width, lease->frame->height,
        [](void *owned) { delete static_cast<Lease *>(owned); }, lease};
    return &lease->descriptor;
  }

  std::shared_ptr<const WorkspaceMediaFrame> frame_;
};

} // namespace

class WorkspaceMediaChannel::State {
public:
  State(flutter::BinaryMessenger *messenger,
        FlutterDesktopTextureRegistrarRef textures)
      : textures_(textures),
        channel_(messenger, "orionekox/workspace-media",
                 &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [this](const auto &call, auto result) { Handle(call, *result); });
  }

  ~State() {
    channel_.SetMethodCallHandler(nullptr);
    Retire();
    retired_.clear();
  }

private:
  void Retire() {
    if (player_) {
      player_->Stop();
      retired_.push_back(std::move(player_));
    }
    if (texture_) {
      texture_->Retire();
      if (texture_->id >= 0) {
        auto *retained = new std::shared_ptr<Texture>(texture_);
        FlutterDesktopTextureRegistrarUnregisterExternalTexture(
            textures_, texture_->id,
            [](void *owned) {
              delete static_cast<std::shared_ptr<Texture> *>(owned);
            },
            retained);
      }
      texture_.reset();
    }
    ticket_.clear();
  }

  void Handle(const flutter::MethodCall<Value> &call, Result &result) {
    retired_.erase(
        std::remove_if(retired_.begin(), retired_.end(),
                       [](const auto &item) { return item->finished(); }),
        retired_.end());
    const auto *arguments =
        call.arguments() ? std::get_if<Map>(call.arguments()) : nullptr;
    if (!arguments)
      return result.Error("workspace_media", "播放参数无效。");
    const auto *ticket = Get<std::string>(*arguments, "ticket");
    if (!ticket || ticket->empty() || ticket->size() > 96) {
      return result.Error("workspace_media", "播放标识无效。");
    }
    const auto &method = call.method_name();
    if (method == "play")
      return Start(*arguments, *ticket, result);
    if (method != "stop" && method != "status" && method != "setPaused") {
      return result.NotImplemented();
    }
    if (!player_ || *ticket != ticket_)
      return result.Success();
    if (method == "stop") {
      Retire();
      return result.Success();
    }
    if (method == "setPaused") {
      const auto *paused = Get<bool>(*arguments, "paused");
      if (!paused)
        return result.Error("workspace_media", "播放状态无效。");
      player_->SetPaused(*paused);
    }
    const auto state = player_->state();
    if (!state.error.empty())
      return result.Error("workspace_media", state.error);
    Map value = {
        {Value("ready"), Value(state.ready)},
        {Value("playing"), Value(state.playing)},
        {Value("paused"), Value(state.paused)},
        {Value("positionMs"), Value(state.position_ms)},
        {Value("durationMs"), Value(state.duration_ms)},
    };
    if (texture_ && state.ready) {
      value.emplace(Value("textureId"), Value(texture_->id));
      value.emplace(Value("width"), Value(static_cast<int32_t>(state.width)));
      value.emplace(Value("height"), Value(static_cast<int32_t>(state.height)));
    }
    result.Success(Value(std::move(value)));
  }

  void Start(const Map &arguments, const std::string &ticket, Result &result) {
    const auto *digest = Get<std::string>(arguments, "digest");
    const auto *path = Get<std::string>(arguments, "path");
    const auto *video = Get<bool>(arguments, "video");
    const auto *format = Get<std::string>(arguments, "extension");
    const auto bytes = Number(arguments, "byteCount");
    const auto start = Number(arguments, "startMs");
    const auto duration = Number(arguments, "durationMs");
    if (!digest || !path || !video || !format || !bytes || !start ||
        !duration) {
      return result.Error("workspace_media", "媒体原件字段不完整。");
    }
    auto wide_path = Utf16(*path);
    if (wide_path.empty())
      return result.Error("workspace_media", "媒体原件地址无效。");
    if (retired_.size() >= 4) {
      return result.Error("workspace_media",
                          "正在释放上一段媒体，请稍后再试。");
    }
    Retire();
    if (*video) {
      texture_ = std::make_shared<Texture>();
      texture_->Register(textures_);
      if (texture_->id < 0) {
        texture_.reset();
        return result.Error("workspace_media", "无法显示视频画面。");
      }
    }
    ticket_ = ticket;
    auto input = WorkspaceMediaInput{std::move(wide_path),
                                     *digest,
                                     *format,
                                     *bytes,
                                     *start,
                                     *duration,
                                     *video};
    player_ = std::make_unique<WorkspacePlayer>(
        std::move(input), [textures = textures_, weak = std::weak_ptr<Texture>(
                                                     texture_)](auto frame) {
          if (const auto texture = weak.lock(); texture && texture->active) {
            texture->Publish(std::move(frame));
            if (texture->active)
              FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
                  textures, texture->id);
          }
        });
    result.Success();
  }

  FlutterDesktopTextureRegistrarRef textures_;
  flutter::MethodChannel<Value> channel_;
  std::string ticket_;
  std::shared_ptr<Texture> texture_;
  std::unique_ptr<WorkspacePlayer> player_;
  std::vector<std::unique_ptr<WorkspacePlayer>> retired_;
};

WorkspaceMediaChannel::WorkspaceMediaChannel(
    flutter::BinaryMessenger *messenger,
    FlutterDesktopTextureRegistrarRef textures)
    : state_(std::make_unique<State>(messenger, textures)) {}

WorkspaceMediaChannel::~WorkspaceMediaChannel() = default;

} // namespace ox
