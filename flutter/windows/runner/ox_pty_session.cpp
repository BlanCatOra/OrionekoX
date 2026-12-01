#include "ox_pty_session.h"

#include <algorithm>
#include <filesystem>
#include <utility>
#include <vector>

namespace ox {
namespace {
void CloseHandleIfOpen(HANDLE &handle) {
  if (handle) {
    CloseHandle(handle);
    handle = nullptr;
  }
}

std::wstring Environment(const wchar_t *name) {
  const DWORD size = GetEnvironmentVariableW(name, nullptr, 0);
  if (size == 0)
    return {};
  std::wstring value(size, L'\0');
  const DWORD length = GetEnvironmentVariableW(name, value.data(), size);
  if (length == 0 || length >= size)
    return {};
  value.resize(length);
  return value;
}

bool IsPowerShell7(const std::wstring &path) {
  DWORD ignored = 0;
  const auto size = GetFileVersionInfoSizeW(path.c_str(), &ignored);
  if (size == 0)
    return false;
  std::vector<char> version(size);
  if (!GetFileVersionInfoW(path.c_str(), 0, size, version.data()))
    return false;
  void *raw = nullptr;
  UINT length = 0;
  return VerQueryValueW(version.data(), L"\\", &raw, &length) &&
         length >= sizeof(VS_FIXEDFILEINFO) &&
         HIWORD(static_cast<VS_FIXEDFILEINFO *>(raw)->dwProductVersionMS) == 7;
}

struct ProcessAttributes {
  std::vector<char> storage;
  LPPROC_THREAD_ATTRIBUTE_LIST value = nullptr;

  bool Init(HPCON console) {
    SIZE_T size = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
    if (size == 0)
      return false;
    storage.resize(size);
    auto *list = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
    if (!InitializeProcThreadAttributeList(list, 1, 0, &size))
      return false;
    value = list;
    return UpdateProcThreadAttribute(
               value, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, console,
               sizeof(console), nullptr, nullptr) != FALSE;
  }

  ~ProcessAttributes() {
    if (value)
      DeleteProcThreadAttributeList(value);
  }
};
} // namespace

std::wstring FindPowerShell() {
  const auto program_files = Environment(L"ProgramFiles");
  if (!program_files.empty()) {
    const auto installed = program_files + L"\\PowerShell\\7\\pwsh.exe";
    if (IsPowerShell7(installed))
      return installed;
  }
  const auto path = Environment(L"PATH");
  for (size_t start = 0; start < path.size();) {
    const auto end = path.find(L';', start);
    auto folder =
        path.substr(start, end == std::wstring::npos ? end : end - start);
    if (folder.size() > 2 && folder.front() == L'"' && folder.back() == L'"') {
      folder = folder.substr(1, folder.size() - 2);
    }
    const std::filesystem::path directory(folder);
    if (directory.is_absolute()) {
      const auto candidate = (directory / L"pwsh.exe").wstring();
      if (IsPowerShell7(candidate))
        return candidate;
    }
    if (end == std::wstring::npos)
      break;
    start = end + 1;
  }
  return {};
}

PtySession::PtySession(int rows, int columns, int history)
    : screen(rows, columns, history) {}

PtySession::~PtySession() { Close(); }

bool PtySession::Start(const std::wstring &program,
                       const std::wstring &directory) {
  int rows, columns;
  vterm_get_size(screen.vt, &rows, &columns);
  HANDLE host_input = nullptr, host_output = nullptr;
  const bool pipes = CreatePipe(&host_input, &input_, nullptr, 64 * 1024) &&
                     CreatePipe(&output_, &host_output, nullptr, 64 * 1024);
  DWORD mode = PIPE_NOWAIT;
  const bool created =
      pipes && SetNamedPipeHandleState(input_, &mode, nullptr, nullptr) &&
      SUCCEEDED(CreatePseudoConsole(
          {static_cast<SHORT>(columns), static_cast<SHORT>(rows)}, host_input,
          host_output, 0, &console_));
  CloseHandleIfOpen(host_input);
  CloseHandleIfOpen(host_output);
  if (!created)
    return false;

  ProcessAttributes attributes;
  if (!attributes.Init(console_))
    return false;
  job_ = CreateJobObjectW(nullptr, nullptr);
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limit{};
  limit.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!job_ || !SetInformationJobObject(job_, JobObjectExtendedLimitInformation,
                                        &limit, sizeof(limit)))
    return false;

