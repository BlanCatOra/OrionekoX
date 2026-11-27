#include "ox_vault_channel.h"

#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>

#include <cstring>
#include <limits>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "ox_secret_key.h"

namespace {

constexpr size_t kIv = 12;
constexpr size_t kTag = 16;
constexpr char kPrefix[] = "ox1:";
using Entries = std::vector<std::pair<std::string, std::string>>;

bool Wrapped(const std::string& value) {
  return value.compare(0, sizeof(kPrefix) - 1, kPrefix) == 0;
}

FlValue* Failure(const char* code, const char* message) {
  FlValue* value = fl_value_new_map();
  fl_value_set_string_take(value, "ok", fl_value_new_bool(false));
  fl_value_set_string_take(value, "code", fl_value_new_string(code));
  fl_value_set_string_take(value, "error", fl_value_new_string(message));
  return value;
}

std::nullptr_t InvalidCiphertext(ox::VaultError& error) {
  return error.Set("INVALID_CIPHERTEXT", "密文损坏或来自其他钥匙环。");
}

std::nullptr_t CipherUnavailable(ox::VaultError& error) {
  return error.Set("CIPHER_UNAVAILABLE", "系统加密服务不可用，请重试。");
}

class CleanBuffer {
 public:
  explicit CleanBuffer(size_t size) : bytes(size) {}
  ~CleanBuffer() { OPENSSL_cleanse(bytes.data(), bytes.size()); }
  std::vector<unsigned char> bytes;
};

using Cipher = std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>;

const unsigned char* KeyBytes(SecretValue* key) {
  gsize length = 0;
  const char* bytes = secret_value_get(key, &length);
  g_assert(bytes && length == 32);
  return reinterpret_cast<const unsigned char*>(bytes);
}

FlValue* StringValue(const unsigned char* data, size_t length) {
  // Flutter Linux 的 FlValue 字符串以 NUL 结尾。含 NUL 的 UTF-8 通过字节传递。
  if (length == 0) return fl_value_new_string("");
  if (std::memchr(data, 0, length) ||
      !g_utf8_validate(reinterpret_cast<const char*>(data), length, nullptr)) {
    return fl_value_new_uint8_list(data, length);
  }
  return fl_value_new_string_sized(reinterpret_cast<const char*>(data), length);
}

FlValue* Decrypt(const std::string& wrapped, SecretValue* key,
                 ox::VaultError& error) {
  if (!key) return InvalidCiphertext(error);
  auto encoded = wrapped.substr(sizeof(kPrefix) - 1);
  gsize length = 0;
  g_autofree guchar* blob = g_base64_decode(encoded.c_str(), &length);
  if (length < kIv + kTag ||
      length > static_cast<size_t>(std::numeric_limits<int>::max())) {
    return InvalidCiphertext(error);
  }
  g_autofree gchar* canonical = g_base64_encode(blob, length);
  if (encoded != canonical) return InvalidCiphertext(error);

  Cipher ctx(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
  if (!ctx || EVP_DecryptInit_ex(ctx.get(), EVP_aes_256_gcm(), nullptr,
                                 KeyBytes(key), blob) != 1)
    return CipherUnavailable(error);
  const int cipher_size = static_cast<int>(length - kIv - kTag);
  CleanBuffer plain(static_cast<size_t>(cipher_size) + EVP_MAX_BLOCK_LENGTH);
  int size = 0, tail = 0;
  if (EVP_DecryptUpdate(ctx.get(), plain.bytes.data(), &size, blob + kIv,
                        cipher_size) != 1)
    return CipherUnavailable(error);
  if (EVP_CIPHER_CTX_ctrl(ctx.get(), EVP_CTRL_GCM_SET_TAG, kTag,
                          blob + length - kTag) != 1)
    return CipherUnavailable(error);
  if (EVP_DecryptFinal_ex(ctx.get(), plain.bytes.data() + size, &tail) != 1)
    return InvalidCiphertext(error);
  return StringValue(plain.bytes.data(), size + tail);
}

FlValue* Encrypt(const std::string& plain, SecretValue* key,
                 ox::VaultError& error) {
  if (plain.empty()) return fl_value_new_string("");
  if (Wrapped(plain)) {
    g_autoptr(FlValue) verified = Decrypt(plain, key, error);
    if (!verified) return nullptr;
    return fl_value_new_string(plain.c_str());
  }
  if (plain.size() > static_cast<size_t>(std::numeric_limits<int>::max())) {
    return error.Set("VALUE_TOO_LARGE", "凭据过长，无法加密。");
  }
  std::vector<unsigned char> blob(kIv + plain.size() + EVP_MAX_BLOCK_LENGTH +
                                  kTag);
  if (RAND_bytes(blob.data(), kIv) != 1) return CipherUnavailable(error);
  Cipher ctx(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
  if (!ctx || EVP_EncryptInit_ex(ctx.get(), EVP_aes_256_gcm(), nullptr,
                                 KeyBytes(key), blob.data()) != 1)
    return CipherUnavailable(error);
  int size = 0, tail = 0;
  if (EVP_EncryptUpdate(ctx.get(), blob.data() + kIv, &size,
                        reinterpret_cast<const unsigned char*>(plain.data()),
                        static_cast<int>(plain.size())) != 1)
    return CipherUnavailable(error);
  if (EVP_EncryptFinal_ex(ctx.get(), blob.data() + kIv + size, &tail) != 1)
    return CipherUnavailable(error);
  const size_t tag_at = kIv + size + tail;
  if (EVP_CIPHER_CTX_ctrl(ctx.get(), EVP_CTRL_GCM_GET_TAG, kTag,
                          blob.data() + tag_at) != 1)
    return CipherUnavailable(error);
  g_autofree char* b64 = g_base64_encode(blob.data(), tag_at + kTag);
  return fl_value_new_string((kPrefix + std::string(b64)).c_str());
}

FlValue* UnwrapItem(const std::string& input, SecretValue* key,
                    ox::VaultError& error) {
  g_autoptr(FlValue) item = fl_value_new_map();
  const char* status = input.empty() ? "empty" : "plaintext";
  if (Wrapped(input)) {
    ox::VaultError entry_error;
    g_autoptr(FlValue) plain = Decrypt(input, key, entry_error);
    if (plain) {
      fl_value_set_string_take(item, "value", g_steal_pointer(&plain));
      status = "ok";
    } else if (std::strcmp(entry_error.code, "INVALID_CIPHERTEXT") == 0) {
      status = "corrupted";
      fl_value_set_string_take(item, "error",
                               fl_value_new_string(entry_error.message));
    } else {
      error = entry_error;
      return nullptr;
    }
  } else {
    fl_value_set_string_take(
        item, "value",
        StringValue(reinterpret_cast<const unsigned char*>(input.data()),
                    input.size()));
  }
  fl_value_set_string_take(item, "status", fl_value_new_string(status));
  return g_steal_pointer(&item);
}

struct Request {
  std::string method;
  Entries entries;
  ~Request() {
    for (auto& entry : entries) {
      if (!entry.second.empty())
        OPENSSL_cleanse(&entry.second[0], entry.second.size());
    }
  }
};

FlValue* Process(const Request& request) {
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "ok", fl_value_new_bool(true));
  ox::VaultError error;
  if (request.method == "isAvailable") {
    ox::CheckKeyring(error);
    if (error.code) return Failure(error.code, error.message);
    return g_steal_pointer(&result);
  }
  const bool wrap = request.method == "wrapBatch";
  bool needs_key = false, create = false, has_wrapped = false;
  for (const auto& entry : request.entries) {
    has_wrapped |= Wrapped(entry.second);
    needs_key |= wrap ? !entry.second.empty() : Wrapped(entry.second);
    create |= wrap && !entry.second.empty() && !Wrapped(entry.second);
  }
  g_autoptr(SecretValue) key =
      needs_key ? ox::LoadKey(create && !has_wrapped, error) : nullptr;
  if (error.code) return Failure(error.code, error.message);
  if (wrap && needs_key && !key)
    return Failure("INVALID_CIPHERTEXT", "本机钥匙环中没有匹配的密钥。");
  g_autoptr(FlValue) items = fl_value_new_map();
  for (const auto& entry : request.entries) {
    FlValue* value = wrap ? Encrypt(entry.second, key, error)
                          : UnwrapItem(entry.second, key, error);
    if (!value) return Failure(error.code, error.message);
    fl_value_set_string_take(items, entry.first.c_str(), value);
  }
  fl_value_set_string_take(result, "entries", g_steal_pointer(&items));
  return g_steal_pointer(&result);
}

void Work(GTask* task, gpointer, gpointer user_data, GCancellable*) {
  FlValue* result = Process(*static_cast<Request*>(user_data));
  g_task_return_pointer(task, result, [](gpointer value) {
    fl_value_unref(static_cast<FlValue*>(value));
  });
}

void Respond(GObject* source, GAsyncResult* result, gpointer) {
  g_autoptr(FlValue) value =
      static_cast<FlValue*>(g_task_propagate_pointer(G_TASK(result), nullptr));
  fl_method_call_respond_success(FL_METHOD_CALL(source), value, nullptr);
}

void Handle(FlMethodChannel*, FlMethodCall* call, gpointer) {
  auto request = std::make_unique<Request>();
  request->method = fl_method_call_get_name(call);
  if (request->method != "isAvailable") {
    if (request->method != "wrapBatch" && request->method != "unwrapBatch") {
      fl_method_call_respond_not_implemented(call, nullptr);
      return;
    }
    FlValue* args = fl_method_call_get_args(call);
    FlValue* entries = fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                           ? fl_value_lookup_string(args, "entries")
                           : nullptr;
    if (!entries || fl_value_get_type(entries) != FL_VALUE_TYPE_MAP) {
      fl_method_call_respond_error(call, "INVALID_ARGUMENT", "缺少凭据列表。",
                                   nullptr, nullptr);
      return;
    }
    for (size_t i = 0; i < fl_value_get_length(entries); ++i) {
      FlValue* name = fl_value_get_map_key(entries, i);
      FlValue* value = fl_value_get_map_value(entries, i);
      if (fl_value_get_type(name) != FL_VALUE_TYPE_STRING ||
          (fl_value_get_type(value) != FL_VALUE_TYPE_STRING &&
           fl_value_get_type(value) != FL_VALUE_TYPE_UINT8_LIST)) {
        fl_method_call_respond_error(call, "INVALID_ARGUMENT",
                                     "凭据条目格式有误。", nullptr, nullptr);
        return;
      }
      if (fl_value_get_type(value) == FL_VALUE_TYPE_UINT8_LIST) {
        const auto* bytes = fl_value_get_uint8_list(value);
        request->entries.emplace_back(
            fl_value_get_string(name),
            std::string(fl_value_get_length(value)
                            ? reinterpret_cast<const char*>(bytes)
                            : "",
                        fl_value_get_length(value)));
      } else {
        request->entries.emplace_back(fl_value_get_string(name),
                                      fl_value_get_string(value));
      }
    }
  }
  g_autoptr(GTask) task = g_task_new(call, nullptr, Respond, nullptr);
  g_task_set_task_data(task, request.release(),
                       [](gpointer ptr) { delete static_cast<Request*>(ptr); });
  g_task_run_in_thread(task, Work);
}

}  // namespace

void ox_register_vault_channel(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      messenger, "orionekox/vault", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, Handle, nullptr, nullptr);
}
