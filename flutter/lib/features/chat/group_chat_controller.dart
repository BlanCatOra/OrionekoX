import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_group_conversation_store.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show OxHarnessDigest;
import 'package:orionekox/core/services/ox_notification_sync_service.dart';

import 'chat_runtime_state.dart';

/// 群聊按群排队，成员分别使用其已有的模型配置和独立的宿主会话。
class OxGroupChatController extends ChangeNotifier {
  OxGroupChatController(this.providers)
    : store = OxGroupConversationStore(persistence: providers.persistence) {
    _restore();
    providers.addListener(_checkMemberAvailability);
  }

  void _restore() {
    try {
      store.restoreSync(providers.persistence?.loadSync() ?? const {});
      loadingError = null;
    } on Exception {
      loadingError = '群聊记录暂不可用。';
    }
  }

  void refresh() {
    if (_draining.isNotEmpty || providers.persistence == null) return;
    _restore();
    notifyListeners();
  }

  final OxAppProviders providers;
  final OxGroupConversationStore store;
  String? loadingError;
  final _workers = <String, _GroupWorker>{};
  final _draining = <String>{};
  final _errors = <String, String>{};
  bool _disposed = false;

  bool memberAvailable(String agentId) =>
      providers.activeAgentById(agentId) != null;

  bool isRunning(String groupId) => _draining.contains(groupId);
  String? problem(String groupId) => _errors[groupId];

  OxChatRuntimeController? activeMember(String groupId, String memberRunId) {
    final worker = _workers[groupId];
    return worker?.task.message == memberRunId ? worker?.runtime : null;
  }

  String? groupForTask(OxChatTaskRef task) {
    for (final entry in _workers.entries) {
      if (entry.value.task == task) return entry.key;
    }
    return null;
  }

  OxGroupConversation create({
    required String title,
    required List<OxGroupMember> members,
    String? legacyGroupId,
    List<Map<String, dynamic>> legacyMessages = const [],
  }) {
    final group = store.create(
      title: title,
      members: members,
      legacyGroupId: legacyGroupId,
      legacyMessages: legacyMessages,
    );
    notifyListeners();
    return group;
  }

  void update(
    String id, {
    required String title,
    required List<OxGroupMember> members,
  }) {
    if (isRunning(id)) throw StateError('请先结束本轮回复。');
    store.update(id, title: title, members: members);
    notifyListeners();
  }

  void remove(String id) {
    if (isRunning(id)) throw StateError('请先结束本轮回复。');
    if (store.remove(id)) notifyListeners();
  }

  void saveDraft(String id, OxGroupDraft draft) {
    if (_disposed || store.byId(id) == null) return;
    store.saveDraft(id, draft);
  }

  void send(String id, OxGroupDraft draft) {
    store.enqueue(
      id,
      text: draft.text,
      attachments: draft.attachments,
      quote: draft.quote,
      isEligible: memberAvailable,
    );
    notifyListeners();
    unawaited(_drain(id));
  }

  void retry(String id, String runId, {String? memberRunId}) {
    final changed = store.retry(
      id,
      runId,
      memberRunId: memberRunId,
      isEligible: memberAvailable,
    );
    if (changed.isEmpty && !_errors.containsKey(id)) return;
    notifyListeners();
    unawaited(_drain(id));
  }

  void cancel(String id, String runId, {String? memberRunId}) {
    final worker = _workers[id];
    ({String id, int attempt, Map<String, dynamic> reply})? checkpoint;
    if (worker != null &&
        worker.task.turn == runId &&
        (memberRunId == null || memberRunId == worker.task.message)) {
      worker.runtime.stopGroupMemberMessage();
      if (worker.reply case final reply?) {
        checkpoint = (
          id: worker.task.message,
          attempt: worker.attempt,
          reply: reply.toJson(),
        );
      }
    }
    if (store.cancel(
      id,
      runId,
      memberRunId: memberRunId,
      checkpoint: checkpoint,
    )) {
      notifyListeners();
    }
  }

  void checkpoint() {
    for (final worker in _workers.values) {
      worker.runtime.checkpointActiveReply();
    }
  }

  void _checkMemberAvailability() {
    for (final entry in _workers.entries.toList(growable: false)) {
      final task = entry.value.task;
      if (memberAvailable(task.agent)) continue;
      try {
        cancel(entry.key, task.turn, memberRunId: task.message);
      } on Exception {
        entry.value.runtime.stopGroupMemberMessage();
      }
    }
  }

