import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 对横向滚动区仍有内容的一端施加透明渐隐。
class OxHorizontalScrollFade extends StatefulWidget {
  const OxHorizontalScrollFade({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<OxHorizontalScrollFade> createState() => _OxHorizontalScrollFadeState();
}

class _OxHorizontalScrollFadeState extends State<OxHorizontalScrollFade> {
  final _viewport = GlobalKey();
  final _edges = ValueNotifier((left: 0.0, right: 0.0));

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_readPosition);
    WidgetsBinding.instance.addPostFrameCallback((_) => _readPosition());
  }

  @override
  void didUpdateWidget(covariant OxHorizontalScrollFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == oldWidget.controller) return;
    oldWidget.controller.removeListener(_readPosition);
    widget.controller.addListener(_readPosition);
    WidgetsBinding.instance.addPostFrameCallback((_) => _readPosition());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_readPosition);
    _edges.dispose();
    super.dispose();
  }

  void _readPosition() {
    if (!mounted || !widget.controller.hasClients) return;
    final position = widget.controller.position;
    if (position.hasContentDimensions) _updateEdges(position);
  }

  void _updateEdges(ScrollMetrics metrics) {
    final before = metrics.extentBefore.clamp(0.0, 18.0) / 18.0;
    final after = metrics.extentAfter.clamp(0.0, 18.0) / 18.0;
    _edges.value = metrics.axisDirection == AxisDirection.left
        ? (left: after, right: before)
        : (left: before, right: after);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.horizontal) {
          _updateEdges(notification.metrics);
        }
        return false;
      },
      child: ValueListenableBuilder(
        valueListenable: _edges,
        child: KeyedSubtree(key: _viewport, child: widget.child),
        builder: (context, edges, viewport) {
          if (edges.left == 0 && edges.right == 0) return viewport!;
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final edge = bounds.width > 0
                  ? math.min(18 / bounds.width, 0.25)
                  : 0.0;
              return LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 1 - edges.left),
                  Colors.white,
                  Colors.white,
                  Colors.white.withValues(alpha: 1 - edges.right),
                ],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(bounds);
            },
            child: viewport,
          );
        },
      ),
    );
  }
}
