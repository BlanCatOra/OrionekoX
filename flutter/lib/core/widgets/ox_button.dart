import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxButtonTone {
  primary,
  secondary,
  ghost,
  danger,

  /// 语义化着色操作：温润纸墨着色胶囊。
  tintedCapsule,
}

enum OxButtonSize {
  regular,
  compact,
}

class OxButton extends StatefulWidget {
  const OxButton({
    super.key,
    required this.label,
    this.onPressed,
    this.tone = OxButtonTone.primary,
    this.size = OxButtonSize.regular,
    this.icon,
    this.expanded = false,
    this.busy = false,
    this.semanticLabel,
    this.actionId,
    this.actionGuard,
    this.releaseOnComplete = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final OxButtonTone tone;
  final OxButtonSize size;
  final IconData? icon;
  final bool expanded;
  final bool busy;
  final String? semanticLabel;

  /// 动作标识。与 [actionGuard] 同时提供时，同一次进行中的动作只执行一次。
  final String? actionId;

  /// 动作去重器。用于防止连点、长按松开与晚回状态重复提交。
  final OxActionGuard? actionGuard;

  /// 为 true 时，同步回调结束后立即释放动作占用。
  /// 异步动作应设为 false，由调用方在完成后调用 [OxActionGuard.finish]。
  final bool releaseOnComplete;

  @override
  State<OxButton> createState() => _OxButtonState();
}

class _OxButtonState extends State<OxButton> {
  bool _pressed = false;

  void _handleTap(OxMotionConfig motion) {
    OxHaptics.trigger(
      widget.tone == OxButtonTone.danger
          ? OxHapticKind.danger
          : OxHapticKind.tap,
      enabled: motion.hapticsEnabled,
    );
    final guard = widget.actionGuard;
    final id = widget.actionId;
    if (guard == null || id == null) {
      widget.onPressed?.call();
      return;
    }
    if (!guard.tryStart(id)) return;
    try {
      widget.onPressed?.call();
    } finally {
      if (widget.releaseOnComplete) guard.finish(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final enabled = widget.onPressed != null && !widget.busy;
    final isPaper = t.id == 'paper_ink';
    final isCompact = widget.size == OxButtonSize.compact;

    final Color bg;
    final Color fg;
    final Color borderColor;
    final BorderRadius radius;

    switch (widget.tone) {
      case OxButtonTone.primary:
        bg = enabled ? c.accent : c.disabledBg;
        fg = enabled ? c.accentOn : c.disabledInk;
        borderColor = const Color(0x00000000);
        radius = BorderRadius.circular(isCompact ? 999 : 12);
      case OxButtonTone.secondary:
        bg = enabled
            ? (isPaper ? const Color(0xFFF3EDE1) : c.surfaceSubtle)
            : c.disabledBg;
        fg = enabled ? c.inkPrimary : c.disabledInk;
        borderColor = enabled
            ? (isPaper ? const Color(0xFFE0D6C6) : c.border)
            : c.border;
        radius = BorderRadius.circular(isCompact ? 999 : 11);
      case OxButtonTone.ghost:
        bg = _pressed && enabled
            ? c.inkPrimary.withValues(alpha: 0.06)
            : const Color(0x00000000);
        fg = enabled ? c.accent : c.disabledInk;
        borderColor = const Color(0x00000000);
        radius = BorderRadius.circular(isCompact ? 999 : 10);
      case OxButtonTone.danger:
        bg = enabled
            ? c.danger.withValues(alpha: 0.08)
            : c.disabledBg;
        fg = enabled ? c.danger : c.disabledInk;
        borderColor = enabled
            ? c.danger.withValues(alpha: 0.42)
            : c.border;
        radius = BorderRadius.circular(isCompact ? 999 : 11);
      case OxButtonTone.tintedCapsule:
        bg = enabled
            ? (isPaper ? const Color(0xFFF7EFDF) : c.accentSoft)
            : c.disabledBg;
        fg = enabled
            ? (isPaper ? c.inkPrimary : c.accent)
            : c.disabledInk;
        borderColor = enabled
            ? (isPaper
                ? const Color(0xFFD9CBB8)
                : c.accent.withValues(alpha: 0.34))
            : c.border;
        radius = t.radius.capsuleBorderRadius;
    }

    // 外层触控热区始终消费设计令牌 buttonMinHeight (48dp)，内部视觉胶囊保持克制呼吸感。
    final double minTouchHeight = t.components.buttonMinHeight;
    final double visualMinHeight = isCompact ? 32.0 : 40.0;
    final EdgeInsetsGeometry visualPadding = isCompact
        ? EdgeInsets.symmetric(horizontal: sp.md, vertical: 5.0)
        : EdgeInsets.symmetric(horizontal: sp.lg, vertical: 8.0);
    final bool useChamfer =
        widget.tone == OxButtonTone.primary && t.id == 'terminal_mono';
    final pressScale = (_pressed && enabled) ? 0.965 : 1.0;

    final TextStyle labelStyle = t.typography.body.copyWith(
      fontSize: isCompact ? 12.5 : 13.5,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
      color: fg,
    );

    final Widget visualBox = AnimatedContainer(
      duration: motion.scale(Duration(milliseconds: t.motion.stateMs)),
      curve: Curves.easeOutCubic,
      constraints: BoxConstraints(minHeight: visualMinHeight),
      padding: visualPadding,
      decoration: useChamfer
          ? BoxDecoration(color: bg)
          : BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: borderColor.a > 0
                  ? Border.all(color: borderColor, width: 1.0)
                  : null,
              boxShadow: (widget.tone == OxButtonTone.primary && enabled)
                  ? [
                      BoxShadow(
                        color: c.accent.withValues(alpha: isPaper ? 0.18 : 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
      child: Row(
        mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.busy) ...[
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            ),
            SizedBox(width: sp.xs + 2),
          ] else if (widget.icon != null) ...[
            Icon(widget.icon, size: isCompact ? 14.0 : t.components.iconSm, color: fg),
            SizedBox(width: sp.xs + 2),
          ],
          Flexible(
            child: Text(
              widget.label,
              style: labelStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    final Widget styledVisual = useChamfer
        ? ClipPath(
            clipper: const OxChamferClipper(primaryCut: 10, secondaryCut: 10),
            child: CustomPaint(
              foregroundPainter: OxChamferBorderPainter(
                borderColor: enabled ? c.accent : c.border,
                borderWidth: 1.0,
                primaryCut: 10,
                secondaryCut: 10,
              ),
              child: visualBox,
            ),
          )
        : visualBox;

    final Duration scaleDuration = _pressed
        ? motion.scale(const Duration(milliseconds: 90))
        : motion.scale(const Duration(milliseconds: 200));

    final Widget hitZone = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minTouchHeight),
      child: Center(
        widthFactor: widget.expanded ? null : 1.0,
        child: AnimatedScale(
          scale: scaleDuration == Duration.zero ? 1.0 : pressScale,
          duration: scaleDuration,
          curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
          child: widget.expanded
              ? SizedBox(width: double.infinity, child: styledVisual)
              : styledVisual,
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      onTap: enabled ? () => _handleTap(motion) : null,
      label: widget.semanticLabel ?? widget.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTap: enabled ? () => _handleTap(motion) : null,
          child: widget.expanded
              ? SizedBox(width: double.infinity, child: hitZone)
              : hitZone,
        ),
      ),
    );
  }
}
