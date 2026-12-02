#define WIN32_LEAN_AND_MEAN
#include <windows.h>

namespace {

constexpr DWORD kLimit = 32768;
WCHAR bundle[kLimit];
WCHAR search_path[kLimit];
WCHAR python[kLimit];
WCHAR command[kLimit];
STARTUPINFOW startup;
PROCESS_INFORMATION child;

bool Append(const WCHAR* text, DWORD& length) {
  while (*text) {
    if (length + 1 >= kLimit) return false;
    command[length++] = *text++;
  }
  command[length] = L'\0';
  return true;
}

void Report(const WCHAR* message) {
  HANDLE output = GetStdHandle(STD_ERROR_HANDLE);
  DWORD written;
  const DWORD length = static_cast<DWORD>(lstrlenW(message));
  if (WriteConsoleW(output, message, length, &written, nullptr)) return;
  char bytes[512];
  const int size = WideCharToMultiByte(CP_UTF8, 0, message,
                                      static_cast<int>(length), bytes,
                                      static_cast<int>(sizeof(bytes)), nullptr, nullptr);
  if (size > 0) WriteFile(output, bytes, static_cast<DWORD>(size), &written, nullptr);
}

BOOL WINAPI KeepLauncher(DWORD signal) {
  // The Python client receives the same console event and cancels its turn.
  return signal == CTRL_C_EVENT || signal == CTRL_BREAK_EVENT;
}

DWORD Run() {
  const DWORD size = GetModuleFileNameW(nullptr, bundle, kLimit);
  if (!size || size >= kLimit) return 2;
  DWORD end = size;
  while (end && bundle[end - 1] != L'\\') --end;
  if (!end) return 2;
  bundle[end] = L'\0';

  const DWORD path_size = GetEnvironmentVariableW(L"PATH", search_path, kLimit);
  if (!path_size || path_size >= kLimit) {
    Report(L"PATH does not contain the Python launcher. Run ox doctor after installing Python.\n");
    return 2;
  }
  DWORD found = SearchPathW(search_path, L"py.exe", nullptr, kLimit, python, nullptr);
  const bool uses_launcher = found && found < kLimit;
  if (!uses_launcher) {
    found = SearchPathW(search_path, L"python.exe", nullptr, kLimit, python, nullptr);
    if (!found || found >= kLimit) {
      Report(L"Ox requires Python 3.10 or later. Install Python and add it to PATH.\n");
      return 2;
    }
  }

  // Leave Windows argument quoting from the caller intact.
  const WCHAR* arguments = GetCommandLineW();
  while (*arguments == L' ' || *arguments == L'\t') ++arguments;
  bool quoted = false;
  while (*arguments && (quoted || (*arguments != L' ' && *arguments != L'\t'))) {
    if (*arguments == L'"') quoted = !quoted;
    ++arguments;
  }
  DWORD length = 0;
  if (!Append(L"\"", length) || !Append(python, length) ||
      !Append(uses_launcher ? L"\" -3 -I -X utf8 \"" : L"\" -I -X utf8 \"", length) ||
      !Append(bundle, length) || !Append(L"libexec\\ox-cli.py\"", length) ||
      !Append(arguments, length)) {
    Report(L"Ox command line is too long.\n");
    return 2;
  }
  SetConsoleCtrlHandler(KeepLauncher, TRUE);
  startup.cb = static_cast<DWORD>(sizeof(startup));
  startup.dwFlags = STARTF_USESTDHANDLES;
  startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
  startup.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
  startup.hStdError = GetStdHandle(STD_ERROR_HANDLE);
  if (!CreateProcessW(python, command, nullptr, nullptr, TRUE, 0, nullptr,
                      nullptr, &startup, &child)) {
    Report(L"Could not start Python. Check the installation and PATH.\n");
    return 2;
  }
  CloseHandle(child.hThread);
  DWORD code = 2;
  if (WaitForSingleObject(child.hProcess, INFINITE) == WAIT_OBJECT_0)
    GetExitCodeProcess(child.hProcess, &code);
  CloseHandle(child.hProcess);
  return code;
}

}  // namespace

extern "C" void OxEntry() {
  ExitProcess(Run());
}
