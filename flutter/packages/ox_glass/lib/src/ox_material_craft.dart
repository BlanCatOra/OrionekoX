import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// 同心嵌套圆角工具：保证内圆角 = max(minRadius, 外圆角 - 内边距)，使里外弧线严格平行。
abstract final class OxConcentricRadius {
  static double compute(
    double outerRadius,
    double inset, {
    double minRadius = 4.0,
  }) {
    return math.max(minRadius, outerRadius - inset);
  }

  static BorderRadius circular(
    double outerRadius,
    double inset, {
    double minRadius = 4.0,
  }) {
    return BorderRadius.circular(
      compute(outerRadius, inset, minRadius: minRadius),
    );
  }
}

/// 零外部资源的过程式棉纸/胶片细微噪点层（3%–5% 透明度，去除纯色数字塑料感）。
///
/// 使用确定性点阵分布并包裹在 [RepaintBoundary] 内，静态绘制一次后零每帧开销。
class OxPaperNoiseOverlay extends StatelessWidget {
  const OxPaperNoiseOverlay({
    super.key,
    this.opacity = 0.04,
    this.grainColor = const Color(0xFF1A1815),
    this.density = 180,
  });

  final double opacity;
  final Color grainColor;
  final int density;

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0.001) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PaperNoisePainter(
            opacity: opacity.clamp(0.0, 0.12),
            grainColor: grainColor,
            density: density,
          ),
        ),
      ),
    );
  }
}

class _PaperNoisePainter extends CustomPainter {
  const _PaperNoisePainter({
    required this.opacity,
    required this.grainColor,
    required this.density,
  });

  final double opacity;
  final Color grainColor;
  final int density;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rng = math.Random(4219);
    final paintDark = Paint()
      ..color = grainColor.withValues(alpha: opacity)
      ..style = PaintingStyle.fill;
    final paintLight = Paint()
      ..color = Color.fromRGBO(255, 255, 255, opacity * 0.7)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < density; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 0.45 + rng.nextDouble() * 0.65;
      canvas.drawCircle(Offset(x, y), r, i.isEven ? paintDark : paintLight);
    }
  }

  @override
  bool shouldRepaint(_PaperNoisePainter oldDelegate) =>
      oldDelegate.opacity != opacity ||
      oldDelegate.grainColor != grainColor ||
      oldDelegate.density != density;
}

/// 居中微光渐隐分割线（两端归零、中央清晰，适合深色玻璃与星仪编排界面）。
class OxLuminousDivider extends StatelessWidget {
  const OxLuminousDivider({
    super.key,
    this.color = const Color(0x38FFFFFF),
    this.height = 1.0,
    this.margin = EdgeInsets.zero,
    this.glowOpacity = 0.0,
  });

