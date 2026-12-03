import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

/// 为自绘触控组件提供键盘焦点、焦点轮廓和激活操作。
class OxKeyboardAction extends StatefulWidget {
  const OxKeyboardAction({
    super.key,
    required this.onActivate,
    required this.child,
    this.surfaceColor,
    this.borderRadius,
  });

  final VoidCallback? onActivate;
  final Widget child;
  final Color? surfaceColor;
  final BorderRadius? borderRadius;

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
    final showRing =
        _hasFocus && enabled && _mode == FocusHighlightMode.traditional;
    final surface = widget.surfaceColor;
    Color ringColor() {
      if (surface == null) return t.colors.accent;
      final bg = Color.alphaBlend(surface, t.colors.canvas);
      for (final candidate in [
        t.colors.accent,
        t.colors.accentOn,
        t.colors.contentPrimary,
      ]) {
        if (OxContrastAudit.contrastRatio(candidate, bg) >= 3.5)
          return candidate;
      }
      return bg.computeLuminance() > 0.179
          ? const Color(0xFF000000)
          : const Color(0xFFFFFFFF);
    }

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
          if (showRing)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.all(surface == null ? 0.0 : 3.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius:
                          widget.borderRadius ?? t.radius.controlBorderRadius,
                      border: Border.all(
                        color: ringColor(),
                        width: surface == null
                            ? t.components.borderFocus
                            : t.components.borderFocus.clamp(3.0, 4.0),
                      ),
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
