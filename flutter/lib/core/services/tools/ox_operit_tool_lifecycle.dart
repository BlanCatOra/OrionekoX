import 'dart:convert';

import 'ox_operit_package_store.dart';
import 'ox_operit_prompt_family.dart';
import 'ox_operit_prompt_grants.dart';
import 'ox_operit_prompt_runner.dart';
import 'ox_tool_registry.dart';

enum OxOperitToolStage {
  requested('tool_call_requested', '收到请求'),
  intercept('tool_call_intercept', '执行前拦截'),
  permission('tool_permission_checked', '权限判定'),
  started('tool_execution_started', '开始执行'),
  result('tool_execution_result', '执行结果'),
  error('tool_execution_error', '执行异常'),
  finished('tool_execution_finished', '调用结束');

  const OxOperitToolStage(this.eventName, this.label);
  final String eventName, label;
}

enum OxOperitToolHookState {
  delivered('已处理'),
  allowed('放行'),
  blocked('阻止'),
  failed('失败');

  const OxOperitToolHookState(this.label);
  final String label;
}

class OxOperitToolHookReceipt {
  const OxOperitToolHookReceipt({
    required this.packageId,
    required this.hookId,
    required this.stage,
    required this.state,
  });

  final String packageId, hookId;
  final OxOperitToolStage stage;
  final OxOperitToolHookState state;

  Map<String, String> toJson() => {
    'packageId': packageId,
    'hookId': hookId,
    'event': stage.eventName,
    'state': state.name,
  };

  static List<OxOperitToolHookReceipt> read(Object? json) {
    if (json is! List) return const [];
    return List.unmodifiable([
      for (final value in json)
        if (value case {
          'packageId': final String packageId,
          'hookId': final String hookId,
          'event': final String event,
          'state': final String state,
        })
          if (OxOperitToolStage.values
                  .where((stage) => stage.eventName == event)
                  .firstOrNull
              case final stage?)
            if (OxOperitToolHookState.values
                    .where((candidate) => candidate.name == state)
                    .firstOrNull
                case final outcome?)
              OxOperitToolHookReceipt(
                packageId: packageId,
                hookId: hookId,
                stage: stage,
                state: outcome,
              ),
    ]);
  }
}

typedef _ToolHook = ({
  OxInstalledOperitPackage installed,
  OxOperitPromptGrant grant,
});

class OxOperitToolLifecycle {
  OxOperitToolLifecycle(this.grants, this.runner);

  final OxOperitPromptGrants grants;
  final OxOperitPromptRunner runner;
  Future<void> _notifications = Future.value();

  OxOperitToolInvocation? begin({
    required String agentId,
    required String sessionId,
    required String callId,
    required OxToolSpec tool,
    required Map<String, dynamic> arguments,
    required bool Function() ownsCall,
    required void Function(OxOperitToolHookReceipt) record,
  }) {
    final hooks =
        <_ToolHook>[
          for (final grant in grants.forAgent(agentId, prompt: false))
            if (runner.store.find(grant.packageKey) case final installed?)
              (installed: installed, grant: grant),
        ]..sort((a, b) {
          final packages = a.installed.package.id.compareTo(
            b.installed.package.id,
          );
          return packages == 0
              ? a.grant.hookId.compareTo(b.grant.hookId)
              : packages;
        });
    if (hooks.isEmpty) return null;
    final invocation = OxOperitToolInvocation._(
      this,
      hooks,
      {
        'toolName': tool.name,
        'description': tool.description,
        'parameters': {
          for (final entry in arguments.entries)
            entry.key: entry.value is String
                ? entry.value
                : jsonEncode(entry.value),
        },
        'chatId': sessionId,
        'toolCallId': callId,
      },
      ownsCall,
      record,
    );
    invocation._notify(OxOperitToolStage.requested);
    return invocation;
  }

  void _enqueue(Future<void> Function() notify) {
    _notifications = _notifications
        .then((_) => notify())
        .catchError((Object _) {});
  }
}

/// 一次调用的授权、参数快照和事件跨越审批停顿保留在原轮次。
class OxOperitToolInvocation {
  OxOperitToolInvocation._(
    this._owner,
    this._hooks,
    this._payload,
    this._ownsCall,
    this._record,
  );

  final OxOperitToolLifecycle _owner;
  final List<_ToolHook> _hooks;
  final Map<String, dynamic> _payload;
  final bool Function() _ownsCall;
  final void Function(OxOperitToolHookReceipt) _record;
  final _modules = <String, Future<OxOperitPromptModule?>>{};
  final _cancellation = OxOperitPromptCancellation();
  bool _intercepted = false;
  bool _permissionChecked = false;
  bool _started = false;
  bool _closed = false;

  void _checkHook(_ToolHook hook) {
    if (!_ownsCall() || !_owner.grants.isCurrent(hook.grant)) {
      throw const FormatException('工具生命周期授权已更改。');
    }
    _owner.runner.ensureInstallationCurrent(hook.installed);
  }

