part of 'chat_runtime_state.dart';

enum OxChatMcpElicitationStatus {
  waiting('等你回答'),
  answered('已答复'),
  declined('已拒绝'),
  cancelled('已取消'),
  expired('请求已失效');

  const OxChatMcpElicitationStatus(this.label);

  final String label;
}

/// 服务会话中补问的处理状态。
class OxChatMcpElicitationReceipt {
  const OxChatMcpElicitationReceipt._(this.agentId, this.mode, this.status);

  final String agentId;
  final OxMcpElicitationMode mode;
  final OxChatMcpElicitationStatus status;

  Map<String, String> toJson() => {
    'agent': agentId,
    'mode': mode.name,
    'status': status.name,
  };

  static OxChatMcpElicitationReceipt? read(Object? raw) {
    if (raw
        case {
          'agent': String agentId,
          'mode': String modeName,
          'status': String state,
        }
        when agentId.isNotEmpty && agentId.length <= 256) {
      final mode = OxMcpElicitationMode.values.asNameMap()[modeName];
      final status = OxChatMcpElicitationStatus.values.asNameMap()[state];
      if (mode != null && status != null) {
        return OxChatMcpElicitationReceipt._(agentId, mode, status);
      }
    }
    return null;
  }
}

class OxPendingMcpElicitation {
  OxPendingMcpElicitation._({
    required this.request,
    required this.serverLabel,
    required this.toolLabel,
    required this._owner,
    required this._reply,
    required this._entry,
    required this._checkCurrent,
  });

  final OxMcpElicitation request;
  final String serverLabel;
  final String toolLabel;
  final OxToolContext _owner;
  final OxChatMessage _reply;
  final _RoundToolCall _entry;
  final void Function() _checkCurrent;
  final _completion = Completer<OxMcpElicitationResponse>();
  late final Timer _timeout;
  int? _selectionRevision;

  String get agentId => _owner.agentId;
  String get sessionId => _owner.sessionId;
  String get replyId => _reply.id;
  bool get presenting => _selectionRevision != null;

  bool get _isCurrent {
    try {
      _checkCurrent();
      return true;
    } on Exception {
      return false;
    }
  }
}

typedef OxChatMcpElicitationView = ({
  String label,
  OxMcpElicitationMode mode,
  OxChatMcpElicitationStatus status,
  OxPendingMcpElicitation? pending,
});

extension OxChatMcpElicitation on OxChatRuntimeController {
  OxPendingMcpElicitation? get pendingMcpElicitation {
    final pending = _pendingMcpElicitation;
    return pending != null &&
            activeSessionId == pending.sessionId &&
            activeSession.agentId == pending.agentId
        ? pending
        : null;
  }

  Future<OxMcpElicitationResponse> _requestMcpElicitation({
    required OxMcpElicitation request,
    required OxToolContext owner,
    required OxChatMessage reply,
    required _RoundToolCall entry,
    required void Function() checkCurrent,
  }) async {
    checkCurrent();
    final spec = _appProviders?.toolRegistry.byName(entry.trace.toolName);
    if (spec == null ||
        spec.registration != entry.registration ||
        spec.source != OxToolSource.mcp ||
        entry.trace.mcpLabel.isEmpty) {
      throw const FormatException('发起补问的 MCP 工具已更改。');
    }
    if (_pendingMcpElicitation != null ||
        _pendingCredentialRequest != null ||
        _pendingMcpConnection != null ||
        _pendingUserQuestion != null) {
      throw const OxToolExecutionError('上一项聊天请求仍在等待处理。');
    }
    final pending = OxPendingMcpElicitation._(
      request: request,
      serverLabel: spec.packageName.isNotEmpty ? spec.packageName : 'MCP',
      toolLabel: spec.remoteName,
      owner: owner,
      reply: reply,
      entry: entry,
      checkCurrent: checkCurrent,
    );
    _pendingMcpElicitation = pending;
    pending._timeout = Timer(
      const Duration(minutes: 10),
      () => _finishMcpElicitation(pending, OxChatMcpElicitationStatus.expired),
    );
    _writeMcpElicitationReceipt(pending, OxChatMcpElicitationStatus.waiting);
    _persistSafely();
    _notifySafely();
    final response = await pending._completion.future;
    checkCurrent();
    return response;
  }

  void _checkPendingMcpElicitation() {
    final pending = _pendingMcpElicitation;
    if (pending != null && !pending._isCurrent) {
      _finishMcpElicitation(pending, OxChatMcpElicitationStatus.expired);
    }
  }

