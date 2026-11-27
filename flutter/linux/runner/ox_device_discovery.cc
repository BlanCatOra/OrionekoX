#include "ox_device_discovery.h"

#include <gio/gio.h>

#include <algorithm>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <tuple>
#include <vector>

namespace {
constexpr char kAvahi[] = "org.freedesktop.Avahi";
constexpr char kServer[] = "org.freedesktop.Avahi.Server";
constexpr char kBrowser[] = "org.freedesktop.Avahi.ServiceBrowser";
constexpr char kResolver[] = "org.freedesktop.Avahi.ServiceResolver";
constexpr char kBus[] = "org.freedesktop.DBus";
constexpr char kBusPath[] = "/org/freedesktop/DBus";
constexpr char kType[] = "_ox-harness._tcp";
constexpr guint32 kMulticast = 2;
constexpr guint32 kNoTxt = 4;
constexpr int kWindowMs = 4000;

struct Host {
  std::string name, address;
  guint16 port;
};

using ServiceKey = std::tuple<std::string, int, int>;  // instance, interface, protocol
struct Service {
  std::string resolver, address;
  guint16 port = 0;
};

class Scan {
 public:
  explicit Scan(GCancellable* cancellable)
      : cancel(cancellable), until(g_get_monotonic_time() + kWindowMs * 1000) {}

  // This connection belongs to one scan. Closing it releases every browser and resolver in Avahi.
  std::vector<Host> run(GError** error) {
    g_autofree char* address = g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SYSTEM, cancel, nullptr);
    if (address) {
      bus = g_dbus_connection_new_for_address_sync(address,
          static_cast<GDBusConnectionFlags>(G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
                                             G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
          nullptr, cancel, nullptr);
    }
    if (!bus) return unavailable(error);
    g_autoptr(GVariant) owner_reply = call(kBus, kBusPath, kBus, "GetNameOwner",
        g_variant_new("(s)", kAvahi), G_VARIANT_TYPE("(s)"));
    if (!owner_reply) return unavailable(error);
    const char* unique_name;
    g_variant_get(owner_reply, "(&s)", &unique_name);
    owner = unique_name;
    subscribe(kBus, kBus, "NameOwnerChanged", kBusPath, kAvahi);
    // Subscribe before creating objects. Cached results can precede their creation reply.
    subscribe(owner.c_str(), kBrowser, nullptr, nullptr, nullptr);
    subscribe(owner.c_str(), kResolver, nullptr, nullptr, nullptr);
    g_autoptr(GError) create_error = nullptr;
    g_autoptr(GVariant) created = call(owner.c_str(), "/", kServer, "ServiceBrowserNew",
        g_variant_new("(iissu)", -1, -1, kType, "local", kMulticast), G_VARIANT_TYPE("(o)"),
        &create_error);
    if (!created) {
      if (g_error_matches(create_error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
          g_dbus_connection_is_closed(bus)) return unavailable(error);
      g_propagate_error(error, g_steal_pointer(&create_error));
      return {};
    }
    const char* path;
    g_variant_get(created, "(&o)", &path);
    browser = path;

    GMainContext* context = g_main_context_get_thread_default();
    loop = g_main_loop_new(context, FALSE);
    g_autoptr(GSource) deadline = g_timeout_source_new(remaining_ms());
    g_source_set_callback(deadline, [](gpointer data) -> gboolean {
      g_main_loop_quit(static_cast<GMainLoop*>(data));
      return G_SOURCE_REMOVE;
    }, loop, nullptr);
    g_source_attach(deadline, context);
    g_autoptr(GSource) cancelled = g_cancellable_source_new(cancel);
    g_source_set_callback(cancelled, G_SOURCE_FUNC(on_cancelled), loop, nullptr);
    g_source_attach(cancelled, context);
    g_main_loop_run(loop);
    g_source_destroy(cancelled);
    g_source_destroy(deadline);
    if (service_lost || g_dbus_connection_is_closed(bus)) return unavailable(error);
    if (browser_failed) g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED, "Browser failed");

    std::vector<Host> result;
    std::set<std::pair<std::string, int>> instances, endpoints;
    for (const auto& item : services) {
      const auto& service = item.second;
      if (service.address.empty()) continue;
      const auto& name = std::get<0>(item.first);
      // On a dual-stack interface the sorted protocol order prefers a resolved IPv4 address.
      if (instances.emplace(name, std::get<1>(item.first)).second &&
          endpoints.emplace(service.address, service.port).second) {
        result.push_back({name, service.address, service.port});
      }
    }
    return result;
  }

