part of 'chat_runtime_state.dart';

List<OxChatAttachment> _mergeDraftAttachments(
  List<OxChatAttachment>? previous,
  List<OxChatAttachment> added,
) {
  final merged = [...?previous];
  for (final file in added) {
    final index = merged.indexWhere((item) => item.path == file.path);
    if (index < 0) {
      merged.add(file);
    } else {
      merged[index] = file;
    }
  }
  return merged;
}

extension OxSharedChatDraft on OxChatRuntimeController {
  String savedDraftOf(String session) => _drafts[session] ?? '';
  int draftAttachmentCount(String session) =>
      _pendingAttachments[session]?.length ?? 0;
  bool hasAcceptedShare(String id) => id.isNotEmpty && _acceptedShare == id;

  bool canReceiveShare(OxChatSessionMeta session) =>
      sessions.contains(session) &&
      (_appProviders == null ||
          _appProviders.activeAgentById(session.agentId) != null);

  /// 系统截图选目标时，只显示已配置的 API 模型图片能力。
  bool? configuredShareImageSupport(OxChatSessionMeta session) {
    final providers = _appProviders;
    if (providers == null ||
        session.usesDesktopSettings ||
        !sessions.contains(session)) {
      return null;
    }
    final agent = providers.activeAgentById(session.agentId);
    if (agent == null || providers.agentUsesHarness(agent)) return null;
    final provider = providers.resolveProviderForAgent(agent);
    if (provider == null || !provider.isConfigured) return null;
    final model = providers.resolveEffectiveModel(
      agentId: session.agentId,
      modelOverride: session.modelOverride,
    );
    final explicit = provider.modelCapabilities[model];
    if (explicit != null) return explicit.supportsVision;
    if (provider.modelCapabilities.isEmpty &&
        model == provider.selectedModel.trim()) {
      // 与发送入口一致，旧版开关只适用于 Provider 的选中模型。
      return provider.supportsVision;
    }
    return null;
  }

  /// 对话归属、文字、附件和系统交付回执在同一次写入中确认。
  String? appendSystemShare({
    required String id,
    required OxChatSessionMeta session,
    required String agent,
    required String text,
    String? visibleDraft,
    OxChatAttachment? attachment,
    List<OxChatAttachment> attachments = const [],
  }) {
    if (id.isEmpty) return '系统分享已失效。';
    return _appendShare(
      session: session,
      agent: agent,
      text: text,
      visibleDraft: visibleDraft,
      attachments: [?attachment, ...attachments],
      deliveryId: id,
    );
  }

  String? appendLocalText({
    required OxChatSessionMeta session,
    required String agent,
    required String text,
    String? visibleDraft,
  }) => _appendShare(
    session: session,
    agent: agent,
    text: text,
    visibleDraft: visibleDraft,
  );

  String? useAttachmentPassage({
    required OxChatSessionMeta session,
    required OxChatAttachment source,
    required String text,
    String? messageId,
    String? visibleDraft,
  }) {
    if (_disposed ||
        activeSessionId != session.id ||
        !canReceiveShare(session)) {
      return '原会话已更改。';
    }
    final inSource = messageId == null
        ? (_pendingAttachments[session.id]?.contains(source) ?? false)
        : messagesOf(session.id).any(
            (row) => row.id == messageId && row.attachments.contains(source),
          );
    if (!inSource) return '原附件已移除或更换。';
    return _appendShare(
      session: session,
      agent: session.agentId,
      text: text,
      visibleDraft: visibleDraft,
      replacePending: messageId == null ? source : null,
    );
  }

  String? appendLocalAttachment({
    required OxChatSessionMeta session,
    required String agent,
    required OxChatAttachment attachment,
    String? visibleDraft,
  }) => _appendShare(
    session: session,
    agent: agent,
    text: '',
    attachments: [attachment],
    visibleDraft: visibleDraft,
  );

  String? appendLocalAttachments({
    required OxChatSessionMeta session,
    required List<OxChatAttachment> attachments,
    required String visibleDraft,
  }) => _appendShare(
    session: session,
    agent: session.agentId,
    text: '',
    attachments: attachments,
    visibleDraft: visibleDraft,
  );

  String? _appendShare({
    required OxChatSessionMeta session,
    required String agent,
    required String text,
    String? visibleDraft,
    String? deliveryId,
    List<OxChatAttachment> attachments = const [],
    OxChatAttachment? replacePending,
  }) {
    if (_disposed || !canReceiveShare(session) || session.agentId != agent) {
      return '目标会话已更改，请重新选择。';
    }
    if (deliveryId != null && hasAcceptedShare(deliveryId)) return null;
    if (text.trim().isEmpty && attachments.isEmpty) return '没有可加入草稿的内容。';
    final previous = _drafts[session.id];
    final original = visibleDraft ?? previous ?? '';
    final separatorLength = original.isNotEmpty && text.isNotEmpty ? 2 : 0;
    if (original.length + separatorLength + text.length >
        OxChatRuntimeController.maxDraftChars) {
      return '加入后将超过草稿的 ${OxChatRuntimeController.maxDraftChars} 字符上限。';
    }
    final combined = text.isEmpty
        ? original
        : original.isEmpty
        ? text
        : '$original\n\n$text';
    final files = _pendingAttachments[session.id];
    final merged = _mergeDraftAttachments(files, attachments);
    if (attachments.isNotEmpty &&
        _appProviders?.agentUsesHarness(_appProviders.resolveAgent(agent)) ==
            true &&
        merged.length > OxHarnessAttachment.countLimit) {
      return '这条消息最多可带 ${OxHarnessAttachment.countLimit} 个附件。';
    }
    final previousReceipt = _acceptedShare;
    if (deliveryId != null) _acceptedShare = deliveryId;
    if (combined.isNotEmpty) _drafts[session.id] = combined;
    if (attachments.isNotEmpty) {
      _pendingAttachments[session.id] = merged;
    }
    if (replacePending != null) {
      final remaining = [...?files]..remove(replacePending);
      if (remaining.isEmpty) {
        _pendingAttachments.remove(session.id);
      } else {
        _pendingAttachments[session.id] = remaining;
      }
    }
    try {
      _persistNow();
      // 旧版明文凭据迁移时普通保存可能延迟。落盘后才可移除系统交付项。
      final stored = _persistence?.loadSync();
      if (stored != null) {
        final drafts = stored['chatDrafts'];
        final pending = stored['chatPendingAttachments'];
        final rows = pending is Map ? pending[session.id] : null;
        if ((deliveryId != null && stored['chatAcceptedShare'] != deliveryId) ||
            (attachments.isNotEmpty &&
                (rows is! List ||
                    !merged.every(
                      (file) => rows.any(
                        (item) =>
                            item is Map &&
                            item['id'] == file.id &&
                            item['path'] == file.path,
                      ),
                    ))) ||
            (replacePending != null &&
                (rows is List ? rows.length : 0) != files!.length - 1) ||
            (combined.isNotEmpty &&
                (drafts is! Map || drafts[session.id] != combined))) {
          throw const FileSystemException('草稿等待写入');
        }
      }
    } catch (_) {
      _acceptedShare = previousReceipt;
      if (previous == null) {
        _drafts.remove(session.id);
      } else {
        _drafts[session.id] = previous;
      }
      if (files == null) {
        _pendingAttachments.remove(session.id);
      } else {
        _pendingAttachments[session.id] = files;
      }
      _persistSafely();
      return '草稿未保存，请稍后重试或检查存储空间。';
    }
    _notifySafely();
    return null;
  }
}
