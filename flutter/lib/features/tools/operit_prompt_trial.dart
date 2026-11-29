part of 'operit_prompt_sheet.dart';

class _PromptTrial extends StatefulWidget {
  const _PromptTrial({
    super.key,
    required this.agentId,
    required this.installed,
    required this.pipeline,
    required this.defaultModel,
    required this.hasToolCompose,
    required this.canTryPlan,
    required this.ownsPreview,
  });

  final String agentId;
  final OxInstalledOperitPackage installed;
  final OxOperitPromptPipeline pipeline;
  final String defaultModel;
  final bool hasToolCompose;
  final bool canTryPlan;
  final bool Function() ownsPreview;

  @override
  State<_PromptTrial> createState() => _PromptTrialState();
}

class _PromptTrialState extends State<_PromptTrial> {
  final _input = TextEditingController();
  bool _expanded = false, _json = false, _planMode = false;
  OxOperitPromptCancellation? _pending;
  OxOperitPromptPreview? _result;
  String? _status;
  static const _pageSize = 20;
  int _shown = _pageSize;
  int _shownTools = _pageSize;

  @override
  void didUpdateWidget(covariant _PromptTrial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_planMode && !widget.canTryPlan) {
      _pending?.cancel();
      _planMode = false;
      _clearResult();
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _clearResult() {
    _status = null;
    _result = null;
    _shown = _pageSize;
    _shownTools = _pageSize;
  }

  void _collapse() {
    _pending?.cancel();
    _input.clear();
    setState(() {
      _expanded = false;
      _json = false;
      _planMode = false;
      _clearResult();
    });
  }

  Future<void> _run() async {
    if (_pending != null) return;
    final route = ModalRoute.of(context);
    bool isCurrent() =>
        mounted &&
        _expanded &&
        route?.isCurrent == true &&
        widget.ownsPreview();
    final attempt = OxOperitPromptCancellation();
    setState(() {
      _pending = attempt;
      _clearResult();
    });
    try {
      final sample = OxOperitPromptSample.parse(_input.text, json: _json);
      FocusScope.of(context).unfocus();
      final result = await widget.pipeline.preview(
        agentId: widget.agentId,
        installed: widget.installed,
        sample: sample,
        defaultModel: widget.defaultModel,
        ownsPreview: isCurrent,
        cancellation: attempt,
        planMode: _planMode,
      );
      if (isCurrent() && !attempt.cancelled) {
        setState(() => _result = result);
      }
    } on FormatException catch (error) {
      if (isCurrent() && !attempt.cancelled) {
        setState(() => _status = error.message);
      }
    } on Exception {
      if (isCurrent() && !attempt.cancelled) {
        setState(() => _status = '无法试跑预处理，请重试。');
      }
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  void _cancel() {
    _pending?.cancel();
    setState(() => _status = '已取消试跑。');
  }

  Widget _message(Map<String, dynamic> message, String change) {
    final t = OxThemeScope.of(context);
    final role = switch (message['role']) {
      'user' => '用户',
      'assistant' => '助手',
      'system' || 'developer' => '系统',
      'tool' => '工具结果',
      _ => '消息',
    };
    final content = message['content'];
    final text = OxOperitPromptHistory.textContent(content);
    final parts = content is List
        ? content.whereType<Map>().where((p) => p['type'] != 'text').length
        : 0;
    final calls = message['tool_calls'];
    return Padding(
      padding: EdgeInsets.only(top: t.spacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$role · $change', style: t.typography.bodyMuted),
          if (text.isNotEmpty) SelectableText(text, style: t.typography.body),
          if (parts > 0) Text('$parts 个非文本区块', style: t.typography.bodyMuted),
          if (calls is List && calls.isNotEmpty)
            Text('${calls.length} 个工具调用', style: t.typography.bodyMuted),
        ],
      ),
    );
  }

  Widget _output(OxOperitPromptPreview result) {
    final t = OxThemeScope.of(context);
    final counts = {
      for (final change in OxOperitPromptChange.values) change: 0,
    };
    for (final row in result.messages) {
      counts.update(row.change, (value) => value + 1);
    }
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: t.spacing.md),
          Text('处理后消息', style: t.typography.cardTitle),
          Semantics(
            liveRegion: true,
            child: Text(
              '保留 ${counts[OxOperitPromptChange.kept]} · 改写 ${counts[OxOperitPromptChange.rewritten]}'
              ' · 移除 ${result.removed.length} · 新增 ${counts[OxOperitPromptChange.added]}',
              style: t.typography.bodyMuted,
            ),
          ),
          for (final row in result.messages.take(_shown))
            _message(row.message, switch (row.change) {
              OxOperitPromptChange.kept => '保留',
              OxOperitPromptChange.rewritten => '改写',
              OxOperitPromptChange.added => '新增',
            }),
          if (result.removed.isNotEmpty) ...[
            SizedBox(height: t.spacing.md),
            Text('已移除的样本', style: t.typography.cardTitle),
            for (final message in result.removed.take(_shown))
              _message(message, '移除'),
          ],
          if (result.messages.length > _shown || result.removed.length > _shown)
            OxButton(
              label: '显示更多消息',
              tone: OxButtonTone.secondary,
              onPressed: () => setState(() => _shown += _pageSize),
            ),
          if (result.tools case final tools?) _toolsOutput(tools),
        ],
      ),
    );
  }

  Widget _toolsOutput(OxOperitToolPromptResult result) {
    final t = OxThemeScope.of(context);
    final changes = result.changes;
    final tools = result.declarations
        .map(OxOperitToolPrompt.function)
        .whereType<Map<String, dynamic>>()
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: t.spacing.md),
        Text('处理后工具', style: t.typography.cardTitle),
        Semantics(
          liveRegion: true,
          child: Text(
            [
              '保留 ${changes.kept}',
              '改写说明 ${changes.rewritten}',
              '移除 ${changes.removed}',
              if (changes.reordered) '顺序已调整',
              if (changes.failed > 0) '${changes.failed} 个回调执行失败',
            ].join(' · '),
            style: t.typography.bodyMuted,
          ),
        ),
        for (final tool in tools.take(_shownTools)) ...[
          SizedBox(height: t.spacing.sm),
          Text(tool['name'].toString(), style: t.typography.label),
          if (tool['description'] case final String description
              when description.isNotEmpty)
            SelectableText(description, style: t.typography.body),
          for (final parameter in OxOperitToolPrompt.parameterItems(tool))
            if (parameter['description'] case final String description
                when description.isNotEmpty)
              SelectableText(
                '${parameter['name']} · $description',
                style: t.typography.bodyMuted,
              ),
        ],
        if (result.removedNames.isNotEmpty) ...[
          SizedBox(height: t.spacing.sm),
          Text('已移除的工具', style: t.typography.label),
          for (final name in result.removedNames.take(_shownTools))
            Text(name, style: t.typography.bodyMuted),
        ],
        if (tools.length > _shownTools ||
            result.removedNames.length > _shownTools)
          OxButton(
            label: '显示更多工具',
            tone: OxButtonTone.secondary,
            onPressed: () => setState(() => _shownTools += _pageSize),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return OxButton(
        label: '试跑预处理',
        tone: OxButtonTone.secondary,
        onPressed: () => setState(() => _expanded = true),
      );
    }
    final t = OxThemeScope.of(context);
    final pending = _pending;
    final busy = pending != null;
    final status = _status ?? (busy ? '正在试跑…' : null);
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _pending?.cancel();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('在本机执行当前包已授权的预处理项。消息只取自这里填写的样本。', style: t.typography.bodyMuted),
          SizedBox(height: t.spacing.sm),
          IgnorePointer(
            ignoring: busy,
            child: OxChoiceChipGroup<bool>(
              items: const [
                OxSegmentItem(value: false, label: '文本'),
                OxSegmentItem(value: true, label: '消息 JSON'),
              ],
              selectedValue: _json,
              onChanged: (value) => setState(() {
                _json = value;
                _clearResult();
              }),
            ),
          ),
          SizedBox(height: t.spacing.sm),
          if (widget.canTryPlan)
            OxListTile(
              title: '计划模式',
              showDivider: false,
              horizontalPadding: 0,
              trailing: OxSwitch(
                value: _planMode,
                semanticLabel: '计划模式',
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        _planMode = value;
                        _clearResult();
                      }),
              ),
            ),
          OxTextField(
            label: '样本消息',
            hint: _json ? '[{"role":"user","content":"样本文字"}]' : null,
            helperText: _json
                ? widget.hasToolCompose
                      ? '可粘贴请求的 messages 和 tools。'
                      : '可粘贴消息数组或包含 messages 的请求。'
                : '每行一条，按用户、助手交替填写，末行为用户消息。',
            controller: _input,
            enabled: !busy,
            minLines: 2,
            maxLines: 5,
            keyboardType: TextInputType.multiline,
            onChanged: (_) => setState(_clearResult),
          ),
          SizedBox(height: t.spacing.sm),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.sm,
            children: [
              if (!busy)
                OxButton(label: '运行预处理', onPressed: _run)
              else if (!pending.cancelled)
                OxButton(label: '取消试跑', onPressed: _cancel),
              OxButton(
                label: '收起试跑',
                tone: OxButtonTone.secondary,
                onPressed: _collapse,
              ),
            ],
          ),
          if (status != null)
            Semantics(
              liveRegion: true,
              child: Text(status, style: t.typography.body),
            ),
          if (_result case final result?) _output(result),
        ],
      ),
    );
  }
}