  final Color color;
  final double height;
  final EdgeInsetsGeometry margin;
  final double glowOpacity;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: SizedBox(
        height: glowOpacity > 0 ? height + 4 : height,
        width: double.infinity,
        child: Center(
          child: Container(
            height: height,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  color.withValues(alpha: 0.0),
                  color,
                  color.withValues(alpha: 0.0),
                ],
                stops: const <double>[0.0, 0.5, 1.0],
              ),
              boxShadow: glowOpacity > 0
                  ? <BoxShadow>[
                      BoxShadow(
                        color: color.withValues(alpha: glowOpacity.clamp(0.0, 0.5)),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// 建筑感细虚线圆角边框容器（专用于空态容器与拖拽落点区分真实数据卡片）。
class OxDashedBorderBox extends StatelessWidget {
  const OxDashedBorderBox({
    super.key,
    required this.child,
    required this.borderColor,
    this.backgroundColor = const Color(0x00000000),
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.strokeWidth = 1.0,
    this.dashLength = 5.0,
    this.dashGap = 4.0,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final Color borderColor;
  final Color backgroundColor;
  final BorderRadius borderRadius;
  final double strokeWidth;
  final double dashLength;
  final double dashGap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(
        color: borderColor,
        radius: borderRadius.topLeft,
        strokeWidth: strokeWidth,
        dashLength: dashLength,
        dashGap: dashGap,
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: borderRadius,
        ),
        child: child,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
    required this.dashLength,
    required this.dashGap,
  });

  final Color color;
  final Radius radius;
  final double strokeWidth;
  final double dashLength;
  final double dashGap;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - strokeWidth, size.height - strokeWidth),
      radius,
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLength + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dashLength != dashLength ||
      oldDelegate.dashGap != dashGap;
}

/// 焦点卡片轻度 3D 透视倾斜与跟随高光组件（倾角严格克制在 6° 以内，松手物理回正）。
class OxTiltSpecularCard extends StatefulWidget {
  const OxTiltSpecularCard({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.maxTiltDegrees = 5.5,
    this.specularColor = const Color(0x28FFFFFF),
    this.enabled = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double maxTiltDegrees;
  final Color specularColor;
  final bool enabled;

  @override
  State<OxTiltSpecularCard> createState() => _OxTiltSpecularCardState();
}

class _OxTiltSpecularCardState extends State<OxTiltSpecularCard>
    with TickerProviderStateMixin {
  late final AnimationController _rxCtrl;
  late final AnimationController _ryCtrl;
  Offset _spotNormalized = const Offset(0.5, 0.25);
  bool _active = false;

  static final SpringDescription _returnSpring =
      SpringDescription.withDampingRatio(mass: 1.0, stiffness: 220.0, ratio: 0.76);

  @override
  void initState() {
    super.initState();
    _rxCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _ryCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _rxCtrl.dispose();
    _ryCtrl.dispose();
    super.dispose();
  }

  void _updateFromLocal(Offset pos, Size size) {
    if (!widget.enabled || size.isEmpty) return;
    final nx = ((pos.dx / size.width) - 0.5).clamp(-0.5, 0.5) * 2.0;
    final ny = ((pos.dy / size.height) - 0.5).clamp(-0.5, 0.5) * 2.0;
    final maxRad = widget.maxTiltDegrees * math.pi / 180.0;
    _rxCtrl.value = -ny * maxRad;
    _ryCtrl.value = nx * maxRad;
    setState(() {
      _active = true;
      _spotNormalized = Offset(
        (pos.dx / size.width).clamp(0.0, 1.0),
        (pos.dy / size.height).clamp(0.0, 1.0),
      );
    });
  }

  void _resetTilt() {
    if (!_active) return;
    setState(() => _active = false);
    _rxCtrl.animateWith(SpringSimulation(_returnSpring, _rxCtrl.value, 0.0, 0.0));
    _ryCtrl.animateWith(SpringSimulation(_returnSpring, _ryCtrl.value, 0.0, 0.0));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return LayoutBuilder(
      builder: (context, _) {
        return Listener(
          onPointerDown: (e) {
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updateFromLocal(e.localPosition, box.size);
            }
          },
          onPointerMove: (e) {
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updateFromLocal(e.localPosition, box.size);
            }
          },
          onPointerUp: (_) => _resetTilt(),
          onPointerCancel: (_) => _resetTilt(),
          child: MouseRegion(
            onHover: (e) {
              final box = context.findRenderObject() as RenderBox?;
              if (box != null && box.hasSize) {
                _updateFromLocal(e.localPosition, box.size);
              }
            },
            onExit: (_) => _resetTilt(),
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[_rxCtrl, _ryCtrl]),
              builder: (context, child) {
                final matrix = Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateX(_rxCtrl.value)
                  ..rotateY(_ryCtrl.value);
                return Transform(
                  alignment: Alignment.center,
                  transform: matrix,
                  child: Stack(
                    children: <Widget>[
                      child!,
                      if (_active)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipRRect(
                              borderRadius: widget.borderRadius,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: Alignment(
                                      _spotNormalized.dx * 2.0 - 1.0,
                                      _spotNormalized.dy * 2.0 - 1.0,
                                    ),
                                    radius: 0.85,
                                    colors: <Color>[
                                      widget.specularColor,
                                      widget.specularColor.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}
