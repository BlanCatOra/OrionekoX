import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart'
    show OxUserQuestionDraft;

import 'ox_question_choice.dart';

class OxUserQuestionCard extends StatefulWidget {
  const OxUserQuestionCard({
    super.key,
    required this.questions,
    required this.onSubmit,
    required this.onCancel,
    this.initialDraft,
    this.onDraftChanged,
    this.submitLabel = '提交答复',
    this.cancelLabel = '取消答复',
    this.onStop,
  });

  final OxUserQuestionnaire questions;
  final OxUserQuestionDraft? initialDraft;
  final ValueChanged<OxUserQuestionDraft>? onDraftChanged;
  final bool Function(Map<String, OxUserQuestionAnswer> answers) onSubmit;
  final VoidCallback onCancel;
  final String submitLabel;
  final String cancelLabel;
  final VoidCallback? onStop;

  @override
  State<OxUserQuestionCard> createState() => _OxUserQuestionCardState();
}

class _OxUserQuestionCardState extends State<OxUserQuestionCard> {
  final _answers = <String, OxUserQuestionAnswer>{};
  final _inputText = <String, String>{};
  final _inputs = <String, TextEditingController>{};
  final _focusNodes = <String, FocusNode>{};
  final _heading = GlobalKey();
  int _index = 0;
  String? _status;
  bool _resolved = false;

  OxUserQuestion get _question => widget.questions.questions[_index];

  @override
  void initState() {
    super.initState();
    if (widget.initialDraft case final draft?) {
      _index = draft.questionIndex.clamp(0, widget.questions.questions.length - 1);
      _answers.addAll(draft.answers);
      _inputText.addAll(draft.inputText);
    }
  }

  void _rememberDraft() {
    widget.onDraftChanged?.call(
      OxUserQuestionDraft(
        questionIndex: _index,
        answers: _answers,
        inputText: _inputText,
      ),
    );
  }

  void _goTo(int index) {
    if (_resolved || index == _index) return;
    _focusNodes[_question.id]?.unfocus();
    setState(() => _index = index);
    _rememberDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_heading.currentContext case final heading?) {
        Scrollable.ensureVisible(heading);
      }
    });
  }

  void _choose(OxUserQuestion question, String id) {
    if (_resolved || !identical(_question, question)) return;
    _focusNodes[question.id]?.unfocus();
    _inputs[question.id]?.clear();
    setState(() {
      _inputText.remove(question.id);
      if (!question.multiSelect) {
        _answers[question.id] = OxUserQuestionAnswer.option(id);
        return;
      }
      final selected = {...?_answers[question.id]?.optionIds};
      if (!selected.remove(id)) selected.add(id);
      if (selected.isEmpty) {
        _answers.remove(question.id);
      } else {
        _answers[question.id] = OxUserQuestionAnswer.options(selected);
      }
    });
    _rememberDraft();
  }

  void _changeText(OxUserQuestion question, String value) {
    if (_resolved || !identical(_question, question)) return;
    final text = value.trim();
    setState(() {
      _inputText[question.id] = value;
      if (text.isEmpty) {
        if (_answers[question.id]?.text != null) _answers.remove(question.id);
      } else {
        _answers[question.id] = OxUserQuestionAnswer.freeText(text);
      }
    });
    _rememberDraft();
  }

  void _submit() {
    if (_resolved) return;
    final answers = widget.questions.validateAnswers(_answers);
    if (answers == null) return;
    _focusNodes[_question.id]?.unfocus();
    final submitted = widget.onSubmit(answers);
    if (!mounted) return;
    setState(() {
      _resolved = submitted;
      _status = submitted ? '已提交答复' : '答复未提交';
    });
  }

  void _cancel() {
    if (_resolved) return;
    _focusNodes[_question.id]?.unfocus();
    setState(() {
      _resolved = true;
      _status = '已取消答复';
    });
    widget.onCancel();
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final question = _question;
    final count = widget.questions.questions.length;
    final last = _index == count - 1;
    final answer = _answers[question.id];
    return OxCard(
      leftAccentColor: t.colors.brandPrimary,
      padding: EdgeInsets.all(t.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: t.spacing.sm,
        children: [
          if (!_resolved) ...[
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(widget.questions.title, style: t.typography.label),
            ),
            if (widget.questions.description.isNotEmpty)
              Text(widget.questions.description, style: t.typography.bodyMuted),
            if (count > 1)
              Semantics(
                liveRegion: true,
                child: Text(
                  '第 ${_index + 1} 题，共 $count 题',
                  style: t.typography.label,
                ),
              ),
            OxFadeSlideIn(
              key: ValueKey(question.id),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: t.spacing.xs,
                children: [
                  if (question.header.isNotEmpty &&
                      question.header != question.question &&
                      question.header != widget.questions.title)
                    Text(question.header, style: t.typography.label),
                  Semantics(
                    key: _heading,
                    header: true,
                    child: Text(
                      question.question,
                      style: t.typography.resolvedBodyReading.copyWith(
                        fontWeight: FontWeight.w600,
                        color: t.colors.contentPrimary,
                      ),
                    ),
                  ),
                  for (final option in question.options)
                    OxQuestionChoice(
                      key: ValueKey(option.id),
                      label: option.label,
                      description: option.description,
                      multiSelect: question.multiSelect,
                      selected:
                          answer?.optionId == option.id ||
                          answer?.optionIds?.contains(option.id) == true,
                      onSelected: () => _choose(question, option.id),
                    ),
                  if (question.allowFreeText)
                    OxTextField(
                      label: question.options.isEmpty ? '答复' : '自填答复',
                      controller: _inputs.putIfAbsent(
                        question.id,
                        () => TextEditingController(text: _inputText[question.id]),
                      ),
                      focusNode: _focusNodes.putIfAbsent(
                        question.id,
                        FocusNode.new,
                      ),
                      maxLength: OxUserQuestionAnswer.maxTextLength,
                      minLines: 1,
                      maxLines: 3,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      onChanged: (value) => _changeText(question, value),
                    ),
                ],
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                if (widget.onStop case final stop?)
                  OxButton(
                    label: '停止生成',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.ghost,
                    onPressed: stop,
                  ),
                OxButton(
                  label: widget.cancelLabel,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: _cancel,
                ),
                if (_index > 0)
                  OxButton(
                    label: '上一题',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: () => _goTo(_index - 1),
                  ),
                OxButton(
                  label: last ? widget.submitLabel : '下一题',
                  size: OxButtonSize.compact,
                  onPressed: answer == null
                      ? null
                      : last
                      ? _submit
                      : () => _goTo(_index + 1),
                ),
              ],
            ),
          ],
          if (_status case final status?)
            Semantics(
              liveRegion: true,
              child: Text(status, style: t.typography.label),
            ),
        ],
      ),
    );
  }
}
