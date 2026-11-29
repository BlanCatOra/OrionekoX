part of 'chat_runtime_state.dart';

enum OxChatCredentialRequestStatus {
  waiting('待授权'),
  authorizing('正在授权'),
  authorized('授权已保存'),
  cancelled('已取消'),
  failed('授权未完成'),
  expired('请求已失效');

  const OxChatCredentialRequestStatus(this.label);

  final String label;
}

/// 原对话中的授权回执。保存用途和处理状态。
class OxChatCredentialRequest {
  const OxChatCredentialRequest._(this.agentId, this.purpose, this.status);

  final String agentId;
  final OxCredentialPurpose purpose;
  final OxChatCredentialRequestStatus status;

  Map<String, Object> toJson() => {
    'agent': agentId,
    'service': OxCredentialRequestTool.service,
    'purpose': purpose.wire,
    'status': status.name,
  };

  static OxChatCredentialRequest? read(Object? raw) {
    if (raw
        case {
          'agent': String agentId,
          'service': OxCredentialRequestTool.service,
          'purpose': String wire,
          'status': String state,
        }
        when agentId.isNotEmpty && agentId.length <= 256) {
      final purpose = OxCredentialPurpose.fromWire(wire);
      final status = OxChatCredentialRequestStatus.values.asNameMap()[state];
      if (purpose != null && status != null) {
        return OxChatCredentialRequest._(agentId, purpose, status);
      }
    }
    return null;
  }
}

class OxPendingCredentialRequest {
  OxPendingCredentialRequest._({
    required this.purpose,
    required this._owner,
    required this._reply,
    required this._entry,
    required this._checkCurrent,
    required this._recordGrant,
  });

  final OxCredentialPurpose purpose;
  final OxToolContext _owner;
  final OxChatMessage _reply;
  final _RoundToolCall _entry;
  final void Function() _checkCurrent;
  final void Function(OxAgentAccount) _recordGrant;
  final _completion = Completer<String>();
  late final Timer _timeout;
  int? _selectionRevision;

  String get agentId => _owner.agentId;
  String get sessionId => _owner.sessionId;
  String get replyId => _reply.id;
  String get callId => _entry.trace.callId;
}

typedef OxChatCredentialRequestView = ({
  OxCredentialPurpose purpose,
  OxChatCredentialRequestStatus status,
  OxPendingCredentialRequest? pending,
});

extension OxChatCredentialRequests on OxChatRuntimeController {
  OxPendingCredentialRequest? get pendingCredentialRequest {
    final pending = _pendingCredentialRequest;
    return pending != null &&
            activeSessionId == pending.sessionId &&
            activeSession.agentId == pending.agentId
        ? pending
        : null;
  }

  Future<String> _requestCredential({
    required OxCredentialPurpose purpose,
    required OxToolContext owner,
    required OxChatMessage reply,
    required _RoundToolCall entry,
    required OxProviderConfig recipient,
    required String? model,
    required void Function() checkCurrent,
    required void Function(OxAgentAccount) recordGrant,
  }) async {
    void check() {
      checkCurrent();
      _checkUserQuestionRecipient(
        providers: _appProviders!,
        owner: owner,
        recipient: recipient,
        model: model,
      );
    }

    check();
    if (_pendingCredentialRequest != null ||
        _pendingMcpConnection != null ||
        _pendingUserQuestion != null) {
      throw const OxToolExecutionError('上一项聊天请求仍在等待处理。');
    }
    final request = OxPendingCredentialRequest._(
      purpose: purpose,
      owner: owner,
      reply: reply,
      entry: entry,
      checkCurrent: check,
      recordGrant: recordGrant,
    );
    _pendingCredentialRequest = request;
    request._timeout = Timer(
      const Duration(minutes: 10),
      () => _finishCredentialRequest(
        request,
        OxChatCredentialRequestStatus.expired,
      ),
    );
    _updateCredentialTrace(request, OxChatCredentialRequestStatus.waiting);
    _persistSafely();
    _notifySafely();
    final result = await request._completion.future;
    check();
    return result;
  }

  bool _checkPendingCredentialRequest() {
    final request = _pendingCredentialRequest;
    if (request == null) return false;
    try {
      request._checkCurrent();
      return true;
    } on Exception {
      _finishCredentialRequest(request, OxChatCredentialRequestStatus.expired);
      return false;
    }
  }

  bool _ownsCredentialAction(
    OxPendingCredentialRequest request,
    int revision,
  ) =>
      !_disposed &&
      !multiSelect &&
      sessionSelectionRevision == revision &&
      identical(pendingCredentialRequest, request) &&
      _checkPendingCredentialRequest();

