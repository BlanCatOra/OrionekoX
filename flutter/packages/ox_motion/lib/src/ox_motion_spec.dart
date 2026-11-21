import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 动效调度优先级。
enum OxMotionPriority { page, overlay, local, control }

/// 统一触觉反馈语义。
enum OxHapticKind { tap, select, success, danger }

/// 触觉反馈触发器。
abstract final class OxHaptics {
  static void trigger(OxHapticKind kind, {bool enabled = true}) {
    if (!enabled) return;
    switch (kind) {
      case OxHapticKind.tap:
        HapticFeedback.lightImpact();
      case OxHapticKind.select:
        HapticFeedback.selectionClick();
      case OxHapticKind.success:
        HapticFeedback.mediumImpact();
      case OxHapticKind.danger:
        HapticFeedback.heavyImpact();
    }
  }
}

/// 全局统一动效节奏与物理弹簧规格。
///
/// 覆盖五类标准节奏：微交互、页面转场、展开/收起、加载循环与阻尼弹簧回弹。
abstract final class OxMotionSpec {
  /// 微交互（按钮按压、开关切换）：150ms easeOut。
  static const Duration microDuration = Duration(milliseconds: 150);
  static const Curve microCurve = Curves.easeOut;

  /// 页面转场（水平滑动）：280ms easeInOut。
  static const Duration pageTransitionDuration = Duration(milliseconds: 280);
  static const Curve pageTransitionCurve = Curves.easeInOut;

  /// 减弱动态效果下的页面淡入淡出时长：100ms。
  static const Duration reducedPageFadeDuration = Duration(milliseconds: 100);

  /// 展开/收起（列表折叠、面板滑出）：220ms easeOut。
  static const Duration expandCollapseDuration = Duration(milliseconds: 220);
  static const Curve expandCollapseCurve = Curves.easeOut;

  /// 加载占位循环（骨架屏、脉动加载）：800ms linear。
  static const Duration loadingCycleDuration = Duration(milliseconds: 800);
  static const Curve loadingCycleCurve = Curves.linear;

  /// 弹性回弹参考时长：400ms（物理模拟以弹簧参数驱动，不以硬时长截断）。
  static const Duration springReferenceDuration = Duration(milliseconds: 400);

  /// 液态导航指示器连续拉伸与回弹总时长：320ms。
  static const Duration liquidIndicatorDuration = Duration(milliseconds: 320);

  /// 跟手转场默认提交比例阈值（50% 宽度）。
  static const double swipeCommitFraction = 0.50;

  /// 跟手转场默认提交速度阈值（500 dp/s）。
  static const double swipeCommitVelocity = 500.0;

  /// 默认弹簧阻尼比：0.7（适度过冲后自然收敛）。
  static const double defaultDampingRatio = 0.7;

  /// 标准物理弹簧（阻尼比 0.7，用于跟手退回、卡片复位与磁吸归位）。
  static final SpringDescription standardSpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 240.0,
        ratio: defaultDampingRatio,
      );

  /// 轻快物理弹簧（阻尼比 0.72，用于按钮按压释放与液态指示器回弹）。
  static final SpringDescription snappySpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 380.0,
        ratio: 0.72,
      );

  /// 舒缓物理弹簧（阻尼比 0.78，用于原位全屏展开与视差回正）。
  static final SpringDescription gentleSpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 200.0,
        ratio: 0.78,
      );

  /// 构造自定义阻尼比与刚度的弹簧描述。
  static SpringDescription springWith({
    double mass = 1.0,
    double stiffness = 240.0,
    double dampingRatio = defaultDampingRatio,
  }) {
    return SpringDescription.withDampingRatio(
      mass: mass,
      stiffness: stiffness,
      ratio: dampingRatio,
    );
  }
}

/// 全局动效偏好配置。
@immutable
class OxMotionConfig {
  const OxMotionConfig({
    this.enabled = true,
    this.durationScale = 1.0,
    this.reduceMotion = false,
    this.hapticsEnabled = true,
  });

  final bool enabled;
  final double durationScale;
  final bool reduceMotion;
  final bool hapticsEnabled;

  /// 当前是否允许运行物理模拟（弹簧、碰撞、速度形变、视差）。
  bool get physicsEnabled => enabled && !reduceMotion;

  /// 是否处于减弱动态或关闭动效模式。
  bool get isReduced => !enabled || reduceMotion;

  /// 通用时长缩放。减弱动态或关闭动效时返回 [Duration.zero]。
  Duration scale(Duration base) {
    if (!enabled || reduceMotion) return Duration.zero;
    return Duration(
      milliseconds: (base.inMilliseconds * durationScale).round(),
    );
  }

  /// 微交互时长：减弱动态模式下时长减半（75ms），关闭动效时归零。
  Duration get microDuration {
    if (!enabled) return Duration.zero;
    if (reduceMotion) {
      return Duration(
        milliseconds: (OxMotionSpec.microDuration.inMilliseconds / 2).round(),
      );
    }
    return scale(OxMotionSpec.microDuration);
  }

  /// 页面转场时长：正常 280ms，减弱动态下退化为 100ms 淡入淡出。
  Duration get pageTransitionDuration {
    if (!enabled) return Duration.zero;
    if (reduceMotion) return OxMotionSpec.reducedPageFadeDuration;
    return scale(OxMotionSpec.pageTransitionDuration);
  }

  /// 展开/收起时长：正常 220ms，减弱动态或关闭动效时归零。
  Duration get expandDuration => scale(OxMotionSpec.expandCollapseDuration);

  /// 液态指示器时长：正常 320ms，减弱动态或关闭动效时归零。
  Duration get liquidIndicatorDuration =>
      scale(OxMotionSpec.liquidIndicatorDuration);

  /// 加载循环时长：在减弱动态模式下保留（800ms），仅在完全关闭动效时归零。
  Duration get loadingCycleDuration {
    if (!enabled) return Duration.zero;
    return Duration(
      milliseconds:
          (OxMotionSpec.loadingCycleDuration.inMilliseconds *
                  (reduceMotion ? 1.0 : durationScale))
              .round(),
    );
  }

  OxMotionConfig copyWith({
    bool? enabled,
    double? durationScale,
    bool? reduceMotion,
    bool? hapticsEnabled,
  }) {
    return OxMotionConfig(
      enabled: enabled ?? this.enabled,
      durationScale: durationScale ?? this.durationScale,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OxMotionConfig &&
        other.enabled == enabled &&
        other.durationScale == durationScale &&
        other.reduceMotion == reduceMotion &&
        other.hapticsEnabled == hapticsEnabled;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, durationScale, reduceMotion, hapticsEnabled);
}

/// 向下传递全局动效配置并融合系统无障碍「减少动态效果」设置。
class OxMotionScope extends InheritedWidget {
  const OxMotionScope({
    super.key,
    required this.config,
    required super.child,
  });

  final OxMotionConfig config;

  static OxMotionConfig of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxMotionScope>();
    final base = scope?.config ?? const OxMotionConfig();
    final systemDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (systemDisable && !base.reduceMotion) {
      return base.copyWith(reduceMotion: true);
    }
    return base;
  }

  @override
  bool updateShouldNotify(OxMotionScope oldWidget) => config != oldWidget.config;
}
