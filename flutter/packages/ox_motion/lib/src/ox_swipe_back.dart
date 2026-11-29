import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 7. 全局统一页面转场构建器。
///
/// - 正常模式：统一水平滑动（进入自右向左，退出向右，280ms easeInOut），下层页面轻度视差退让；
/// - 减弱动态模式：自动退化为 100ms 淡入淡出；
/// - 拖动跟手期间禁止叠加密集缓动，保持 1:1 位移。
class OxUnifiedPageTransitionsBuilder extends PageTransitionsBuilder {
  const OxUnifiedPageTransitionsBuilder({
    this.reduceMotion = false,
    this.motionEnabled = true,
  });

  final bool reduceMotion;
  final bool motionEnabled;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final scopeMotion = OxMotionScope.of(context);
    final effectiveEnabled = motionEnabled && scopeMotion.enabled;
    final effectiveReduced = reduceMotion || scopeMotion.reduceMotion;

    if (!effectiveEnabled) {
      return child;
    }

    if (effectiveReduced) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.linear,
        ),
        child: child,
      );
    }

    // 交互手势拖动期间保持严格 1:1 线性响应；程序驱动时采用快启长尾曲线（零启动迟滞）。
    final bool userGesture = route.navigator?.userGestureInProgress ?? false;
    final Animation<double> primary = userGesture
        ? animation
        : CurvedAnimation(
            parent: animation,
            curve: OxMotionSpec.pageTransitionCurve,
            reverseCurve: OxMotionSpec.pageTransitionCurve.flipped,
          );
    final Animation<double> secondary = userGesture
        ? secondaryAnimation
        : CurvedAnimation(
            parent: secondaryAnimation,
            curve: OxMotionSpec.pageTransitionCurve,
            reverseCurve: OxMotionSpec.pageTransitionCurve.flipped,
          );

    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.24, 0.0),
      ).animate(secondary),
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[primary, secondary]),
        builder: (context, innerChild) {
          final enterV = primary.value.clamp(0.0, 1.0);
          final exitCover = secondary.value.clamp(0.0, 1.0);
          final showEdgeShadow = enterV > 0.002 && enterV < 0.998;
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1.0, 0.0),
              end: Offset.zero,
            ).animate(primary),
            child: DecoratedBox(
              decoration: showEdgeShadow
                  ? const BoxDecoration(
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Color(0x24000000),
                          blurRadius: 24,
                          offset: Offset(-6, 0),
                        ),
                      ],
                    )
                  : const BoxDecoration(),
              child: exitCover > 0.002
                  ? Stack(
                      fit: StackFit.passthrough,
                      children: <Widget>[
                        innerChild!,
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ColoredBox(
                              color: Color.fromRGBO(0, 0, 0, 0.12 * exitCover),
                            ),
                          ),
                        ),
                      ],
                    )
                  : innerChild!,
            ),
          );
        },
        child: child,
      ),
    );
  }
}

/// 7. 支持 1:1 实时跟手右滑返回与物理弹簧退回的页面路由。
///
/// 提交条件：松手位移超过屏幕宽度 50%，或松手速度超过 500 dp/s；
/// 未满足提交条件时以阻尼 0.7 的弹簧模拟弹回原位。
class OxSwipeBackRoute<T> extends PageRoute<T> {
  OxSwipeBackRoute({
    required this.builder,
    super.settings,
    super.fullscreenDialog,
    this.edgeWidth = 36.0,
  });

  final WidgetBuilder builder;
  final double edgeWidth;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration {
    final ctx = navigator?.context;
    if (ctx == null) return OxMotionSpec.pageTransitionDuration;
    return OxMotionScope.of(ctx).pageTransitionDuration;
  }

  @override
  Duration get reverseTransitionDuration => transitionDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = builder(context);
    if (fullscreenDialog || !canPop) return page;
    return OxSwipeBackGestureDetector(
      edgeWidth: edgeWidth,
      controller: controller!,
      onStartGesture: () => navigator?.didStartUserGesture(),
      onEndGesture: () => navigator?.didStopUserGesture(),
      onCommitPop: () async {
        final guarded = popDisposition == RoutePopDisposition.doNotPop;
        await navigator?.maybePop();
        if (guarded && isActive) controller?.forward();
      },
      child: page,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return const OxUnifiedPageTransitionsBuilder().buildTransitions<T>(
      this,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// 7. 可复用跟手右滑返回手势识别与物理回弹控制器。
///
/// 拖动期间与页面位移严格 1:1 同步，不叠加缓动；
/// 松手满足 `位移 > 屏幕宽度 50%` 或 `速度 > 500 dp/s` 即触发 [onCommitPop]；
/// 否则以 [OxMotionSpec.standardSpring] 弹簧退回原位。
class OxSwipeBackGestureDetector extends StatefulWidget {
  const OxSwipeBackGestureDetector({
    super.key,
    required this.controller,
    required this.onCommitPop,
    required this.child,
    this.edgeWidth = 36.0,
    this.onStartGesture,
    this.onEndGesture,
    this.enabled = true,
  });

  final AnimationController controller;
  final VoidCallback onCommitPop;
  final Widget child;
  final double edgeWidth;
  final VoidCallback? onStartGesture;
  final VoidCallback? onEndGesture;
  final bool enabled;

  @override
  State<OxSwipeBackGestureDetector> createState() =>
      _OxSwipeBackGestureDetectorState();
}

class _OxSwipeBackGestureDetectorState
    extends State<OxSwipeBackGestureDetector> {
  bool _dragging = false;
  double _startX = 0.0;

  void _handleStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _dragging = true;
    _startX = details.globalPosition.dx;
    widget.controller.stop();
    widget.onStartGesture?.call();
  }

  void _handleUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    final moved = (details.globalPosition.dx - _startX).clamp(0.0, width);
    widget.controller.value = (1.0 - moved / width).clamp(0.0, 1.0);
  }

  void _handleEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final width = MediaQuery.sizeOf(context).width;
    final moved = (1.0 - widget.controller.value) * width;
    final velocityPx = details.primaryVelocity ?? 0.0;

    final shouldPop =
        moved > width * OxMotionSpec.swipeCommitFraction ||
        velocityPx > OxMotionSpec.swipeCommitVelocity;

    widget.onEndGesture?.call();

    if (shouldPop) {
      widget.onCommitPop();
      return;
    }

    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      widget.controller.value = 1.0;
      return;
    }
    final normalizedVelocity = width > 0 ? (-velocityPx / width) : 0.0;
    widget.controller.animateWith(
      SpringSimulation(
        OxMotionSpec.standardSpring,
        widget.controller.value,
        1.0,
        normalizedVelocity.clamp(-4.0, 4.0),
      ),
    );
  }

  void _handleCancel() {
    if (!_dragging) return;
    _dragging = false;
    widget.onEndGesture?.call();
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      widget.controller.value = 1.0;
      return;
    }
    widget.controller.animateWith(
      SpringSimulation(
        OxMotionSpec.standardSpring,
        widget.controller.value,
        1.0,
        0.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        widget.child,
        if (widget.enabled)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: widget.edgeWidth,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _handleStart,
              onHorizontalDragUpdate: _handleUpdate,
              onHorizontalDragEnd: _handleEnd,
              onHorizontalDragCancel: _handleCancel,
            ),
          ),
      ],
    );
  }
}
