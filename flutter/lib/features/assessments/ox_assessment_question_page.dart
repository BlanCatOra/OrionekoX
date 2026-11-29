import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 按发布顺序作答，或打开指定题号修改本机保存的答案。
class OxAssessmentQuestionPage extends StatefulWidget {
  const OxAssessmentQuestionPage({
    super.key,
    required this.store,
    required this.run,
    this.revisionItemId,
  });

  final OxAssessmentStore store;
  final OxAssessmentRun run;
  final int? revisionItemId;

  @override
  State<OxAssessmentQuestionPage> createState() =>
      _OxAssessmentQuestionPageState();
}

class _OxAssessmentQuestionPageState extends State<OxAssessmentQuestionPage> {
  final _scroll = ScrollController();
  late OxAssessmentRun _run = widget.run;
  late int? _selected = _run.answers[widget.revisionItemId];
  bool _saving = false;
  String? _error;
  bool _conflict = false;

  OxAssessmentItem? get _item {
    final revisionItemId = widget.revisionItemId;
    return revisionItemId == null
        ? _run.nextUnanswered
        : _run.definition.findItem(revisionItemId);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _save(OxAssessmentItem item, int value) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.store.answer(
        _run.definition.id,
        runId: _run.runId,
        expectedRevision: _run.revision,
        itemId: item.id,
        value: value,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      if (widget.revisionItemId != null || saved.nextUnanswered == null) {
        Navigator.of(context).pop(saved);
        return;
      }
      setState(() {
        _run = saved;
        _selected = null;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on OxAssessmentException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _conflict = error.code == OxAssessmentError.conflict;
        });
      }
    } on FileSystemException {
      if (mounted) setState(() => _error = '未能保存，请检查存储空间后重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final definition = _run.definition;
    final item = _item;
    final selected = _selected;
    final editing = widget.revisionItemId != null;
    final error = _error;
    return OxPageScaffold(
      title: editing ? '修改答案' : definition.title,
      scrollController: _scroll,
      children: [
        if (item == null)
          const OxStatusBanner(title: '此题已结束，请返回查看作答记录。')
        else ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '第 ${item.id} 题，共 ${definition.items.length} 题',
                  style: t.typography.label,
                ),
                if (!editing) ...[
                  SizedBox(height: sp.sm),
                  LinearProgressIndicator(
                    value: _run.answeredCount / definition.items.length,
                    color: t.colors.brandPrimary,
                    backgroundColor: t.colors.controlTrack,
                    borderRadius: t.radius.controlBorderRadius,
                    semanticsLabel: '作答进度，已保存 ${_run.answeredCount} 题',
                  ),
                ],
                SizedBox(height: sp.lg),
                Text(item.text, style: t.typography.resolvedPageTitle),
              ],
            ),
          ),
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final option in definition.options)
                  OxListTile(
                    key: ValueKey('assessment-option-${option.value}'),
                    title: '${option.value}. ${option.label}',
                    selected: selected == option.value,
                    trailing: selected == option.value
                        ? Icon(
                            Icons.check_circle_outline,
                            size: 20,
                            color: t.colors.brandPrimary,
                          )
                        : null,
                    showDivider: option != definition.options.last,
                    onTap: _saving || _conflict
                        ? null
                        : () => setState(() => _selected = option.value),
                  ),
              ],
            ),
          ),
          if (error != null) ...[
            SizedBox(height: sp.md),
            OxStatusBanner(
              title: error,
              tone: OxStatusTone.error,
              actionLabel: _conflict ? '返回' : null,
              onAction: _conflict ? () => Navigator.of(context).pop() : null,
            ),
          ],
          SizedBox(height: sp.md),
          OxButton(
            label: editing ? '保存修改' : '保存并继续',
            expanded: true,
            busy: _saving,
            onPressed: selected == null || _saving || _conflict
                ? null
                : () => _save(item, selected),
          ),
        ],
      ],
    );
  }
}

class OxAssessmentAnswersPage extends StatefulWidget {
  const OxAssessmentAnswersPage({
    super.key,
    required this.store,
    required this.run,
  });

  final OxAssessmentStore store;
  final OxAssessmentRun run;

  @override
  State<OxAssessmentAnswersPage> createState() =>
      _OxAssessmentAnswersPageState();
}

class _OxAssessmentAnswersPageState extends State<OxAssessmentAnswersPage> {
  late var _run = widget.run;
  var _query = '';
  var _opening = false;

  Future<void> _reload() async {
    try {
      final next = await widget.store.load(_run.definition.id);
      if (!mounted) return;
      if (next == null || next.runId != _run.runId) {
        Navigator.of(context).pop();
        return;
      }
      setState(() => _run = next);
    } on OxAssessmentException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } on FileSystemException {
      if (mounted) OxToast.show(context, '未能读取本机作答记录，请重试。');
    }
  }

  Future<void> _open(int itemId) async {
    if (_opening) return;
    _opening = true;
    final run = _run;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await oxPushPage<OxAssessmentRun>(
        context,
        OxAssessmentQuestionPage(
          store: widget.store,
          run: run,
          revisionItemId: itemId,
        ),
      );
      if (mounted) await _reload();
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final definition = _run.definition;
    final items = [
      for (final item in definition.items)
        if (_run.answers.containsKey(item.id) &&
            (_query.isEmpty ||
                '${item.id}' == _query ||
                item.text.contains(_query)))
          item,
    ];
    return OxPageScaffold(
      title: '修改答案',
      onRefresh: _reload,
      listDelegate: SliverChildBuilderDelegate((context, index) {
        if (index == 0) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: OxThemeScope.of(context).spacing.md,
            ),
            child: OxTextField(
              label: '查找已答题目',
              hint: '题号或题目文字',
              onChanged: (value) => setState(() => _query = value.trim()),
            ),
          );
        }
        if (items.isEmpty) return const OxStatusBanner(title: '未找到已答题目。');
        final item = items[index - 1];
        final answer = definition.options.firstWhere(
          (option) => option.value == _run.answers[item.id],
        );
        return OxListTile(
          key: ValueKey('assessment-answer-${item.id}'),
          title: '第 ${item.id} 题 · ${answer.label}',
          subtitle: item.text,
          showChevron: true,
          onTap: () => _open(item.id),
        );
      }, childCount: items.isEmpty ? 2 : items.length + 1),
    );
  }
}
