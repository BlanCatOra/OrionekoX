import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 统一图标按钮语义色调。
enum OxIconButtonTone {
  /// 无底色纯图标，按压时呈现极轻墨色反馈。
  plain,

  /// 轻着色表面，适合工具栏高频操作或选中态。
  tinted,

  /// 带发丝边框的表面按钮，适合卡片顶部与操作栏。
  bordered,

  /// 危险操作（删除、终止、清空）。
  danger,
}

/// 统一触感图标按钮：保证 ≥44×44dp 触控热区、物理弹簧按压缩放、触觉反馈与完整无障碍语义。
class OxIconButton extends StatefulWidget {
  const OxIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.onPressed,
    this.tone = OxIconButtonTone.plain,
    this.iconSize,
    this.color,
    this.tooltip,
    this.minSize = 44.0,
    this.visualSize = 36.0,
    this.selected = false,
    this.showDot = false,
    this.circular = false,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final OxIconButtonTone tone;
  final double? iconSize;
  final Color? color;
  final String? tooltip;
  final double minSize;
  final double visualSize;
  final bool selected;
  final bool showDot;
  final bool circular;

  @override
  State<OxIconButton> createState() => _OxIconButtonState();
}

class _OxIconButtonState extends State<OxIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _pressDown(OxMotionConfig motion) {
    setState(() => _pressed = true);
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateTo(
      0.90,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release(OxMotionConfig motion) {
    if (_pressed) {
      setState(() => _pressed = false);
    }
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(OxMotionSpec.tactileSpring, _scaleCtrl.value, 1.0, 0.45),
    );
  }

  void _handleTap(OxMotionConfig motion) {
    OxHaptics.trigger(
      widget.tone == OxIconButtonTone.danger
          ? OxHapticKind.danger
          : OxHapticKind.tap,
      enabled: motion.hapticsEnabled,
    );
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final enabled = widget.onPressed != null;
    final isDark = t.brightness == Brightness.dark;

    final Color bg;
    final Color fg;
    final Color borderColor;

    switch (widget.tone) {
      case OxIconButtonTone.plain:
        bg = widget.selected
            ? c.brandPrimary.withValues(alpha: isDark ? 0.18 : 0.10)
            : (_pressed && enabled
                  ? c.contentPrimary.withValues(alpha: isDark ? 0.10 : 0.06)
                  : const Color(0x00000000));
        fg = !enabled
            ? c.contentDisabled
            : (widget.color ??
                  (widget.selected ? c.brandPrimary : c.contentPrimary));
        borderColor = const Color(0x00000000);
      case OxIconButtonTone.tinted:
        bg = !enabled
            ? c.disabledBg
            : (widget.selected
                  ? c.brandPrimary.withValues(alpha: isDark ? 0.24 : 0.14)
                  : (_pressed ? c.surfaceMuted : c.surfaceTinted));
        fg = !enabled ? c.contentDisabled : (widget.color ?? c.accentInk);
        borderColor = enabled && widget.selected
            ? c.brandPrimary.withValues(alpha: 0.36)
            : const Color(0x00000000);
      case OxIconButtonTone.bordered:
        bg = !enabled
            ? c.disabledBg
            : (_pressed
                  ? c.surfaceMuted
                  : (widget.selected ? c.surfaceTinted : c.surfaceElevated));
        fg = !enabled
            ? c.contentDisabled
            : (widget.color ??
                  (widget.selected ? c.brandPrimary : c.contentPrimary));
        borderColor = !enabled
            ? c.borderDefault
            : (widget.selected
                  ? c.brandPrimary.withValues(alpha: 0.52)
                  : c.borderStrong.withValues(alpha: isDark ? 0.48 : 0.56));
      case OxIconButtonTone.danger:
        bg = !enabled
            ? c.disabledBg
            : c.statusError.withValues(alpha: _pressed ? 0.18 : 0.10);
        fg = !enabled ? c.contentDisabled : (widget.color ?? c.statusError);
        borderColor = enabled
            ? c.statusError.withValues(alpha: 0.36)
            : c.borderDefault;
    }

    final radius = widget.circular
        ? BorderRadius.circular(widget.visualSize / 2)
        : t.radius.controlBorderRadius;

    final iconGlyph = Icon(
      widget.icon,
      size: widget.iconSize ?? t.components.iconMd,
      color: fg,
    );

    final visualBox = AnimatedContainer(
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
      width: widget.visualSize,
      height: widget.visualSize,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: borderColor.a > 0
            ? Border.all(color: borderColor, width: t.components.borderThin)
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          iconGlyph,
          if (widget.showDot)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: c.brandPrimary,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.canvas, width: 1.2),
                ),
              ),
            ),
        ],
      ),
    );

    final hitSize = widget.minSize < 44.0 ? 44.0 : widget.minSize;

    Widget content = ConstrainedBox(
      constraints: BoxConstraints(minWidth: hitSize, minHeight: hitSize),
      child: Center(
        widthFactor: 1.0,
        heightFactor: 1.0,
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          builder: (context, child) {
            final s = motion.physicsEnabled
                ? _scaleCtrl.value.clamp(0.84, 1.08)
                : 1.0;
            if ((s - 1.0).abs() < 0.0005) return child!;
            return Transform.scale(scale: s, child: child);
          },
          child: visualBox,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      content = Tooltip(
        message: widget.tooltip!,
        waitDuration: const Duration(milliseconds: 520),
        child: content,
      );
    }

    final activate = enabled ? () => _handleTap(motion) : null;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      onTap: activate,
      child: OxKeyboardAction(
        onActivate: activate,
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _pressDown(motion) : null,
            onTapUp: enabled ? (_) => _release(motion) : null,
            onTapCancel: enabled ? () => _release(motion) : null,
            onTap: activate,
            child: content,
          ),
        ),
      ),
    );
  }
}
