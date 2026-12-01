#include <windows.h>

#include <cstdio>
#include <cwchar>
#include <string>

#ifdef _MSC_VER
#pragma comment(linker, "\"/manifestdependency:type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#endif

namespace {

enum ControlId {
  kInvoke = 10,
  kHide,
  kMove,
  kMinimize,
  kProtect,
};

constexpr wchar_t kWindowClass[] = L"OxDesktopControlFixture";
HWND second_window = nullptr;
HWND hidden_target = nullptr;
HWND movable = nullptr;
HWND toggle = nullptr;
HWND options = nullptr;
HWND editor = nullptr;
HWND invoke_state = nullptr;
HWND toggle_state = nullptr;
HWND selection_state = nullptr;
HWND text_state = nullptr;

void Report(const char* event) {
  std::puts(event);
  std::fflush(stdout);
}

HWND AddControl(HWND parent, const wchar_t* type, const wchar_t* name, DWORD style,
                int x, int y, int width, int height, int id = 0) {
  return CreateWindowExW(0, type, name, WS_CHILD | WS_VISIBLE | style,
                         x, y, width, height, parent,
                         reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
                         GetModuleHandleW(nullptr), nullptr);
}

void UpdateState() {
  if (SendMessageW(toggle, BM_GETCHECK, 0, 0) == BST_CHECKED) {
    SetWindowTextW(toggle_state, L"Fixture checked");
  }
  if (SendMessageW(options, LB_GETCURSEL, 0, 0) == 1) {
    SetWindowTextW(selection_state, L"Fixture selected");
  }
  wchar_t buffer[100]{};
  GetWindowTextW(editor, buffer, 100);
  if (std::wcscmp(buffer, L"Fixture text \u03a9") == 0) {
    SetWindowTextW(text_state, L"Fixture text set");
  }
}

LRESULT CALLBACK WindowProcedure(HWND window, UINT message, WPARAM wparam,
                                 LPARAM lparam) {
  switch (message) {
    case WM_TIMER:
      if (wparam == 1) UpdateState();
      return 0;
    case WM_COMMAND:
      if (HIWORD(wparam) == BN_CLICKED) {
        switch (LOWORD(wparam)) {
          case kInvoke:
            SetWindowTextW(invoke_state, L"Fixture invoked");
            return 0;
          case kHide:
            ShowWindow(hidden_target, SW_HIDE);
            if (!IsWindowVisible(hidden_target)) Report("hidden");
            return 0;
          case kMove:
            SetParent(movable, second_window);
            MoveWindow(movable, 16, 60, 195, 28, TRUE);
            if (GetParent(movable) == second_window) Report("moved");
            return 0;
          case kMinimize:
            ShowWindow(window, SW_MINIMIZE);
            if (IsIconic(window)) Report("minimized");
            return 0;
          case kProtect:
            SetWindowLongPtrW(editor, GWL_STYLE,
                              GetWindowLongPtrW(editor, GWL_STYLE) | ES_PASSWORD);
            SendMessageW(editor, EM_SETPASSWORDCHAR, static_cast<WPARAM>(L'*'), 0);
            if (GetWindowLongPtrW(editor, GWL_STYLE) & ES_PASSWORD) Report("protected");
            return 0;
        }
      }
      break;
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

bool BuildControls(HWND first) {
  const auto invoke = AddControl(first, L"BUTTON", L"Fixture invoke", BS_PUSHBUTTON,
                                 16, 16, 172, 28, kInvoke);
  invoke_state = AddControl(first, L"STATIC", L"Fixture pending invoke", SS_LEFT,
                            206, 22, 232, 22);
  toggle = AddControl(first, L"BUTTON", L"Fixture toggle", BS_AUTOCHECKBOX,
                       16, 50, 172, 26);
  toggle_state = AddControl(first, L"STATIC", L"Fixture pending toggle", SS_LEFT,
                            206, 54, 232, 22);
  options = AddControl(first, L"LISTBOX", L"", LBS_NOTIFY | WS_BORDER,
                        16, 84, 172, 52);
  selection_state = AddControl(first, L"STATIC", L"Fixture pending selection", SS_LEFT,
                                206, 92, 232, 22);
  editor = AddControl(first, L"EDIT", L"fixture-private-edit-initial",
                       WS_BORDER | ES_AUTOHSCROLL, 16, 146, 172, 24);
  text_state = AddControl(first, L"STATIC", L"Fixture pending text", SS_LEFT,
                          206, 149, 232, 22);
  const auto password = AddControl(first, L"EDIT", L"fixture-private-password",
                                   WS_BORDER | ES_PASSWORD | ES_AUTOHSCROLL, 16, 176, 172, 24);
  const auto read_only = AddControl(first, L"EDIT", L"fixture-private-read-only",
                                    WS_BORDER | ES_READONLY | ES_AUTOHSCROLL, 206, 176, 172, 24);
  const auto hide = AddControl(first, L"BUTTON", L"Fixture hide target", BS_PUSHBUTTON,
                               16, 214, 172, 28, kHide);
  hidden_target = AddControl(first, L"BUTTON", L"Fixture hidden target", BS_PUSHBUTTON,
                             206, 214, 172, 28);
  const auto move = AddControl(first, L"BUTTON", L"Fixture move target", BS_PUSHBUTTON,
                               16, 250, 172, 28, kMove);
  movable = AddControl(first, L"BUTTON", L"Fixture movable", BS_PUSHBUTTON,
                       206, 250, 172, 28);
  const auto minimize = AddControl(first, L"BUTTON", L"Fixture minimize", BS_PUSHBUTTON,
                                   16, 286, 172, 28, kMinimize);
  const auto disabled = AddControl(first, L"BUTTON", L"Fixture disabled target",
                                   WS_DISABLED | BS_PUSHBUTTON, 206, 286, 172, 28);
  const auto protect = AddControl(first, L"BUTTON", L"Fixture protect editor", BS_PUSHBUTTON,
                                  16, 322, 172, 28, kProtect);
  const auto second_label = AddControl(second_window, L"STATIC", L"Fixture second window",
                                       SS_LEFT, 16, 22, 232, 24);
  if (!invoke || !invoke_state || !toggle || !toggle_state || !options ||
      !selection_state || !editor || !text_state || !password || !read_only ||
      !hide || !hidden_target || !move || !movable || !minimize || !disabled ||
      !protect || !second_label) {
    return false;
  }
  SendMessageW(options, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Fixture option one"));
  SendMessageW(options, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Fixture option two"));
  return SetTimer(first, 1, 50, nullptr) != 0;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc != 2) return 2;
  std::wstring suffix;
  for (const char* byte = argv[1]; *byte; ++byte) {
    if (*byte < '0' || *byte > '9') return 2;
    suffix.push_back(static_cast<wchar_t>(*byte));
  }
  if (suffix.empty()) return 2;
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  const auto instance = GetModuleHandleW(nullptr);
  WNDCLASSW window_class{};
  window_class.lpfnWndProc = WindowProcedure;
  window_class.hInstance = instance;
  window_class.lpszClassName = kWindowClass;
  window_class.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
  if (!RegisterClassW(&window_class)) return 3;
  const auto first_title = L"OX UIA fixture A " + suffix;
  const auto second_title = L"OX UIA fixture B " + suffix;
  const auto first = CreateWindowExW(0, kWindowClass, first_title.c_str(),
                                     WS_OVERLAPPEDWINDOW, 16, 32, 474, 420,
                                     nullptr, nullptr, instance, nullptr);
  second_window = CreateWindowExW(0, kWindowClass, second_title.c_str(),
                                  WS_OVERLAPPEDWINDOW, 510, 32, 270, 170,
                                  nullptr, nullptr, instance, nullptr);
  if (!first || !second_window || !BuildControls(first)) return 4;
  ShowWindow(first, SW_SHOWNORMAL);
  ShowWindow(second_window, SW_SHOWNORMAL);
  Report("ready");
  MSG message{};
  BOOL status = 0;
  while ((status = GetMessageW(&message, nullptr, 0, 0)) > 0) {
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
  return status < 0 ? 5 : 0;
}
