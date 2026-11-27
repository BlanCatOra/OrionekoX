part of 'chat_runtime_state.dart';

extension OxSharedChatDraft on OxChatRuntimeController {
  String savedDraftOf(String session) => _drafts[session] ?? '';
  int draftAttachmentCount(String session) =>
      _pendingAttachments[session]?.length ?? 0;
  bool hasAcceptedShare(String id) => id.isNotEmpty && _acceptedShare == id;

  bool canReceiveShare(OxChatSessionMeta session) =>
      sessions.contains(session) &&
      (_appProviders == null ||
          _appProviders.activeAgentById(session.agentId) != null);

  /// 对话归属、文字、附件和系统交付回执在同一次写入中确认。
  String? appendSystemShare({
    required String id,
    required OxChatSessionMeta session,
    required String agent,
    required String text,
    String? visibleDraft,
    OxChatAttachment? attachment,
  }) {
    if (_disposed ||
        id.isEmpty ||
        !canReceiveShare(session) ||
        session.agentId != agent) {
      return '目标会话已更改，请重新选择。';
    }
    if (hasAcceptedShare(id)) return null;
    if (text.trim().isEmpty && attachment == null) return '没有可加入草稿的内容。';
    final previous = _drafts[session.id];
    final original = visibleDraft ?? previous ?? '';
    final combined = text.isEmpty
        ? original
        : original.isEmpty
        ? text
        : '$original\n\n$text';
    if (combined.length > OxChatRuntimeController.maxDraftChars) {
      return '加入后将超过草稿的 ${OxChatRuntimeController.maxDraftChars} 字符上限。';
    }
    final files = _pendingAttachments[session.id];
    if (attachment != null &&
        _appProviders?.agentUsesHarness(_appProviders.resolveAgent(agent)) ==
            true &&
        (files?.length ?? 0) >= OxHarnessAttachment.countLimit) {
      return '这条消息最多可带 ${OxHarnessAttachment.countLimit} 个附件。';
    }
    final previousReceipt = _acceptedShare;
    _acceptedShare = id;
    if (combined.isNotEmpty) _drafts[session.id] = combined;
    if (attachment != null) {
      _pendingAttachments[session.id] = [...?files, attachment];
    }
    try {
      _persistNow();
      // 旧版明文凭据迁移时普通保存可能延迟。落盘后才可移除系统交付项。
      if (_persistence != null &&
          _persistence.loadSync()['chatAcceptedShare'] != id) {
        throw const FileSystemException('草稿等待写入');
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
