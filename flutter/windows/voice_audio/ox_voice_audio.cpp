#include <windows.h>
#include <audioclient.h>
#include <fcntl.h>
#include <io.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <algorithm>
#include <array>
#include <charconv>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string_view>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
using UniqueHandle = std::unique_ptr<void, decltype(&CloseHandle)>;

constexpr int kBadArguments = 2;
constexpr int kNoDevice = 10;
constexpr int kPermissionDenied = 11;
constexpr int kDeviceError = 12;
constexpr int kInvalidAudio = 13;
constexpr UINT32 kCaptureRate = 16000;
constexpr size_t kMaxPlaybackBytes = 16 * 1024 * 1024;
constexpr DWORD kDeviceTimeoutMs = 5000;

int AudioError(HRESULT result) {
  if (result == E_ACCESSDENIED) return kPermissionDenied;
  if (result == E_NOTFOUND || result == AUDCLNT_E_DEVICE_INVALIDATED ||
      result == AUDCLNT_E_ENDPOINT_CREATE_FAILED) {
    return kNoDevice;
  }
  return kDeviceError;
}

bool ReadNumber(std::string_view text, DWORD& value) {
  const auto end = text.data() + text.size();
  const auto parsed = std::from_chars(text.data(), end, value);
  return parsed.ec == std::errc{} && parsed.ptr == end;
}

WAVEFORMATEX PcmFormat(DWORD rate, WORD channels) {
  WAVEFORMATEX format{};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = channels;
  format.nSamplesPerSec = rate;
  format.wBitsPerSample = 16;
  format.nBlockAlign = static_cast<WORD>(channels * 2);
  format.nAvgBytesPerSec = rate * format.nBlockAlign;
  return format;
}

class SharedDevice {
 public:
  ~SharedDevice() {
    if (started_) client_->Stop();
  }

  HRESULT Open(EDataFlow flow, const WAVEFORMATEX& format) {
    ComPtr<IMMDeviceEnumerator> enumerator;
    HRESULT status = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&enumerator));
    if (FAILED(status)) return status;
    ComPtr<IMMDevice> endpoint;
    status = enumerator->GetDefaultAudioEndpoint(flow, eCommunications, &endpoint);
    if (status == E_NOTFOUND) {
      status = enumerator->GetDefaultAudioEndpoint(flow, eConsole, &endpoint);
    }
    if (FAILED(status)) return status;
    status = endpoint->Activate(__uuidof(IAudioClient), CLSCTX_INPROC_SERVER,
                                nullptr, reinterpret_cast<void**>(client_.GetAddressOf()));
    if (FAILED(status)) return status;
    // WASAPI 在共享模式下转换采样率和声道，设备沿用系统选择。
    const DWORD flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
                        AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                        AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
    status = client_->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 0, 0,
                                 &format, nullptr);
    if (FAILED(status)) return status;
    event_.reset(CreateEventW(nullptr, FALSE, FALSE, nullptr));
    if (!event_) return HRESULT_FROM_WIN32(GetLastError());
    return client_->SetEventHandle(event_.get());
  }

  IAudioClient* client() const { return client_.Get(); }

  HRESULT Start() {
    const HRESULT status = client_->Start();
    started_ = SUCCEEDED(status);
    return status;
  }

  DWORD Wait(HANDLE parent) const {
    const HANDLE events[] = {parent, event_.get()};
    return WaitForMultipleObjects(2, events, FALSE, kDeviceTimeoutMs);
  }

 private:
  UniqueHandle event_{nullptr, CloseHandle};
  ComPtr<IAudioClient> client_;
  bool started_ = false;
};

int Capture(HANDLE parent) {
  if (_setmode(_fileno(stdout), _O_BINARY) == -1) return kInvalidAudio;
  const auto format = PcmFormat(kCaptureRate, 1);
  SharedDevice device;
  HRESULT status = device.Open(eCapture, format);
  if (FAILED(status)) return AudioError(status);
  ComPtr<IAudioCaptureClient> input;
  status = device.client()->GetService(IID_PPV_ARGS(&input));
  if (FAILED(status)) return AudioError(status);
  status = device.Start();
  if (FAILED(status)) return AudioError(status);

  std::vector<BYTE> silence;
  for (;;) {
    const DWORD signal = device.Wait(parent);
    if (signal == WAIT_OBJECT_0) return 0;
    if (signal != WAIT_OBJECT_0 + 1) return kDeviceError;

    UINT32 pending = 0;
    while (SUCCEEDED(status = input->GetNextPacketSize(&pending)) && pending != 0) {
      BYTE* data = nullptr;
      UINT32 frames = 0;
      DWORD flags = 0;
      status = input->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
      if (status == AUDCLNT_S_BUFFER_EMPTY) break;
      if (FAILED(status)) return AudioError(status);
      const size_t bytes = static_cast<size_t>(frames) * format.nBlockAlign;
      if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0) {
        silence.resize(bytes, 0);
        data = silence.data();
      }
      const bool wrote = data != nullptr && std::fwrite(data, 1, bytes, stdout) == bytes;
      status = input->ReleaseBuffer(frames);
      if (FAILED(status)) return AudioError(status);
      if (!wrote || std::fflush(stdout) == EOF) return kInvalidAudio;
    }
    if (FAILED(status)) return AudioError(status);
  }
}

