import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

/// 为自绘触控组件提供键盘焦点、焦点轮廓和激活操作。
class OxKeyboardAction extends StatefulWidget {
  const OxKeyboardAction({
    super.key,
    required this.onActivate,
    required this.child,
  });

  final VoidCallback? onActivate;
  final Widget child;

  @override
  State<OxKeyboardAction> createState() => _OxKeyboardActionState();
}

class _OxKeyboardActionState extends State<OxKeyboardAction> {
  bool _hasFocus = false;
  late FocusHighlightMode _mode;

  @override
  void initState() {
    super.initState();
    _mode = FocusManager.instance.highlightMode;
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  void _onHighlightMode(FocusHighlightMode mode) {
    if (mounted) setState(() => _mode = mode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final enabled = widget.onActivate != null;
    return Focus(
      canRequestFocus: enabled,
      skipTraversal: !enabled,
      onFocusChange: (focused) => setState(() => _hasFocus = focused),
      onKeyEvent: (_, event) {
        if (!enabled || event is! KeyDownEvent) return KeyEventResult.ignored;
        const keys = [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.space,
        ];
        if (!keys.contains(event.logicalKey)) return KeyEventResult.ignored;
        widget.onActivate!();
        return KeyEventResult.handled;
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_hasFocus && enabled && _mode == FocusHighlightMode.traditional)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: t.colors.accent,
                      width: t.components.borderFocus,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
