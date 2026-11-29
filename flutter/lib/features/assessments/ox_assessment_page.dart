import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/tutorial_page.dart'
    show openOxHelpLink;

import 'ox_assessment_question_page.dart';

class OxAssessmentPage extends StatelessWidget {
  const OxAssessmentPage({super.key, required this.store, this.instrumentId});

  final OxAssessmentStore store;
  final String? instrumentId;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final id = instrumentId;
    if (id != null) {
      final definition = OxAssessmentCatalog.find(id);
      return definition == null
          ? const OxPageScaffold(
              title: '心理测评',
              children: [OxStatusBanner(title: '未找到此量表。')],
            )
          : _InstrumentPage(store: store, definition: definition);
    }
    return OxPageScaffold(
      title: '心理测评',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, definition)
                  in OxAssessmentCatalog.definitions.indexed)
                OxListTile(
                  leading: Icon(
                    Icons.fact_check_outlined,
                    color: t.colors.accentInk,
                  ),
                  title: definition.title,
                  subtitle: '${definition.name} · ${definition.items.length} 题',
                  showChevron: true,
                  showDivider:
                      index < OxAssessmentCatalog.definitions.length - 1,
                  onTap: () => oxPushPage<void>(
                    context,
                    OxAssessmentPage(store: store, instrumentId: definition.id),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InstrumentPage extends StatefulWidget {
  const _InstrumentPage({required this.store, required this.definition});

  final OxAssessmentStore store;
  final OxAssessmentDefinition definition;

  @override
  State<_InstrumentPage> createState() => _InstrumentPageState();
}

class _InstrumentPageState extends State<_InstrumentPage> {
  OxAssessmentRun? _run;
  OxAssessmentException? _error;
  bool _busy = false;

  OxAssessmentDefinition get _definition => widget.definition;
  OxAssessmentStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _update(() => _store.load(_definition.id));
  }

  Future<OxAssessmentRun?> _update(
    Future<OxAssessmentRun?> Function() read,
  ) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await read();
      if (mounted) setState(() => _run = next);
      return next;
    } on OxAssessmentException catch (error) {
      if (mounted) setState(() => _error = error);
    } on FileSystemException {
      if (mounted) {
        setState(
          () => _error = const OxAssessmentException(
            OxAssessmentError.unavailable,
            '未能读写本机作答记录，请检查存储空间后重试。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return null;
  }

  Future<void> _continue() async {
    final run = await _update(() => _store.start(_definition.id));
    if (!mounted || run == null || run.completedAt != null) return;
    if (run.nextUnanswered == null) {
      await _update(
        () => _store.finish(
          _definition.id,
          runId: run.runId,
          expectedRevision: run.revision,
        ),
      );
      return;
    }
    await oxPushPage<OxAssessmentRun>(
      context,
      OxAssessmentQuestionPage(store: _store, run: run),
    );
    if (mounted) await _load();
  }

  Future<void> _review(OxAssessmentRun run) async {
    await oxPushPage<void>(
      context,
      OxAssessmentAnswersPage(store: _store, run: run),
    );
    if (mounted) await _load();
  }

  Future<void> _share(OxAssessmentRun run, bool enabled) async {
    if (enabled) {
      final confirmed = await OxDialog.confirm(
        context,
        title: '允许 Agent 读取结果摘要？',
        message: '开启后，Agent 可通过测评工具读取五个维度的原始分，对话使用的模型可能收到这份摘要。逐题答案保存在本机。',
        confirmLabel: '允许读取',
      );
      if (!confirmed || !mounted) return;
    }
    await _update(
      () => _store.setSummarySharing(
        _definition.id,
        runId: run.runId,
        expectedRevision: run.revision,
        enabled: enabled,
      ),
    );
  }

  Future<void> _remove(OxAssessmentRun? run) async {
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除本机作答记录？',
      message: '这份量表的逐题答案、结果和摘要共享授权都会从本机删除。',
      confirmLabel: '删除记录',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _update(() async {
      await _store.delete(
        _definition.id,
        runId: run?.runId,
        expectedRevision: run?.revision,
      );
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final run = _run;
    final result = run?.result;
    final error = _error;
    final unreadable =
        error?.code == OxAssessmentError.invalidRecord ||
        error?.code == OxAssessmentError.incompatibleVersion;
    return OxPageScaffold(
      title: _definition.title,
      children: [
        if (error != null) ...[
          OxStatusBanner(
            title: error.message,
            tone: OxStatusTone.error,
            actionLabel: '重新读取',
            onAction: _busy ? null : _load,
            secondaryActionLabel: unreadable ? '删除记录' : null,
            onSecondaryAction: unreadable && !_busy
                ? () => _remove(null)
                : null,
          ),
          SizedBox(height: sp.md),
        ],
        if (run == null && _busy)
          const OxLoadingState(title: '正在读取本机作答记录')
        else if (result == null) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_definition.name, style: t.typography.resolvedPageTitle),
                SizedBox(height: sp.sm),
                Text(
                  '${_definition.items.length} 题 · ${_definition.durationLabel}',
                  style: t.typography.label,
                ),
                SizedBox(height: sp.md),
                Text(
                  _definition.instructions,
                  style: t.typography.resolvedBodyReading,
                ),
                SizedBox(height: sp.sm),
                Text(
                  '用于了解自己的人格特质。作答和计分在本机完成，进度随每题保存。',
                  style: t.typography.bodyMuted,
                ),
              ],
            ),
          ),
          if (run != null) ...[
            SizedBox(height: sp.md),
            Text(
              '已作答 ${run.answeredCount} / ${_definition.items.length} 题',
              style: t.typography.label,
            ),
          ],
          SizedBox(height: sp.md),
          OxButton(
            label: run == null
                ? '开始作答'
                : run.nextUnanswered == null
                ? '查看结果'
                : '继续作答',
            icon: Icons.arrow_forward_rounded,
            expanded: true,
            busy: _busy,
            onPressed: _busy || unreadable ? null : _continue,
          ),
        ] else ...[
          _DomainScores(result: result),
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '查看 ${result.facets.length} 个侧面',
                  showChevron: true,
                  onTap: () =>
                      oxPushPage<void>(context, _FacetScores(result: result)),
                ),
                OxListTile(
                  title: '允许 Agent 读取结果摘要',
                  subtitle: '共享五个维度的原始分。修改答案后可重新授权。',
                  trailing: OxSwitch(
                    value: run!.summaryShared,
                    semanticLabel: '允许 Agent 读取结果摘要',
                    onChanged: _busy ? null : (enabled) => _share(run, enabled),
                  ),
                  showDivider: false,
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (run != null && run.answeredCount > 0)
                OxListTile(
                  title: '修改答案',
                  leading: Icon(Icons.edit_outlined, color: t.colors.accentInk),
                  showChevron: true,
                  onTap: _busy ? null : () => _review(run),
                ),
              OxListTile(
                title: '量表来源与计分',
                leading: Icon(
                  Icons.description_outlined,
                  color: t.colors.accentInk,
                ),
                showChevron: true,
                showDivider: run != null,
                onTap: () => oxPushPage<void>(
                  context,
                  _AssessmentSources(definition: _definition),
                ),
              ),
              if (run != null)
                OxListTile(
                  title: '删除本机作答记录',
                  destructive: true,
                  showDivider: false,
                  onTap: _busy ? null : () => _remove(run),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DomainScores extends StatelessWidget {
  const _DomainScores({required this.result});

  final OxAssessmentResult result;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('五大人格维度', style: t.typography.resolvedPageTitle),
          SizedBox(height: sp.xs),
          Text('原始分用于了解本次作答反映的人格倾向。', style: t.typography.bodyMuted),
          for (final score in result.domains) ...[
            SizedBox(height: sp.md),
            _ScoreRow(score: score),
            SizedBox(height: sp.xs),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (score.value - score.min) / (score.max - score.min),
                color: t.colors.brandPrimary,
                backgroundColor: t.colors.controlTrack,
                borderRadius: t.radius.controlBorderRadius,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FacetScores extends StatelessWidget {
  const _FacetScores({required this.result});

  final OxAssessmentResult result;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '人格侧面',
      children: [
        for (final domain in result.domains) ...[
          OxSectionHeader(title: domain.scale.label, subtitle: '原始分与可取范围'),
          OxCard(
            child: Column(
              children: [
                for (final score in result.facets.where(
                  (score) => score.scale.domainId == domain.scale.id,
                ))
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
                    child: _ScoreRow(score: score),
                  ),
              ],
            ),
          ),
          SizedBox(height: t.spacing.md),
        ],
      ],
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.score});

  final OxAssessmentScaleScore score;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: t.spacing.sm,
      children: [
        Text(score.scale.label, style: t.typography.body),
        Text(
          '${score.value} 分（${score.min}–${score.max}）',
          style: t.typography.bodyMuted,
        ),
      ],
    );
  }
}

class _AssessmentSources extends StatelessWidget {
  const _AssessmentSources({required this.definition});

  final OxAssessmentDefinition definition;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final links = [
      ('普通话题项与说明', definition.itemsSource),
      ('Johnson 计分键', definition.scoringSource),
      ('原始研究论文', definition.paperSource),
      ('普通话版信度与效度', definition.translationValidationSource),
      ('IPIP 公共领域声明', definition.licenseSource),
    ];
    return OxPageScaffold(
      title: '量表来源与计分',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(definition.name, style: t.typography.cardTitle),
              SizedBox(height: t.spacing.sm),
              Text(definition.authorCredit, style: t.typography.body),
              SizedBox(height: t.spacing.xs),
              Text('题库版本 ${definition.version}', style: t.typography.bodyMuted),
              SizedBox(height: t.spacing.md),
              Text(
                '全部题目回答后计分。正向题取选项原值，反向题翻转分值。各侧面分别求和，同一维度的侧面分数相加。',
                style: t.typography.resolvedBodyReading,
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, (label, address)) in links.indexed)
                OxListTile(
                  title: label,
                  showDivider: index < links.length - 1,
                  trailing: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: t.colors.contentSecondary,
                  ),
                  onTap: () => openOxHelpLink(context, address),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
