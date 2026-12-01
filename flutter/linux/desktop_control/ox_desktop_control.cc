#include "ox_desktop_control.h"

#include <atspi/atspi.h>
#include <gio/gio.h>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <limits>
#include <map>
#include <memory>
#include <set>
#include <string_view>
#include <utility>

namespace {

using Clock = std::chrono::steady_clock;
using Variant = std::unique_ptr<GVariant, decltype(&g_variant_unref)>;
using Connection = std::unique_ptr<GDBusConnection, decltype(&g_object_unref)>;

constexpr auto kRequestTimeout = std::chrono::milliseconds(2500);
constexpr auto kCallTimeout = std::chrono::milliseconds(400);
constexpr std::size_t kMaxElements = 256;
constexpr std::size_t kMaxWindows = 128;
constexpr std::size_t kMaxCandidates = 2048;
constexpr std::size_t kMaxNameBytes = 512;
constexpr int kMaxDepth = 24;

struct Object {
  std::string owner;
  std::string path;

  bool operator==(const Object& other) const {
    return owner == other.owner && path == other.path;
  }

  bool operator!=(const Object& other) const { return !(*this == other); }
};

struct Window {
  Object object;
  guint32 pid;
};

struct Element {
  Object object;
  AtspiRole role;
  bool click;
  bool edit;
};

struct Interfaces {
  bool action = false;
  bool editable_text = false;
};

bool HasState(std::uint64_t states, AtspiStateType state) {
  return (states & (std::uint64_t{1} << state)) != 0;
}

bool IsShowing(std::uint64_t states) {
  return HasState(states, ATSPI_STATE_SHOWING) &&
         HasState(states, ATSPI_STATE_VISIBLE) &&
         !HasState(states, ATSPI_STATE_DEFUNCT) &&
         !HasState(states, ATSPI_STATE_ICONIFIED);
}

bool IsEnabled(std::uint64_t states) {
  return HasState(states, ATSPI_STATE_ENABLED) &&
         HasState(states, ATSPI_STATE_SENSITIVE);
}

bool IsWindow(AtspiRole role) {
  return role == ATSPI_ROLE_FRAME || role == ATSPI_ROLE_DIALOG ||
         role == ATSPI_ROLE_WINDOW || role == ATSPI_ROLE_ALERT;
}

class LinuxDesktopControl final : public ox::DesktopControl {
 public:
  bool Available() override {
    BeginRequest();
    windows_.clear();
    applications_.reset();
    if (!Connect()) return false;
    applications_ = Children({ATSPI_DBUS_NAME_REGISTRY, ATSPI_DBUS_PATH_ROOT});
    if (!applications_) Release();
    return applications_.has_value();
  }

  std::vector<ox::DesktopWindow> Windows() override {
    std::vector<ox::DesktopWindow> windows;
    if (!applications_) return windows;
    auto applications = std::exchange(applications_, std::nullopt);
    for (const auto& app : *applications) {
      if (windows.size() >= kMaxWindows || Expired()) break;
      if (app.path != ATSPI_DBUS_PATH_ROOT) continue;
      const auto children = Children(app);
      if (!children) continue;
      const guint32 pid = ProcessId(app);
      if (pid == 0) continue;
      std::optional<std::string> application;
      for (const auto& child : *children) {
        if (windows.size() >= kMaxWindows || Expired()) break;
        if (child.owner != app.owner || child.path == app.path ||
            !IsTopLevel(child)) {
          continue;
        }
        const auto title = Name(child);
        if (!title) continue;
        if (!application) application = Name(app).value_or("");
        const int id = NextId();
        if (id == 0) break;
        windows_.emplace(id, Window{child, pid});
        windows.push_back({id, *title, *application});
      }
    }
    return windows;
  }

  bool Select(int id) override {
    BeginRequest();
    selected_.reset();
    elements_.clear();
    const auto found = windows_.find(id);
    if (found == windows_.end()) return false;
    const Window window = found->second;
    windows_.clear();
    if (!IsLiveWindow(window)) return false;
    selected_ = window;
    return true;
  }

