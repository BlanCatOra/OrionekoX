import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

enum OxFieldErrorKind { localFormat, networkAuth, protocol, modelError }

class OxTextField extends StatefulWidget {
  const OxTextField({
    super.key,
    this.label,
    this.hint,
    this.helperText,
    this.errorText,
    this.errorKind,
    this.errorFixHint,
    this.controller,
    this.initialValue,
    this.onChanged,
    this.maxLines = 1,
    this.obscureText = false,
    this.mono = false,
    this.showClearButton = false,
  });

  final String? label;
  final String? hint;
  final String? helperText;
  final String? errorText;
  final OxFieldErrorKind? errorKind;
  final String? errorFixHint;
  final TextEditingController? controller;
  final String? initialValue;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final bool obscureText;
  final bool mono;
  final bool showClearButton;

  @override
  State<OxTextField> createState() => _OxTextFieldState();
}

class _OxTextFieldState extends State<OxTextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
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

    Widget? suffix;
    if (widget.obscureText) {
      suffix = Semantics(
        button: true,
        label: _obscured ? '显示密钥' : '隐藏密钥',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _obscured = !_obscured),
          child: Icon(
            _obscured
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            size: 18,
            color: c.inkMuted,
          ),
        ),
      );
    } else if (widget.showClearButton && widget.controller != null) {
      suffix = Semantics(
        button: true,
        label: '清除输入',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            widget.controller!.clear();
            widget.onChanged?.call('');
          },
          child: Icon(Icons.close, size: 16, color: c.inkMuted),
        ),
      );
    }

    return Semantics(
      textField: true,
      label: widget.label ?? widget.hint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.label != null) ...[
            Text(
              widget.label!,
              style: t.typography.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: sp.xs),
          ],
          TextFormField(
            controller: widget.controller,
            initialValue: controllerOrInitial(),
            onChanged: widget.onChanged,
            obscureText: _obscured,
            maxLines: widget.obscureText ? 1 : widget.maxLines,
            style: widget.mono || widget.maxLines > 1
                ? t.typography.mono
                : t.typography.body,
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: t.typography.bodyMuted,
              errorText: formattedError,
              errorMaxLines: 3,
              errorStyle: t.typography.topBarSubtitle.copyWith(color: c.danger),
              isDense: true,
              filled: true,
              fillColor: c.surfaceSubtle,
              contentPadding: EdgeInsets.all(sp.md),
              suffixIcon: suffix,
              enabledBorder: OutlineInputBorder(
                borderRadius: t.radius.controlBorderRadius,
                borderSide: BorderSide(
                  color: hasError ? c.statusError : c.borderDefault,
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
      ),
    );
  }

  String? controllerOrInitial() =>
      widget.controller == null ? widget.initialValue : null;
}