  Future<bool> authorizeCredentialFromChat(
    OxPendingCredentialRequest request, {
    required int selectionRevision,
    required Future<OxAgentAccount?> Function(bool Function() stillCurrent)
    authorize,
  }) async {
    bool current() => _ownsCredentialAction(request, selectionRevision);
    if (!current() || request._selectionRevision != null) return false;
    request._selectionRevision = selectionRevision;
    _updateCredentialTrace(request, OxChatCredentialRequestStatus.authorizing);
    _persistSafely();
    _notifySafely();
    try {
      final account = await authorize(current);
      if (!current()) return false;
      if (account == null) {
        _finishCredentialRequest(
          request,
          OxChatCredentialRequestStatus.cancelled,
        );
        return true;
      }
      if (account.agentId != request.agentId ||
          !request.purpose.allows(account)) {
        _finishCredentialRequest(request, OxChatCredentialRequestStatus.failed);
        return false;
      }
      _appProviders!.agentAccounts.checkAccountCurrent(account);
      _finishCredentialRequest(
        request,
        OxChatCredentialRequestStatus.authorized,
        grant: account,
      );
      return true;
    } on Exception {
      if (current()) {
        _finishCredentialRequest(request, OxChatCredentialRequestStatus.failed);
      }
      return false;
    }
  }

  bool cancelCredentialFromChat(
    OxPendingCredentialRequest request, {
    required int selectionRevision,
  }) {
    if (!_ownsCredentialAction(request, selectionRevision)) return false;
    _finishCredentialRequest(request, OxChatCredentialRequestStatus.cancelled);
    return true;
  }

  void _clearCredentialRequest({OxChatMessage? onlyReply}) {
    final request = _pendingCredentialRequest;
    if (request != null &&
        (onlyReply == null || identical(request._reply, onlyReply))) {
      _finishCredentialRequest(
        request,
        OxChatCredentialRequestStatus.cancelled,
        publish: false,
      );
    }
  }

  void _updateCredentialTrace(
    OxPendingCredentialRequest request,
    OxChatCredentialRequestStatus status,
  ) {
    final index = request._entry.traceIndex;
    final trace = request._reply.toolChain.elementAtOrNull(index);
    if (trace == null ||
        trace.id != request._entry.trace.id ||
        trace.callId != request.callId ||
        trace.toolName != OxCredentialRequestTool.name ||
        trace.mcpLabel.isNotEmpty) {
      return;
    }
    request._reply.toolChain[index] = trace.copyWith(
      credentialRequest: OxChatCredentialRequest._(
        request.agentId,
        request.purpose,
        status,
      ),
      outputSummary: status.label,
    );
  }

  void _finishCredentialRequest(
    OxPendingCredentialRequest request,
    OxChatCredentialRequestStatus status, {
    OxAgentAccount? grant,
    bool publish = true,
  }) {
    if (!identical(_pendingCredentialRequest, request)) return;
    _pendingCredentialRequest = null;
    request._timeout.cancel();
    if (grant != null) request._recordGrant(grant);
    _updateCredentialTrace(request, status);
    request._completion.complete(
      jsonEncode({
        'status': status.name,
        'service': OxCredentialRequestTool.service,
        'purpose': request.purpose.wire,
        'account_id': ?grant?.id,
      }),
    );
    if (publish) {
      _persistSafely();
      _notifySafely();
    }
  }

  OxChatCredentialRequestView? credentialRequestViewFor(
    OxChatMessage reply,
    OxToolCallTrace trace,
  ) {
    final saved = trace.credentialRequest;
    if (saved == null ||
        activeSession.agentId != saved.agentId ||
        _sessionMessages[activeSessionId]?.contains(reply) != true) {
      return null;
    }
    final pending = pendingCredentialRequest;
    final isCurrent =
        pending != null &&
        identical(pending._reply, reply) &&
        pending.callId == trace.callId &&
        pending._entry.trace.id == trace.id;
    final status =
        !isCurrent &&
            (saved.status == OxChatCredentialRequestStatus.waiting ||
                saved.status == OxChatCredentialRequestStatus.authorizing)
        ? OxChatCredentialRequestStatus.expired
        : saved.status;
    return (
      purpose: saved.purpose,
      status: status,
      pending: isCurrent ? pending : null,
    );
  }

  void _checkCredentialGrants(
    OxAppProviders app,
    Iterable<OxAgentAccount> grants,
  ) {
    try {
      for (final grant in grants) {
        app.agentAccounts.checkAccountCurrent(grant);
      }
    } on OxAgentAccountException {
      throw const FormatException('账号授权已变更，请重新发送。');
    }
  }
}