  std::optional<std::vector<ox::DesktopElement>> Snapshot() override {
    BeginRequest();
    elements_.clear();
    if (!CheckSelection()) return std::nullopt;
    const Object root = selected_->object;
    std::vector<ox::DesktopElement> items;
    std::set<std::string> visited;
    ReadTree(root, {root.owner, ATSPI_DBUS_PATH_ROOT}, 0, visited, items);
    if (items.empty() || !CheckSelection()) {
      elements_.clear();
      return std::nullopt;
    }
    return items;
  }

  bool Click(int id) override {
    BeginRequest();
    const auto element = elements_.find(id);
    if (element == elements_.end() || !element->second.click) return false;
    const Element target = element->second;
    if (!CheckTarget(target, false) || !GetInterfaces(target.object).action ||
        !HasAction(target.object)) {
      return false;
    }
    return ReadBool(Call(target.object, ATSPI_DBUS_INTERFACE_ACTION, "DoAction",
                         g_variant_new("(i)", 0), "(b)"));
  }

  bool SetText(int id, const std::string& text) override {
    BeginRequest();
    const auto element = elements_.find(id);
    if (element == elements_.end() || !element->second.edit ||
        !g_utf8_validate(text.data(), text.size(), nullptr)) {
      return false;
    }
    const Element target = element->second;
    if (!CheckTarget(target, true) ||
        !GetInterfaces(target.object).editable_text) {
      return false;
    }
    return ReadBool(Call(target.object, ATSPI_DBUS_INTERFACE_EDITABLE_TEXT,
                         "SetTextContents", g_variant_new("(s)", text.c_str()),
                         "(b)"));
  }

  void Release() override {
    selected_.reset();
    elements_.clear();
    windows_.clear();
  }

 private:
  void BeginRequest() { deadline_ = Clock::now() + kRequestTimeout; }

  bool Expired() const { return Clock::now() >= deadline_; }

  int NextId() {
    if (last_id_ == std::numeric_limits<int>::max()) return 0;
    return ++last_id_;
  }

  Variant Invoke(GDBusConnection* connection, const Object& object,
                 const char* interface, const char* method,
                 GVariant* parameters, const char* result_type) const {
    Variant args(parameters ? g_variant_ref_sink(parameters) : nullptr,
                 g_variant_unref);
    const auto remaining = deadline_ - Clock::now();
    if (!connection || remaining <= Clock::duration::zero()) {
      return {nullptr, g_variant_unref};
    }
    const auto timeout = std::min(
        kCallTimeout, std::chrono::ceil<std::chrono::milliseconds>(remaining));
    return {g_dbus_connection_call_sync(
                connection, object.owner.c_str(), object.path.c_str(),
                interface, method, args.get(), G_VARIANT_TYPE(result_type),
                G_DBUS_CALL_FLAGS_NONE, timeout.count(), nullptr, nullptr),
            g_variant_unref};
  }

  Variant Call(const Object& object, const char* interface, const char* method,
               GVariant* parameters, const char* result_type) const {
    return Invoke(bus_.get(), object, interface, method, parameters,
                  result_type);
  }

  bool Connect() {
    if (bus_ && !g_dbus_connection_is_closed(bus_.get())) return true;
    Release();
    bus_.reset();
    const char* address = g_getenv("AT_SPI_BUS_ADDRESS");
    Variant address_reply(nullptr, g_variant_unref);
    if (!address || !*address) {
      Connection session(g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr),
                         g_object_unref);
      address_reply = Invoke(session.get(), {"org.a11y.Bus", "/org/a11y/bus"},
                             "org.a11y.Bus", "GetAddress", nullptr, "(s)");
      if (!address_reply) return false;
      g_variant_get(address_reply.get(), "(&s)", &address);
    }
    bus_.reset(g_dbus_connection_new_for_address_sync(
        address,
        static_cast<GDBusConnectionFlags>(
            G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
            G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
        nullptr, nullptr, nullptr));
    return bus_ != nullptr;
  }

  // The AT-SPI object cache requests the entire application tree. These calls
  // address only the necessary objects and always read live properties.
  Variant Property(const Object& object, const char* interface,
                   const char* name, const GVariantType* type) const {
    const auto reply = Call(object, "org.freedesktop.DBus.Properties", "Get",
                            g_variant_new("(ss)", interface, name), "(v)");
    if (!reply) return {nullptr, g_variant_unref};
    GVariant* value = nullptr;
    g_variant_get(reply.get(), "(v)", &value);
    Variant property(value, g_variant_unref);
    if (!g_variant_is_of_type(property.get(), type)) property.reset();
    return property;
  }

