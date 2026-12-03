import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxButtonTone {
  primary,
  secondary,
  ghost,
  danger,

  /// 语义化着色操作胶囊。
  tintedCapsule,
}

enum OxButtonSize {
  regular,
  compact,
}

/// 统一按钮组件：消费语义颜色令牌、触控尺寸令牌与 150ms + 物理弹簧按压微交互。
class OxButton extends StatefulWidget {
  const OxButton({
    super.key,
    required this.label,
    this.onPressed,
    this.tone = OxButtonTone.primary,
    this.size = OxButtonSize.regular,
    this.icon,
    this.expanded = false,
    this.wrapLabel = false,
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
  final bool wrapLabel;
  final bool busy;
  final String? semanticLabel;

  /// 动作标识。与 [actionGuard] 同时提供时，同一次进行中的动作只执行一次。
  final String? actionId;

  /// 动作去重器。用于防止连点、长按松开与晚回状态重复提交。
  final OxActionGuard? actionGuard;

  /// 为 true 时，同步回调结束后立即释放动作占用。
  final bool releaseOnComplete;

  TextStyle _labelStyle(BuildContext context) {
    final body = OxThemeScope.of(context).typography.body;
    final ratio = size == OxButtonSize.compact ? 0.87 : 0.93;
    return body.copyWith(
      fontSize: ((body.fontSize ?? 15.0) * ratio).clamp(11.5, 22.0),
      height: 1.25,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    );
  }

  double _iconSize(TextStyle style) =>
      (style.fontSize! * (size == OxButtonSize.compact ? 1.08 : 1.14))
          .clamp(13.5, 22.0);

  @override
  State<OxButton> createState() => _OxButtonState();
}

class _OxButtonState extends State<OxButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  bool _pressed = false;

  static BoxConstraints _visualConstraints(BoxConstraints touch) =>
      touch.copyWith(minHeight: 0);

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  bool _canScale(OxMotionConfig motion) =>
      motion.physicsEnabled && motion.durationScale > 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canScale(OxMotionScope.of(context)) &&
        (_scaleCtrl.isAnimating || _scaleCtrl.value != 1)) {
      _scaleCtrl.value = 1;
    }
  }

  @override
  void didUpdateWidget(OxButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.busy || widget.onPressed == null) &&
        (_pressed || _scaleCtrl.isAnimating || _scaleCtrl.value != 1)) {
      _pressed = false;
      _scaleCtrl.value = 1;
    }
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _pressDown(OxMotionConfig motion) {
    _pressed = true;
    if (widget.tone == OxButtonTone.ghost) setState(() {});
    if (!_canScale(motion)) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateTo(
      0.965,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release(OxMotionConfig motion) {
    if (!_pressed) return;
    _pressed = false;
    if (widget.tone == OxButtonTone.ghost) setState(() {});
    if (!_canScale(motion)) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(
        motion.scaleSpring(OxMotionSpec.tactileSpring),
        _scaleCtrl.value,
        1,
        0.4 / motion.durationScale,
      ),
    );
  }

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
    final isCompact = widget.size == OxButtonSize.compact;

    final Color bg;
    final Color fg;
    final Color borderColor;
    final BorderRadius radius;

    final isLight = t.brightness == Brightness.light;

    switch (widget.tone) {
      case OxButtonTone.primary:
        bg = enabled ? c.brandPrimary : c.disabledBg;
        fg = enabled ? c.accentOn : c.contentDisabled;
        borderColor = const Color(0x00000000);
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.secondary:
        bg = enabled ? c.surfaceElevated : c.disabledBg;
        fg = enabled ? c.contentPrimary : c.contentDisabled;
        borderColor = enabled
            ? (isLight
                ? c.borderStrong.withValues(alpha: 0.78)
                : c.borderStrong.withValues(alpha: 0.56))
            : c.borderDefault;
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.ghost:
        bg = _pressed && enabled
            ? c.contentPrimary.withValues(alpha: 0.06)
            : const Color(0x00000000);
        fg = enabled ? c.accentInk : c.contentDisabled;
        borderColor = const Color(0x00000000);
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.danger:
        bg = enabled
            ? c.statusError.withValues(alpha: 0.10)
            : c.disabledBg;
        fg = enabled ? c.statusError : c.contentDisabled;
        borderColor = enabled
            ? c.statusError.withValues(alpha: 0.44)
            : c.borderDefault;
        radius = t.radius.controlBorderRadius;
      case OxButtonTone.tintedCapsule:
        bg = enabled ? c.surfaceTinted : c.disabledBg;
        fg = enabled ? c.accentInk : c.contentDisabled;
        borderColor = enabled
            ? c.brandPrimary.withValues(alpha: 0.30)
            : c.borderDefault;
        radius = t.radius.capsuleBorderRadius;
    }

    // 外层触控热区始终消费设计令牌 buttonMinHeight (48dp)，内部视觉胶囊保持克制留白。
    final double minTouchHeight = t.components.buttonMinHeight;
    final double visualMinHeight = isCompact ? 36.0 : 44.0;
    final EdgeInsetsGeometry visualPadding = isCompact
        ? EdgeInsets.symmetric(horizontal: sp.md, vertical: 7.0)
        : EdgeInsets.symmetric(horizontal: sp.lg, vertical: 10.0);
    final bool useChamfer =
        widget.tone == OxButtonTone.primary && t.id == 'terminal_mono';

    final labelStyle = widget._labelStyle(context).copyWith(color: fg);
    final resolvedIconSize = widget._iconSize(labelStyle);

    final Widget visualBox = AnimatedContainer(
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
      constraints: BoxConstraints(minHeight: visualMinHeight),
      padding: visualPadding,
      decoration: useChamfer
          ? BoxDecoration(color: bg)
          : BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: borderColor.a > 0
                  ? Border.all(
                      color: borderColor,
                      width: t.components.borderThin,
                    )
                  : null,
              boxShadow: (widget.tone == OxButtonTone.primary && enabled)
                  ? <BoxShadow>[
                      BoxShadow(
                        color: c.brandPrimary.withValues(alpha: 0.20),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : (widget.tone == OxButtonTone.secondary && enabled && isLight)
                      ? const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x0D000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : null,
            ),
      child: Row(
        mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (widget.busy) ...<Widget>[
            SizedBox(
              width: 13,
              height: 13,
              child: motion.isReduced
                  ? Icon(Icons.hourglass_empty_rounded, size: 13, color: fg)
                  : CircularProgressIndicator(
                      strokeWidth: 1.8,
                      valueColor: AlwaysStoppedAnimation<Color>(fg),
                    ),
            ),
            SizedBox(width: sp.xs + 2),
          ] else if (widget.icon != null) ...<Widget>[
            Icon(
              widget.icon,
              size: resolvedIconSize,
              color: fg,
            ),
            SizedBox(width: sp.xs + 2),
          ],
          Flexible(
            child: Text(
              widget.label,
              style: labelStyle,
              textAlign: widget.wrapLabel ? TextAlign.center : null,
              maxLines: widget.wrapLabel ? null : 1,
              overflow: widget.wrapLabel
                  ? TextOverflow.clip
                  : TextOverflow.ellipsis,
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
                borderColor: enabled ? c.brandPrimary : c.borderDefault,
                borderWidth: t.components.borderThin,
                primaryCut: 10,
                secondaryCut: 10,
              ),
              child: visualBox,
            ),
          )
        : visualBox;

    final Widget hitZone = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minTouchHeight),
      child: ConstraintsTransformBox(
        // Keep the width assigned by a sheet, list, or action bar.
        constraintsTransform: _visualConstraints,
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          builder: (context, child) {
            final s = _canScale(motion)
                ? _scaleCtrl.value.clamp(0.90, 1.06)
                : 1.0;
            return Transform.scale(
              scale: (s - 1).abs() < 0.0005 ? 1 : s,
              child: child,
            );
          },
          child: widget.expanded
              ? SizedBox(width: double.infinity, child: styledVisual)
              : styledVisual,
        ),
      ),
    );

    final VoidCallback? activate = enabled ? () => _handleTap(motion) : null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      onTap: activate,
      label: widget.semanticLabel ?? widget.label,
      value: widget.busy ? '处理中' : null,
      child: OxKeyboardAction(
        onActivate: activate,
        surfaceColor: bg,
        borderRadius: radius,
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _pressDown(motion) : null,
            onTapUp: enabled ? (_) => _release(motion) : null,
            onTapCancel: enabled ? () => _release(motion) : null,
            onTap: activate,
            child: widget.expanded
                ? SizedBox(width: double.infinity, child: hitZone)
                : hitZone,
          ),
        ),
      ),
    );
  }
}

