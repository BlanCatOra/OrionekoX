#include "ox_secret_key.h"

#include <openssl/crypto.h>
#include <openssl/rand.h>

#include <mutex>

namespace ox {
namespace {

const SecretSchema kSchema = [] {
  SecretSchema schema{};
  schema.name = "io.github.blancatora.orionekox.Vault";
  schema.attributes[0] = {"purpose", SECRET_SCHEMA_ATTRIBUTE_STRING};
  return schema;
}();

constexpr const char* kCreationName =
    "io.github.blancatora.orionekox.VaultInit";
constexpr const char* kBus = "org.freedesktop.DBus";
constexpr const char* kBusPath = "/org/freedesktop/DBus";
constexpr int kKeyBytes = 32;
// org.freedesktop.DBus.RequestName 的返回值。
constexpr guint32 kPrimaryOwner = 1;
constexpr guint32 kNameExists = 3;
std::mutex creation_mutex;

std::nullptr_t Locked(VaultError& error) {
  return error.Set("KEYRING_LOCKED", "系统钥匙环已锁定，请解锁后重试。");
}

std::nullptr_t Unavailable(VaultError& error, const GError* cause = nullptr) {
  if (g_error_matches(cause, SECRET_ERROR, SECRET_ERROR_IS_LOCKED))
    return Locked(error);
  return error.Set("KEYRING_UNAVAILABLE",
                   "无法访问系统钥匙环，请启动 Secret Service 后重试。");
}

SecretService* OpenService(VaultError& error) {
  g_autoptr(GError) cause = nullptr;
  auto* service =
      secret_service_open_sync(SECRET_TYPE_SERVICE, nullptr,
                               SECRET_SERVICE_OPEN_SESSION, nullptr, &cause);
  return service ? service : Unavailable(error, cause);
}

// Secret Service 的 session 集合会在注销时清空，即使用户将它设为默认集合。
void CheckPersistentLocation(SecretService* service, GDBusProxy* location,
                             VaultError& error) {
  g_autoptr(GError) cause = nullptr;
  g_autoptr(SecretCollection) session =
      secret_collection_for_alias_sync(service, SECRET_COLLECTION_SESSION,
                                       SECRET_COLLECTION_NONE, nullptr, &cause);
  if (cause) {
    Unavailable(error, cause);
    return;
  }
  if (!session) return;

  auto* proxy = G_DBUS_PROXY(session);
  const char* path = g_dbus_proxy_get_object_path(location);
  bool temporary = g_str_equal(path, g_dbus_proxy_get_object_path(proxy));
  if (!temporary && SECRET_IS_ITEM(location)) {
    g_autoptr(GVariant) items =
        g_dbus_proxy_get_cached_property(proxy, "Items");
    if (!items) {
      Unavailable(error);
      return;
    }
    GVariantIter iter;
    g_variant_iter_init(&iter, items);
    const char* member;
    while (g_variant_iter_loop(&iter, "&o", &member)) {
      if (g_str_equal(member, path)) {
        temporary = true;
        break;
      }
    }
  }
  if (temporary) {
    error.Set("KEYRING_VOLATILE",
              "当前钥匙环会在注销时清空，请选择持久化集合后重试。");
  }
}

SecretCollection* DefaultCollection(SecretService* service, VaultError& error) {
  g_autoptr(GError) cause = nullptr;
  g_autoptr(SecretCollection) collection =
      secret_collection_for_alias_sync(service, SECRET_COLLECTION_DEFAULT,
                                       SECRET_COLLECTION_NONE, nullptr, &cause);
  if (cause) return Unavailable(error, cause);
  if (!collection)
    return error.Set("KEYRING_NO_DEFAULT",
                     "请在系统钥匙环中设置默认集合后重试。");
  CheckPersistentLocation(service, G_DBUS_PROXY(collection), error);
  if (error.code) return nullptr;
  if (secret_collection_get_locked(collection)) return Locked(error);
  return g_steal_pointer(&collection);
}

// 搜索包括已锁定的匹配项。锁定、重复和损坏的密钥都需要由用户处理。
SecretValue* FindKey(SecretService* service, GHashTable* attributes,
                     VaultError& error) {
  g_autoptr(GError) cause = nullptr;
  GList* items = secret_service_search_sync(service, &kSchema, attributes,
                                            SECRET_SEARCH_ALL, nullptr, &cause);
  if (cause) return Unavailable(error, cause);
  if (!items) return nullptr;
  const bool multiple = items->next != nullptr;
  g_autoptr(SecretItem) item = SECRET_ITEM(g_object_ref(items->data));
  g_list_free_full(items, g_object_unref);
  if (multiple)
    return error.Set("KEYRING_AMBIGUOUS",
                     "系统钥匙环中存在多个 OrionekoX 主密钥，请检查钥匙环。");
  if (secret_item_get_locked(item)) return Locked(error);
  CheckPersistentLocation(service, G_DBUS_PROXY(item), error);
  if (error.code) return nullptr;
  if (!secret_item_load_secret_sync(item, nullptr, &cause))
    return Unavailable(error, cause);
  g_autoptr(SecretValue) value = secret_item_get_secret(item);
  if (!value) return Unavailable(error);
  gsize length = 0;
  secret_value_get(value, &length);
  if (length != kKeyBytes)
    return error.Set("KEYRING_INVALID_KEY",
                     "系统钥匙环中的 OrionekoX 主密钥格式有误。");
  return g_steal_pointer(&value);
}

// 同一 Secret Service 总线上的进程共享创建权，连接关闭时总线释放名称。
class CreationLease {
 public:
  explicit CreationLease(SecretService* service)
      : local_(creation_mutex),
        bus_(g_dbus_proxy_get_connection(G_DBUS_PROXY(service))) {}

