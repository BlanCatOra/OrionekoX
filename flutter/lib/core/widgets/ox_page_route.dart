import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// Ox 的二级页面路由。
class OxPageRoute<T> extends OxSwipeBackRoute<T> {
  OxPageRoute({
    required super.builder,
    super.settings,
    super.maintainState,
    super.fullscreenDialog,
    super.motionConfig,
  });
}

/// 打开二级页面，沿用当前位置的动效设置。
Future<T?> oxPushPage<T>(
  BuildContext context,
  Widget page, {
  RouteSettings? settings,
  bool fullscreenDialog = false,
}) {
  return Navigator.of(context).push<T>(
    OxPageRoute<T>(
      builder: (_) => page,
      settings: settings,
      fullscreenDialog: fullscreenDialog,
      motionConfig: OxMotionScope.of(context),
    ),
  );
}
