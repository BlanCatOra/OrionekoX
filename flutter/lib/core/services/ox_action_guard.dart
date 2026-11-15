/// 按动作 ID 与对象版本去重执行，防止连点、长按松开与晚回状态重复提交。
class OxActionGuard {
  final Set<String> _inFlight = <String>{};
  final Map<String, int> _versions = <String, int>{};

  bool isBusy(String actionId) => _inFlight.contains(actionId);

  int currentVersion(String actionId) => _versions[actionId] ?? 0;

  int bumpVersion(String actionId) {
    final next = (_versions[actionId] ?? 0) + 1;
    _versions[actionId] = next;
    return next;
  }

  /// 尝试开启一次动作；若同一动作正在执行或版本号已过期则返回 false。
  bool tryStart(String actionId, {int? expectedVersion}) {
    if (_inFlight.contains(actionId)) return false;
    if (expectedVersion != null && expectedVersion != currentVersion(actionId)) {
      return false;
    }
    _inFlight.add(actionId);
    return true;
  }

  /// 校验异步回调返回时对象版本是否仍然有效。
  bool isResultValid(String actionId, int boundVersion) {
    return currentVersion(actionId) == boundVersion;
  }

  void finish(String actionId) {
    _inFlight.remove(actionId);
  }

  void cancel(String actionId) {
    _inFlight.remove(actionId);
    bumpVersion(actionId);
  }
}
