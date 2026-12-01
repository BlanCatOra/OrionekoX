#include <windows.h>

#include <dwmapi.h>
#include <fcntl.h>
#include <io.h>
#include <oleacc.h>
#include <uiautomationclient.h>
#include <uiautomationcoreapi.h>

#include <chrono>
#include <cstdio>
#include <iterator>
#include <limits>
#include <memory>
#include <string_view>
#include <unordered_map>
#include <utility>

#include "../../native/desktop_control/ox_desktop_control.h"

namespace {

using Clock = std::chrono::steady_clock;
using Element = IUIAutomationElement;

constexpr size_t kWindowLimit = 128;
constexpr size_t kElementLimit = 200;
constexpr size_t kVisitLimit = 512;
constexpr int kDepthLimit = 24;
constexpr DWORD kProviderTimeoutMs = 750;
constexpr auto kSnapshotDuration = std::chrono::seconds(3);
constexpr auto kTargetCheckDuration = std::chrono::seconds(3);
// Keep the JSON response below the client's limit even when labels need escaping.
constexpr size_t kNameLimit = 384;

template <typename T>
struct ReleaseInterface {
  void operator()(T* value) const { value->Release(); }
};

template <typename T>
using ComPtr = std::unique_ptr<T, ReleaseInterface<T>>;

template <typename T, typename Get>
ComPtr<T> GetInterface(Get get) {
  T* value = nullptr;
  const auto result = get(&value);
  ComPtr<T> owned(value);
  if (FAILED(result)) return {};
  return owned;
}

struct CloseProcess {
  void operator()(HANDLE process) const { CloseHandle(process); }
};

using ProcessHandle = std::unique_ptr<void, CloseProcess>;
using ScopedBstr = std::unique_ptr<wchar_t, decltype(&SysFreeString)>;

class ComApartment {
 public:
  ComApartment() : ready_(SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {}
  ComApartment(const ComApartment&) = delete;
  ComApartment& operator=(const ComApartment&) = delete;
  ~ComApartment() {
    if (ready_) CoUninitialize();
  }
  bool ready() const { return ready_; }

 private:
  bool ready_;
};

std::string Utf8(std::wstring_view text) {
  if (text.size() > kNameLimit) {
    text = text.substr(0, kNameLimit);
    if (text.back() >= 0xd800 && text.back() <= 0xdbff) text.remove_suffix(1);
  }
  const int length = static_cast<int>(text.size());
  if (!length) return {};
  const int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text.data(),
                                      length, nullptr, 0, nullptr, nullptr);
  if (!size) return {};
  std::string bytes(static_cast<size_t>(size), '\0');
  if (!WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text.data(), length,
                           bytes.data(), size, nullptr, nullptr)) {
    return {};
  }
  return bytes;
}

ScopedBstr InputText(const std::string& text) {
  ScopedBstr wide(nullptr, SysFreeString);
  if (text.empty()) {
    wide.reset(SysAllocStringLen(nullptr, 0));
    return wide;
  }
  const int length = static_cast<int>(text.size());
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                      text.data(), length, nullptr, 0);
  if (!size) return wide;
  wide.reset(SysAllocStringLen(nullptr, static_cast<UINT>(size)));
  if (wide && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
                                  length, wide.get(), size)) {
    wide.reset();
  }
  return wide;
}

bool VisibleTopLevel(HWND window) {
  DWORD cloaked = 0;
  return IsWindowVisible(window) && !IsIconic(window) &&
         GetAncestor(window, GA_ROOT) == window &&
         SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_CLOAKED, &cloaked,
                                         sizeof(cloaked))) &&
         cloaked == 0;
}

struct WindowIdentity {
  HWND window;
  DWORD thread;
  DWORD process_id;
  ProcessHandle process;

