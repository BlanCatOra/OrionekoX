part of 'chat_runtime_state.dart';

typedef OxChatQuotePreview = ({
  String sourceMessageId,
  String author,
  String excerpt,
  String timestamp,
});

class OxChatSentQuote {
  const OxChatSentQuote({
    required this.sourceMessageId,
    required this.author,
    required this.excerpt,
  });

  final String sourceMessageId;
  final String author;
  final String excerpt;

  String get markdown => '> $author: ${excerpt.replaceAll('\n', '\n> ')}';

  String? bodyOf(String text) {
    final quote = markdown;
    if (text == quote) return '';
    final prefix = '$quote\n\n';
    return text.startsWith(prefix) ? text.substring(prefix.length) : null;
  }

  Map<String, String> toJson() => {
    'sourceMessageId': sourceMessageId,
    'author': author,
    'excerpt': excerpt,
  };

  static OxChatSentQuote? read(Object? json) => switch (json) {
    {
      'sourceMessageId': String source,
      'author': String author,
      'excerpt': String excerpt,
    } when source.isNotEmpty && excerpt.trim().isNotEmpty => OxChatSentQuote(
      sourceMessageId: source,
      author: author,
      excerpt: excerpt,
    ),
    _ => null,
  };
}

/// 引用绑定原消息。划选引用保留屏幕上选中的排版文字和原文校验值。
class _QuoteDraft {
  const _QuoteDraft(
    this.agent,
    this.session,
    this.message,
    this.selection,
    this.length,
    this.digest,
    this.ellipsis, {
    this.excerpt,
    this.sourceDigest,
  });
  final String agent, session, message, selection, digest;
  final String? excerpt, sourceDigest;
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
    if (excerpt != null) 'excerpt': excerpt,
    if (sourceDigest != null) 'sourceDigest': sourceDigest,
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
            RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      final excerpt = raw['excerpt'];
      final sourceDigest = raw['sourceDigest'];
      if (excerpt == null && sourceDigest == null) {
        if (length > 140) return null;
      } else if (excerpt is! String ||
          excerpt.trim().isEmpty ||
          excerpt.characters.length != length ||
          OxHarnessDigest.sha256Hex(excerpt) != digest ||
          sourceDigest is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(sourceDigest) ||
          ellipsis) {
        return null;
      }
      return _QuoteDraft(
        agent,
        session,
        message,
        selection,
        length,
        digest,
        ellipsis,
        excerpt: excerpt as String?,
        sourceDigest: sourceDigest as String?,
      );
    }
    return null;
  }
}

class OxChatComposerTurn {
  OxChatComposerTurn._(
    this.session,
    this.agent,
    this._quote,
    this.sentQuote,
    this.onAccepted,
  );
  final String session, agent;
  final _QuoteDraft? _quote;
  final OxChatSentQuote? sentQuote;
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
    final String excerpt;
    if (draft.excerpt case final selected?) {
      if (OxHarnessDigest.sha256Hex(message.text) != draft.sourceDigest) {
        return null;
      }
      excerpt = selected;
    } else {
      final prefix = _visibleQuoteText(message).characters
          .take(draft.length)
          .join();
      if (OxHarnessDigest.sha256Hex(prefix) != draft.digest) return null;
      excerpt = draft.ellipsis ? '$prefix…' : prefix;
    }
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
      sourceMessageId: draft.message,
      author: author,
      excerpt: excerpt,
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

