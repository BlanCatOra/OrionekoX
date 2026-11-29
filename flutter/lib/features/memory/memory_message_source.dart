import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_compaction_originals.dart';

const memoryMessageUnavailable = '这条来源当前不可用。';

OxChatReadingSource? locateMemoryMessageSource(
  OxAppProviders? providers,
  OxChatRuntimeController? runtime, {
  required String agent,
  required String session,
  required String turn,
  String digest = '',
}) {
  if (session.isEmpty ||
      turn.isEmpty ||
      providers?.activeAgentById(agent) == null) {
    return null;
  }
  final source = runtime?.locateMessageForReading(
    agentId: agent,
    sessionId: session,
    messageId: turn,
  );
  return matchesMemoryMessageSource(source, digest) ? source : null;
}

bool matchesMemoryMessageSource(OxChatReadingSource? source, String digest) {
  if (digest.isEmpty) return true;
  final message = source?.message;
  return message != null &&
      message.deliveryState == 'sent' &&
      OxMemoryRecord.digestSourceMessage(message.text) == digest;
}

String memoryMessageAction(OxChatReadingSource source) {
  if (source.message.localOriginalCount > 0) return '查看压缩前原文';
  return source.archived ? '阅读压缩前原文' : '阅读来源消息';
}

/// 面板打开前和每次状态变化时，从原会话重新读取同一条消息。
Future<void> showMemoryMessageSource(
  BuildContext context, {
  required OxAppProviders providers,
  required OxChatRuntimeController runtime,
  required OxChatReadingSource opened,
  required OxChatReadingSource? Function() resolve,
}) async {
  if (ModalRoute.isCurrentOf(context) != true) return;
  final address = (
    opened.session.agentId,
    opened.session.id,
    opened.message.id,
  );
  OxChatReadingSource? current() {
    final source = resolve();
    if (source == null ||
        (source.session.agentId, source.session.id, source.message.id) !=
            address) {
      return null;
    }
    return source;
  }

  final source = current();
  if (source == null) {
    OxToast.show(context, memoryMessageUnavailable);
    return;
  }
  if (source.message.localOriginalCount > 0) {
    await showCompactionOriginals(
      context,
      runtime,
      source.session,
      source.message,
      accessChanges: providers,
      canRead: () => identical(current()?.message, source.message),
    );
    return;
  }
  await OxSheet.show<void>(
    context,
    title: source.archived ? '压缩前的来源消息' : '来源消息',
    bodyHandlesScroll: true,
    child: ListenableBuilder(
      listenable: Listenable.merge([providers, runtime]),
      builder: (sheet, _) {
        final latest = current();
        if (latest == null) return const Text(memoryMessageUnavailable);
        final message = latest.message;
        final visible = message.visibleTextAt(
          DateTime.now().millisecondsSinceEpoch,
        );
        final text =
            latest.archived &&
                visible.isEmpty &&
                message.text.isEmpty &&
                message.deliveryState == 'sent' &&
                !message.awaitingSegmentCommit
            ? message.rawMarkdown
            : visible;
        if (text.isEmpty) return const Text('这条来源消息没有可阅读的正文。');
        return OxExcerptReader(
          text: text,
          searchLabel: '查找来源原文',
          style: OxThemeScope.of(sheet).typography.body,
        );
      },
    ),
  );
}
