import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 测量指定 [GlobalKey] 对应的渲染框在屏幕坐标系中的矩形区域。
///
/// 若元素已卸载或已完全滚出当前可视视口，返回 null，以便原位展开关闭时平滑退化为淡出。
Rect? measureVisibleGlobalRect(GlobalKey key, Size screenSize) {
  final ctx = key.currentContext;
  if (ctx == null || !ctx.mounted) return null;
  final renderObj = ctx.findRenderObject();
  if (renderObj is! RenderBox || !renderObj.hasSize || !renderObj.attached) {
    return null;
  }
  final topLeft = renderObj.localToGlobal(Offset.zero);
  final rect = topLeft & renderObj.size;
  final viewport = Offset.zero & screenSize;
  if (!rect.overlaps(viewport)) return null;
  return rect;
}

/// 6. 原位展开容器：点击小图或卡片时，从原始屏幕位置与尺寸连续扩张至全屏；
/// 关闭时缩回原始位置与尺寸；若原始元素已滚出视口，则退化为柔和淡出。
class OxInPlaceExpandable extends StatefulWidget {
  const OxInPlaceExpandable({
    super.key,
    required this.thumbnailBuilder,
    required this.fullscreenBuilder,
    this.sourceBorderRadius = const BorderRadius.all(Radius.circular(14)),
    this.scrimColor = const Color(0xCC0D0F16),
    this.semanticLabel,
  });

  final WidgetBuilder thumbnailBuilder;
  final Widget Function(BuildContext context, VoidCallback close)
      fullscreenBuilder;
  final BorderRadius sourceBorderRadius;
  final Color scrimColor;
  final String? semanticLabel;

  @override
  State<OxInPlaceExpandable> createState() => _OxInPlaceExpandableState();
}

class _OxInPlaceExpandableState extends State<OxInPlaceExpandable> {
  final GlobalKey _originKey = GlobalKey();
  bool _expanded = false;

  Future<void> _openExpanded() async {
    final screenSize = MediaQuery.sizeOf(context);
    final originRect = measureVisibleGlobalRect(_originKey, screenSize);
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
    setState(() => _expanded = true);
    try {
      await Navigator.of(context).push<void>(
        OxInPlaceExpandRoute(
          originKey: _originKey,
          initialOriginRect: originRect,
          sourceBorderRadius: widget.sourceBorderRadius,
          scrimColor: widget.scrimColor,
          motion: motion,
          fullscreenBuilder: widget.fullscreenBuilder,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _expanded = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _openExpanded,
        child: KeyedSubtree(
          key: _originKey,
          child: Opacity(
            opacity: _expanded ? 0.0 : 1.0,
            child: widget.thumbnailBuilder(context),
          ),
        ),
      ),
    );
  }
}

/// 6. 原位展开全屏路由（支持下拉跟手缩放关闭与原位回缩 / 滚出视口淡出降级）。
class OxInPlaceExpandRoute extends PageRoute<void> {
  OxInPlaceExpandRoute({
    required this.originKey,
    required this.initialOriginRect,
    required this.sourceBorderRadius,
    required this.scrimColor,
    required this.motion,
    required this.fullscreenBuilder,
  });

  final GlobalKey originKey;
  final Rect? initialOriginRect;
  final BorderRadius sourceBorderRadius;
  final Color scrimColor;
  final OxMotionConfig motion;
  final Widget Function(BuildContext context, VoidCallback close)
      fullscreenBuilder;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => '关闭全屏预览';

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => motion.isReduced
      ? motion.pageTransitionDuration
      : motion.scale(OxMotionSpec.pageTransitionDuration);

  @override
  Duration get reverseTransitionDuration => transitionDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _OxInPlaceExpandedStage(
      routeAnimation: animation,
      originKey: originKey,
      initialOriginRect: initialOriginRect,
      sourceBorderRadius: sourceBorderRadius,
      scrimColor: scrimColor,
      motion: motion,
      fullscreenBuilder: fullscreenBuilder,
      onClose: () => Navigator.of(context).maybePop(),
    );
  }
}

class _OxInPlaceExpandedStage extends StatefulWidget {
  const _OxInPlaceExpandedStage({
    required this.routeAnimation,
    required this.originKey,
    required this.initialOriginRect,
    required this.sourceBorderRadius,
    required this.scrimColor,
    required this.motion,
    required this.fullscreenBuilder,
    required this.onClose,
  });

