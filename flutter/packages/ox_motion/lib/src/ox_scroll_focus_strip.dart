import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 4. 滚动聚焦缩放横向容器。
///
/// 适用于「一次聚焦一项」的横向轮播、日期选择与方案卡片浏览：
/// 以视口中心为基准，实时按距离连续插值缩放（中心 1.0，边缘 0.85）；
/// 滚动过程中逐帧更新，不在停止后突变；减弱动态模式下保持统一 1.0 比例。
class OxScrollFocusStrip extends StatefulWidget {
  const OxScrollFocusStrip({
    super.key,
    required this.itemCount,
    this.itemBuilder,
    this.listenableItemBuilder,
    this.initialIndex = 0,
    this.controller,
    this.viewportFraction = 0.72,
    this.padEnds = true,
    this.minScale = 0.85,
    this.minOpacity = 0.78,
    this.height = 148.0,
    this.onSelectedChanged,
  }) : assert((itemBuilder == null) != (listenableItemBuilder == null));

  final int itemCount;

  /// 在焦点值变化时重建单项内容。
  final Widget Function(BuildContext context, int index, double focus)?
  itemBuilder;

  /// 构建稳定的单项内容。减弱动态时，动效焦点固定为 1.0。
  final Widget Function(
    BuildContext context,
    int index,
    ValueListenable<double> focus,
  )?
  listenableItemBuilder;
  final int initialIndex;
  final PageController? controller;
  final double viewportFraction;
  final bool padEnds;
  final double minScale;
  final double minOpacity;
  final double height;
  final ValueChanged<int>? onSelectedChanged;

  @override
  State<OxScrollFocusStrip> createState() => _OxScrollFocusStripState();
}

class _OxScrollFocusStripState extends State<OxScrollFocusStrip> {
  late PageController _pageCtrl;
  final _currentPage = ValueNotifier(0.0);
  int _lastReportedIndex = 0;

  @override
  void initState() {
    super.initState();
    _bindController(widget.initialIndex);
    _currentPage.value = _pageCtrl.initialPage.toDouble();
    _lastReportedIndex = _pageCtrl.initialPage;
    _syncPageAfterLayout();
  }

  void _bindController(int index) {
    final page = widget.itemCount == 0
        ? 0
        : index.clamp(0, widget.itemCount - 1);
    _pageCtrl =
        widget.controller ??
        PageController(
          initialPage: page,
          viewportFraction: widget.viewportFraction.clamp(0.35, 0.95),
        );
    _pageCtrl.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(OxScrollFocusStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged =
        oldWidget.controller != widget.controller ||
        (widget.controller == null &&
            oldWidget.viewportFraction != widget.viewportFraction);
    if (controllerChanged) {
      _pageCtrl.removeListener(_onScroll);
      if (oldWidget.controller == null) _pageCtrl.dispose();
      _bindController(_currentPage.value.round());
    }
    if (controllerChanged || oldWidget.itemCount != widget.itemCount) {
      _syncPageAfterLayout();
    }
  }

  void _syncPageAfterLayout() {
    // 布局可以校正页位置而不通知控制器，例如末页被移除。
    final controller = _pageCtrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(controller, _pageCtrl)) _onScroll();
    });
  }

  void _onScroll() {
    if (widget.itemCount == 0 || _pageCtrl.positions.length != 1) return;
    final next = _pageCtrl.page;
    if (next == null) return;
    if ((next - _currentPage.value).abs() > 0.0005) {
      _currentPage.value = next;
    }
    final snapped = next.round();
    if (snapped != _lastReportedIndex &&
        snapped >= 0 &&
        snapped < widget.itemCount) {
      _lastReportedIndex = snapped;
      widget.onSelectedChanged?.call(snapped);
    }
  }

  @override
  void dispose() {
    _pageCtrl.removeListener(_onScroll);
    if (widget.controller == null) _pageCtrl.dispose();
    _currentPage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) return const SizedBox.shrink();
    final animate = OxMotionScope.of(context).physicsEnabled;

    return SizedBox(
      height: widget.height,
      child: PageView.builder(
        controller: _pageCtrl,
        padEnds: widget.padEnds,
        itemCount: widget.itemCount,
        physics: const BouncingScrollPhysics(),
        itemBuilder: (context, index) {
          final buildStableItem = widget.listenableItemBuilder;
          final ValueListenable<double> focus =
              !animate && buildStableItem != null
              ? const AlwaysStoppedAnimation<double>(1.0)
              : _ItemFocus(_currentPage, index);
          return ValueListenableBuilder<double>(
            valueListenable: focus,
            child: buildStableItem?.call(context, index, focus),
            builder: (context, focus, child) {
              final content =
                  child ?? widget.itemBuilder!(context, index, focus);
              final scale = animate
                  ? widget.minScale + (1.0 - widget.minScale) * focus
                  : 1.0;
              final opacity = animate
                  ? widget.minOpacity + (1.0 - widget.minOpacity) * focus
                  : 1.0;
              return Center(
                child: Opacity(
                  opacity: opacity.clamp(0.0, 1.0),
                  child: Transform.scale(scale: scale, child: content),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ItemFocus implements ValueListenable<double> {
  const _ItemFocus(this.page, this.index);

  final ValueListenable<double> page;
  final int index;

  @override
  double get value => 1.0 - (page.value - index).abs().clamp(0.0, 1.0);

  @override
  void addListener(VoidCallback listener) => page.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => page.removeListener(listener);
}
