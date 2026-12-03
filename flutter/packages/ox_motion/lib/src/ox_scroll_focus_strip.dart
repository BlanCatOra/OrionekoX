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
    required this.itemBuilder,
    this.initialIndex = 0,
    this.controller,
    this.viewportFraction = 0.72,
    this.padEnds = true,
    this.minScale = 0.85,
    this.minOpacity = 0.78,
    this.height = 148.0,
    this.onSelectedChanged,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, double focus)
  itemBuilder;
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
  late double _currentPage;
  int _lastReportedIndex = 0;

  @override
  void initState() {
    super.initState();
    _bindController(widget.initialIndex);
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
    _currentPage = _pageCtrl.initialPage.toDouble();
    _lastReportedIndex = _pageCtrl.initialPage;
    _pageCtrl.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(OxScrollFocusStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        (widget.controller == null &&
            oldWidget.viewportFraction != widget.viewportFraction)) {
      _pageCtrl.removeListener(_onScroll);
      if (oldWidget.controller == null) _pageCtrl.dispose();
      _bindController(_currentPage.round());
    }
  }

  void _onScroll() {
    if (!_pageCtrl.hasClients) return;
    final next = _pageCtrl.page ?? _currentPage;
    if ((next - _currentPage).abs() > 0.0005) {
      setState(() => _currentPage = next);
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) return const SizedBox.shrink();
    final motion = OxMotionScope.of(context);

    return SizedBox(
      height: widget.height,
      child: PageView.builder(
        controller: _pageCtrl,
        padEnds: widget.padEnds,
        itemCount: widget.itemCount,
        physics: const BouncingScrollPhysics(),
        itemBuilder: (context, index) {
          final dist = (_currentPage - index).abs().clamp(0.0, 1.0);
          final focus = 1.0 - dist;
          final scale = motion.physicsEnabled
              ? widget.minScale + (1.0 - widget.minScale) * focus
              : 1.0;
          final opacity = motion.physicsEnabled
              ? widget.minOpacity + (1.0 - widget.minOpacity) * focus
              : 1.0;

          return Center(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: scale,
                child: widget.itemBuilder(context, index, focus),
              ),
            ),
          );
        },
      ),
    );
  }
}
