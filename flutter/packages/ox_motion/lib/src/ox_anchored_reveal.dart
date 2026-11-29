import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// 沿顶边的触发点展开或收拢圆角面板，子节点保持原有布局。
class OxAnchoredReveal extends StatelessWidget {
  const OxAnchoredReveal({
    super.key,
    required this.progress,
    required this.originX,
    required this.originDiameter,
    required this.borderRadius,
    required this.color,
    this.originColor,
    this.border = BorderSide.none,
    this.interactive = true,
    this.backdropBuilder,
    required this.child,
  });

  /// 外层展开进度，0 表示收起，1 表示完整展开。
  final Animation<double> progress;

  /// 触发点相对面板左边缘的横坐标。
  final double originX;
  final double originDiameter;
  final BorderRadius borderRadius;
  final Color color;
  final Color? originColor;
  final BorderSide border;

  /// 面板完整展开后允许操作，收起时立即禁用。
  final bool interactive;

  /// 在当前轮廓的实际位置和尺寸内绘制背景，位于填充色与内容下方。
  final Widget Function(
    BuildContext context,
    BorderRadius borderRadius,
    double progress,
  )?
  backdropBuilder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final fraction = progress.value.clamp(0.0, 1.0);
        final canInteract = interactive && fraction == 1.0;
        final clipper = _AnchoredRevealClipper(
          fraction: fraction,
          originX: originX,
          originDiameter: originDiameter,
          borderRadius: borderRadius,
        );
        final content = ColoredBox(
          color: Color.lerp(originColor ?? color, color, fraction)!,
          child: ExcludeSemantics(
            excluding: !canInteract,
            child: ExcludeFocus(
              excluding: !canInteract,
              child: IgnorePointer(
                ignoring: !canInteract,
                child: Opacity(
                  opacity: const Interval(0.36, 0.88).transform(fraction),
                  child: child,
                ),
              ),
            ),
          ),
        );
        final backdrop = backdropBuilder;
        return ClipRRect(
          clipper: clipper,
          child: CustomPaint(
            foregroundPainter: _AnchoredRevealBorder(clipper, border),
            child: backdrop == null
                ? content
                : Stack(
                    fit: StackFit.passthrough,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final shape = clipper.getClip(
                                constraints.biggest,
                              );
                              if (shape.isEmpty) return const SizedBox.shrink();
                              final corners = shape.scaleRadii();
                              return Stack(
                                children: [
                                  Positioned.fromRect(
                                    rect: corners.outerRect,
                                    child: backdrop(
                                      context,
                                      BorderRadius.only(
                                        topLeft: corners.tlRadius,
                                        topRight: corners.trRadius,
                                        bottomLeft: corners.blRadius,
                                        bottomRight: corners.brRadius,
                                      ),
                                      fraction,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      content,
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _AnchoredRevealClipper extends CustomClipper<RRect> {
  const _AnchoredRevealClipper({
    required this.fraction,
    required this.originX,
    required this.originDiameter,
    required this.borderRadius,
  });

  final double fraction;
  final double originX;
  final double originDiameter;
  final BorderRadius borderRadius;

  @override
  RRect getClip(Size size) {
    final depth = size.height * fraction;
    final radius = math.min(originDiameter, math.min(size.width, depth)) / 2;
    final x = originX.clamp(radius, size.width - radius);
    final spread = Curves.easeInOutCubic.transform(fraction);
    final outline = Rect.fromLTRB(
      lerpDouble(x - radius, 0, spread)!,
      0,
      lerpDouble(x + radius, size.width, spread)!,
      depth,
    );
    return BorderRadius.lerp(
      BorderRadius.circular(radius),
      borderRadius,
      spread,
    )!.toRRect(outline);
  }

  @override
  bool shouldReclip(_AnchoredRevealClipper oldClipper) =>
      fraction != oldClipper.fraction ||
      originX != oldClipper.originX ||
      originDiameter != oldClipper.originDiameter ||
      borderRadius != oldClipper.borderRadius;
}

class _AnchoredRevealBorder extends CustomPainter {
  const _AnchoredRevealBorder(this.clipper, this.border);

  final _AnchoredRevealClipper clipper;
  final BorderSide border;

  @override
  void paint(Canvas canvas, Size size) {
    if (border.style == BorderStyle.none) return;
    final outline = clipper.getClip(size);
    final width = math.min(border.width, outline.outerRect.shortestSide);
    if (width <= 0) return;
    final paint = border.toPaint()..strokeWidth = width;
    canvas.drawRRect(outline.deflate(width / 2), paint);
  }

  @override
  bool shouldRepaint(_AnchoredRevealBorder oldDelegate) =>
      border != oldDelegate.border || clipper.shouldReclip(oldDelegate.clipper);
}
