part of 'chat_task_notifications.dart';

typedef _Offer = ({
  OxPendingNotice notice,
  String agentName,
  String token,
  bool quiet,
});

/// Approval buttons are only valid for the exact request displayed.
class _ApprovalNotices {
  _ApprovalNotices(this.parent);
  final OxChatTaskNotifications parent;
  final _tokens = Expando<String>();
  Map<String, _Offer> _visible = {};
  bool _lastFailed = false;

  bool get enabled =>
      parent.providers.notificationsEnabled &&
      parent.providers.notifyToolApproval;

  bool sync(bool quiet, OxChatTaskRef? task) {
    final offers = <String, _Offer>{};
    var waiting = false;
    for (final item in parent.runtime.pendingNotices) {
      if (item.task == task) waiting = true;
      if (!enabled || parent._disposed) {
        _tokens[item.request] = null;
        continue;
      }
      if (!parent._background &&
          item.task.session == parent.runtime.activeSessionId) {
        continue;
      }
      final token = _tokens[item.request] ??= _newToken();
      offers[token] = (
        notice: item,
        agentName: parent.runtime.agentLabelOf(item.task.agent),
        token: token,
        quiet: quiet,
      );
    }
    if (!mapEquals(offers, _visible) || _lastFailed) {
      _lastFailed = false;
      _visible = offers;
      unawaited(_post(offers));
    }
    return waiting;
  }

  static String _newToken() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> _post(Map<String, _Offer> offers) async {
    try {
      await OxChatTaskNotifications.channel.invokeMethod<void>('approvals', [
        for (final value in offers.values)
          {
            'token': value.token,
            'agentName': value.agentName,
            'tool': value.notice.tool,
            'stage': value.notice.stage,
            'summary': value.notice.summary,
            'actionable': value.notice.actionable,
            'busy': value.notice.busy,
            'quiet': value.quiet,
          },
      ]);
    } on PlatformException {
      if (identical(offers, _visible)) _lastFailed = true;
    } on MissingPluginException {
      return;
    }
  }

  bool process(Object? arguments) {
    if (arguments is! Map || !enabled || parent._disposed) return false;
    final token = arguments['token'];
    final action = arguments['action'];
    if (token is! String || token.isEmpty) return false;
    for (final item in parent.runtime.pendingNotices) {
      if (_tokens[item.request] != token) continue;
      if (action == 'open') {
        parent.open(item.task);
        return true;
      }
      if (_visible[token]?.notice != item ||
          item.busy ||
          (action != 'reject' && (action != 'approve' || !item.actionable))) {
        return false;
      }
      final approval = parent.runtime.approvalFor(
        item.task.message,
        sessionId: item.task.session,
      );
      if (approval == null) return false;
      _tokens[item.request] = null;
      approval.decide(
        action == 'approve'
            ? OxApprovalStatus.approved
            : OxApprovalStatus.rejected,
      );
      parent._refresh();
      return true;
    }
    return false;
  }
}
