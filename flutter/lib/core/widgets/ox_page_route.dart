import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 统一物理感二级页面路由转场。
///
/// 入场采用快启缓落曲线（280ms）搭配轻柔水平滑入 + 淡入；
/// 被覆盖页面以 `-5%` 轻视差退后并叠加柔和压暗遮罩，形成清晰的空间层次。
/// 在减弱动态或关闭动效模式下自动退化为无位移 100ms 轻淡入或立即切换。
class OxPageRoute<T> extends PageRoute<T> {
  OxPageRoute({
    required this.builder,
    super.settings,
    this.maintainState = true,
    super.fullscreenDialog,
    this.motionConfig,
  });

  final WidgetBuilder builder;

  @override
  final bool maintainState;

  /// 可选显式传入动效配置；未传入时按默认节奏运行，并在 [buildTransitions] 中感知 [OxMotionScope]。
  final OxMotionConfig? motionConfig;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration =>
      motionConfig?.pageTransitionDuration ??
      OxMotionSpec.pageTransitionDuration;

  @override
  Duration get reverseTransitionDuration {
    if (motionConfig != null) {
      if (!motionConfig!.enabled) return Duration.zero;
      if (motionConfig!.reduceMotion) {
        return OxMotionSpec.reducedPageFadeDuration;
      }
      return motionConfig!.scale(const Duration(milliseconds: 240));
    }
    return const Duration(milliseconds: 240);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final motion = motionConfig ?? OxMotionScope.of(context);
    if (!motion.enabled) {
      return child;
    }

    if (motion.reduceMotion) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
          reverseCurve: Curves.easeIn,
        ),
        child: child,
      );
    }

    final primary = CurvedAnimation(
      parent: animation,
      curve: OxMotionSpec.pageTransitionCurve,
      reverseCurve: OxMotionSpec.exitCurve,
    );
    final secondary = CurvedAnimation(
      parent: secondaryAnimation,
      curve: OxMotionSpec.pageTransitionCurve,
      reverseCurve: OxMotionSpec.exitCurve,
    );

    final Widget incoming = SlideTransition(
      position: Tween<Offset>(
        begin: fullscreenDialog ? const Offset(0.0, 0.08) : const Offset(0.14, 0.0),
        end: Offset.zero,
      ).animate(primary),
      child: FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
          reverseCurve: const Interval(0.25, 1.0, curve: Curves.easeIn),
        ),
        child: child,
      ),
    );

    if (fullscreenDialog) {
      return incoming;
    }

    // 被新页覆盖时，当前页轻微左移 5% 并柔和压暗 6%，营造纵深空间感。
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.05, 0.0),
      ).animate(secondary),
      child: AnimatedBuilder(
        animation: secondary,
        child: incoming,
        builder: (context, content) {
          final dim = (secondary.value * 0.065).clamp(0.0, 0.08);
          if (dim <= 0.001) return content!;
          return Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              content!,
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Color.fromRGBO(0, 0, 0, dim),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 便捷路由推入辅助方法，自动携带当前上下文的 [OxMotionScope]。
Future<T?> oxPushPage<T>(
  BuildContext context,
  Widget page, {
  RouteSettings? settings,
  bool fullscreenDialog = false,
}) {
  final motion = OxMotionScope.of(context);
  return Navigator.of(context).push<T>(
    OxPageRoute<T>(
      builder: (_) => page,
      settings: settings,
      fullscreenDialog: fullscreenDialog,
      motionConfig: motion,
    ),
  );
}