  bool IsLive() const {
    DWORD current_process = 0;
    return WaitForSingleObject(process.get(), 0) == WAIT_TIMEOUT &&
           GetWindowThreadProcessId(window, &current_process) == thread &&
           current_process == process_id && VisibleTopLevel(window);
  }
};

std::string ApplicationName(HANDLE process) {
  std::wstring path(32768, L'\0');
  DWORD length = static_cast<DWORD>(path.size());
  if (!QueryFullProcessImageNameW(process, 0, path.data(), &length)) return {};
  path.resize(length);
  const auto separator = path.find_last_of(L"\\/");
  return Utf8(std::wstring_view(path).substr(
      separator == std::wstring::npos ? 0 : separator + 1));
}

bool HasNativePasswordStyle(HWND window) {
  if ((GetWindowLongPtrW(window, GWL_STYLE) & ES_PASSWORD) == 0) return false;
  wchar_t type[64]{};
  const int length = GetClassNameW(window, type, static_cast<int>(std::size(type)));
  if (!length) return true;
  return CompareStringOrdinal(type, length, L"Edit", 4, TRUE) == CSTR_EQUAL ||
         (length >= 8 &&
          CompareStringOrdinal(type, 8, L"RichEdit", 8, TRUE) == CSTR_EQUAL);
}

const char* Role(CONTROLTYPEID type) {
  switch (type) {
    case UIA_ButtonControlTypeId: return "button";
    case UIA_CheckBoxControlTypeId: return "check box";
    case UIA_ComboBoxControlTypeId: return "combo box";
    case UIA_DocumentControlTypeId: return "document";
    case UIA_EditControlTypeId: return "edit";
    case UIA_GroupControlTypeId: return "group";
    case UIA_HyperlinkControlTypeId: return "link";
    case UIA_ImageControlTypeId: return "image";
    case UIA_ListControlTypeId: return "list";
    case UIA_ListItemControlTypeId: return "list item";
    case UIA_MenuControlTypeId: return "menu";
    case UIA_MenuBarControlTypeId: return "menu bar";
    case UIA_MenuItemControlTypeId: return "menu item";
    case UIA_PaneControlTypeId: return "pane";
    case UIA_RadioButtonControlTypeId: return "radio button";
    case UIA_SliderControlTypeId: return "slider";
    case UIA_TabControlTypeId: return "tab list";
    case UIA_TabItemControlTypeId: return "tab";
    case UIA_TextControlTypeId: return "text";
    case UIA_ToolBarControlTypeId: return "toolbar";
    case UIA_TreeControlTypeId: return "tree";
    case UIA_TreeItemControlTypeId: return "tree item";
    default: return "control";
  }
}

enum class ClickPattern { None, Invoke, Toggle, Select, LegacySelect };

bool HasPattern(Element* element, PROPERTYID property) {
  VARIANT value{};
  const auto result = element->GetCurrentPropertyValue(property, &value);
  const bool supported = SUCCEEDED(result) && value.vt == VT_BOOL &&
                         value.boolVal == VARIANT_TRUE;
  VariantClear(&value);
  return supported;
}

template <typename T>
ComPtr<T> GetPattern(Element* element, PATTERNID pattern) {
  return GetInterface<T>([&](T** out) {
    return element->GetCurrentPatternAs(pattern, IID_PPV_ARGS(out));
  });
}

bool IsSelectionControl(CONTROLTYPEID type) {
  return type == UIA_ListItemControlTypeId || type == UIA_RadioButtonControlTypeId ||
         type == UIA_TabItemControlTypeId || type == UIA_TreeItemControlTypeId ||
         type == UIA_DataItemControlTypeId;
}

ComPtr<IUIAutomationLegacyIAccessiblePattern> SelectableLegacy(Element* element) {
  auto pattern = GetPattern<IUIAutomationLegacyIAccessiblePattern>(
      element, UIA_LegacyIAccessiblePatternId);
  DWORD state = 0;
  if (!pattern || FAILED(pattern->get_CurrentState(&state)) ||
      !(state & STATE_SYSTEM_SELECTABLE) || (state & STATE_SYSTEM_UNAVAILABLE)) {
    return {};
  }
  return pattern;
}

