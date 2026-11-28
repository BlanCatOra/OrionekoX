import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:ox_chat/ox_chat.dart' show OxPlanQuestion, OxPlanQuestionnaire;

enum _SubmitPhase { idle, confirming, sending, sent, failed }

class OxPlanAskCard extends StatefulWidget {
  const OxPlanAskCard({
    super.key,
    required this.questions,
    this.streaming = false,
    this.onSubmit,
  });

  final OxPlanQuestionnaire questions;
  final bool streaming;

  /// 点下最终确认后调用 [onConfirmed]。返回 null 表示用户关闭确认。
  final Future<bool?> Function(
    Map<String, String> answers,
    VoidCallback onConfirmed,
  )?
  onSubmit;

  @override
  State<OxPlanAskCard> createState() => _OxPlanAskCardState();
}

class _OxPlanAskCardState extends State<OxPlanAskCard> {
  final _selected = <String, String>{};
  final _inputs = <String, TextEditingController>{};
  final _focus = <String, FocusNode>{};
  var _index = 0;
  var _phase = _SubmitPhase.idle;

  bool get _active =>
      widget.onSubmit != null &&
      (_phase == _SubmitPhase.idle || _phase == _SubmitPhase.failed);

  String? _answer(OxPlanQuestion question) {
    final custom = _inputs[question.id]?.text.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final optionId = _selected[question.id];
    return question.options
        .where((option) => option.id == optionId)
        .firstOrNull
        ?.label;
  }

  Map<String, String> get _answers => {
    for (final question in widget.questions.questions)
      question.id: ?_answer(question),
  };

  void _goTo(int index) {
    if (!_active) return;
    _focus[widget.questions.questions[_index].id]?.unfocus();
    setState(() => _index = index);
  }

  void _select(String question, String option, int index) {
    if (!_active || index != _index) return;
    _inputs[question]?.clear();
    _focus[question]?.unfocus();
    setState(() => _selected[question] = option);
  }

  void _changeCustom(String question, String answer, int index) {
    if (!_active || index != _index) return;
    setState(() {
      if (answer.trim().isNotEmpty) _selected.remove(question);
    });
  }

  Future<void> _submit() async {
    final send = widget.onSubmit;
    if (!_active || send == null) return;
    final answers = _answers;
    if (answers.length != widget.questions.questions.length) return;
    _focus[widget.questions.questions[_index].id]?.unfocus();
    setState(() => _phase = _SubmitPhase.confirming);
    var phase = _SubmitPhase.failed;
    try {
      final result = await send(answers, () {
        if (mounted) setState(() => _phase = _SubmitPhase.sending);
      });
      phase = switch (result) {
        true => _SubmitPhase.sent,
        false => _SubmitPhase.failed,
        null => _SubmitPhase.idle,
      };
    } finally {
      if (mounted) setState(() => _phase = phase);
    }
  }

