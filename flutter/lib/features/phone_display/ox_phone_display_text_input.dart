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
      await widget.send(_controller.text);
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _displayError(error, '文字未输入。请检查副屏中的输入框。');
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final tooLong =
        _controller.text.length > OxPhoneDisplayService.maxTextLength;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OxTextField(
          controller: _controller,
          autofocus: true,
          hint: '字母、数字或符号',
          semanticLabel: '副屏输入文字',
          minLines: 2,
          maxLines: 5,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          showClearButton: true,
          enabled: !_sending,
          errorText: tooLong ? '文字过长。请分段输入。' : _error,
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
            onPressed: _sending || tooLong || _controller.text.isEmpty
                ? null
                : () => unawaited(_send()),
          ),
        ),
      ],
    );
  }
}