  void checkAuthorization() {
    if (_cancellation.cancelled) throw const FormatException('工具调用已取消。');
    for (final hook in _hooks) {
      _checkHook(hook);
    }
  }

  Future<Object?> _invoke(
    _ToolHook hook,
    OxOperitToolStage stage,
    Map<String, dynamic> extra,
    int timestamp,
  ) async {
    final isIntercept = stage == OxOperitToolStage.intercept;
    void check() {
      if (isIntercept) {
        checkAuthorization();
      } else {
        _checkHook(hook);
      }
    }

    check();
    final module = await _modules.putIfAbsent(
      hook.grant.packageKey,
      () => _owner.runner.open(hook.installed),
    );
    check();
    if (module == null) throw const FormatException('工具包缺少生命周期回调入口。');
    final packageId = hook.installed.package.id;
    return _owner.runner.run(
      module,
      {
        'event': stage.eventName,
        'eventName': stage.eventName,
        'toolPkgId': packageId,
        'containerPackageName': packageId,
        'pluginId': hook.grant.hookId,
        'hookId': hook.grant.hookId,
        'timestampMs': timestamp,
        'eventPayload': {..._payload, ...extra},
      },
      family: OxOperitPromptFamily.toolLifecycle,
      checkCurrent: check,
      cancellation: isIntercept ? _cancellation : null,
      notification: !isIntercept,
    );
  }

  void _receipt(
    _ToolHook hook,
    OxOperitToolStage stage,
    OxOperitToolHookState state,
  ) {
    try {
      _checkHook(hook);
      _record(
        OxOperitToolHookReceipt(
          packageId: hook.installed.package.id,
          hookId: hook.grant.hookId,
          stage: stage,
          state: state,
        ),
      );
    } on Exception {
      // 授权或会话归属变化后丢弃回执。
    }
  }

  void _notify(
    OxOperitToolStage stage, [
    Map<String, dynamic> extra = const {},
  ]) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    _owner._enqueue(() async {
      for (final hook in _hooks) {
        var state = OxOperitToolHookState.delivered;
        try {
          await _invoke(hook, stage, extra, timestamp);
        } catch (_) {
          state = OxOperitToolHookState.failed;
        }
        _receipt(hook, stage, state);
      }
    });
  }

  Future<String?> intercept() async {
    const stage = OxOperitToolStage.intercept;
    try {
      checkAuthorization();
    } on Exception {
      return '工具生命周期授权已更改，请重新发送。';
    }
    if (_intercepted) return null;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    for (final hook in _hooks) {
      final Object? value;
      try {
        value = await _invoke(hook, stage, const {}, timestamp);
        checkAuthorization();
      } catch (_) {
        if (!_cancellation.cancelled) {
          _receipt(hook, stage, OxOperitToolHookState.failed);
        }
        return '工具生命周期拦截失败：${hook.grant.hookId}';
      }
      if (value case {'action': final String action}
          when action.trim().toLowerCase() == 'block') {
        if (value case {'reason': final String reason}
            when reason.trim().isNotEmpty) {
          _receipt(hook, stage, OxOperitToolHookState.blocked);
          return reason.trim();
        }
        _receipt(hook, stage, OxOperitToolHookState.failed);
        return '拦截回调须提供阻止原因：${hook.grant.hookId}';
      }
      _receipt(hook, stage, OxOperitToolHookState.allowed);
    }
    _intercepted = true;
    return null;
  }

  void permission(bool granted, {String? reason}) {
    if (_closed || _permissionChecked) return;
    _permissionChecked = true;
    _notify(OxOperitToolStage.permission, {
      'granted': granted,
      'reason': ?reason,
    });
  }

  void started() {
    if (_closed) return;
    _started = true;
    _notify(OxOperitToolStage.started);
  }

  void finish({
    required bool success,
    String? output,
    String? error,
    bool threw = false,
  }) {
    if (_closed) return;
    _closed = true;
    _notify(threw ? OxOperitToolStage.error : OxOperitToolStage.result, {
      'success': success,
      'errorMessage': ?error,
      'resultText': ?output,
      'resultJson': ?_structuredResult(output),
    });
    _notify(OxOperitToolStage.finished);
  }

  void cancel(String reason, {bool awaitingApproval = false}) {
    _cancellation.cancel();
    if (awaitingApproval) permission(false, reason: reason);
    finish(success: false, error: reason, threw: _started);
  }

  static Object? _structuredResult(String? text) {
    final trimmed = text?.trimLeft();
    if (trimmed == null ||
        (!trimmed.startsWith('{') && !trimmed.startsWith('['))) {
      return null;
    }
    try {
      final decoded = jsonDecode(trimmed);
      return decoded is Map || decoded is List ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