/// Fills the available action area. Large labels stack in reading order.
class OxActionBar extends StatelessWidget {
  const OxActionBar({super.key, required this.children}) : _panel = false;

  /// Keep card actions close to their content on wide screens.
  const OxActionBar.panel({super.key, required this.children}) : _panel = true;

  final bool _panel;

  final List<OxButton> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final gap = OxThemeScope.of(context).spacing.sm;
    final bar = LayoutBuilder(
      builder: (context, bounds) {
        if (!bounds.hasBoundedWidth) {
          return Row(mainAxisSize: MainAxisSize.min, spacing: gap, children: children);
        }
        final width = (bounds.maxWidth - gap * (children.length - 1)) / children.length;
        final scaler = MediaQuery.textScalerOf(context);
        final stack = children.length > 1 && children.any((action) {
          final spacing = OxThemeScope.of(context).spacing;
          final compact = action.size == OxButtonSize.compact;
          final inset = compact ? spacing.md : spacing.lg;
          final style = action._labelStyle(context);
          final labelWidth = TextPainter.computeWidth(
            text: TextSpan(text: action.label, style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            locale: Localizations.maybeLocaleOf(context),
            maxLines: 1,
          );
          // Reserve the spinner's space to keep busy actions on the same row.
          final leading = action.icon == null ? 13.0 : action._iconSize(style);
          return labelWidth + 2 * inset + leading + spacing.xs + 4 > width;
        });
        if (stack) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: children,
          );
        }
        return Row(
          spacing: gap,
          children: [for (final action in children) Expanded(child: action)],
        );
      },
    );
    return _panel
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: bar,
          )
        : bar;
  }
}