ClickPattern GetClickPattern(Element* element, CONTROLTYPEID type) {
  const bool selectable =
      HasPattern(element, UIA_IsSelectionItemPatternAvailablePropertyId);
  if (IsSelectionControl(type)) {
    if (selectable) return ClickPattern::Select;
    if (HasPattern(element, UIA_IsLegacyIAccessiblePatternAvailablePropertyId) &&
        SelectableLegacy(element)) {
      return ClickPattern::LegacySelect;
    }
  }
  if (HasPattern(element, UIA_IsInvokePatternAvailablePropertyId)) {
    return ClickPattern::Invoke;
  }
  if (HasPattern(element, UIA_IsTogglePatternAvailablePropertyId)) {
    return ClickPattern::Toggle;
  }
  if (selectable) return ClickPattern::Select;
  return ClickPattern::None;
}

ComPtr<IUIAutomationValuePattern> WritableValue(Element* element) {
  auto value = GetPattern<IUIAutomationValuePattern>(element, UIA_ValuePatternId);
  BOOL read_only = TRUE;
  if (!value || FAILED(value->get_CurrentIsReadOnly(&read_only)) || read_only) return {};
  return value;
}

std::optional<std::string> ReadName(Element* element, CONTROLTYPEID type,
                                    bool editable) {
  // Text editors can expose their contents through provider-specific names.
  if (editable || type == UIA_EditControlTypeId || type == UIA_DocumentControlTypeId ||
      type == UIA_ComboBoxControlTypeId) {
    return std::string{};
  }
  BSTR text = nullptr;
  const auto result = element->get_CurrentName(&text);
  const ScopedBstr owned(text, SysFreeString);
  if (FAILED(result)) return std::nullopt;
  return text ? Utf8(std::wstring_view(text, SysStringLen(text))) : std::string{};
}

struct Target {
  ComPtr<Element> element;
  CONTROLTYPEID type;
  std::string name;
  ClickPattern click;
  bool edit;
};

struct SnapshotWalk {
  RECT bounds;
  Clock::time_point deadline;
  std::vector<ox::DesktopElement> elements;
  std::unordered_map<int, Target> targets;
  size_t visited = 0;

  bool CanVisit() const {
    return visited < kVisitLimit && elements.size() < kElementLimit &&
           Clock::now() < deadline;
  }
};

class WindowsDesktopControl final : public ox::DesktopControl {
 public:
  explicit WindowsDesktopControl(bool com_ready) {
    if (!com_ready) return;
    automation_ = GetInterface<IUIAutomation2>([](IUIAutomation2** out) {
      return CoCreateInstance(__uuidof(CUIAutomation8), nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(out));
    });
    if (!automation_) return;
    if (FAILED(automation_->put_ConnectionTimeout(kProviderTimeoutMs)) ||
        FAILED(automation_->put_TransactionTimeout(kProviderTimeoutMs))) {
      automation_.reset();
      return;
    }
    walker_ = GetInterface<IUIAutomationTreeWalker>(
        [&](IUIAutomationTreeWalker** out) { return automation_->get_RawViewWalker(out); });
  }

  bool Available() override { return automation_ && walker_; }

  std::vector<ox::DesktopWindow> Windows() override {
    windows_.clear();
    std::vector<ox::DesktopWindow> entries;
    if (!Available()) return entries;
    Enumeration context{this, &entries, Clock::now() + std::chrono::seconds(1)};
    EnumWindows(EnumerateWindow, reinterpret_cast<LPARAM>(&context));
    return entries;
  }