  ~Scan() {
    if (bus) {
      for (auto id : subscriptions) g_dbus_connection_signal_unsubscribe(bus, id);
      g_dbus_connection_close(bus, nullptr, nullptr, nullptr);
      g_object_unref(bus);
    }
    if (loop) g_main_loop_unref(loop);
  }

 private:
  GCancellable* cancel;
  const gint64 until;
  GDBusConnection* bus = nullptr;
  GMainLoop* loop = nullptr;
  std::string owner, browser;
  std::vector<guint> subscriptions;
  std::map<ServiceKey, Service> services;
  bool service_lost = false, browser_failed = false;

  int remaining_ms() const {
    return static_cast<int>(std::max<gint64>(1, (until - g_get_monotonic_time()) / 1000));
  }
  static std::vector<Host> unavailable(GError** error) {
    g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_NOT_CONNECTED, "Avahi unavailable");
    return {};
  }
  static gboolean on_cancelled(GCancellable*, gpointer loop) {
    g_main_loop_quit(static_cast<GMainLoop*>(loop));
    return G_SOURCE_REMOVE;
  }
  GVariant* call(const char* destination, const char* path, const char* iface,
                 const char* method, GVariant* args, const GVariantType* reply,
                 GError** error = nullptr) {
    return g_dbus_connection_call_sync(bus, destination, path, iface, method, args, reply,
        G_DBUS_CALL_FLAGS_NO_AUTO_START, remaining_ms(), cancel, error);
  }
  void subscribe(const char* sender, const char* iface, const char* signal,
                 const char* path, const char* first_arg) {
    subscriptions.push_back(g_dbus_connection_signal_subscribe(bus, sender, iface, signal,
        path, first_arg, G_DBUS_SIGNAL_FLAGS_NONE,
        [](GDBusConnection*, const char*, const char* path, const char* iface,
           const char* signal, GVariant* args, gpointer data) {
          static_cast<Scan*>(data)->notify(path, iface, signal, args);
        }, this, nullptr));
  }
  void notify(const char* path, const char* iface, const char* signal, GVariant* args) {
    if (g_str_equal(iface, kBus)) {
      const char *name, *old, *current;
      g_variant_get(args, "(&s&s&s)", &name, &old, &current);
      if (owner == old && owner != current) {
        service_lost = true;
        g_main_loop_quit(loop);
      }
    } else if (g_str_equal(iface, kBrowser) && browser == path) {
      if (g_str_equal(signal, "Failure")) {
        browser_failed = true;
        g_main_loop_quit(loop);
      } else if (g_str_equal(signal, "ItemNew") || g_str_equal(signal, "ItemRemove")) {
        browse(signal, args);
      }
    } else if (g_str_equal(iface, kResolver)) {
      resolve(path, signal, args);
    }
  }
  void browse(const char* signal, GVariant* args) {
    int index, protocol;
    const char *name, *type, *domain;
    guint32 flags;
    g_variant_get(args, "(ii&s&s&su)", &index, &protocol, &name, &type, &domain, &flags);
    if (!*name || g_ascii_strcasecmp(type, kType) || g_ascii_strcasecmp(domain, "local")) return;
    const ServiceKey key(name, index, protocol);
    auto existing = services.find(key);
    if (g_str_equal(signal, "ItemRemove")) {
      if (existing != services.end()) {
        g_dbus_connection_call(bus, owner.c_str(), existing->second.resolver.c_str(), kResolver,
            "Free", nullptr, nullptr, G_DBUS_CALL_FLAGS_NO_AUTO_START, remaining_ms(),
            cancel, nullptr, nullptr);
        services.erase(existing);
      }
      return;
    }
    if (existing != services.end() || g_cancellable_is_cancelled(cancel) ||
        g_get_monotonic_time() >= until) return;
    g_autoptr(GVariant) created = call(owner.c_str(), "/", kServer, "ServiceResolverNew",
        g_variant_new("(iisssiu)", index, protocol, name, type, domain, protocol,
                      kMulticast | kNoTxt), G_VARIANT_TYPE("(o)"));
    if (!created) return;
    const char* path;
    g_variant_get(created, "(&o)", &path);
    services[key].resolver = path;
  }
  void resolve(const char* path, const char* signal, GVariant* args) {
    auto item = std::find_if(services.begin(), services.end(),
        [path](const auto& entry) { return entry.second.resolver == path; });
    if (item == services.end()) return;
    auto& service = item->second;
    if (g_str_equal(signal, "Failure")) {
      service.address.clear();
      return;
    }
    if (!g_str_equal(signal, "Found")) return;
    gint index;
    const char* address;
    guint16 port;
    g_variant_get_child(args, 0, "i", &index);
    g_variant_get_child(args, 7, "&s", &address);
    g_variant_get_child(args, 8, "q", &port);
    g_autoptr(GInetAddress) ip = g_inet_address_new_from_string(address);
    service.address.clear();
    if (!ip || !port || g_inet_address_get_is_any(ip) || g_inet_address_get_is_loopback(ip) ||
        g_inet_address_get_is_multicast(ip)) return;
    g_autofree char* numeric = g_inet_address_to_string(ip);
    if (g_inet_address_get_family(ip) == G_SOCKET_FAMILY_IPV6 && g_inet_address_get_is_link_local(ip)) {
      if (index <= 0) return;
      service.address = std::string(numeric) + "%" + std::to_string(index);
    } else {
      service.address = numeric;
    }
    service.port = port;
  }
};

