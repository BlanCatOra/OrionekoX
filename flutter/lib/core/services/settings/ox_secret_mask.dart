/// 凭据脱敏工具。
///
/// 只暴露首尾少量字符，中间用固定长度圆点替代，避免长度泄露。
/// 空值返回空串，过短的值整体隐藏。
String maskSecret(String secret) {
  final value = secret.trim();
  if (value.isEmpty) return '';
  if (value.length <= 8) return '••••';
  final head = value.substring(0, 4);
  final tail = value.substring(value.length - 4);
  return '$head••••$tail';
}

/// 判断凭据是否看起来已配置。
bool hasSecret(String secret) => secret.trim().isNotEmpty;