  String? selectQuote(OxChatMessage message, {String? selectedText}) {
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
    final selected = selectedText?.trim();
    if (selected?.isEmpty == true) return '请选择要引用的文字。';
    final excerpt = selected ?? visible.take(140).join();
    final selection =
        '${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 32)}';
    return _setQuote(
      owner.id,
      _QuoteDraft(
        owner.agentId,
        owner.id,
        message.id,
        selection,
        excerpt.characters.length,
        OxHarnessDigest.sha256Hex(excerpt),
        selected == null && visible.skip(140).isNotEmpty,
        excerpt: selected,
        sourceDigest: selected == null
            ? null
            : OxHarnessDigest.sha256Hex(message.text),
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
    final sentQuote = preview == null
        ? null
        : OxChatSentQuote(
            sourceMessageId: preview.sourceMessageId,
            author: preview.author,
            excerpt: preview.excerpt,
          );
    final quoted = sentQuote == null ? '' : '${sentQuote.markdown}\n\n';
    await _sendConfiguredMessage(
      '$quoted$raw',
      composer: OxChatComposerTurn._(session.id, session.agentId, quote, sentQuote, () {
        accepted = true;
        onAccepted();
      }),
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

const oxChatReactionGroups = <String, Map<String, String>>{
  '常用': {
    '👍': '点赞',
    '❤️': '喜欢',
    '😂': '大笑',
    '🥹': '感动',
    '😮': '惊讶',
    '🤔': '思考',
    '😢': '难过',
    '🙏': '感谢',
    '🫂': '拥抱',
    '👏': '鼓掌',
    '🎉': '庆祝',
    '👎': '不同意',
  },
  '开心': {
    '😊': '微笑',
    '🥰': '开心',
    '😄': '欢快',
    '🤣': '笑倒',
    '😘': '亲亲',
    '😋': '美味',
    '🤭': '偷笑',
    '😜': '调皮',
    '🥳': '派对',
    '🤩': '崇拜',
    '😎': '酷',
    '😇': '天使',
  },
  '心情': {
    '😅': '尴尬',
    '😤': '生气',
    '😭': '大哭',
    '🥺': '委屈',
    '😡': '愤怒',
    '😱': '害怕',
    '😴': '困了',
    '😳': '脸红',
    '🙃': '无奈',
    '😶': '沉默',
    '😌': '安心',
    '🤯': '震撼',
  },
  '动作': {
    '🤝': '认同',
    '👀': '关注',
    '🫡': '收到',
    '🙌': '太好了',
    '👌': '好的',
    '💪': '加油',
    '✌️': '胜利',
    '🤞': '好运',
    '👋': '招手',
    '🤦': '扶额',
    '🤷': '摊手',
    '🤫': '安静',
  },
  '心意': {
    '🫶': '比心',
    '💕': '爱你',
    '💞': '心动',
    '💖': '闪亮心',
    '💔': '心碎',
    '❤️‍🔥': '热恋',
    '❤️‍🩹': '安慰',
    '💗': '心跳',
    '🤍': '白心',
    '💙': '蓝心',
    '💜': '紫心',
    '💛': '黄心',
  },
  '标记': {
    '✨': '闪亮',
    '💡': '灵感',
    '🔥': '火热',
    '💯': '满分',
    '✅': '完成',
    '❌': '错误',
    '❓': '疑问',
    '❗': '注意',
    '⭐': '星标',
    '📌': '重点',
    '🎯': '目标',
    '🏆': '奖杯',
  },
  '生活': {
    '🌹': '玫瑰',
    '🌸': '樱花',
    '🍀': '幸运',
    '🌞': '早安',
    '🌙': '晚安',
    '🌈': '彩虹',
    '🎁': '礼物',
    '🎂': '生日',
    '☕': '咖啡',
    '🥂': '干杯',
    '🍉': '吃瓜',
    '🚀': '出发',
  },
  '动物': {
    '🐱': '猫咪',
    '🐶': '小狗',
    '🐰': '兔子',
    '🐼': '熊猫',
    '🦊': '狐狸',
    '🐧': '企鹅',
    '🐾': '爪印',
    '🙈': '害羞',
    '😻': '爱慕',
    '🙀': '吃惊',
    '😿': '伤心',
    '😽': '亲吻',
  },
};

final Map<String, String> oxChatReactionChoices = Map.unmodifiable({
  for (final group in oxChatReactionGroups.values) ...group,
});

// Feedback accepts one emoji, including joined images, flags and keycaps.
const _pictograph = r'(?=\p{Emoji})\p{Extended_Pictographic}\uFE0F?\p{Emoji_Modifier}?';
final _reactionEmoji = RegExp(
  '^($_pictograph(?:\\u200D$_pictograph)*|'
  r'\p{Regional_Indicator}{2}|[0-9#*]\uFE0F?\u20E3)$',
  unicode: true,
);

bool oxIsChatReaction(String value) =>
    value.length <= 32 &&
    (oxChatReactionChoices.containsKey(value) ||
        (_reactionEmoji.hasMatch(value) && value.characters.length == 1));

extension OxChatMessageReactions on OxChatRuntimeController {
  String? toggleMessageReaction(OxChatMessage message, String emoji, {int? segment}) {
    final parts = message.replySegments;
    final index = segment ?? (parts.isEmpty ? null : parts.length - 1);
    if (index != null && (index < 0 || index >= parts.length ||
        parts[index].availableAt > DateTime.now().millisecondsSinceEpoch)) {
      return '这段回复还没显示。';
    }
    if (!oxIsChatReaction(emoji) ||
        message.isUser ||
        message.deliveryState == 'streaming' ||
        message
            .visibleTextAt(DateTime.now().millisecondsSinceEpoch)
            .trim()
            .isEmpty ||
        !identical(
          messages.where((row) => row.id == message.id).singleOrNull,
          message,
        )) {
      return '这条回复已变更，请重新打开。';
    }
    final previous = message._reaction;
    final session = activeSession;
    final previousFeedback = session._pendingChatFeedback.toList();
    final previousSegments = message._segmentReactions;
    final remove = message.reactionAt(index) == emoji;
    if (index == null || index == parts.length - 1) {
      message._reaction = remove
          ? null
          : (emoji: emoji, digest: OxHarnessDigest.sha256Hex(message.text));
    } else {
      final stamps = {...?previousSegments};
      if (remove) {
        stamps.remove(index);
      } else {
        stamps[index] = (emoji: emoji, digest: message._segmentDigest(index));
      }
      message._segmentReactions = stamps;
    }
    final recorded = _stageChatFeedback(
      session, message, 'reaction', remove ? '' : emoji, segment: index,
    );
    if (!_persistSafely()) {
      message._reaction = previous;
      message._segmentReactions = previousSegments;
      session._pendingChatFeedback = previousFeedback;
      return '表情未保存，请重试。';
    }
    if (recorded) {
      if (remove && _appProviders?.agentContact?.available(session.agentId, session.id) != true) {
        _cancelChatFeedbackProbe();
      } else {
        _scheduleChatFeedback(session);
      }
    }
    _notifySafely();
    return null;
  }
}
