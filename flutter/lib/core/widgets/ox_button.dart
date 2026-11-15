import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxButtonTone {
  primary,
  secondary,
  ghost,
  danger,
  /// 语义化着色操作：有色字符搭配透明胶囊底色。
  tintedCapsule,
}

class OxButton extends StatefulWidget {
  const OxButton({
    super.key,
    required this.label,
    this.onPressed,
    this.tone = OxButtonTone.primary,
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

  void _handleTap() {
    final guard = widget.actionGuard;
    final id = widget.actionId;
    if (guard == null || id == null) {
      widget.onPressed?.call();
      return;
    }
    if (!guard.tryStart(id)) return;
    // 动作在本次点击期间保持占用，下一次点击在 finish 前会被丢弃。
    try {
      widget.onPressed?.call();
    } finally {
      // 同步回调立即释放；异步回调由调用方通过 guard.finish 释放。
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

    final Color bg;
    final Color fg;
    final Color borderColor;
    final BorderRadius radius;

    switch (widget.tone) {
      case OxButtonTone.primary:
        bg = enabled ? c.accentSoft : c.disabledBg;
        fg = enabled ? c.accent : c.disabledInk;
        borderColor = enabled ? c.accent : c.border;
        radius = t.radius.capsuleBorderRadius;
      case OxButtonTone.secondary:
        bg = const Color(0x00000000);
        fg = enabled ? c.inkPrimary : c.disabledInk;
        borderColor = const Color(0x00000000);
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.ghost:
        bg = const Color(0x00000000);
        fg = enabled ? c.accent : c.disabledInk;
        borderColor = const Color(0x00000000);
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.danger:
        bg = const Color(0x00000000);
        fg = enabled ? c.danger : c.disabledInk;
        borderColor = enabled ? c.danger : c.border;
        radius = t.radius.capsuleBorderRadius;
      case OxButtonTone.tintedCapsule:
        bg = enabled ? c.accentSoft : c.disabledBg;
        fg = enabled ? c.accent : c.disabledInk;
        borderColor = enabled ? c.accent.withValues(alpha: 0.35) : c.border;
        radius = t.radius.capsuleBorderRadius;
    }

    final minHeight = widget.tone == OxButtonTone.ghost ? 40.0 : 44.0;
    final scale = _pressed && enabled ? 0.97 : 1.0;

    final isPrimary = widget.tone == OxButtonTone.primary;
    final isSecondary = widget.tone == OxButtonTone.secondary;

    final innerBox = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.symmetric(horizontal: sp.lg, vertical: sp.sm),
      decoration: isPrimary
          ? BoxDecoration(color: bg)
          : isSecondary
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: enabled ? c.accent : c.disabledInk,
                      width: 2.0,
                    ),
                  ),
                )
              : BoxDecoration(
                  color: bg,
                  borderRadius: radius,
                  border: Border.all(
                    color: borderColor,
                    width: t.components.borderThin,
                  ),
                ),
      child: Row(
        mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.busy) ...[
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            ),
            SizedBox(width: sp.xs + 2),
          ] else if (widget.icon != null) ...[
            Icon(widget.icon, size: t.components.iconSm, color: fg),
            SizedBox(width: sp.xs + 2),
          ],
          Flexible(
            child: Text(
              widget.label,
              style: t.typography.label.copyWith(color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    final Widget content = isPrimary
        ? ClipPath(
            clipper: const OxChamferClipper(primaryCut: 10, secondaryCut: 4),
            child: CustomPaint(
              foregroundPainter: OxChamferBorderPainter(
                borderColor: borderColor,
                borderWidth: t.components.borderThin,
                primaryCut: 10,
                secondaryCut: 4,
              ),
              child: innerBox,
            ),
          )
        : innerBox;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.label,
      child: AnimatedScale(
        scale: scale,
        duration: motion.scale(Duration(milliseconds: t.motion.stateMs)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: enabled ? _handleTap : null,
            onHighlightChanged: (v) {
              if (mounted && _pressed != v) setState(() => _pressed = v);
            },
            child: widget.expanded
                ? SizedBox(width: double.infinity, child: content)
                : content,
          ),
        ),
      ),
    );
  }
}
