part of 'chat_runtime_state.dart';

typedef OxChatQuotePreview = ({
  String author,
  String excerpt,
  String timestamp,
});

/// 引用草稿只保存消息定位与所选片段的校验信息，正文仍由原消息提供。
class _QuoteDraft {
  const _QuoteDraft(
    this.agent,
    this.session,
    this.message,
    this.selection,
    this.length,
    this.digest,
    this.ellipsis,
  );
  final String agent, session, message, selection, digest;
  final int length;
  final bool ellipsis;

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'session': session,
    'message': message,
    'selection': selection,
    'length': length,
    'digest': digest,
    'ellipsis': ellipsis,
  };

  static _QuoteDraft? read(Object? raw) {
    if (raw
        case {
          'agent': final String agent,
          'session': final String session,
          'message': final String message,
          'selection': final String selection,
          'length': final int length,
          'digest': final String digest,
          'ellipsis': final bool ellipsis,
        }
        when agent.isNotEmpty &&
            session.isNotEmpty &&
            message.isNotEmpty &&
            selection.isNotEmpty &&
            length >= 1 &&
            length <= 140 &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      return _QuoteDraft(
        agent,
        session,
        message,
        selection,
        length,
        digest,
        ellipsis,
      );
    }
    return null;
  }
}

class OxChatComposerTurn {
  OxChatComposerTurn._(this.session, this.agent, this._quote, this.onAccepted);
  final String session, agent;
  final _QuoteDraft? _quote;
  final VoidCallback onAccepted;
}

extension OxChatQuoteComposer on OxChatRuntimeController {
  String _visibleQuoteText(OxChatMessage message) => message
      .visibleTextAt(DateTime.now().millisecondsSinceEpoch)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  OxChatQuotePreview? _previewQuote(_QuoteDraft draft) {
    final session = sessions
        .where((s) => s.id == draft.session && s.agentId == draft.agent)
        .singleOrNull;
    if (session == null) return null;
    final message = messagesOf(session.id)
        .where((m) => m.id == draft.message)
        .singleOrNull;
    if (message == null) return null;
    final prefix = _visibleQuoteText(message).characters
        .take(draft.length)
        .join();
    if (OxHarnessDigest.sha256Hex(prefix) != draft.digest) return null;
    final greeting = message.cardGreeting;
    final author =
        message.sourceAuthorLabel ??
        (message.isUser
            ? _appProviders?.userNickname ?? '用户'
            : greeting == null
            ? agentLabelOf(draft.agent)
            : message.fromTranscript
            ? greeting.name
            : _appProviders?.activeAgentById(greeting.agentId)?.name ??
                  greeting.name);
    return (
      author: author,
      excerpt: draft.ellipsis ? '$prefix…' : prefix,
      timestamp: message.timestampLabel,
    );
  }

  OxChatQuotePreview? get currentQuote {
    final draft = _quoteDrafts[activeSessionId];
    return draft == null ? null : _previewQuote(draft);
  }

  void _loadQuoteDrafts(Object? raw) {
    _quoteDrafts.clear();
    if (raw is! Map) return;
    for (final entry in raw.entries) {
      final draft = _QuoteDraft.read(entry.value);
      if (draft != null && entry.key == draft.session) {
        _quoteDrafts[draft.session] = draft;
      }
    }
  }

  String? _setQuote(String session, _QuoteDraft? next) {
    final previous = _quoteDrafts[session];
    if (previous == null && next == null) return null;
    try {
      _persistence?.saveChatQuoteSync(
        session,
        previous: previous?.selection,
        next: next?.toJson(),
      );
    } catch (_) {
      final service = _persistence;
      if (service != null) {
        _loadQuoteDrafts(service.loadSync()['chatQuoteDrafts']);
      }
      _notifySafely();
      return '引用草稿未保存，请重新选择。';
    }
    if (next == null) {
      _quoteDrafts.remove(session);
    } else {
      _quoteDrafts[session] = next;
    }
    _notifySafely();
    return null;
  }

