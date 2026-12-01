#include "ox_windows.h"

#include <flutter/standard_method_codec.h>
#include <wincrypt.h>

#include <memory>
#include <vector>

namespace ox {
namespace {
constexpr char kPrefix[] = "ox1:";
constexpr DWORD kFlags = CRYPTPROTECT_UI_FORBIDDEN;

struct LocalBlob {
  DATA_BLOB data{};
  ~LocalBlob() {
    if (data.pbData) {
      SecureZeroMemory(data.pbData, data.cbData);
      LocalFree(data.pbData);
    }
  }
};

DATA_BLOB Blob(const std::string &text) {
  return {static_cast<DWORD>(text.size()),
          reinterpret_cast<BYTE *>(const_cast<char *>(text.data()))};
}

std::string Wrap(const std::string &slot, const std::string &value) {
  auto input = Blob(value);
  auto entropy = Blob(slot);
  LocalBlob cipher;
  if (!CryptProtectData(&input, nullptr, &entropy, nullptr, nullptr, kFlags,
                        &cipher.data))
    return {};
  const DWORD format = CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF;
  DWORD count = 0;
  if (!CryptBinaryToStringA(cipher.data.pbData, cipher.data.cbData, format,
                            nullptr, &count))
    return {};
  std::string encoded(count, '\0');
  if (!CryptBinaryToStringA(cipher.data.pbData, cipher.data.cbData, format,
                            encoded.data(), &count))
    return {};
  encoded.resize(count);
  return kPrefix + encoded;
}

Map Unwrap(const std::string &slot, const std::string &value) {
  auto row = [](const char *status, const std::string &text,
                const char *error) {
    return Map{{Value("status"), Value(status)},
               {Value("value"), Value(text)},
               {Value("error"), Value(error)}};
  };
  if (value.empty())
    return row("empty", {}, "");
  if (value.rfind(kPrefix, 0) != 0)
    return row("plaintext", value, "");

  const auto encoded = value.substr(sizeof(kPrefix) - 1);
  const auto length = static_cast<DWORD>(encoded.size());
  const DWORD format = CRYPT_STRING_BASE64 | CRYPT_STRING_STRICT;
  DWORD count = 0;
  if (encoded.empty() ||
      !CryptStringToBinaryA(encoded.data(), length, format, nullptr, &count,
                            nullptr, nullptr)) {
    return row("corrupted", {}, u8"密文格式无效");
  }
  std::vector<BYTE> bytes(count);
  if (!CryptStringToBinaryA(encoded.data(), length, format, bytes.data(),
                            &count, nullptr, nullptr)) {
    return row("corrupted", {}, u8"密文格式无效");
  }
  DATA_BLOB input{count, bytes.data()};
  auto entropy = Blob(slot);
  LocalBlob decoded;
  if (!CryptUnprotectData(&input, nullptr, &entropy, nullptr, nullptr, kFlags,
                          &decoded.data)) {
    return row("corrupted", {}, u8"当前 Windows 账户无法解封此凭据");
  }
  const std::string text(reinterpret_cast<char *>(decoded.data.pbData),
                         decoded.data.cbData);
  return row("ok", text, "");
}

void VaultCall(const flutter::MethodCall<Value> &call,
               std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto &method = call.method_name();
  if (method == "isAvailable") {
    constexpr char probe[] = "orionekox/vault";
    const auto wrapped = Wrap(probe, probe);
    const auto clear = Unwrap(probe, wrapped);
    const bool ok =
        !wrapped.empty() && clear.at(Value("status")) == Value("ok");
    result->Success(Value(Map{{Value("ok"), Value(ok)}}));
    return;
  }
  const bool wrap = method == "wrapBatch";
  if (!wrap && method != "unwrapBatch") {
    result->NotImplemented();
    return;
  }
  const auto *entries = Field<Map>(call.arguments(), "entries");
  if (!entries) {
    result->Error("INVALID_ARGS", u8"凭据字段无效。");
    return;
  }
  Map rows;
  for (const auto &[key, item] : *entries) {
    const auto *slot = std::get_if<std::string>(&key);
    const auto *text = std::get_if<std::string>(&item);
    if (!slot || !text || slot->empty() || text->size() > 4 * 1024 * 1024) {
      result->Error("INVALID_ARGS", u8"凭据字段无效。");
      return;
    }
    if (wrap) {
      const auto encoded = text->empty() ? std::string() : Wrap(*slot, *text);
      if (!text->empty() && encoded.empty()) {
        result->Error("WRAP_FAILED", u8"Windows 凭据加密失败。");
        return;
      }
      rows.emplace(key, Value(encoded));
    } else {
      rows.emplace(key, Value(Unwrap(*slot, *text)));
    }
  }
  result->Success(Value(Map{{Value("ok"), Value(true)},
                            {Value("entries"), Value(std::move(rows))}}));
}
} // namespace

void RegisterVault(flutter::BinaryMessenger *messenger) {
  flutter::MethodChannel<Value> channel(
      messenger, "orionekox/vault",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(VaultCall);
}
} // namespace ox
