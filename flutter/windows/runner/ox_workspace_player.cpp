#include "ox_workspace_player.h"

#include <windows.h>

#include <bcrypt.h>
#include <dxgiformat.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfmediaengine.h>
#include <oleauto.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <string_view>
#include <utility>

namespace ox {
namespace {
using Microsoft::WRL::ComPtr;
using namespace std::chrono_literals;
using UniqueHandle = std::unique_ptr<void, decltype(&CloseHandle)>;
constexpr auto kFileLimit = 128ll * 1024 * 1024;
constexpr auto kMaxMillis = 0x7fffffff;

class EngineEvents final : public IMFMediaEngineNotify {
public:
  IFACEMETHODIMP QueryInterface(REFIID riid, void **result) override {
    if (result == nullptr)
      return E_POINTER;
    *result = nullptr;
    if (riid != __uuidof(IUnknown) && riid != __uuidof(IMFMediaEngineNotify)) {
      return E_NOINTERFACE;
    }
    *result = static_cast<IMFMediaEngineNotify *>(this);
    AddRef();
    return S_OK;
  }

  IFACEMETHODIMP_(ULONG) AddRef() override { return ++references_; }
  IFACEMETHODIMP_(ULONG) Release() override {
    const auto remaining = --references_;
    if (remaining == 0)
      delete this;
    return remaining;
  }

  IFACEMETHODIMP EventNotify(DWORD event, DWORD_PTR, DWORD) override {
    if (event == MF_MEDIA_ENGINE_EVENT_ERROR)
      failed_ = true;
    return S_OK;
  }

  bool failed() const { return failed_.load(); }

private:
  std::atomic<ULONG> references_{1};
  std::atomic<bool> failed_{false};
};

struct MediaFoundation {
  HMODULE module =
      LoadLibraryExW(L"mfplat.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  HRESULT mf = !module          ? E_NOTIMPL
               : SUCCEEDED(com) ? MFStartup(MF_VERSION, MFSTARTUP_LITE)
                                : com;
  ~MediaFoundation() {
    if (SUCCEEDED(mf))
      MFShutdown();
    if (SUCCEEDED(com))
      CoUninitialize();
    if (module)
      FreeLibrary(module);
  }
};

struct Engine {
  ComPtr<IMFMediaEngine> value;
  ~Engine() {
    if (value)
      value->Shutdown();
  }
};

struct Sha256 {
  BCRYPT_ALG_HANDLE algorithm = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  std::vector<UCHAR> object;
  ~Sha256() {
    if (hash)
      BCryptDestroyHash(hash);
    if (algorithm)
      BCryptCloseAlgorithmProvider(algorithm, 0);
  }

  bool Create() {
    if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM,
                                    nullptr, 0) < 0) {
      return false;
    }
    ULONG bytes = 0;
    DWORD returned = 0;
    if (BCryptGetProperty(algorithm, BCRYPT_OBJECT_LENGTH,
                          reinterpret_cast<PUCHAR>(&bytes), sizeof(bytes),
                          &returned, 0) < 0 ||
        bytes == 0 || bytes > 65536) {
      return false;
    }
    object.resize(bytes);
    return BCryptCreateHash(algorithm, &hash, object.data(), bytes, nullptr, 0,
                            0) >= 0;
  }