  bool Select(int id) override {
    ClearSelection();
    auto candidate = windows_.extract(id);
    windows_.clear();
    if (candidate.empty() || !candidate.mapped().IsLive()) return false;
    selected_ = std::move(candidate.mapped());
    root_ = ResolveRoot();
    if (root_) return true;
    ClearSelection();
    return false;
  }

  std::optional<std::vector<ox::DesktopElement>> Snapshot() override {
    targets_.clear();
    const auto root = CurrentRoot();
    RECT bounds{};
    if (!root || !VisibleBounds(root.get(), bounds)) return std::nullopt;

    SnapshotWalk walk{bounds, Clock::now() + kSnapshotDuration, {}, {}};
    VisitChildren(root.get(), 0, walk);
    if (!CurrentRoot()) return std::nullopt;
    targets_ = std::move(walk.targets);
    return std::move(walk.elements);
  }

  bool Click(int id) override {
    const auto* target = ActionTarget(id);
    if (!target) return false;
    switch (target->click) {
      case ClickPattern::Invoke:
        return ClickWith<IUIAutomationInvokePattern>(
            id, target->element.get(), UIA_InvokePatternId, &IUIAutomationInvokePattern::Invoke);
      case ClickPattern::Toggle:
        return ClickWith<IUIAutomationTogglePattern>(
            id, target->element.get(), UIA_TogglePatternId, &IUIAutomationTogglePattern::Toggle);
      case ClickPattern::Select:
        return SelectItem(id, *target);
      case ClickPattern::LegacySelect:
        return SelectLegacyItem(id, target->element.get());
      case ClickPattern::None:
        return false;
    }
    return false;
  }

  bool SetText(int id, const std::string& text) override {
    const auto input = InputText(text);
    if (!input) return false;
    const auto* target = ActionTarget(id);
    if (!target || !target->edit) return false;
    const auto pattern = WritableValue(target->element.get());
    return pattern && ActionTarget(id) && SUCCEEDED(pattern->SetValue(input.get()));
  }

  void Release() override {
    ClearSelection();
    windows_.clear();
  }

 private:
  struct Enumeration {
    WindowsDesktopControl* control;
    std::vector<ox::DesktopWindow>* entries;
    Clock::time_point deadline;
  };

  static BOOL CALLBACK EnumerateWindow(HWND window, LPARAM data) {
    auto& context = *reinterpret_cast<Enumeration*>(data);
    if (context.entries->size() >= kWindowLimit || Clock::now() >= context.deadline) {
      return FALSE;
    }
    context.control->AddWindow(window, *context.entries);
    return TRUE;
  }

