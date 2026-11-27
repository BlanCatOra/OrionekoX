#ifndef RUNNER_OX_SECRET_KEY_H_
#define RUNNER_OX_SECRET_KEY_H_

#include <libsecret/secret.h>

#include <cstddef>

namespace ox {

struct VaultError {
  const char* code = nullptr;
  const char* message = nullptr;

  std::nullptr_t Set(const char* reason, const char* detail) {
    code = reason;
    message = detail;
    return nullptr;
  }
};

// 返回由调用者释放的二进制 256 位密钥。只读查找没有匹配项时返回空。
SecretValue* LoadKey(bool create, VaultError& error);
void CheckKeyring(VaultError& error);

}  // namespace ox
#endif  // RUNNER_OX_SECRET_KEY_H_
