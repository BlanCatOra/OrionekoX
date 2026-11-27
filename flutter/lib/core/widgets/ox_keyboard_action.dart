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
  bool _highlight = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FocusableActionDetector(
      enabled: widget.onActivate != null,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (value) => setState(() => _highlight = value),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: t.radius.controlBorderRadius,
          border: _highlight && widget.onActivate != null
              ? Border.all(
                  color: t.colors.accent,
                  width: t.components.borderFocus,
                )
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}