  std::optional<std::vector<Object>> Children(const Object& parent) const {
    const auto reply = Call(parent, ATSPI_DBUS_INTERFACE_ACCESSIBLE,
                            "GetChildren", nullptr, "(a(so))");
    if (!reply) return std::nullopt;
    Variant array(g_variant_get_child_value(reply.get(), 0), g_variant_unref);
    GVariantIter iter;
    g_variant_iter_init(&iter, array.get());
    std::vector<Object> children;
    const char* owner = nullptr;
    const char* path = nullptr;
    for (std::size_t index = 0;
         index < kMaxCandidates &&
         g_variant_iter_next(&iter, "(&s&o)", &owner, &path);
         ++index) {
      if (g_dbus_is_unique_name(owner) &&
          std::string_view(path) != ATSPI_DBUS_PATH_NULL) {
        children.push_back({owner, path});
      }
    }
    return children;
  }

  std::optional<Object> Parent(const Object& object) const {
    const auto value = Property(object, ATSPI_DBUS_INTERFACE_ACCESSIBLE,
                                "Parent", G_VARIANT_TYPE("(so)"));
    if (!value) return std::nullopt;
    const char* owner = nullptr;
    const char* path = nullptr;
    g_variant_get(value.get(), "(&s&o)", &owner, &path);
    return Object{owner, path};
  }

  std::optional<std::string> Name(const Object& object) const {
    const auto value = Property(object, ATSPI_DBUS_INTERFACE_ACCESSIBLE, "Name",
                                G_VARIANT_TYPE_STRING);
    if (!value) return std::nullopt;
    gsize length = 0;
    const char* name = g_variant_get_string(value.get(), &length);
    const char* end = name + length;
    if (length > kMaxNameBytes) {
      end = g_utf8_find_prev_char(name, name + kMaxNameBytes + 1);
    }
    return std::string(name, end);
  }

  AtspiRole Role(const Object& object) const {
    const auto value = Call(object, ATSPI_DBUS_INTERFACE_ACCESSIBLE, "GetRole",
                            nullptr, "(u)");
    guint32 role = ATSPI_ROLE_INVALID;
    if (value) g_variant_get(value.get(), "(u)", &role);
    return role < ATSPI_ROLE_LAST_DEFINED ? static_cast<AtspiRole>(role)
                                          : ATSPI_ROLE_UNKNOWN;
  }

  std::uint64_t States(const Object& object) const {
    const auto value = Call(object, ATSPI_DBUS_INTERFACE_ACCESSIBLE, "GetState",
                            nullptr, "(au)");
    if (!value) return 0;
    Variant array(g_variant_get_child_value(value.get(), 0), g_variant_unref);
    gsize count = 0;
    const auto* words = static_cast<const guint32*>(
        g_variant_get_fixed_array(array.get(), &count, sizeof(guint32)));
    // The wire format uses two 32-bit state bitsets in low-to-high order.
    if (count != 2) return 0;
    return (std::uint64_t{words[1]} << 32) | words[0];
  }

  guint32 ProcessId(const Object& object) const {
    const auto value =
        Call({"org.freedesktop.DBus", "/org/freedesktop/DBus"},
             "org.freedesktop.DBus", "GetConnectionUnixProcessID",
             g_variant_new("(s)", object.owner.c_str()), "(u)");
    guint32 pid = 0;
    if (value) g_variant_get(value.get(), "(u)", &pid);
    return pid;
  }

  bool IsTopLevel(const Object& object) const {
    return Parent(object) == Object{object.owner, ATSPI_DBUS_PATH_ROOT} &&
           IsWindow(Role(object)) && IsShowing(States(object));
  }

  bool IsLiveWindow(const Window& window) const {
    return ProcessId(window.object) == window.pid && IsTopLevel(window.object);
  }

  bool CheckSelection() {
    if (selected_ && IsLiveWindow(*selected_)) return true;
    selected_.reset();
    elements_.clear();
    return false;
  }

  bool HasAction(const Object& object) const {
    const auto value = Property(object, ATSPI_DBUS_INTERFACE_ACTION, "NActions",
                                G_VARIANT_TYPE_INT32);
    return value && g_variant_get_int32(value.get()) > 0;
  }

