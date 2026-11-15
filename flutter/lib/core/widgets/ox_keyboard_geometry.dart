import 'package:material_ui/material_ui.dart';

/// 键盘高度、底部安全区与滚动留白的单点几何来源。
class OxKeyboardGeometry {
  const OxKeyboardGeometry({
    required this.keyboardHeight,
    required this.safeBottom,
    required this.safeTop,
    required this.viewportHeight,
  });

  final double keyboardHeight;
  final double safeBottom;
  final double safeTop;
  final double viewportHeight;

  bool get isKeyboardVisible => keyboardHeight > 0;

  /// 键盘弹出时由键盘高度接管，否则保留底部安全区。
  double get effectiveBottom =>
      keyboardHeight > safeBottom ? keyboardHeight : safeBottom;

  /// 底部弹层内边距。
  double sheetBottomPadding(double basePadding) => basePadding + keyboardHeight;

  /// 列表或输入页底部滚动缓冲。
  double scrollBottomPadding(double basePadding) =>
      basePadding + effectiveBottom;

  static OxKeyboardGeometry of(BuildContext context) {
    final mq = MediaQuery.of(context);
    return OxKeyboardGeometry(
      keyboardHeight: mq.viewInsets.bottom,
      safeBottom: mq.padding.bottom,
      safeTop: mq.padding.top,
      viewportHeight: mq.size.height,
    );
  }
}
