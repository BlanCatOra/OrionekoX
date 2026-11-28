import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_labels.dart';
import 'memory_recall_controller.dart';

typedef MemoryRecallOpenMatch = void Function(
  OxMemoryRecord record,
  String query,
  double scrollOffset,
);

class MemoryRecallPanel extends StatelessWidget {
  const MemoryRecallPanel({
    super.key,
    required this.store,
    required this.agent,
    required this.model,
    required this.recall,
    required this.input,
    this.chatTitles,
    this.onOpenMatch,
    this.onOpenSource,
    this.onSearch,
    this.openConversationHit,
  });

  final OxMemoryStore? store;
  final String agent;
  final String model;
  final MemoryRecallController recall;
  final TextEditingController input;
  final OxMemoryChatTitles? chatTitles;
  final MemoryRecallOpenMatch? onOpenMatch;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final ValueChanged<String>? onSearch;
  final bool Function(OxMemoryFtsHit hit, String query)? openConversationHit;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final result = recall.result;
    final query = recall.query;
    final hits = result?.hits ?? const <OxMemoryFtsHit>[];
    final titles = hits.isEmpty
        ? const <String, String>{}
        : chatTitles?.call(agent) ?? const <String, String>{};
    final canOpen = onOpenMatch != null || onOpenSource != null || openConversationHit != null;

    if (hits.isNotEmpty && recall.returnOffset > 0) {
      final offset = recall.returnOffset;
      recall.returnOffset = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || result != recall.result) return;
        final position = Scrollable.maybeOf(context)?.position;
        if (position != null && position.hasContentDimensions) {
          position.jumpTo(
            offset.clamp(position.minScrollExtent, position.maxScrollExtent),
          );
        }
      });
    }

    void search() {
      if (store != null && input.text.trim().isNotEmpty && !recall.loading) {
        final search = onSearch;
        if (search != null) {
          search(input.text);
        } else {
          recall.search(store, agent, model, input.text);
        }
      }
    }

    void open(OxMemoryFtsHit hit) {
      if (result != recall.result || input.text.trim() != query) return;
      try {
        final record = store?.resolveRecallHit(agent, hit);
        if (record == null) {
          if (openConversationHit?.call(hit, query) != true) {
            OxToast.show(context, '当前无法打开这条记忆。');
          }
        } else if (onOpenMatch case final callback?) {
          callback(
            record,
            query,
            Scrollable.maybeOf(context)?.position.pixels ?? 0,
          );
        } else {
          onOpenSource?.call(record);
        }
      } on OxMemoryStorageException catch (error) {
        OxToast.show(context, error.message);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OxTextField(
                controller: input,
                semanticLabel: '检索记忆',
                hint: '搜索记忆',
                prefixIcon: Icons.search_rounded,
                showClearButton: true,
                textInputAction: TextInputAction.search,
                onChanged: recall.edit,
                onSubmitted: (_) => search(),
              ),
            ),
            SizedBox(width: t.spacing.sm),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: input,
              builder: (_, value, _) => OxButton(
                label: '检索',
                onPressed:
                    store != null &&
                        value.text.trim().isNotEmpty &&
                        !recall.loading
                    ? search
                    : null,
              ),
            ),
          ],
        ),
        if (store == null ||
            recall.loading ||
            recall.error != null ||
            result != null)
          SizedBox(height: t.spacing.md),
        if (store == null)
          Text('未接入记忆库，无法执行检索。', style: t.typography.bodyMuted)
        else if (recall.loading)
          Text('正在检索记忆…', style: t.typography.bodyMuted)
        else if (recall.error case final error?)
          Text(error, style: t.typography.bodyMuted)
        else if (result != null) ...[
          Text(
            hits.isEmpty
                ? result.description
                : '命中 ${hits.length} 条 · ${result.description}',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: t.spacing.sm),
          if (hits.isEmpty)
            Text('未命中相关记忆', style: t.typography.body)
          else
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < hits.length; i++)
                    OxListTile(
                      title: hits[i].snippet,
                      matchQuery: query,
                      subtitle: [
                        if (hits[i].recallPaused) memoryRecallPausedLabel,
                        if (hits[i].sourceSession.isNotEmpty)
                          memorySourceLabel(hits[i].sourceSession, titles),
                        hits[i].layer,
                        hits[i].matchLabel,
                        if (!hits[i].isLiteral) hits[i].scoreLabel,
                      ].join(' · '),
                      showDivider: i < hits.length - 1,
                      showChevron: canOpen,
                      onTap: canOpen ? () => open(hits[i]) : null,
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
