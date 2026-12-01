#ifndef RUNNER_OX_WINDOWS_H_
#define RUNNER_OX_WINDOWS_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <string>

namespace ox {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;

template <typename T> const T *Field(const Value *value, const char *name) {
  if (!value)
    return nullptr;
  const auto *map = std::get_if<Map>(value);
  if (!map)
    return nullptr;
  const auto entry = map->find(Value(name));
  return entry == map->end() ? nullptr : std::get_if<T>(&entry->second);
}

inline std::string Text(const Value *value, const char *name) {
  const auto *text = Field<std::string>(value, name);
  return text ? *text : std::string();
}

inline std::wstring Wide(const std::string &text) {
  const int length = static_cast<int>(text.size());
  const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                        text.data(), length, nullptr, 0);
  std::wstring result(count, L'\0');
  if (count > 0) {
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), length,
                        result.data(), count);
  }
  return result;
}

inline std::string Utf8(const std::wstring &text) {
  const int length = static_cast<int>(text.size());
  const int count =
      WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text.data(), length,
                          nullptr, 0, nullptr, nullptr);
  std::string result(count, '\0');
  if (count > 0) {
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text.data(), length,
                        result.data(), count, nullptr, nullptr);
  }
  return result;
}

void RegisterFilePicker(flutter::BinaryMessenger *messenger, HWND window);
void RegisterVault(flutter::BinaryMessenger *messenger);
} // namespace ox

#endif // RUNNER_OX_WINDOWS_H_
