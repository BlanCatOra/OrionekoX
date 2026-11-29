import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxFieldErrorKind { localFormat, networkAuth, protocol, modelError }

class OxTextField extends StatefulWidget {
  const OxTextField({
    super.key,
    this.label,
    this.semanticLabel,
    this.hint,
    this.helperText,
    this.errorText,
    this.errorKind,
    this.errorFixHint,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.onChanged,
    this.onSubmitted,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.inputFormatters,
    this.obscureText = false,
    this.showPasswordToggle = true,
    this.mono = false,
    this.showClearButton = false,
    this.enabled = true,
    this.autofocus = false,
    this.prefixIcon,
    this.keyboardType,
    this.textInputAction,
  });

  final String? label;
  final String? semanticLabel;
  final String? hint;
  final String? helperText;
  final String? errorText;
  final OxFieldErrorKind? errorKind;
  final String? errorFixHint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? minLines;
  final int maxLines;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final bool showPasswordToggle;
  final bool mono;
  final bool showClearButton;
  final bool enabled;
  final bool autofocus;
  final IconData? prefixIcon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;

  @override
  State<OxTextField> createState() => _OxTextFieldState();
}

class _OxTextFieldState extends State<OxTextField> {
  late bool _obscured;
  int _errorShakeEpoch = 0;
  final _formFieldKey = GlobalKey<FormFieldState<String>>();

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
  }

  @override
  void didUpdateWidget(covariant OxTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText ||
        oldWidget.controller != widget.controller ||
        oldWidget.label != widget.label ||
        oldWidget.semanticLabel != widget.semanticLabel ||
        (widget.controller == null &&
            oldWidget.initialValue != widget.initialValue)) {
      _obscured = widget.obscureText;
    }
    final oldErr = oldWidget.errorText?.trim() ?? '';
    final newErr = widget.errorText?.trim() ?? '';
    if (newErr.isNotEmpty && newErr != oldErr) {
      _errorShakeEpoch += 1;
    }
  }

  String _errorKindPrefix(OxFieldErrorKind kind) {
    switch (kind) {
      case OxFieldErrorKind.localFormat:
        return '格式校验';
      case OxFieldErrorKind.networkAuth:
        return '网络/认证';
      case OxFieldErrorKind.protocol:
        return '协议错误';
      case OxFieldErrorKind.modelError:
        return '模型返回异常';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;
    final formattedError = hasError && widget.errorKind != null
        ? '[${_errorKindPrefix(widget.errorKind!)}] ${widget.errorText!}'
        : widget.errorText;

    final fieldName = widget.semanticLabel ?? widget.label;
    final target = fieldName == null || fieldName.isEmpty
        ? '输入内容'
        : '“$fieldName”的输入内容';

    Widget fieldAction(String label, IconData icon, VoidCallback onPressed) {
      final activate = widget.enabled ? onPressed : null;
      return Semantics(
        button: true,
        enabled: widget.enabled,
        label: label,
        onTap: activate,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: activate,
          child: SizedBox.square(
            dimension: 48,
            child: Icon(icon, size: 19, color: c.contentSecondary),
          ),
        ),
      );
    }

    Widget? suffix;
    if (widget.obscureText && widget.showPasswordToggle) {
      suffix = fieldAction(
        '${_obscured ? '显示' : '隐藏'}$target',
        _obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        () => setState(() => _obscured = !_obscured),
      );
    } else if (!widget.obscureText && widget.showClearButton) {
      Widget clearButton() => fieldAction('清除$target', Icons.close_rounded, () {
        _formFieldKey.currentState?.didChange('');
        widget.onChanged?.call('');
        if (widget.controller == null) setState(() {});
      });

      final controller = widget.controller;
      if (controller != null) {
        suffix = ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, value, _) =>
              value.text.isEmpty ? const SizedBox.shrink() : clearButton(),
        );
      } else if ((_formFieldKey.currentState?.value ??
              widget.initialValue ??
              '')
          .isNotEmpty) {
        suffix = clearButton();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          ExcludeSemantics(
            child: Text(
              widget.label!,
              style: t.typography.label.copyWith(
                color: c.contentSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          SizedBox(height: sp.xs + 1),
        ],
        OxErrorShake(
          shakeEpoch: _errorShakeEpoch,
          child: Semantics(
            identifier: fieldName,
            label: fieldName ?? widget.hint,
            child: TextFormField(
              key: _formFieldKey,
              controller: widget.controller,
              focusNode: widget.focusNode,
              enabled: widget.enabled,
              initialValue: widget.controller == null
                  ? widget.initialValue
                  : null,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              autofocus: widget.autofocus,
              onFieldSubmitted: widget.onSubmitted,
              onChanged: (value) {
                widget.onChanged?.call(value);
                if (widget.showClearButton && widget.controller == null) {
                  setState(() {});
                }
              },
              obscureText:
                  widget.obscureText &&
                  (!widget.showPasswordToggle || _obscured),
              enableSuggestions: !widget.obscureText,
              enableIMEPersonalizedLearning: !widget.obscureText,
              autocorrect: !widget.obscureText,
              autofillHints: widget.obscureText ? null : const [],
              smartDashesType: widget.obscureText
                  ? SmartDashesType.disabled
                  : null,
              smartQuotesType: widget.obscureText
                  ? SmartQuotesType.disabled
                  : null,
              maxLength: widget.maxLength,
              inputFormatters: widget.inputFormatters,
              minLines: widget.obscureText ? 1 : widget.minLines,
              maxLines: widget.obscureText ? 1 : widget.maxLines,
              style: widget.mono ? t.typography.mono : t.typography.body,
              decoration: InputDecoration(
                hintText: widget.label != null ? widget.hint : null,
                hint: widget.label == null && widget.hint != null
                    ? ExcludeSemantics(child: Text(widget.hint!))
                    : null,
                hintStyle:
                    (widget.mono ? t.typography.mono : t.typography.bodyMuted)
                        .copyWith(
                          color: c.contentSecondary.withValues(alpha: 0.80),
                        ),
                prefixIcon: widget.prefixIcon == null
                    ? null
                    : Icon(
                        widget.prefixIcon,
                        size: 18,
                        color: c.contentSecondary,
                      ),
                prefixIconConstraints: widget.prefixIcon == null
                    ? null
                    : const BoxConstraints(minWidth: 40, minHeight: 40),
                errorText: formattedError,
                errorMaxLines: 3,
                errorStyle: t.typography.topBarSubtitle.copyWith(
                  color: c.danger,
                ),
                isDense: true,
                filled: true,
                fillColor: t.brightness == Brightness.light
                    ? c.surfaceSubtle
                    : c.surfaceMuted,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: sp.md,
                  vertical: 12.5,
                ),
                suffixIcon: suffix,
                suffixIconConstraints:
                    widget.showClearButton && !widget.obscureText
                    ? const BoxConstraints()
                    : null,
                enabledBorder: OutlineInputBorder(
                  borderRadius: t.radius.controlBorderRadius,
                  borderSide: BorderSide(
                    color: hasError
                        ? c.statusError
                        : c.borderStrong.withValues(
                            alpha: t.brightness == Brightness.dark
                                ? 0.52
                                : 0.45,
                          ),
                    width: t.components.borderThin,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: t.radius.controlBorderRadius,
                  borderSide: BorderSide(
                    color: hasError ? c.statusError : c.brandPrimary,
                    width: t.components.borderFocus,
                  ),
                ),
                errorBorder: OutlineInputBorder(
                  borderRadius: t.radius.controlBorderRadius,
                  borderSide: BorderSide(
                    color: c.statusError,
                    width: t.components.borderThin,
                  ),
                ),
                focusedErrorBorder: OutlineInputBorder(
                  borderRadius: t.radius.controlBorderRadius,
                  borderSide: BorderSide(
                    color: c.statusError,
                    width: t.components.borderFocus,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hasError && widget.errorFixHint != null) ...[
          SizedBox(height: sp.xs),
          Text(
            '修复建议：${widget.errorFixHint!}',
            style: t.typography.topBarSubtitle.copyWith(color: c.inkSecondary),
          ),
        ] else if (widget.helperText != null && !hasError) ...[
          SizedBox(height: sp.xs),
          Text(widget.helperText!, style: t.typography.topBarSubtitle),
        ],
      ],
    );
  }
}
