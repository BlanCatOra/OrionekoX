part of 'chat_runtime_state.dart';

/// 群聊的一名成员使用独立会话标识和截至本轮的群消息快照。
class OxGroupMemberDispatch {
  const OxGroupMemberDispatch({
    required this.task,
    required this.title,
    required this.history,
    required this.attachments,
    required this.checkpoint,
  });

  final OxChatTaskRef task;
  final String title;
  final List<OxChatMessage> history;
  final List<OxChatAttachment> attachments;
  final void Function(OxChatMessage reply) checkpoint;
}

extension OxChatGroupDispatch on OxChatRuntimeController {
  Future<bool> sendGroupMemberMessage(String text) {
    final dispatch = _groupDispatch;
    if (dispatch == null ||
        activeSessionId != dispatch.task.session ||
        activeSession.agentId != dispatch.task.agent ||
        messages.any((message) => message.id == dispatch.task.turn)) {
      return Future.value(false);
    }
    return _sendConfiguredMessage(
      text,
      source: OxChatInputSource.group,
      backgroundTask: dispatch.task,
    );
  }

  void stopGroupMemberMessage() {
    final dispatch = _groupDispatch;
    if (dispatch == null) return;
    if (_activeOperationToken != null) {
      stopStream();
      return;
    }
    final pending = _pendingApprovals[dispatch.task.message];
    if (pending != null) pending.reply.deliveryState = 'interrupted';
    _cancelBackgroundTurn(dispatch.task, OxChatInputSource.group);
  }
}