  final Animation<double> routeAnimation;
  final GlobalKey originKey;
  final Rect? initialOriginRect;
  final BorderRadius sourceBorderRadius;
  final Color scrimColor;
  final OxMotionConfig motion;
  final Widget Function(BuildContext context, VoidCallback close)
      fullscreenBuilder;
  final VoidCallback onClose;

  @override
  State<_OxInPlaceExpandedStage> createState() =>
      _OxInPlaceExpandedStageState();
}

class _OxInPlaceExpandedStageState extends State<_OxInPlaceExpandedStage>
    with TickerProviderStateMixin {
  late final AnimationController _dragX;
  late final AnimationController _dragY;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _dragX = AnimationController.unbounded(vsync: this, value: 0.0);
    _dragY = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _dragX.dispose();
    _dragY.dispose();
    super.dispose();
  }

  void _springReturn() {
    if (!widget.motion.physicsEnabled) {
      _dragX.value = 0.0;
      _dragY.value = 0.0;
      return;
    }
    _dragX.animateWith(
      SpringSimulation(OxMotionSpec.standardSpring, _dragX.value, 0.0, 0.0),
    );
    _dragY.animateWith(
      SpringSimulation(OxMotionSpec.standardSpring, _dragY.value, 0.0, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final fullRect = Offset.zero & screen;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.routeAnimation,
        _dragX,
        _dragY,
      ]),
      builder: (context, _) {
        final rawT = widget.routeAnimation.value.clamp(0.0, 1.0);
        final isClosing =
            widget.routeAnimation.status == AnimationStatus.reverse;

        // 关闭时实时重新探测源元素是否仍在视口内；若已滚出视口，退化为淡出。
        final Rect? activeOrigin = isClosing
            ? measureVisibleGlobalRect(widget.originKey, screen)
            : (widget.initialOriginRect ??
                measureVisibleGlobalRect(widget.originKey, screen));

        final dragDy = _dragY.value;
        final dragFraction = (dragDy.abs() / (screen.height * 0.45)).clamp(
          0.0,
          1.0,
        );
        final dragScale = (1.0 - dragFraction * 0.22).clamp(0.75, 1.0);

        final scrimAlpha = (rawT * (1.0 - dragFraction * 0.65)).clamp(0.0, 1.0);
        final content = widget.fullscreenBuilder(context, widget.onClose);

        // 减弱动态效果或源元素滚出视口时，采用干净淡入淡出。
        if (widget.motion.isReduced || activeOrigin == null) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                child: ColoredBox(
                  color: widget.scrimColor.withValues(
                    alpha: widget.scrimColor.a * scrimAlpha,
                  ),
                ),
              ),
              Opacity(
                opacity: rawT,
                child: content,
              ),
            ],
          );
        }

        final curvedT = OxMotionSpec.pageTransitionCurve.transform(rawT);
        final rect = Rect.lerp(activeOrigin, fullRect, curvedT)!;
        final radius = BorderRadius.lerp(
          widget.sourceBorderRadius,
          BorderRadius.zero,
          curvedT,
        )!;

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: ColoredBox(
                color: widget.scrimColor.withValues(
                  alpha: widget.scrimColor.a * scrimAlpha,
                ),
              ),
            ),
            Positioned.fromRect(
              rect: rect,
              child: GestureDetector(
                onVerticalDragStart: (_) {
                  if (rawT < 0.98) return;
                  _dragging = true;
                  _dragX.stop();
                  _dragY.stop();
                },
                onVerticalDragUpdate: (d) {
                  if (!_dragging) return;
                  _dragX.value += d.delta.dx * 0.5;
                  _dragY.value += d.delta.dy;
                },
                onVerticalDragEnd: (d) {
                  if (!_dragging) return;
                  _dragging = false;
                  final velocityY = d.primaryVelocity ?? 0.0;
                  if (_dragY.value.abs() > screen.height * 0.16 ||
                      velocityY.abs() > OxMotionSpec.swipeCommitVelocity) {
                    widget.onClose();
                  } else {
                    _springReturn();
                  }
                },
                onVerticalDragCancel: () {
                  _dragging = false;
                  _springReturn();
                },
                child: Transform.translate(
                  offset: Offset(
                    ui.lerpDouble(0.0, _dragX.value, curvedT) ?? 0.0,
                    ui.lerpDouble(0.0, _dragY.value, curvedT) ?? 0.0,
                  ),
                  child: Transform.scale(
                    scale: ui.lerpDouble(1.0, dragScale, curvedT) ?? 1.0,
                    child: ClipRRect(
                      borderRadius: radius,
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