  bool _ownsMcpElicitationAction(
    OxPendingMcpElicitation pending,
    int revision,
  ) =>
      !_disposed &&
      !multiSelect &&
      sessionSelectionRevision == revision &&
      identical(pendingMcpElicitation, pending) &&
      pending._isCurrent;

  Future<bool> presentMcpElicitationFromChat(
    OxPendingMcpElicitation pending, {
    required int selectionRevision,
    required Future<OxMcpElicitationResponse> Function(
      bool Function() stillCurrent,
    )
    present,
  }) async {
    bool current() => _ownsMcpElicitationAction(pending, selectionRevision);
    if (!current() || pending.presenting) return false;
    pending._selectionRevision = selectionRevision;
    _notifySafely();
    try {
      final response = await present(current);
      if (!current()) return false;
      response.toWire(pending.request);
      final status = switch (response.action) {
        OxMcpElicitationAction.accept => OxChatMcpElicitationStatus.answered,
        OxMcpElicitationAction.decline => OxChatMcpElicitationStatus.declined,
        OxMcpElicitationAction.cancel => OxChatMcpElicitationStatus.cancelled,
      };
      _finishMcpElicitation(pending, status, response: response);
      return true;
    } on Exception {
      return false;
    } finally {
      if (identical(_pendingMcpElicitation, pending)) {
        pending._selectionRevision = null;
        if (pending._isCurrent) {
          _notifySafely();
        } else {
          _finishMcpElicitation(pending, OxChatMcpElicitationStatus.expired);
        }
      }
    }
  }

  bool cancelMcpElicitationFromChat(
    OxPendingMcpElicitation pending, {
    required int selectionRevision,
  }) {
    if (!_ownsMcpElicitationAction(pending, selectionRevision)) return false;
    _finishMcpElicitation(pending, OxChatMcpElicitationStatus.cancelled);
    return true;
  }

  void _clearMcpElicitation({OxChatMessage? onlyReply}) {
    final pending = _pendingMcpElicitation;
    if (pending != null &&
        (onlyReply == null || identical(pending._reply, onlyReply))) {
      _finishMcpElicitation(
        pending,
        OxChatMcpElicitationStatus.cancelled,
        publish: false,
      );
    }
  }

  void _writeMcpElicitationReceipt(
    OxPendingMcpElicitation pending,
    OxChatMcpElicitationStatus status,
  ) {
    final index = pending._entry.traceIndex;
    final trace = pending._reply.toolChain.elementAtOrNull(index);
    if (trace == null ||
        trace.id != pending._entry.trace.id ||
        trace.callId != pending._entry.trace.callId ||
        trace.mcpLabel.isEmpty) {
      return;
    }
    pending._reply.toolChain[index] = trace.copyWith(
      mcpElicitation: OxChatMcpElicitationReceipt._(
        pending.agentId,
        pending.request.mode,
        status,
      ),
    );
  }

  void _finishMcpElicitation(
    OxPendingMcpElicitation pending,
    OxChatMcpElicitationStatus status, {
    OxMcpElicitationResponse response = const OxMcpElicitationResponse.cancel(),
    bool publish = true,
  }) {
    if (!identical(_pendingMcpElicitation, pending)) return;
    _pendingMcpElicitation = null;
    pending._timeout.cancel();
    _writeMcpElicitationReceipt(pending, status);
    pending._completion.complete(response);
    if (publish) {
      _persistSafely();
      _notifySafely();
    }
  }

  OxChatMcpElicitationView? mcpElicitationViewFor(
    OxChatMessage reply,
    OxToolCallTrace trace,
  ) {
    final saved = trace.mcpElicitation;
    if (saved == null ||
        activeSession.agentId != saved.agentId ||
        _sessionMessages[activeSessionId]?.contains(reply) != true) {
      return null;
    }
    final pending = pendingMcpElicitation;
    final isCurrent =
        pending != null &&
        identical(pending._reply, reply) &&
        pending._entry.trace.id == trace.id &&
        pending._entry.trace.callId == trace.callId;
    return (
      label: trace.mcpLabel,
      mode: saved.mode,
      status: !isCurrent && saved.status == OxChatMcpElicitationStatus.waiting
          ? OxChatMcpElicitationStatus.expired
          : saved.status,
      pending: isCurrent ? pending : null,
    );
  }
}
