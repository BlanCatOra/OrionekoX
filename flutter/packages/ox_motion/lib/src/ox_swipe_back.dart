import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 二级页面沿水平方向进出。返回手势直接驱动位移。
class OxUnifiedPageTransitionsBuilder extends PageTransitionsBuilder {
  const OxUnifiedPageTransitionsBuilder({
    this.reduceMotion = false,
    this.motionEnabled = true,
  });

  final bool reduceMotion;
  final bool motionEnabled;

  OxMotionConfig get _config =>
      OxMotionConfig(enabled: motionEnabled, reduceMotion: reduceMotion);

  @override
  Duration get transitionDuration => _config.pageTransitionDuration;

  @override
  Duration get reverseTransitionDuration => _config.pageReturnDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final motion = OxMotionScope.of(context);
    if (!motionEnabled || !motion.enabled) return child;
    if (reduceMotion || motion.reduceMotion) {
      return FadeTransition(opacity: animation, child: child);
    }
    if (route.fullscreenDialog) {
      return SlideTransition(
        position: animation.drive(
          Tween(begin: const Offset(0, 0.06), end: Offset.zero)
              .chain(CurveTween(curve: OxMotionSpec.pageTransitionCurve)),
        ),
        child: FadeTransition(opacity: animation, child: child),
      );
    }

    final dragging = route.navigator?.userGestureInProgressNotifier;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation, dragging]),
      child: RepaintBoundary(child: child),
      builder: (context, page) {
        final linear = dragging?.value ?? false;
        double progress(Animation<double> track) {
          final value = track.value.clamp(0.0, 1.0);
          if (linear) return value;
          return OxMotionSpec.pageTransitionCurve.transform(value);
        }

        final entering = progress(animation);
        final covered = progress(secondaryAnimation);
        return FractionalTranslation(
          translation: Offset(direction * (1 - entering - 0.12 * covered), 0),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              page!,
              if (covered > 0.002)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Color.fromRGBO(0, 0, 0, 0.10 * covered),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 支持应用内边缘拖动与 Android 系统返回手势。
class OxSwipeBackRoute<T> extends PageRoute<T> {
  OxSwipeBackRoute({
    required this.builder,
    super.settings,
    super.fullscreenDialog,
    this.maintainState = true,
    this.edgeWidth = 36.0,
    this.motionConfig,
  });

  final WidgetBuilder builder;
  final double edgeWidth;
  final OxMotionConfig? motionConfig;
  @override
  final bool maintainState;

  NavigatorState? _gestureNavigator;
  _OxNativeBackObserver? _nativeBack;

  OxMotionConfig get _motion {
    final ctx = navigator?.context;
    return motionConfig ??
        (ctx == null ? const OxMotionConfig() : OxMotionScope.of(ctx));
  }

  bool get _canDragBack =>
      navigator?.userGestureInProgress == false &&
      isCurrent &&
      canPop &&
      (controller?.isCompleted ?? false);

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => _motion.pageTransitionDuration;

  @override
  Duration get reverseTransitionDuration => _motion.pageReturnDuration;

  @override
  Simulation? createSimulation({required bool forward}) {
    if (forward || _gestureNavigator == null || !_motion.physicsEnabled) {
      return null;
    }
    final animation = controller!;
    return ScrollSpringSimulation(
      _motion.scaleSpring(OxMotionSpec.softSpring),
      animation.value,
      0,
      animation.velocity.clamp(-4.0, 0.0),
    );
  }

  @override
  void install() {
    super.install();
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !fullscreenDialog) {
      final observer = _nativeBack = _OxNativeBackObserver(this);
      WidgetsBinding.instance.addObserver(observer);
    }
  }

  void _beginBack() {
    final owner = navigator!;
    _gestureNavigator = owner;
    owner.didStartUserGesture();
  }

  void _endBack() {
    final owner = _gestureNavigator;
    _gestureNavigator = null;
    if (owner != null && owner.mounted) owner.didStopUserGesture();
  }

  void _updateBack(double progress) {
    if (isCurrent) controller!.value = 1 - progress.clamp(0.0, 1.0);
  }

  Future<void> _restoreProgress() async {
    final animation = controller;
    if (animation == null || animation.isCompleted) return;
    try {
      await _returnToPage(animation, _motion, velocity: 0).orCancel;
    } on TickerCanceled {
      // 上层导航已接管转场。
    }
  }

  Future<void> _commitBack() async {
    final owner = _gestureNavigator;
    if (owner == null) return;
    if (!isCurrent) {
      if (isActive) await _restoreProgress();
      return;
    }
    if (popDisposition != RoutePopDisposition.pop) await _restoreProgress();
    if (!isCurrent) return;
    await owner.maybePop<T>();
    if (isActive) {
      await _restoreProgress();
    } else {
      await completed;
    }
  }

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
      canStartGesture: () => _canDragBack,
      onStartGesture: _beginBack,
      onEndGesture: _endBack,
      onCommitPop: _commitBack,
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
    return OxUnifiedPageTransitionsBuilder(
      motionEnabled: motionConfig?.enabled ?? true,
      reduceMotion: motionConfig?.reduceMotion ?? false,
    ).buildTransitions<T>(this, context, animation, secondaryAnimation, child);
  }

  @override
  void dispose() {
    if (_nativeBack case final observer?) {
      WidgetsBinding.instance.removeObserver(observer);
    }
    _endBack();
    super.dispose();
  }
}