  @override
  void dispose() {
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    final questionSet = widget.questions;
    final questions = questionSet.questions;
    final sent = _phase == _SubmitPhase.sent;
    final editing =
        !sent &&
        (widget.onSubmit != null ||
            _phase == _SubmitPhase.sending ||
            _phase == _SubmitPhase.confirming);
    final titleStyle = t.typography.resolvedBodyReading.copyWith(
      color: c.contentPrimary,
      fontWeight: FontWeight.w600,
    );
    final status = switch (_phase) {
      _SubmitPhase.sending => (OxStatusPhase.running, c.brandPrimary, '发送答复中'),
      _SubmitPhase.sent => (OxStatusPhase.success, c.statusSuccess, '答复已发送'),
      _SubmitPhase.failed => (OxStatusPhase.failure, c.statusError, '答复未发送'),
      _ => null,
    };
    return OxCard(
      leftAccentColor: c.brandPrimary,
      padding: EdgeInsets.all(sp.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: sp.sm,
        children: [
          Semantics(
            header: true,
            child: Text(
              questionSet.title.isEmpty ? '计划澄清' : questionSet.title,
              style: t.typography.cardTitle,
            ),
          ),
          if (questionSet.description.isNotEmpty && !sent)
            Text(questionSet.description, style: t.typography.bodyMuted),
          if (widget.streaming) Text('回复完成后可作答', style: t.typography.label),
          if (editing) ...[
            if (questions.length > 1)
              Semantics(
                liveRegion: true,
                child: Text(
                  '第 ${_index + 1} 题，共 ${questions.length} 题',
                  style: t.typography.label.copyWith(color: c.contentSecondary),
                ),
              ),
            _questionStep(context, questions[_index], titleStyle),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: sp.sm,
              runSpacing: sp.xs,
              children: [
                if (_index > 0)
                  OxButton(
                    label: '上一题',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: _active ? () => _goTo(_index - 1) : null,
                  ),
                if (_index + 1 < questions.length)
                  OxButton(
                    label: '下一题',
                    size: OxButtonSize.compact,
                    onPressed: _active && _answer(questions[_index]) != null
                        ? () => _goTo(_index + 1)
                        : null,
                  )
                else if (_phase != _SubmitPhase.sending)
                  OxButton(
                    label: '提交答复',
                    size: OxButtonSize.compact,
                    onPressed: _active && _answers.length == questions.length
                        ? _submit
                        : null,
                  ),
              ],
            ),
          ] else
            for (final question in questions)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: sp.xs,
                children: [
                  Text(question.title, style: titleStyle),
                  for (final label
                      in sent
                          ? [_answer(question)!]
                          : question.options.map((option) => option.label))
                    Text(label, style: t.typography.resolvedBodyReading),
                ],
              ),
          if (status case (final phase, final color, final label))
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  OxStatusMorph(phase: phase, color: color),
                  SizedBox(width: sp.xs),
                  Expanded(
                    child: Text(
                      label,
                      style: t.typography.label.copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _questionStep(
    BuildContext context,
    OxPlanQuestion question,
    TextStyle titleStyle,
  ) {
    final sp = OxThemeScope.of(context).spacing;
    final index = _index;
    final input = _inputs.putIfAbsent(question.id, TextEditingController.new);
    final focus = _focus.putIfAbsent(question.id, FocusNode.new);
    return OxFadeSlideIn(
      key: ValueKey(question.id),
      child: Column(
        spacing: sp.xs,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(question.title, style: titleStyle),
          ),
          for (final option in question.options)
            _OxPlanChoice(
              label: option.label,
              selected: _selected[question.id] == option.id,
              onSelected: _active
                  ? () => _select(question.id, option.id, index)
                  : null,
            ),
          OxTextField(
            label: '自填答复',
            controller: input,
            focusNode: focus,
            enabled: _active,
            maxLines: 3,
            minLines: 1,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            onChanged: (value) => _changeCustom(question.id, value, index),
          ),
        ],
      ),
    );
  }
}

class _OxPlanChoice extends StatelessWidget {
  const _OxPlanChoice({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    return OxKeyboardAction(
      onActivate: onSelected,
      child: Semantics(
        label: label,
        enabled: onSelected != null,
        checked: selected,
        inMutuallyExclusiveGroup: true,
        onTap: onSelected,
        excludeSemantics: true,
        child: OxSpringPress(
          onTap: onSelected,
          pressedScale: 0.985,
          haptic: OxHapticKind.select,
          triggerHaptic: true,
          child: AnimatedContainer(
            duration: motion.microDuration,
            curve: OxMotionSpec.microCurve,
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(
              horizontal: t.spacing.sm,
              vertical: t.spacing.xs,
            ),
            decoration: BoxDecoration(
              color: selected ? c.surfaceTinted : c.surfaceSubtle,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(
                color: selected ? c.brandPrimary : c.borderSubtle,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? c.brandPrimary : c.contentSecondary,
                  size: t.components.iconMd,
                  applyTextScaling: false,
                ),
                SizedBox(width: t.spacing.sm),
                Expanded(
                  child: Text(
                    label,
                    style: t.typography.resolvedBodyReading.copyWith(
                      color: c.contentPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
