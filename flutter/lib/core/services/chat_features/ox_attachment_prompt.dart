const oxAttachmentOnlyPrompt = '请查看我发送的附件。';

/// 旧聊天仅存了渲染后的提示；具有同一文案的旧附件消息无法证明附有手写说明。
bool oxHasAuthoredPrompt(
  String body, {
  required bool hasAttachments,
  bool? suppliedCaption,
}) =>
    body.trim().isNotEmpty &&
    (!hasAttachments || (suppliedCaption ?? body != oxAttachmentOnlyPrompt));
