import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/assessments/ox_agent_assessment_run.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/tutorial_page.dart'
    show openOxHelpLink;

import 'ox_assessment_question_page.dart';

class OxAssessmentPage extends StatefulWidget {
  const OxAssessmentPage({
    super.key,
    required this.store,
    this.instrumentId,
    this.providers,
    this.initialPerspective = OxAssessmentPerspective.self,
    this.agentId,
  });

  final OxAssessmentStore store;
  final String? instrumentId;
  final OxAppProviders? providers;
  final OxAssessmentPerspective initialPerspective;
  final String? agentId;

  @override
  State<OxAssessmentPage> createState() => _OxAssessmentPageState();
}

class _OxAssessmentPageState extends State<OxAssessmentPage> {
  late var _perspective = widget.initialPerspective;
  late var _agentId = widget.agentId ?? widget.providers?.currentAgentId;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final id = widget.instrumentId;
    if (id != null) {
      final definition = OxAssessmentCatalog.find(id);
      return definition == null
          ? const OxPageScaffold(
              title: '心理测评',
              children: [OxStatusBanner(title: '未找到此量表。')],
            )
          : _InstrumentPage(store: widget.store, definition: definition);
    }
    final app = widget.providers;
    return ListenableBuilder(
      listenable: app ?? const AlwaysStoppedAnimation<void>(null),
      builder: (context, _) {
        final agents = app?.agents ?? const <OxAgentSummary>[];
        final agent = agents.where((item) => item.id == _agentId).firstOrNull;
        return _catalog(context, t, agents, agent);
      },
    );
  }

  Widget _catalog(
    BuildContext context,
    OxThemeTokens t,
    List<OxAgentSummary> agents,
    OxAgentSummary? agent,
  ) {
    final agentTest = _perspective == OxAssessmentPerspective.agent;
    return OxPageScaffold(
      title: '心理测评',
      children: [
        if (widget.providers != null) ...[
          OxSegmentedControl<OxAssessmentPerspective>(
            items: [
              for (final item in OxAssessmentPerspective.values)
                OxSegmentItem(value: item, label: item.label),
            ],
            selectedValue: _perspective,
            onChanged: (value) => setState(() => _perspective = value),
          ),
          SizedBox(height: t.spacing.lg),
        ],
        if (agentTest) ...[
          OxSelectField(
            label: '作答的 Agent',
            options: {for (final item in agents) item.id: item.name},
            value: agent?.id,
            searchHint: agents.length > 6 ? '搜索 Agent' : null,
            onChanged: (id) => setState(() => _agentId = id),
          ),
          SizedBox(height: t.spacing.md),
        ],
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
                  onTap: agentTest && agent == null
                      ? null
                      : () => oxPushPage<void>(
                          context,
                          _InstrumentPage(
                            definition: definition,
                            store: widget.store.forPerspective(
                              _perspective,
                              agentId: agentTest ? agent!.id : '',
                            ),
                            perspective: _perspective,
                            agent: agentTest ? agent : null,
                            providers: widget.providers,
                          ),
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
  const _InstrumentPage({
    required this.store,
    required this.definition,
    this.perspective = OxAssessmentPerspective.self,
    this.agent,
    this.providers,
  });

  final OxAssessmentStore store;
  final OxAssessmentDefinition definition;
  final OxAssessmentPerspective perspective;
  final OxAgentSummary? agent;
  final OxAppProviders? providers;

  @override
  State<_InstrumentPage> createState() => _InstrumentPageState();
}

class _InstrumentPageState extends State<_InstrumentPage> {
  OxAssessmentRun? _run;
  OxAssessmentException? _error;
  bool _busy = false;
  OxAgentAssessmentRun? _modelRequest;

  OxAssessmentDefinition get _definition => widget.definition;
  OxAssessmentStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _modelRequest?.cancel();
    super.dispose();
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

  Future<void> _askModel() async {
    final app = widget.providers;
    final agent = widget.agent;
    if (_busy || app == null || agent == null) return;
    final request = OxAgentAssessmentRun(app, agent.id);
    setState(() {
      _modelRequest = request;
      _error = null;
    });
    try {
      final next = await request.answer(_store, _definition.id);
      if (mounted && identical(_modelRequest, request))
        setState(() => _run = next);
    } on FormatException catch (error) {
      if (mounted && identical(_modelRequest, request)) {
        setState(
          () => _error = OxAssessmentException(
            OxAssessmentError.unavailable,
            error.message,
          ),
        );
      }
    } on Exception catch (error) {
      if (mounted && identical(_modelRequest, request)) {
        setState(
          () => _error = error is OxAssessmentException
              ? error
              : const OxAssessmentException(
                  OxAssessmentError.unavailable,
                  '无法保存作答。',
                ),
        );
      }
    } finally {
      if (mounted && identical(_modelRequest, request)) {
        setState(() => _modelRequest = null);
      }
    }
  }

  void _stopModel() {
    _modelRequest?.cancel();
    setState(() => _modelRequest = null);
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
        message: 'Agent 可在对话中读取各维度得分。逐题答案保存在本机。',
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
    final agentTest = widget.perspective == OxAssessmentPerspective.agent;
    final selfTest = widget.perspective == OxAssessmentPerspective.self;
    final modelRunning = _modelRequest != null;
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
                Text(switch (widget.perspective) {
                  OxAssessmentPerspective.self => _definition.instructions,
                  OxAssessmentPerspective.agent =>
                    '${widget.agent?.name ?? 'Agent'} 将根据自己的人设作答。',
                  OxAssessmentPerspective.ideal =>
                    '想象你希望相处的 Agent，按每句话符合这个角色的程度作答。',
                }, style: t.typography.resolvedBodyReading),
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
          if (modelRunning)
            OxButton(label: '停止作答', expanded: true, onPressed: _stopModel)
          else
            OxButton(
              label: agentTest
                  ? '让 Agent 作答'
                  : run == null
                  ? '开始作答'
                  : run.nextUnanswered == null
                  ? '查看结果'
                  : '继续作答',
              icon: Icons.arrow_forward_rounded,
              expanded: true,
              busy: _busy,
              onPressed: _busy || unreadable
                  ? null
                  : agentTest
                  ? _askModel
                  : _continue,
            ),
          if (modelRunning) ...[
            SizedBox(height: sp.sm),
            const OxLoadingTrack(label: 'Agent 正在作答'),
          ],
        ] else ...[
          _DomainScores(result: result, run: run!),
          if (result.facets.isNotEmpty || selfTest) ...[
            SizedBox(height: sp.md),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (result.facets.isNotEmpty)
                    OxListTile(
                      title: '查看 ${result.facets.length} 个侧面',
                      showChevron: true,
                      showDivider: selfTest,
                      onTap: () => oxPushPage<void>(
                        context,
                        _FacetScores(result: result),
                      ),
                    ),
                  if (selfTest)
                    OxListTile(
                      title: '允许 Agent 读取结果摘要',
                      trailing: OxSwitch(
                        value: run.summaryShared,
                        semanticLabel: '允许 Agent 读取结果摘要',
                        onChanged: _busy
                            ? null
                            : (enabled) => _share(run, enabled),
                      ),
                      showDivider: false,
                    ),
                ],
              ),
            ),
          ],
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
                  onTap: _busy || modelRunning ? null : () => _review(run),
                ),
              if (agentTest && result != null)
                OxListTile(
                  title: modelRunning ? '停止作答' : '请 Agent 重新作答',
                  leading: const Icon(Icons.refresh_rounded),
                  onTap: modelRunning ? _stopModel : _askModel,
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
                  onTap: _busy || modelRunning ? null : () => _remove(run),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DomainScores extends StatelessWidget {
  const _DomainScores({required this.result, required this.run});

  final OxAssessmentResult result;
  final OxAssessmentRun run;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('维度得分', style: t.typography.resolvedPageTitle),
          if (run.modelLabel.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            Text(
              '${run.modelLabel} 作答${run.editedAfterModel ? ' · 已手动修改' : ''}',
              style: t.typography.bodyMuted,
            ),
          ],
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
      ('题库与说明', definition.itemsSource),
      ('计分键', definition.scoringSource),
      ('原始研究论文', definition.paperSource),
      if (definition.translationValidationSource.isNotEmpty)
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
                definition.facets.isEmpty
                    ? '将同一维度的四道题相加，每个维度为 4–20 分。'
                    : '正向题取选项原值，反向题翻转分值。各侧面分别求和，同一维度的侧面分数相加。',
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