  void AddWindow(HWND window, std::vector<ox::DesktopWindow>& entries) {
    if (!VisibleTopLevel(window)) return;
    DWORD process_id = 0;
    const DWORD thread = GetWindowThreadProcessId(window, &process_id);
    if (!thread || !process_id || process_id == GetCurrentProcessId()) return;
    ProcessHandle process(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE,
                                      FALSE, process_id));
    if (!process) return;
    WindowIdentity candidate{window, thread, process_id, std::move(process)};
    if (!candidate.IsLive()) return;
    wchar_t caption[kNameLimit + 1]{};
    const int length = GetWindowTextW(window, caption, static_cast<int>(std::size(caption)));
    if (!length) return;
    auto title = Utf8(std::wstring_view(caption, static_cast<size_t>(length)));
    auto application = ApplicationName(candidate.process.get());
    const auto id = NextId();
    if (!id || title.empty() || !candidate.IsLive()) return;
    entries.push_back({*id, std::move(title), std::move(application)});
    windows_.emplace(*id, std::move(candidate));
  }

  std::optional<int> NextId() {
    if (next_id_ == (std::numeric_limits<int>::max)()) return std::nullopt;
    return next_id_++;
  }

  void ClearSelection() {
    targets_.clear();
    root_.reset();
    selected_.reset();
  }

  bool InSelectedWindow(Element* element, HWND* native = nullptr) const {
    int process_id = 0;
    UIA_HWND handle = nullptr;
    BOOL offscreen = TRUE;
    BOOL password = TRUE;
    if (FAILED(element->get_CurrentProcessId(&process_id)) ||
        static_cast<DWORD>(process_id) != selected_->process_id ||
        FAILED(element->get_CurrentNativeWindowHandle(&handle))) {
      return false;
    }
    const auto window = static_cast<HWND>(handle);
    if (window) {
      DWORD native_process = 0;
      if (!GetWindowThreadProcessId(window, &native_process) ||
          native_process != selected_->process_id ||
          GetAncestor(window, GA_ROOT) != selected_->window ||
          !IsWindowVisible(window) || HasNativePasswordStyle(window)) {
        return false;
      }
    }
    if (FAILED(element->get_CurrentIsOffscreen(&offscreen)) || offscreen ||
        FAILED(element->get_CurrentIsPassword(&password)) || password) {
      return false;
    }
    if (native) *native = window;
    return true;
  }

  ComPtr<Element> ResolveRoot() const {
    if (!selected_ || !selected_->IsLive()) return {};
    auto root = GetInterface<Element>(
        [&](Element** out) { return automation_->ElementFromHandle(selected_->window, out); });
    HWND native = nullptr;
    if (!root || !InSelectedWindow(root.get(), &native) || native != selected_->window) {
      return {};
    }
    return root;
  }

  bool SameElement(Element* one, Element* other) const {
    BOOL equal = FALSE;
    return SUCCEEDED(automation_->CompareElements(one, other, &equal)) && equal;
  }

  ComPtr<Element> CurrentRoot() {
    auto root = ResolveRoot();
    if (root && root_ && SameElement(root.get(), root_.get())) return root;
    ClearSelection();
    return {};
  }

  static bool VisibleBounds(Element* element, RECT& bounds) {
    return SUCCEEDED(element->get_CurrentBoundingRectangle(&bounds)) &&
           !IsRectEmpty(&bounds) && MonitorFromRect(&bounds, MONITOR_DEFAULTTONULL);
  }

  static bool WithinBounds(Element* element, const RECT& root_bounds) {
    RECT bounds{}, intersection{};
    return VisibleBounds(element, bounds) &&
           IntersectRect(&intersection, &bounds, &root_bounds) &&
           MonitorFromRect(&intersection, MONITOR_DEFAULTTONULL);
  }

  void VisitChildren(Element* parent, int depth, SnapshotWalk& walk) {
    if (depth >= kDepthLimit || !walk.CanVisit()) return;
    auto child = GetInterface<Element>(
        [&](Element** out) { return walker_->GetFirstChildElement(parent, out); });
    while (child && walk.CanVisit()) {
      ++walk.visited;
      if (InSelectedWindow(child.get())) {
        Describe(child.get(), depth, walk);
        VisitChildren(child.get(), depth + 1, walk);
      }
      if (!walk.CanVisit()) break;
      child = GetInterface<Element>(
          [&](Element** out) { return walker_->GetNextSiblingElement(child.get(), out); });
    }
  }

  void Describe(Element* element, int depth, SnapshotWalk& walk) {
    BOOL control = FALSE;
    BOOL enabled = FALSE;
    CONTROLTYPEID type = 0;
    if (FAILED(element->get_CurrentIsControlElement(&control)) || !control ||
        FAILED(element->get_CurrentControlType(&type)) ||
        FAILED(element->get_CurrentIsEnabled(&enabled)) ||
        !WithinBounds(element, walk.bounds)) {
      return;
    }
    const auto click = enabled ? GetClickPattern(element, type) : ClickPattern::None;
    const bool edit = enabled && HasPattern(element, UIA_IsValuePatternAvailablePropertyId) &&
                      static_cast<bool>(WritableValue(element));
    auto name = ReadName(element, type, edit);
    const auto id = NextId();
    if (!name || !id) return;
    walk.elements.push_back({*id, depth, *name, Role(type), click != ClickPattern::None, edit});
    if (click != ClickPattern::None || edit) {
      element->AddRef();
      walk.targets.emplace(*id, Target{ComPtr<Element>(element), type, std::move(*name), click, edit});
    }
  }

  bool IsDescendant(Element* element, Element* root, Clock::time_point deadline) const {
    ComPtr<Element> parent;
    for (int depth = 0; element && depth <= kDepthLimit && Clock::now() < deadline; ++depth) {
      if (!InSelectedWindow(element)) return false;
      if (SameElement(element, root)) return depth > 0;
      parent = GetInterface<Element>(
          [&](Element** out) { return walker_->GetParentElement(element, out); });
      element = parent.get();
    }
    return false;
  }

  const Target* ActionTarget(int id) {
    const auto it = targets_.find(id);
    if (it == targets_.end()) return nullptr;
    const auto deadline = Clock::now() + kTargetCheckDuration;
    const auto root = CurrentRoot();
    if (!root) return nullptr;
    const Target& target = it->second;
    Element* element = target.element.get();
    RECT bounds{};
    BOOL enabled = FALSE;
    BOOL control = FALSE;
    CONTROLTYPEID type = 0;
    if (!IsWindowEnabled(selected_->window) ||
        !IsDescendant(element, root.get(), deadline) ||
        !VisibleBounds(root.get(), bounds) || !WithinBounds(element, bounds) ||
        FAILED(element->get_CurrentIsEnabled(&enabled)) || !enabled ||
        FAILED(element->get_CurrentIsControlElement(&control)) || !control ||
        FAILED(element->get_CurrentControlType(&type)) || type != target.type) {
      return nullptr;
    }
    const auto name = ReadName(element, type, target.edit);
    if (!name || *name != target.name || Clock::now() >= deadline || !selected_->IsLive()) {
      return nullptr;
    }
    return &target;
  }

  template <typename Pattern, typename Action>
  bool ClickWith(int target_id, Element* element, PATTERNID pattern_id, Action action) {
    const auto pattern = GetPattern<Pattern>(element, pattern_id);
    return pattern && ActionTarget(target_id) && SUCCEEDED((pattern.get()->*action)());
  }

  bool SelectLegacyItem(int id, Element* element) {
    const auto pattern = SelectableLegacy(element);
    return pattern && ActionTarget(id) &&
           SUCCEEDED(pattern->Select(SELFLAG_TAKESELECTION));
  }

  bool SelectItem(int id, const Target& target) {
    auto* element = target.element.get();
    const auto pattern = GetPattern<IUIAutomationSelectionItemPattern>(
        element, UIA_SelectionItemPatternId);
    if (pattern) {
      if (!ActionTarget(id)) return false;
      const auto result = pattern->Select();
      if (SUCCEEDED(result)) return true;
      if (result != E_NOTIMPL && result != static_cast<HRESULT>(UIA_E_NOTSUPPORTED)) {
        return false;
      }
    }
    return IsSelectionControl(target.type) && SelectLegacyItem(id, element);
  }

  int next_id_ = 1;
  ComPtr<IUIAutomation2> automation_;
  ComPtr<IUIAutomationTreeWalker> walker_;
  std::unordered_map<int, WindowIdentity> windows_;
  std::optional<WindowIdentity> selected_;
  ComPtr<Element> root_;
  std::unordered_map<int, Target> targets_;
};

}  // namespace

int main() {
  // Preserve protocol byte counts across Windows stdin/stdout.
  if (_setmode(_fileno(stdin), _O_BINARY) < 0 ||
      _setmode(_fileno(stdout), _O_BINARY) < 0) {
    return 1;
  }
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  const ComApartment apartment;
  WindowsDesktopControl control(apartment.ready());
  return ox::RunDesktopControl(control);
}
