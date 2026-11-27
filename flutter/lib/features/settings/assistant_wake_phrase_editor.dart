import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<OxWakePhrase?> showOxWakePhraseEditor(
  BuildContext context,
  OxWakeStatus status,
) => OxSheet.show<OxWakePhrase>(
  context,
  title: '编辑唤醒词',
  child: _WakePhraseEditor(status),
);

class _WakePhraseEditor extends StatefulWidget {
  const _WakePhraseEditor(this.status);

  final OxWakeStatus status;

  @override
  State<_WakePhraseEditor> createState() => _WakePhraseEditorState();
}

class _WakePhraseEditorState extends State<_WakePhraseEditor> {
  late final TextEditingController _phrase, _pronunciation;
  late TextEditingValue _lastPhraseEdit;
  final _pronunciationFocus = FocusNode();
  bool _manual = false;
  bool _checking = false;
  bool _saving = false;
  Timer? _debounce;
  int _reviewId = 0;
  OxWakePhrase? _preview;
  String? _message;

  @override
  void initState() {
    super.initState();
    _phrase = TextEditingController(text: widget.status.wakePhrase);
    _pronunciation = TextEditingController(
      text: widget.status.wakePronunciation,
    );
    _lastPhraseEdit = _phrase.value;
    _phrase.addListener(_phraseEdited);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pronunciationFocus.dispose();
    _phrase.dispose();
    _pronunciation.dispose();
    super.dispose();
  }

  void _phraseEdited() {
    final current = _phrase.value;
    final changed = current.text != _lastPhraseEdit.text;
    if (!changed && current.composing == _lastPhraseEdit.composing) return;
    _lastPhraseEdit = current;
    if (_saving) return;
    if (changed && !_manual) _pronunciation.clear();
    _checkPronunciation();
  }

  void _checkPronunciation() {
    final id = ++_reviewId;
    _debounce?.cancel();
    final phrase = _phrase.text.trim();
    final pinyin = _manual ? _pronunciation.text.trim() : null;
    final composing =
        _phrase.value.isComposingRangeValid &&
        !_phrase.value.composing.isCollapsed;
    final canPreview = phrase.isNotEmpty && !composing;
    setState(() {
      _checking = canPreview;
      _preview = null;
      _message = null;
    });
    if (!canPreview) return;
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final result = await OxSystemAssistant.previewWakePhrase(
        phrase,
        pinyin: pinyin,
      );
      if (!mounted || id != _reviewId || _saving) return;
      final preview = result.value;
      if (!_manual && preview != null) {
        _pronunciation.value = TextEditingValue(
          text: preview.pronunciation,
          selection: TextSelection.collapsed(
            offset: preview.pronunciation.length,
          ),
        );
      }
      setState(() {
        _checking = false;
        _preview = preview;
        _message = result.message;
      });
    });
  }

  Future<void> _apply(Future<OxWakePhraseResult> Function() action) async {
    if (_saving) return;
    _reviewId++;
    _debounce?.cancel();
    setState(() {
      _saving = true;
      _checking = false;
      _message = null;
    });
    FocusScope.of(context).unfocus();
    final result = await action();
    if (!mounted) return;
    if (result.value case final saved?) {
      Navigator.of(context).pop(saved);
    } else {
      setState(() {
        _saving = false;
        _message = result.message;
      });
    }
  }

  Future<void> _save() async {
    final preview = _preview;
    if (preview == null || _saving) return;
    final pinyin = _manual ? preview.pronunciation : null;
    await _apply(
      () => OxSystemAssistant.setWakePhrase(preview.phrase, pinyin: pinyin),
    );
  }

  Future<void> _restoreDefault() async {
    FocusScope.of(context).unfocus();
    final confirmed = await OxDialog.confirm(
      context,
      title: '恢复默认唤醒词',
      message: '恢复后需重新开启监听。',
      confirmLabel: '恢复默认',
    );
    if (confirmed && mounted) await _apply(OxSystemAssistant.resetWakePhrase);
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return PopScope<OxWakePhrase>(
      canPop: !_saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          OxTextField(
            label: '称呼',
            hint: '输入汉字',
            controller: _phrase,
            autofocus: true,
            enabled: !_saving,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _pronunciationFocus.requestFocus(),
          ),
          SizedBox(height: theme.spacing.sm),
          OxTextField(
            label: '读音',
            helperText: '用空格分隔带声调的拼音。',
            controller: _pronunciation,
            focusNode: _pronunciationFocus,
            enabled: !_saving,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              _manual = value.trim().isNotEmpty;
              _checkPronunciation();
            },
          ),
          if (_checking || _message != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _message ?? '正在检查读音…',
                style: theme.typography.bodyMuted,
              ),
            ),
          SizedBox(height: theme.spacing.md),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: theme.spacing.sm,
            runSpacing: theme.spacing.sm,
            children: [
              OxButton(
                label: '恢复默认',
                tone: OxButtonTone.ghost,
                onPressed: _saving ? null : _restoreDefault,
              ),
              OxButton(
                label: '取消',
                tone: OxButtonTone.secondary,
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
              ),
              OxButton(
                label: '保存唤醒词',
                busy: _saving,
                onPressed: _saving || _preview == null ? null : _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
