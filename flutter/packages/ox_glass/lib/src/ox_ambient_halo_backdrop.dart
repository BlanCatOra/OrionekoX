import 'package:flutter/widgets.dart';

/// 柔和大气径向氛围光晕背景层。
///
/// 采用三段指数衰减 `RadialGradient` 替代硬边纯色圆形，自动包裹在
/// [IgnorePointer] 与 [RepaintBoundary] 内，不拦截任何手势且无每帧重绘开销。
class OxAmbientHaloBackdrop extends StatelessWidget {
  const OxAmbientHaloBackdrop({
    super.key,
    required this.color,
    this.diameter = 300.0,
    this.peakOpacity = 0.22,
    this.alignment = Alignment.topRight,
    this.offset = const Offset(60, -90),
  });

  final Color color;
  final double diameter;
  final double peakOpacity;
  final AlignmentGeometry alignment;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    final peak = peakOpacity.clamp(0.0, 0.5);
    return IgnorePointer(
      child: RepaintBoundary(
        child: Align(
          alignment: alignment,
          child: Transform.translate(
            offset: offset,
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    color.withValues(alpha: peak),
                    color.withValues(alpha: peak * 0.28),
                    const Color(0x00000000),
                  ],
                  stops: const <double>[0.0, 0.52, 1.0],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