bool ReadClip(WORD block_align, std::vector<BYTE>& data) {
  if (_setmode(_fileno(stdin), _O_BINARY) == -1) return false;
  std::array<BYTE, 16384> block{};
  size_t count = 0;
  while ((count = std::fread(block.data(), 1, block.size(), stdin)) != 0) {
    if (data.size() + count > kMaxPlaybackBytes) return false;
    data.insert(data.end(), block.data(), block.data() + count);
  }
  return !std::ferror(stdin) && !data.empty() && data.size() % block_align == 0;
}

int Play(HANDLE parent, const WAVEFORMATEX& format) {
  std::vector<BYTE> clip;
  if (!ReadClip(format.nBlockAlign, clip)) return kInvalidAudio;
  if (WaitForSingleObject(parent, 0) == WAIT_OBJECT_0) return 0;

  SharedDevice device;
  HRESULT status = device.Open(eRender, format);
  if (FAILED(status)) return AudioError(status);
  ComPtr<IAudioRenderClient> output;
  UINT32 capacity = 0;
  status = device.client()->GetService(IID_PPV_ARGS(&output));
  if (FAILED(status)) return AudioError(status);
  status = device.client()->GetBufferSize(&capacity);
  if (FAILED(status)) return AudioError(status);

  size_t position = 0;
  const auto enqueue = [&](UINT32 available) -> HRESULT {
    const size_t remaining = (clip.size() - position) / format.nBlockAlign;
    const auto frames = static_cast<UINT32>(std::min<size_t>(available, remaining));
    if (frames == 0) return S_OK;
    BYTE* data = nullptr;
    const HRESULT acquired = output->GetBuffer(frames, &data);
    if (FAILED(acquired)) return acquired;
    const size_t bytes = static_cast<size_t>(frames) * format.nBlockAlign;
    std::memcpy(data, clip.data() + position, bytes);
    position += bytes;
    return output->ReleaseBuffer(frames, 0);
  };
  status = enqueue(capacity);
  if (FAILED(status)) return AudioError(status);
  status = device.Start();
  if (FAILED(status)) return AudioError(status);

  for (;;) {
    const DWORD signal = device.Wait(parent);
    if (signal == WAIT_OBJECT_0) return 0;
    if (signal != WAIT_OBJECT_0 + 1) return kDeviceError;
    UINT32 queued = 0;
    status = device.client()->GetCurrentPadding(&queued);
    if (FAILED(status)) return AudioError(status);
    if (position == clip.size() && queued == 0) return 0;
    if (queued > capacity) return kDeviceError;
    status = enqueue(capacity - queued);
    if (FAILED(status)) return AudioError(status);
  }
}
}  // namespace

int main(int argc, char* argv[]) {
  if (argc < 3) return kBadArguments;
  const std::string_view command(argv[1]);
  const bool recording = command == "capture" && argc == 3;
  const bool playback = command == "play" && argc == 5;
  DWORD parent_id = 0, rate = 0, channels = 0;
  if ((!recording && !playback) || !ReadNumber(argv[2], parent_id) || parent_id == 0) {
    return kBadArguments;
  }
  if (playback && (!ReadNumber(argv[3], rate) || !ReadNumber(argv[4], channels) ||
                   rate < 8000 || rate > 96000 || (channels != 1 && channels != 2))) {
    return kBadArguments;
  }
  UniqueHandle parent(OpenProcess(SYNCHRONIZE, FALSE, parent_id), CloseHandle);
  if (!parent) return kBadArguments;
  const HRESULT initialized = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (FAILED(initialized)) return AudioError(initialized);
  const int outcome = recording ? Capture(parent.get())
                                : Play(parent.get(), PcmFormat(rate, static_cast<WORD>(channels)));
  CoUninitialize();
  return outcome;
}