  void Acquire(VaultError& error) {
    const gint64 deadline = g_get_monotonic_time() + 5 * G_TIME_SPAN_SECOND;
    do {
      g_autoptr(GError) cause = nullptr;
      g_autoptr(GVariant) result = g_dbus_connection_call_sync(
          bus_, kBus, kBusPath, kBus, "RequestName",
          g_variant_new(
              "(su)", kCreationName,
              static_cast<guint32>(G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE)),
          G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &cause);
      if (!result) {
        Unavailable(error, cause);
        return;
      }
      guint32 code = 0;
      g_variant_get(result, "(u)", &code);
      if (code == kPrimaryOwner) {
        held_ = true;
        return;
      }
      if (code != kNameExists) {
        Unavailable(error);
        return;
      }
      g_usleep(20 * G_TIME_SPAN_MILLISECOND);
    } while (g_get_monotonic_time() < deadline);
    error.Set("KEYRING_BUSY",
              "另一个 OrionekoX 进程正在初始化钥匙环，请重试。");
  }

  ~CreationLease() {
    if (!held_) return;
    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
        bus_, kBus, kBusPath, kBus, "ReleaseName",
        g_variant_new("(s)", kCreationName), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  }

 private:
  std::unique_lock<std::mutex> local_;
  GDBusConnection* bus_;
  bool held_ = false;
};

}  // namespace

SecretValue* LoadKey(bool create, VaultError& error) {
  g_autoptr(SecretService) service = OpenService(error);
  if (!service) return nullptr;
  g_autoptr(GHashTable) attributes = secret_attributes_build(
      &kSchema, "purpose", "credential-master-v1", nullptr);
  g_autoptr(SecretValue) existing = FindKey(service, attributes, error);
  if (existing || error.code) return g_steal_pointer(&existing);
  if (!create) {
    g_autoptr(SecretCollection) available = DefaultCollection(service, error);
    return nullptr;
  }

  CreationLease lease(service);
  lease.Acquire(error);
  if (error.code) return nullptr;
  existing = FindKey(service, attributes, error);
  if (existing || error.code) return g_steal_pointer(&existing);
  g_autoptr(SecretCollection) collection = DefaultCollection(service, error);
  if (!collection) return nullptr;
  unsigned char bytes[kKeyBytes];
  if (RAND_priv_bytes(bytes, sizeof(bytes)) != 1) {
    OPENSSL_cleanse(bytes, sizeof(bytes));
    return error.Set("RANDOM_UNAVAILABLE", "无法生成凭据密钥，请重试。");
  }
  g_autoptr(SecretValue) generated =
      secret_value_new(reinterpret_cast<const char*>(bytes), sizeof(bytes),
                       "application/octet-stream");
  OPENSSL_cleanse(bytes, sizeof(bytes));
  g_autoptr(GError) cause = nullptr;
  g_autoptr(SecretItem) item = secret_item_create_sync(
      collection, &kSchema, attributes, "OrionekoX 凭据主密钥", generated,
      SECRET_ITEM_CREATE_NONE, nullptr, &cause);
  if (!item) return Unavailable(error, cause);
  // 确认可以读回后，再用新密钥加密凭据。
  existing = FindKey(service, attributes, error);
  if (error.code) return nullptr;
  gsize saved_size = 0, generated_size = 0;
  if (!existing || CRYPTO_memcmp(secret_value_get(existing, &saved_size),
                                 secret_value_get(generated, &generated_size),
                                 kKeyBytes) != 0) {
    return error.Set("KEYRING_WRITE_UNCONFIRMED",
                     "钥匙环未确认新密钥，请重试。");
  }
  return g_steal_pointer(&existing);
}

void CheckKeyring(VaultError& error) {
  g_autoptr(SecretValue) key = LoadKey(false, error);
}

}  // namespace ox
