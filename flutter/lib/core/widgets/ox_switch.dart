import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 参照 v4 基准稿的弹簧胶囊开关（44x26dp 视觉轨道 + 按压横向拉伸微交互，外包 48x44dp 触控区）。
class OxSwitch extends StatefulWidget {
  const OxSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<OxSwitch> createState() => _OxSwitchState();
}

class _OxSwitchState extends State<OxSwitch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final enabled = widget.onChanged != null;
    final isPaper = t.id == 'paper_ink';

    final trackColor = !enabled
        ? c.disabledBg
        : (widget.value
            ? c.accent
            : (isPaper
                ? const Color(0x28241E18)
                : c.inkPrimary.withValues(alpha: 0.22)));

    final thumbColor = enabled ? const Color(0xFFFFFCF7) : c.disabledInk;
    final duration = motion.scale(const Duration(milliseconds: 210));
    final thumbWidth = _pressed && enabled && duration > Duration.zero ? 24.0 : 20.0;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: !enabled
            ? null
            : () {
                OxHaptics.trigger(
                  OxHapticKind.select,
                  enabled: motion.hapticsEnabled,
                );
                widget.onChanged!(!widget.value);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48.0, minHeight: 44.0),
          child: Center(
            widthFactor: 1.0,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: 44.0,
              height: 26.0,
              padding: const EdgeInsets.all(3.0),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedAlign(
                duration: duration,
                curve: Curves.easeOutBack,
                alignment:
                    widget.value ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: motion.scale(const Duration(milliseconds: 120)),
                  curve: Curves.easeOutCubic,
                  width: thumbWidth,
                  height: 20.0,
                  decoration: BoxDecoration(
                    color: thumbColor,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x2E18130E),
                        blurRadius: 4,
                        offset: Offset(0, 1.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