class _OxNativeBackObserver extends WidgetsBindingObserver {
  _OxNativeBackObserver(this.route);

  final OxSwipeBackRoute<dynamic> route;
  bool _tracking = false;

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    if (event.isButtonEvent ||
        !route._canDragBack ||
        !route.popGestureEnabled ||
        !route._motion.enabled) {
      return false;
    }
    _tracking = true;
    route._beginBack();
    handleUpdateBackGestureProgress(event);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (_tracking) route._updateBack(event.progress);
  }

  @override
  void handleCancelBackGesture() => unawaited(_finish(commit: false));

  @override
  void handleCommitBackGesture() => unawaited(_finish(commit: true));

  Future<void> _finish({required bool commit}) async {
    if (!_tracking) return;
    _tracking = false;
    try {
      if (commit) {
        await route._commitBack();
      } else if (route.isActive) {
        await route._restoreProgress();
      }
    } finally {
      route._endBack();
    }
  }
}

TickerFuture _returnToPage(
  AnimationController controller,
  OxMotionConfig motion, {
  required double velocity,
}) {
  if (!motion.physicsEnabled) {
    return controller.animateTo(1.0, duration: Duration.zero);
  }
  return controller.animateWith(
    ScrollSpringSimulation(
      motion.scaleSpring(OxMotionSpec.standardSpring),
      controller.value,
      1.0,
      velocity.clamp(-4.0, 4.0),
    ),
  );
}

/// 监听页面边缘的横向拖动，取消时恢复到原位。
class OxSwipeBackGestureDetector extends StatefulWidget {
  const OxSwipeBackGestureDetector({
    super.key,
    required this.controller,
    required this.onCommitPop,
    required this.child,
    this.edgeWidth = 36.0,
    this.onStartGesture,
    this.onEndGesture,
    this.canStartGesture,
    this.enabled = true,
  });

  final AnimationController controller;
  final FutureOr<void> Function() onCommitPop;
  final Widget child;
  final double edgeWidth;
  final VoidCallback? onStartGesture;
  final VoidCallback? onEndGesture;
  final bool Function()? canStartGesture;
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
    if (!widget.enabled || widget.canStartGesture?.call() == false) return;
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
    final velocity = details.primaryVelocity ?? 0.0;
    final shouldPop =
        moved > width * OxMotionSpec.swipeCommitFraction ||
        velocity > OxMotionSpec.swipeCommitVelocity;
    if (shouldPop) {
      unawaited(_commit());
    } else {
      _restore(width > 0 ? -velocity / width : 0.0);
    }
  }

  Future<void> _commit() async {
    final onEnd = widget.onEndGesture;
    try {
      await widget.onCommitPop();
    } finally {
      onEnd?.call();
    }
  }

  void _handleCancel() {
    if (!_dragging) return;
    _dragging = false;
    _restore(0);
  }

  void _restore(double velocity) {
    final onEnd = widget.onEndGesture;
    _returnToPage(
      widget.controller,
      OxMotionScope.of(context),
      velocity: velocity,
    ).whenCompleteOrCancel(() => onEnd?.call());
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (widget.enabled)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: widget.edgeWidth,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              dragStartBehavior: DragStartBehavior.down,
              excludeFromSemantics: true,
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