  Future<void> _drain(String id) async {
    if (_disposed || !_draining.add(id)) return;
    _errors.remove(id);
    notifyListeners();
    try {
      while (!_disposed) {
        final group = store.byId(id);
        if (group == null) break;
        final queued = group.runs
            .expand((run) => run.members.map((member) => (run, member)))
            .where((row) => row.$2.state == OxGroupMemberState.queued)
            .firstOrNull;
        if (queued == null) break;
        final (run, pending) = queued;
        final member = store.startMember(
          id,
          run.id,
          pending.id,
          isEligible: memberAvailable,
        );
        if (member == null) {
          if (!store.cancel(id, run.id, memberRunId: pending.id)) break;
          continue;
        }
        await _sendMember(group, run, member);
      }
    } catch (_) {
      _errors[id] = '群聊记录暂未保存，请重试。';
    } finally {
      _draining.remove(id);
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _sendMember(
    OxGroupConversation group,
    OxGroupRun run,
    OxGroupMemberRun member,
  ) async {
    final task = (
      agent: member.agentId,
      session:
          'group_member_${OxHarnessDigest.sha256Hex(jsonEncode([group.id, member.agentId]))}',
      turn: run.id,
      message: member.id,
    );
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      groupDispatch: OxGroupMemberDispatch(
        task: task,
        title: group.title,
        history: _historyFor(group, run, member.agentId),
        attachments: _attachments(run.attachments),
        checkpoint: (reply) {
          if (reply.deliveryState == 'sent' &&
              reply.approvalStatus != OxApprovalStatus.pending) {
            store.finishMember(
              group.id,
              run.id,
              member.id,
              attempt: member.attempt,
              state: OxGroupMemberState.complete,
              reply: reply.toJson(),
            );
          } else {
            store.checkpointMember(
              group.id,
              run.id,
              member.id,
              attempt: member.attempt,
              reply: reply.toJson(),
            );
          }
        },
      ),
    );
    final worker = _GroupWorker(task, runtime, member.attempt);
    _workers[group.id] = worker;
    final done = Completer<void>();
    var returned = false;
    void update() {
      if (!_disposed) notifyListeners();
      if (!done.isCompleted &&
          returned &&
          runtime.phase != OxStreamPhase.streaming &&
          runtime.phase != OxStreamPhase.reconnecting &&
          !runtime.hasPendingApproval(task.session)) {
        done.complete();
      }
    }

    runtime.addListener(update);
    try {
      final accepted = await runtime.sendGroupMemberMessage(
        _quotedText(run.text, run.quote),
      );
      returned = true;
      update();
      await done.future;
      if (_disposed) return;
      final reply = worker.reply;
      final state = switch (reply?.deliveryState) {
        'sent' when accepted => OxGroupMemberState.complete,
        'interrupted' => OxGroupMemberState.interrupted,
        _ => OxGroupMemberState.failed,
      };
      store.finishMember(
        group.id,
        run.id,
        member.id,
        attempt: member.attempt,
        state: state,
        reply: reply?.toJson(),
        error: state == OxGroupMemberState.complete
            ? null
            : runtime.lastErrorMessage,
      );
    } finally {
      runtime.removeListener(update);
      _workers.remove(group.id);
      runtime.dispose();
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    providers.removeListener(_checkMemberAvailability);
    for (final worker in _workers.values.toList(growable: false)) {
      worker.runtime.stopGroupMemberMessage();
    }
    super.dispose();
  }
}

class _GroupWorker {
  const _GroupWorker(this.task, this.runtime, this.attempt);

  final OxChatTaskRef task;
  final OxChatRuntimeController runtime;
  final int attempt;

  OxChatMessage? get reply =>
      runtime.messages.where((row) => row.id == task.message).firstOrNull;
}

List<OxChatAttachment> _attachments(List<Map<String, dynamic>> rows) => [
  for (final row in rows) OxChatAttachment.fromJson(row),
];

String _quotedText(String text, Map<String, dynamic>? quote) {
  final body = quote?['text'];
  if (body is! String || body.trim().isEmpty) return text;
  final sender = quote?['sender'];
  final author = sender is String && sender.trim().isNotEmpty ? sender : '群成员';
  return '（引用「$author」）\n$body\n\n$text';
}

List<OxChatMessage> _historyFor(
  OxGroupConversation group,
  OxGroupRun target,
  String agentId,
) {
  final history = <OxChatMessage>[];
  for (final row in group.legacyMessages) {
    final text = row['text'];
    final id = row['id'];
    final role = row['role'];
    if (text is! String ||
        text.trim().isEmpty ||
        id is! String ||
        (role != 'user' && role != 'assistant')) {
      continue;
    }
    final own = role == 'assistant' && row['senderAgentId'] == agentId;
    history.add(
      OxChatMessage(
        id: id,
        isUser: !own,
        text: role == 'user' || own ? text : _peerText(row['sender'], text),
        createdAtMs: row['createdAtMs'] is int
            ? row['createdAtMs'] as int
            : null,
      ),
    );
  }
  for (final run in group.runs) {
    if (run.id == target.id) break;
    final completed = run.members.where(
      (member) =>
          member.state == OxGroupMemberState.complete && member.reply != null,
    );
    if (completed.isEmpty) continue;
    history.add(
      OxChatMessage(
        id: run.id,
        isUser: true,
        text: _quotedText(run.text, run.quote),
        attachments: _attachments(run.attachments),
        createdAtMs: run.createdAtMs,
      ),
    );
    for (final member in completed) {
      final reply = OxChatMessage.fromJson(member.reply!);
      if (member.agentId == agentId) {
        history.add(reply);
      } else if (reply.text.trim().isNotEmpty) {
        history.add(
          OxChatMessage(
            id: 'peer_${member.id}',
            isUser: true,
            text: _peerText(member.name, reply.text),
            createdAtMs: reply.createdAtMs,
          ),
        );
      }
    }
  }
  return history;
}

String _peerText(Object? name, String text) =>
    '[群成员「${name is String && name.isNotEmpty ? name : '未记录姓名'}」的历史发言]\n$text';