  String? selectQuote(OxChatMessage message) {
    final owner = activeSession;
    if (owner.agentId.isEmpty) return '请先为这个会话选择 Agent。';
    if (message.id.isEmpty ||
        !identical(
          messages.where((m) => m.id == message.id).singleOrNull,
          message,
        )) {
      return '原消息已变更，请重新选择。';
    }
    final visible = _visibleQuoteText(message).characters;
    if (visible.isEmpty) return '当前还没有可引用的正文。';
    final prefix = visible.take(140);
    final selection =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 32)}';
    return _setQuote(
      owner.id,
      _QuoteDraft(
        owner.agentId,
        owner.id,
        message.id,
        selection,
        prefix.length,
        OxHarnessDigest.sha256Hex(prefix.join()),
        visible.skip(140).isNotEmpty,
      ),
    );
  }

  String? dismissQuote() => _setQuote(activeSessionId, null);

  void _discardInvalidQuotes() {
    for (final draft in _quoteDrafts.values.toList()) {
      if (_previewQuote(draft) != null) continue;
      try {
        _persistence?.saveChatQuoteSync(
          draft.session,
          previous: draft.selection,
        );
      } catch (_) {
        // 其他窗口可能已经选了新的来源。下一次选择前重新读取该会话。
      }
      _quoteDrafts.remove(draft.session);
    }
  }

  Future<bool> sendComposerDraft(
    String raw, {
    required VoidCallback onAccepted,
  }) async {
    final session = activeSession;
    final quote = _quoteDrafts[session.id];
    final service = _persistence;
    if (service != null && quote != null) {
      final raw = service.loadSync()['chatQuoteDrafts'];
      final stored = _QuoteDraft.read(raw is Map ? raw[session.id] : null);
      if (stored?.selection != quote.selection) {
        _loadQuoteDrafts(raw);
        _setSessionError(session.id, '引用已在另一处更改，请核对后再发送。');
        _notifySafely();
        return false;
      }
    }
    final preview = quote == null ? null : _previewQuote(quote);
    if (quote != null && preview == null) {
      _setQuote(session.id, null);
      _setSessionError(session.id, '引用的原消息已变更，请核对后再发送。');
      _notifySafely();
      return false;
    }
    if (raw.trim().isEmpty && pendingAttachments.isEmpty) {
      return false;
    }
    var accepted = false;
    await _sendConfiguredMessage(
      preview == null ? raw : '> ${preview.author}: ${preview.excerpt}\n\n$raw',
      composer: OxChatComposerTurn._(
        session.id,
        session.agentId,
        quote,
        () {
          accepted = true;
          onAccepted();
        },
      ),
    );
    return accepted;
  }

  bool _composerCurrent(
    OxChatComposerTurn? composer,
    OxChatSessionMeta session,
  ) {
    if (composer == null) return true;
    final draft = composer._quote;
    final service = _persistence;
    if (draft != null && service != null) {
      final all = service.loadSync()['chatQuoteDrafts'];
      final stored = _QuoteDraft.read(all is Map ? all[session.id] : null);
      if (stored?.selection != draft.selection) return false;
    }
    return composer.agent == session.agentId &&
        composer.session == session.id &&
        identical(_quoteDrafts[session.id], draft) &&
        (draft == null || _previewQuote(draft) != null);
  }

  bool _commitComposer(OxChatComposerTurn? composer) {
    final quote = composer?._quote;
    if (quote == null) return _persistSafely();
    try {
      final service = _persistence;
      service?.saveChatQuoteSync(
        quote.session,
        previous: quote.selection,
        chat: _chatState(clearReplay: true),
      );
      if (identical(_quoteDrafts[quote.session], quote)) {
        _quoteDrafts.remove(quote.session);
      }
      _releaseCommittedReplies();
      return true;
    } catch (_) {
      return false;
    }
  }
}
