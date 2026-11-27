import 'memory_labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:orionekox/features/memory/memory_recall_controller.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';

/// 召回测试。
///
/// 输入关键词后调用当前 Agent 的真实记忆检索，展示命中的片段、
/// 所属层与相关度。没有命中就如实说没有，不展示示例结果。
class RecallTestPage extends StatefulWidget {
  const RecallTestPage({super.key, this.providers, this.onOpenSource, this.onOpenMatch, this.initialQuery = '', this.chatTitles});
  final OxMemoryChatTitles? chatTitles;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final void Function(OxMemoryRecord, String)? onOpenMatch;
  final String initialQuery;

  /// 共享状态；传入后执行真实检索。
  final OxAppProviders? providers;

  @override
  State<RecallTestPage> createState() => _RecallTestPageState();
}

class _RecallTestPageState extends State<RecallTestPage> {
  final TextEditingController _queryCtrl = TextEditingController();

  final _recall = MemoryRecallController();
  String? _shownAgentId;
  String get _model => widget.providers?.embeddingModel ?? OxLocalLsa.model;
  void _displayRecall() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _recall.addListener(_displayRecall);
    _shownAgentId = widget.providers?.currentAgentId;
    widget.providers?.addListener(_onAgentChanged);
    if (widget.initialQuery.isNotEmpty) {
      _queryCtrl.text = widget.initialQuery;
      _runSearch(widget.initialQuery);
    }
  }

  @override
  void didUpdateWidget(covariant RecallTestPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers)) return;
    oldWidget.providers?.removeListener(_onAgentChanged);
    widget.providers?.addListener(_onAgentChanged);
    _resetRecall();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onAgentChanged);
    _recall.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onAgentChanged() {
    if (!mounted) return;
    if (_shownAgentId != widget.providers?.currentAgentId) {
      setState(_resetRecall);
    } else if (_recall.needsRefresh(widget.providers?.memoryStore, _model)) {
      _runSearch(_recall.query);
    }
  }

  void _resetRecall() {
    _shownAgentId = widget.providers?.currentAgentId;
    _recall.clear();
    _queryCtrl.clear();
  }

  Future<void> _runSearch(String query) => _recall.search(
    widget.providers?.memoryStore,
    widget.providers?.currentAgentId ?? '',
    _model,
    query,
  );

  void _openHit(OxMemoryFtsHit hit) {
    final providers = widget.providers;
    if (providers == null) return;
    try {
      final record = providers.memoryStore.resolveRecallHit(
        providers.currentAgentId,
        hit,
      );
      if (record == null) return;
      final openMatch = widget.onOpenMatch;
      if (openMatch != null) {
        openMatch(record, _recall.query);
      } else {
        widget.onOpenSource?.call(record);
      }
    } on OxMemoryStorageException catch (error) {
      OxToast.show(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final titles = widget.chatTitles?.call(widget.providers?.currentAgentId ?? '') ?? const <String, String>{};
    final hits = _recall.result?.hits;

    return OxPageScaffold(
      title: '召回测试',
      subtitle: hasLive ? '验证命中理由与相关度' : '未接入记忆库',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxTextField(
                label: '测试问题',
                hint: '输入关键词后点击检索',
                prefixIcon: Icons.search_rounded,
                controller: _queryCtrl,
                onChanged: (_) => setState(() {}),
              ),
              SizedBox(height: sp.sm),
              OxButton(
                label: '检索',
                icon: Icons.manage_search_rounded,
                expanded: true,
                onPressed: hasLive && _queryCtrl.text.trim().isNotEmpty
                    ? () => _runSearch(_queryCtrl.text.trim())
                    : null,
              ),
              if (!hasLive) ...[
                SizedBox(height: sp.xs),
                Text('未接入记忆库，无法执行检索。', style: t.typography.bodyMuted),
              ],
            ],
          ),
        ),
        if (_recall.result != null || _recall.error != null)
          Text(
            _recall.error ?? _recall.result!.description,
            style: t.typography.bodyMuted,
          ),
        if (_recall.loading) const Text('正在检索记忆…'),
        if (hits != null) ...[
          SizedBox(height: sp.md),
          if (hits.isEmpty)
            OxCard(
              child: Text(
                _recall.query.isEmpty
                    ? '请输入关键词。'
                    : '没有命中「${_recall.query}」的记忆。',
                style: t.typography.bodyMuted,
              ),
            )
          else ...[
            OxCitationStrip(
              heading: '命中溯源',
              onTapItem: widget.onOpenSource == null && widget.onOpenMatch == null
                  ? null
                  : (item) => _openHit(hits[item.index - 1]),
              items: <OxCitationItem>[
                for (var i = 0; i < hits.length; i++)
                  OxCitationItem(
                    index: i + 1,
                    title: '${hits[i].id} · ${hits[i].layer}',
                    subtitle: hits[i].matchLabel,
                  ),
              ],
              backgroundColor: t.colors.surfaceSubtle,
              borderColor: t.colors.borderDefault,
              indexBgColor: t.colors.accentSoft,
              indexFgColor: t.colors.accentInk,
              textColor: t.colors.contentPrimary,
              mutedColor: t.colors.contentSecondary,
              warningColor: t.colors.statusWarning,
              labelStyle: t.typography.label,
              monoStyle: t.typography.mono,
            ),
            SizedBox(height: sp.sm),
            Text('命中 ${hits.length} 条', style: t.typography.label),
            SizedBox(height: sp.sm),
            ...hits.map((hit) {
              final similarity = hit.similarity;
              return Padding(
                padding: EdgeInsets.only(bottom: sp.sm),
                child: OxCard(
                  highlighted: true,
                  onTap: widget.onOpenSource == null && widget.onOpenMatch == null
                      ? null
                      : () => _openHit(hit),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '命中 ${hit.id} · ${hit.layer}',
                              style: t.typography.cardTitle,
                            ),
                          ),
                          OxBadge(
                            label: hit.scoreLabel,
                            tone: OxBadgeTone.success,
                          ),
                        ],
                      ),
                      SizedBox(height: sp.xs),
                      if (similarity != null)
                        OxSpringProgressBar(
                          value: similarity,
                          height: 4.5,
                          segments: 5,
                          trackColor: t.colors.surfaceMuted,
                          fillColor: t.colors.statusSuccess,
                        ),
                      SizedBox(height: sp.xs),
                      Text(hit.snippet, style: t.typography.bodyMuted),
                      if (hit.sourceSession.isNotEmpty) ...[
                        SizedBox(height: sp.xs),
                        Text(
                          memorySourceLabel(hit.sourceSession, titles),
                          style: t.typography.topBarSubtitle,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ],
    );
  }
}