  bool Equals(std::string_view expected) const {
    std::array<UCHAR, 32> bytes{};
    if (BCryptFinishHash(hash, bytes.data(), static_cast<ULONG>(bytes.size()),
                         0) < 0) {
      return false;
    }
    constexpr std::string_view hex = "0123456789abcdef";
    for (size_t i = 0; i < bytes.size(); ++i) {
      if (hex[bytes[i] >> 4] != expected[2 * i] ||
          hex[bytes[i] & 15] != expected[2 * i + 1]) {
        return false;
      }
    }
    return true;
  }
};

bool MappedFileName(const WorkspaceMediaInput &input) {
  if (input.digest.size() != 64 || input.byte_count <= 0 ||
      input.byte_count > kFileLimit || input.path.size() > 4096 ||
      input.digest.find_first_not_of("0123456789abcdef") != std::string::npos) {
    return false;
  }
  const std::filesystem::path path(input.path);
  return path.is_absolute() && path.lexically_normal() == path &&
         path.filename().native() ==
             std::wstring(input.digest.begin(), input.digest.end()) &&
         path.parent_path().filename() == L"oxworkspace-documents";
}

UniqueHandle OpenVerified(const WorkspaceMediaInput &input,
                          const std::atomic<bool> &stopped) {
  UniqueHandle file(nullptr, CloseHandle);
  if (!MappedFileName(input))
    return file;
  const std::filesystem::path path(input.path);
  const DWORD parent = GetFileAttributesW(path.parent_path().c_str());
  if (parent == INVALID_FILE_ATTRIBUTES ||
      (parent & FILE_ATTRIBUTE_REPARSE_POINT))
    return file;
  const HANDLE raw = CreateFileW(
      input.path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
      FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (raw == INVALID_HANDLE_VALUE)
    return file;
  file.reset(raw);
  BY_HANDLE_FILE_INFORMATION info{};
  LARGE_INTEGER length{};
  if (!GetFileInformationByHandle(raw, &info) ||
      (info.dwFileAttributes &
       (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
      !GetFileSizeEx(raw, &length) || length.QuadPart != input.byte_count) {
    file.reset();
    return file;
  }
  Sha256 digest;
  std::array<UCHAR, 32768> buffer{};
  int64_t remaining = length.QuadPart;
  if (!digest.Create())
    remaining = -1;
  while (remaining > 0 && !stopped.load()) {
    DWORD read = 0;
    const auto count =
        static_cast<DWORD>(std::min<int64_t>(remaining, buffer.size()));
    if (!ReadFile(raw, buffer.data(), count, &read, nullptr) || read != count ||
        BCryptHashData(digest.hash, buffer.data(), read, 0) < 0) {
      remaining = -1;
      break;
    }
    remaining -= read;
  }
  if (remaining != 0 || !digest.Equals(input.digest))
    file.reset();
  return file;
}

std::wstring ResourceName(const WorkspaceMediaInput &input) {
  constexpr std::array<std::string_view, 5> video = {"mp4", "m4v", "mov", "mkv",
                                                     "webm"};
  constexpr std::array<std::string_view, 8> audio = {
      "mp3", "m4a", "aac", "wav", "flac", "ogg", "oga", "opus"};
  const auto name = std::string_view(input.extension);
  const bool supported =
      input.video ? std::find(video.begin(), video.end(), name) != video.end()
                  : std::find(audio.begin(), audio.end(), name) != audio.end();
  return supported
             ? L"file:///workspace." + std::wstring(name.begin(), name.end())
             : L"";
}

int64_t Millis(double seconds, int64_t duration) {
  if (!std::isfinite(seconds))
    return 0;
  return static_cast<int64_t>(std::round(
      std::clamp(seconds * 1000, 0., static_cast<double>(duration))));
}

class FrameReader {
public:
  HRESULT Open(DWORD original_width, DWORD original_height) {
    if (original_width == 0 || original_height == 0 || original_width > 16384 ||
        original_height > 16384)
      return E_INVALIDARG;
    const double scale = std::min({
        1.,
        1280. / original_width,
        1280. / original_height,
        std::sqrt(921600. /
                  (static_cast<double>(original_width) * original_height)),
    });
    width = std::max(1u, static_cast<unsigned>(original_width * scale));
    height = std::max(1u, static_cast<unsigned>(original_height * scale));
    ComPtr<IWICImagingFactory> factory;
    const auto created =
        CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                         IID_PPV_ARGS(&factory));
    if (FAILED(created))
      return created;
    return factory->CreateBitmap(width, height, GUID_WICPixelFormat32bppPBGRA,
                                 WICBitmapCacheOnLoad, &bitmap_);
  }

  std::shared_ptr<const WorkspaceMediaFrame>
  Read(IMFMediaEngine *engine) const {
    const MFVideoNormalizedRect crop{0, 0, 1, 1};
    const RECT destination{0, 0, static_cast<LONG>(width),
                           static_cast<LONG>(height)};
    const MFARGB background{0, 0, 0, 255};
    if (FAILED(engine->TransferVideoFrame(bitmap_.Get(), &crop, &destination,
                                          &background))) {
      return {};
    }
    auto frame = std::make_shared<WorkspaceMediaFrame>();
    frame->width = width;
    frame->height = height;
    frame->pixels.resize(static_cast<size_t>(width) * height * 4);
    if (FAILED(bitmap_->CopyPixels(nullptr, width * 4,
                                   static_cast<UINT>(frame->pixels.size()),
                                   frame->pixels.data()))) {
      return {};
    }
    for (size_t offset = 0; offset < frame->pixels.size(); offset += 4) {
      std::swap(frame->pixels[offset], frame->pixels[offset + 2]);
      frame->pixels[offset + 3] = 255;
    }
    return frame;
  }

  unsigned width = 0, height = 0;

private:
  ComPtr<IWICBitmap> bitmap_;
};

} // namespace

WorkspacePlayer::WorkspacePlayer(WorkspaceMediaInput input, Publish publish)
    : input_(std::move(input)), publish_(std::move(publish)),
      worker_([this] { Work(); }) {}

WorkspacePlayer::~WorkspacePlayer() {
  Stop();
  worker_.join();
}

WorkspaceMediaState WorkspacePlayer::state() const {
  const std::lock_guard lock(mutex_);
  return state_;
}

void WorkspacePlayer::SetPaused(bool paused) {
  requested_pause_ = paused;
  signal_.notify_one();
}

void WorkspacePlayer::Stop() {
  stopped_ = true;
  signal_.notify_one();
}

void WorkspacePlayer::Work() {
  const auto result = Play();
  {
    const std::lock_guard lock(mutex_);
    state_.playing = false;
    if (!stopped_)
      state_.error = result;
  }
  finished_ = true;
}

std::string WorkspacePlayer::Play() {
  const auto hint = ResourceName(input_);
  if (hint.empty() || input_.start_ms < 0 ||
      input_.start_ms >= input_.duration_ms || input_.duration_ms > kMaxMillis)
    return "无法识别工作区媒体格式或播放位置。";
  const auto file = OpenVerified(input_, stopped_);
  if (!file)
    return "原件无法读取或已变更，请重新导入。";
  if (stopped_)
    return {};

  MediaFoundation session;
  if (FAILED(session.mf))
    return "无法启动 Windows 媒体组件。";
  ComPtr<IMFByteStream> bytes;
  if (FAILED(MFCreateFile(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                          MF_FILEFLAGS_NONE, input_.path.c_str(), &bytes))) {
    return "无法打开媒体原件。";
  }
  ComPtr<IMFMediaEngineClassFactory> factory;
  if (FAILED(CoCreateInstance(CLSID_MFMediaEngineClassFactory, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)))) {
    return "Windows 媒体组件不可用。";
  }
  ComPtr<EngineEvents> events;
  events.Attach(new EngineEvents());
  ComPtr<IMFAttributes> attributes;
  if (FAILED(MFCreateAttributes(&attributes, 2)) ||
      FAILED(attributes->SetUnknown(MF_MEDIA_ENGINE_CALLBACK, events.Get())) ||
      (input_.video &&
       FAILED(attributes->SetUINT32(MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT,
                                    DXGI_FORMAT_B8G8R8A8_UNORM)))) {
    return "无法配置 Windows 媒体组件。";
  }
  const DWORD flags =
      MF_MEDIA_ENGINE_DISABLE_LOCAL_PLUGINS |
      (input_.video ? 0u : static_cast<DWORD>(MF_MEDIA_ENGINE_AUDIOONLY));
  Engine media;
  ComPtr<IMFMediaEngineEx> extended;
  if (FAILED(factory->CreateInstance(flags, attributes.Get(), &media.value)) ||
      FAILED(media.value.As(&extended))) {
    return "无法创建 Windows 媒体播放器。";
  }
  const auto location = SysAllocString(hint.c_str());
  if (!location)
    return "无法分配媒体播放器资源。";
  const auto loaded = extended->SetSourceFromByteStream(bytes.Get(), location);
  SysFreeString(location);
  if (FAILED(loaded))
    return "Windows 无法解码该媒体。";

  const auto deadline = std::chrono::steady_clock::now() + 9s;
  while (!stopped_ && !events->failed() &&
         media.value->GetReadyState() <
             MF_MEDIA_ENGINE_READY_HAVE_CURRENT_DATA &&
         std::chrono::steady_clock::now() < deadline) {
    std::unique_lock lock(mutex_);
    signal_.wait_for(lock, 20ms, [this] { return stopped_.load(); });
  }
  if (stopped_)
    return {};
  if (events->failed() ||
      media.value->GetReadyState() < MF_MEDIA_ENGINE_READY_HAVE_CURRENT_DATA) {
    return "无法读取此媒体的音轨或画面。";
  }
  const auto duration = Millis(media.value->GetDuration(), kMaxMillis);
  if (duration <= input_.start_ms)
    return "播放位置超出媒体时长。";
  if (input_.start_ms > 0 &&
      FAILED(media.value->SetCurrentTime(static_cast<double>(input_.start_ms) /
                                         1000.))) {
    return "无法定位到所选时间。";
  }
  FrameReader reader;
  if (input_.video) {
    DWORD width = 0, height = 0;
    if (FAILED(media.value->GetNativeVideoSize(&width, &height)) ||
        FAILED(reader.Open(width, height))) {
      return "无法读取此视频的画面尺寸。";
    }
  }
  if (FAILED(media.value->Play()))
    return "Windows 无法开始播放媒体。";

  {
    const std::lock_guard lock(mutex_);
    state_ = {input_.start_ms, duration, reader.width,
              reader.height,   true,     true,
              false,           {}};
  }
  bool paused = false, drew = false;
  const auto frame_deadline = std::chrono::steady_clock::now() + 4s;
  while (!stopped_) {
    if (events->failed())
      return "播放已中断，请检查解码器或系统输出设备。";
    const bool next_pause = requested_pause_.load();
    if (next_pause != paused) {
      if (FAILED(next_pause ? media.value->Pause() : media.value->Play())) {
        return "无法改变当前播放状态。";
      }
      paused = next_pause;
    }
    if (input_.video) {
      LONGLONG timestamp = 0;
      if (media.value->OnVideoStreamTick(&timestamp) == S_OK || !drew) {
        if (auto frame = reader.Read(media.value.Get())) {
          publish_(std::move(frame));
          drew = true;
        }
      }
      if (!drew && std::chrono::steady_clock::now() >= frame_deadline) {
        return "Windows 解码器未能提供视频画面。";
      }
    }
    const bool ended = media.value->IsEnded() != FALSE;
    {
      std::lock_guard lock(mutex_);
      state_.position_ms =
          ended ? duration : Millis(media.value->GetCurrentTime(), duration);
      state_.paused = paused;
      state_.playing = !paused && !ended;
    }
    if (ended)
      return {};
    std::unique_lock lock(mutex_);
    signal_.wait_for(lock, paused ? 100ms : 16ms, [this, paused] {
      return stopped_ || requested_pause_ != paused;
    });
  }
  return {};
}

} // namespace ox