void discover(GTask* task, gpointer, gpointer, GCancellable* cancellable) {
  g_autoptr(GMainContext) context = g_main_context_new();
  g_main_context_push_thread_default(context);
  g_autoptr(GError) error = nullptr;
  std::vector<Host> hosts;
  {
    Scan scan(cancellable);
    hosts = scan.run(&error);
  }
  g_main_context_pop_thread_default(context);
  if (error) {
    g_task_return_error(task, g_steal_pointer(&error));
  } else {
    g_task_return_pointer(task, new std::vector<Host>(std::move(hosts)),
        [](gpointer value) { delete static_cast<std::vector<Host>*>(value); });
  }
}

void complete(GObject*, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) method = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  std::unique_ptr<std::vector<Host>> hosts(static_cast<std::vector<Host>*>(
      g_task_propagate_pointer(G_TASK(result), &error)));
  if (error && !g_error_matches(error, G_IO_ERROR, G_IO_ERROR_CANCELLED)) {
    const char* code = g_error_matches(error, G_IO_ERROR, G_IO_ERROR_NOT_CONNECTED)
        ? "AVAHI_UNAVAILABLE" : "DISCOVERY_FAILED";
    fl_method_call_respond_error(method, code, nullptr, nullptr, nullptr);
    return;
  }
  g_autoptr(FlValue) list = fl_value_new_list();
  if (hosts) {
    for (const auto& host : *hosts) {
      FlValue* entry = fl_value_new_map();
      fl_value_set_string_take(entry, "name", fl_value_new_string(host.name.c_str()));
      fl_value_set_string_take(entry, "host", fl_value_new_string(host.address.c_str()));
      fl_value_set_string_take(entry, "port", fl_value_new_int(host.port));
      fl_value_append_take(list, entry);
    }
  }
  fl_method_call_respond_success(method, list, nullptr);
}

struct Channel {
  GCancellable* active = nullptr;
  gint64 id = 0;
  void cancel() {
    if (active) g_cancellable_cancel(active);
    g_clear_object(&active);
  }
  ~Channel() { cancel(); }
};

void handle(FlMethodChannel*, FlMethodCall* method, gpointer data) {
  auto* channel = static_cast<Channel*>(data);
  const char* name = fl_method_call_get_name(method);
  if (g_str_equal(name, "isSupported")) {
    g_autoptr(FlValue) available = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method, available, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(method);
  FlValue* id = args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
      ? fl_value_lookup_string(args, "scanId") : nullptr;
  gint64 request = id && fl_value_get_type(id) == FL_VALUE_TYPE_INT ? fl_value_get_int(id) : 0;
  if (g_str_equal(name, "discover")) {
    channel->cancel();
    channel->id = request;
    channel->active = g_cancellable_new();
    g_autoptr(GTask) task = g_task_new(nullptr, channel->active, complete, g_object_ref(method));
    g_task_run_in_thread(task, discover);
  } else if (g_str_equal(name, "cancel")) {
    if (channel->id == request) channel->cancel();
    fl_method_call_respond_success(method, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(method, nullptr);
  }
}
}  // namespace

void ox_register_device_discovery(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel =
      fl_method_channel_new(messenger, "orionekox/discovery", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, handle, new Channel(),
      [](gpointer data) { delete static_cast<Channel*>(data); });
}
