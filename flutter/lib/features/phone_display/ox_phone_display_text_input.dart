part of 'ox_phone_display_page.dart';

class _PhoneDisplayTextInput extends StatefulWidget {
  const _PhoneDisplayTextInput({
    required this.draft,
    required this.onChanged,
    required this.send,
  });

  final String draft;
  final ValueChanged<String> onChanged;
  final Future<void> Function(String) send;

  @override
  State<_PhoneDisplayTextInput> createState() => _PhoneDisplayTextInputState();
}

class _PhoneDisplayTextInputState extends State<_PhoneDisplayTextInput> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.draft,
  );
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final text = _controller.text;
      await widget.send(text);
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop(text.runes.length);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _displayError(error, '文字按键的派发状态未确认。请核对副屏输入框。');
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final text = _controller.text;
    final problem = text.isEmpty
        ? null
        : OxPhoneDisplayService.textInputProblem(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OxTextField(
          controller: _controller,
          autofocus: true,
          hint: '英文字母、数字或键盘符号',
          semanticLabel: '副屏输入文字',
          minLines: 2,
          maxLines: 5,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          showClearButton: true,
          enabled: !_sending,
          errorText: problem ?? _error,
          onChanged: (value) {
            widget.onChanged(value);
            setState(() => _error = null);
          },
        ),
        SizedBox(height: tokens.spacing.md),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: OxButton(
            label: '输入',
            busy: _sending,
            onPressed: _sending || problem != null || text.isEmpty
                ? null
                : () => unawaited(_send()),
          ),
        ),
      ],
    );
  }
}