  Interfaces GetInterfaces(const Object& object) const {
    Interfaces result;
    const auto value = Call(object, ATSPI_DBUS_INTERFACE_ACCESSIBLE,
                            "GetInterfaces", nullptr, "(as)");
    if (!value) return result;
    Variant array(g_variant_get_child_value(value.get(), 0), g_variant_unref);
    GVariantIter iter;
    g_variant_iter_init(&iter, array.get());
    const char* name = nullptr;
    while (g_variant_iter_next(&iter, "&s", &name)) {
      const std::string_view interface(name);
      result.action |= interface == ATSPI_DBUS_INTERFACE_ACTION;
      result.editable_text |= interface == ATSPI_DBUS_INTERFACE_EDITABLE_TEXT;
    }
    return result;
  }

  static bool ReadBool(const Variant& value) {
    gboolean result = false;
    if (value) g_variant_get(value.get(), "(b)", &result);
    return result;
  }

  void ReadTree(const Object& object, const Object& parent, int depth,
                std::set<std::string>& visited,
                std::vector<ox::DesktopElement>& items) {
    if (depth >= kMaxDepth || items.size() >= kMaxElements ||
        visited.size() >= kMaxCandidates || Expired() ||
        object.owner != parent.owner || !visited.insert(object.path).second ||
        Parent(object) != parent) {
      return;
    }
    const auto states = States(object);
    if (!IsShowing(states)) return;
    const auto role = Role(object);
    if (role == ATSPI_ROLE_INVALID || role == ATSPI_ROLE_PASSWORD_TEXT ||
        (depth != 0 && IsWindow(role))) {
      return;
    }
    const auto name = Name(object);
    if (!name) return;
    const int id = NextId();
    if (id == 0) return;
    const bool enabled = depth != 0 && IsEnabled(states);
    const auto interfaces = enabled ? GetInterfaces(object) : Interfaces{};
    const bool click = interfaces.action && HasAction(object);
    const bool edit = interfaces.editable_text &&
                      HasState(states, ATSPI_STATE_EDITABLE) &&
                      !HasState(states, ATSPI_STATE_READ_ONLY);
    const std::unique_ptr<char, decltype(&g_free)> role_name(
        atspi_role_get_name(role), g_free);
    elements_.emplace(id, Element{object, role, click, edit});
    items.push_back(
        {id, depth, *name, role_name ? role_name.get() : "", click, edit});
    const auto children = Children(object);
    if (!children) return;
    for (const auto& child : *children) {
      if (items.size() >= kMaxElements || visited.size() >= kMaxCandidates ||
          Expired()) {
        break;
      }
      ReadTree(child, object, depth + 1, visited, items);
    }
  }

  bool CheckTarget(const Element& target, bool edit) {
    if (!CheckSelection()) return false;
    const Object& root = selected_->object;
    Object current = target.object;
    std::vector<Object> lineage;
    while (current != root) {
      if (lineage.size() >= kMaxDepth - 1 || current.owner != root.owner ||
          current.path == ATSPI_DBUS_PATH_ROOT) {
        return false;
      }
      const auto parent = Parent(current);
      if (!parent) return false;
      lineage.push_back(std::move(current));
      current = *parent;
    }
    if (lineage.empty()) return false;
    for (auto node = lineage.rbegin(); node != lineage.rend(); ++node) {
      const auto role = Role(*node);
      const auto states = States(*node);
      if (!IsShowing(states) || role == ATSPI_ROLE_INVALID ||
          role == ATSPI_ROLE_PASSWORD_TEXT || IsWindow(role)) {
        return false;
      }
      if (*node == target.object &&
          (role != target.role || !IsEnabled(states) ||
           (edit && (!HasState(states, ATSPI_STATE_EDITABLE) ||
                     HasState(states, ATSPI_STATE_READ_ONLY))))) {
        return false;
      }
    }
    return true;
  }

  Connection bus_{nullptr, g_object_unref};
  Clock::time_point deadline_;
  std::optional<std::vector<Object>> applications_;
  std::map<int, Window> windows_;
  std::optional<Window> selected_;
  std::map<int, Element> elements_;
  int last_id_ = 0;
};

}  // namespace

int main() {
  LinuxDesktopControl control;
  return ox::RunDesktopControl(control);
}