  STARTUPINFOEXW startup{};
  startup.StartupInfo.cb = sizeof(startup);
  // Null standard handles let ConPTY supply all three streams even when the
  // launcher itself reads or writes redirected pipes.
  startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
  startup.lpAttributeList = attributes.value;
  PROCESS_INFORMATION child{};
  auto command = L"\"" + program + L"\" -NoLogo";
  if (!CreateProcessW(program.c_str(), command.data(), nullptr, nullptr, FALSE,
                      EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED, nullptr,
                      directory.empty() ? nullptr : directory.c_str(),
                      &startup.StartupInfo, &child))
    return false;
  process_ = child.hProcess;
  pid = child.dwProcessId;
  const bool attached = AssignProcessToJobObject(job_, process_) != FALSE;
  const bool running = attached && ResumeThread(child.hThread) != DWORD(-1);
  CloseHandle(child.hThread);
  if (!running)
    TerminateProcess(process_, 1);
  return running;
}

bool PtySession::Write(const std::string &text) {
  constexpr size_t capacity = 256 * 1024;
  if (!alive() || !input_ || pending_.size() + text.size() > capacity)
    return false;
  pending_ += text;
  DWORD sent = 0;
  if (!pending_.empty() &&
      !WriteFile(input_, pending_.data(), static_cast<DWORD>(pending_.size()),
                 &sent, nullptr) &&
      GetLastError() != ERROR_NO_DATA)
    return false;
  pending_.erase(0, sent);
  return true;
}

bool PtySession::Flush() {
  const auto output = std::exchange(screen.output, {});
  return Write(output);
}

bool PtySession::Resize(int rows, int columns) {
  if (!alive())
    return false;
  int old_rows, old_columns;
  vterm_get_size(screen.vt, &old_rows, &old_columns);
  if (old_rows == rows && old_columns == columns)
    return true;
  if (FAILED(ResizePseudoConsole(
          console_, {static_cast<SHORT>(columns), static_cast<SHORT>(rows)}))) {
    return false;
  }
  vterm_set_size(screen.vt, rows, columns);
  return true;
}

bool PtySession::Poll() {
  if (!alive())
    return false;
  bool changed = false;
  char buffer[8192];
  size_t remaining = 256 * 1024;
  DWORD available = 0;
  while (remaining > 0 &&
         PeekNamedPipe(output_, nullptr, 0, nullptr, &available, nullptr) &&
         available > 0) {
    DWORD got = 0;
    const auto length = static_cast<DWORD>(
        std::min({remaining, sizeof(buffer), static_cast<size_t>(available)}));
    if (!ReadFile(output_, buffer, length, &got, nullptr) || got == 0)
      break;
    vterm_input_write(screen.vt, buffer, got);
    vterm_screen_flush_damage(screen.screen);
    remaining -= got;
    changed = true;
  }
  if (WaitForSingleObject(process_, 0) == WAIT_OBJECT_0) {
    if (console_) {
      DWORD code = 1;
      GetExitCodeProcess(process_, &code);
      exit_code = static_cast<int>(code);
      CloseHandleIfOpen(job_);
      CloseHandleIfOpen(input_);
      // The host writes its final VT frame while closing the pseudoconsole.
      // Keep the reader polling until the output pipe reaches EOF.
      const auto console = std::exchange(console_, nullptr);
      closing_console_ = std::thread([console] { ClosePseudoConsole(console); });
    }
    if (!PeekNamedPipe(output_, nullptr, 0, nullptr, &available, nullptr)) {
      Close();
      return true;
    }
    return changed;
  }
  Flush();
  return changed;
}

void PtySession::Stop() {
  if (alive())
    TerminateJobObject(job_, 130);
}

void PtySession::Close() {
  CloseHandleIfOpen(job_);
  CloseHandleIfOpen(input_);
  CloseHandleIfOpen(output_);
  if (console_) {
    ClosePseudoConsole(console_);
    console_ = nullptr;
  }
  if (closing_console_.joinable())
    closing_console_.join();
  CloseHandleIfOpen(process_);
}
} // namespace ox
