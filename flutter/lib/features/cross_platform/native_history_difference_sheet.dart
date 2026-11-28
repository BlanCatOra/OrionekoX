import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'native_conversation_reader.dart';

Future<bool?> showNativeHistoryDifference(
  BuildContext context,
  OxNativeHistoryDifference difference,
  ValueListenable<bool> current,
) {
  bool? readingPhone;
  return OxSheet.show<bool>(
    context,
    title: '对话差异',
    child: ValueListenableBuilder<bool>(
      valueListenable: current,
      builder: (context, available, _) => StatefulBuilder(
        builder: (context, update) {
          if (!available) return const Text('当前对话或连接已更改。');
          final cli = oxBrowsableNativeClis[difference.target.harness]!;
          final ubuntu = difference.target.endpoint == oxContainerHarnessEndpoint;
          final remote = difference.preview.messages;
          if (readingPhone case final phone?) {
            final rows = phone ? difference.local : remote;
            final index = phone
                ? difference.localIndex
                : difference.remoteIndex;
            return OxNativeConversationReader(
              messages: rows,
              cliName: cli,
              initialMessage: index < rows.length ? index : null,
              onBack: () => update(() => readingPhone = null),
            );
          }
          final t = OxThemeScope.of(context);
          Widget side(
            String title,
            List<OxNativeMessage> rows,
            int index,
            bool phone,
          ) {
            final row = index < rows.length ? rows[index] : null;
            return OxListTile(
              title: row == null
                  ? title
                  : '$title · ${row.isUser ? '用户' : cli} · 第 ${index + 1} 条',
              subtitle: row?.text.characters.take(160).toString() ?? '此处已到对话末尾',
              showChevron: rows.isNotEmpty,
              showDivider: phone,
              onTap: rows.isEmpty
                  ? null
                  : () => update(() => readingPhone = phone),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    side(
                      ubuntu ? 'Ox 聊天' : '手机',
                      difference.local,
                      difference.localIndex,
                      true,
                    ),
                    side(
                      ubuntu ? 'Ubuntu 终端' : '电脑',
                      remote,
                      difference.remoteIndex,
                      false,
                    ),
                  ],
                ),
              ),
              SizedBox(height: t.spacing.md),
              OxButton(
                label: ubuntu ? '另存 Ubuntu 对话' : '另存电脑对话',
                onPressed: () => Navigator.pop(context, true),
              ),
              OxButton(
                label: '返回聊天',
                tone: OxButtonTone.ghost,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          );
        },
      ),
    ),
  );
}
