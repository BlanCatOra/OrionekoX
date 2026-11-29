import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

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
    this.onOpenConversation,
    this.runtime,
  });

  final OxMemoryStore? store;
  final String agent;
  final String model;
  final MemoryRecallController recall;
  final TextEditingController input;
  final OxMemoryChatTitles? chatTitles;
  final MemoryRecallOpenMatch? onOpenMatch;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final void Function(OxMemoryRecord record, String query)? onOpenConversation;
  final OxChatRuntimeController? runtime;

  Set<(String, String)> _sourcesNeedingReview(Iterable<OxMemoryFtsHit> hits) {
    final runtime = this.runtime;
    final store = this.store;
    if (runtime == null || store == null) return const {};
    final targets = {for (final hit in hits) (hit.id, hit.layer)};
    if (targets.isEmpty) return const {};
    final records = store.recordsOf(agent);
    late final available = runtime.memorySourceCheck(agent, records);
    return {
      for (final record in records)
        if (targets.contains((record.id, record.layer.key)) &&
            OxCoreMemory.sourceNeedsReview(record, available))
          (record.id, record.layer.key),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final result = recall.result;
    final comparison = result?.comparison;
    final query = recall.query;
    final hits = result?.hits ?? const <OxMemoryFtsHit>[];
    Map<String, String> sourceTitles() => chatTitles?.call(agent) ?? const {};
    final canOpen =
        onOpenMatch != null ||
        onOpenSource != null ||
        onOpenConversation != null;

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
        recall.search(store, agent, model, input.text, runtime: runtime);
      }
    }

    void open(OxMemoryFtsHit hit) {
      if (result != recall.result || input.text.trim() != query) return;
      try {
        final record = store?.resolveRecallHit(agent, hit);
        if (record == null) {
          final summary = recall.sessionSummary(hit);
          final callback = onOpenConversation;
          if (summary != null && callback != null) {
            callback(summary, query);
          } else {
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

    Future<void> showComparison(OxMemoryRecallComparison comparison) async {
      if (result == null) return;
      final name = comparison.model == OxBgePackage.graniteModel ? 'Granite' : 'BGE';
      final selected = await OxSheet.show<OxMemoryFtsHit>(
        context,
        title: '$name 与关键词对照',
        child: ListenableBuilder(
          listenable: Listenable.merge([recall, input, runtime]),
          builder: (sheet, _) {
            if (result != recall.result || input.text.trim() != query) {
              return Text('查询结果已更新，请重新打开对照。', style: t.typography.bodyMuted);
            }
            return _RecallComparison(
              comparison: comparison,
              documents: result.documents,
              bgeProblem: result.bgeProblem,
              query: query,
              titles: sourceTitles(),
              sourcesNeedingReview: _sourcesNeedingReview(
                comparison.keywords.followedBy(comparison.bgeCandidates),
              ),
              onOpen: canOpen ? (hit) => Navigator.of(sheet).pop(hit) : null,
            );
          },
        ),
      );
      if (selected != null && context.mounted) open(selected);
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
          if (comparison != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: OxButton(
                label: '查看检索对照',
                icon: Icons.compare_arrows_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: () => showComparison(comparison),
              ),
            ),
            SizedBox(height: t.spacing.sm),
          ],
          if (hits.isEmpty)
            Text('未命中相关记忆', style: t.typography.body)
          else
            ListenableBuilder(
              listenable: Listenable.merge([runtime]),
              builder: (_, _) => _RecallHitList(
                hits: hits,
                query: query,
                titles: sourceTitles(),
                sourcesNeedingReview: _sourcesNeedingReview(hits),
                onOpen: canOpen ? open : null,
              ),
            ),
        ],
      ],
    );
  }
}

class _RecallComparison extends StatelessWidget {
  const _RecallComparison({
    required this.comparison,
    required this.documents,
    required this.bgeProblem,
    required this.query,
    required this.titles,
    required this.onOpen,
    required this.sourcesNeedingReview,
  });

  final OxMemoryRecallComparison comparison;
  final int documents;
  final String? bgeProblem;
  final String query;
  final Map<String, String> titles;
  final ValueChanged<OxMemoryFtsHit>? onOpen;
  final Set<(String, String)> sourcesNeedingReview;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final threshold = comparison.minSimilarity;
    final name = comparison.model == OxBgePackage.graniteModel ? 'Granite' : 'BGE';
    final candidates = comparison.bgeCandidates;
    final passing = candidates
        .where((hit) => hit.similarity! >= threshold)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '共检索 $documents 条记忆，每组最多显示 ${comparison.limit} 条',
          style: t.typography.bodyMuted,
        ),
        SizedBox(height: t.spacing.md),
        Text(
          '关键词 · ${comparison.keywords.length} 条',
          style: t.typography.cardTitle,
        ),
        SizedBox(height: t.spacing.sm),
        if (comparison.keywords.isEmpty)
          Text('未找到关键词匹配。', style: t.typography.bodyMuted)
        else
          _RecallHitList(
            hits: comparison.keywords,
            query: query,
            titles: titles,
            onOpen: onOpen,
            sourcesNeedingReview: sourcesNeedingReview,
          ),
        SizedBox(height: t.spacing.md),
        Text('$name 语义候选', style: t.typography.cardTitle),
        SizedBox(height: t.spacing.sm),
        if (bgeProblem case final problem?)
          Text('$name 不可用。$problem', style: t.typography.bodyMuted)
        else if (candidates.isEmpty)
          Text('没有可比较的向量。', style: t.typography.bodyMuted)
        else ...[
          Text(
            '${candidates.length} 条候选中有 $passing 条达到召回阈值 ${threshold.toStringAsFixed(2)}',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: t.spacing.sm),
          _RecallHitList(
            hits: candidates,
            query: query,
            titles: titles,
            onOpen: onOpen,
            sourcesNeedingReview: sourcesNeedingReview,
            threshold: threshold,
          ),
        ],
      ],
    );
  }
}

class _RecallHitList extends StatelessWidget {
  const _RecallHitList({
    required this.hits,
    required this.query,
    required this.titles,
    required this.onOpen,
    required this.sourcesNeedingReview,
    this.threshold,
  });

  final List<OxMemoryFtsHit> hits;
  final String query;
  final Map<String, String> titles;
  final ValueChanged<OxMemoryFtsHit>? onOpen;
  final Set<(String, String)> sourcesNeedingReview;
  final double? threshold;

  @override
  Widget build(BuildContext context) => OxCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (index, hit) in hits.indexed)
          OxListTile(
            title: hit.snippet,
            matchQuery: query,
            subtitle: [
              if (hit.recallPaused) memoryRecallPausedLabel,
              if (sourcesNeedingReview.contains((hit.id, hit.layer)))
                memorySourceReviewLabel,
              if (hit.sourceSession.isNotEmpty)
                memorySourceLabel(hit.sourceSession, titles),
              hit.layer,
              if ((threshold, hit.similarity) case (
                final cutoff?,
                final score?,
              )) ...[
                '余弦相似度 ${score.toStringAsFixed(4)}',
                if (score < cutoff) '低于召回阈值',
              ] else ...[
                hit.matchLabel,
                if (!hit.isLiteral) hit.scoreLabel,
              ],
            ].join(' · '),
            showDivider: index < hits.length - 1,
            showChevron: onOpen != null,
            onTap: onOpen == null ? null : () => onOpen!(hit),
          ),
      ],
    ),
  );
}
