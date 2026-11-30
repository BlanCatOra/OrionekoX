import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';

/// 在阅读区域短时绘制装饰，触摸和读屏继续交给对话。
class OxChatEffectLayer extends StatefulWidget {
  const OxChatEffectLayer({
    super.key,
    required this.effect,
    required this.duration,
    required this.onFinished,
  });

  final OxChatEffect effect;
  final Duration duration;
  final VoidCallback onFinished;

  @override
  State<OxChatEffectLayer> createState() => _OxChatEffectLayerState();
}

class _OxChatEffectLayerState extends State<OxChatEffectLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onFinished();
      })
      ..forward();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final effect = widget.effect;
    final color = switch (effect.tone) {
      OxChatEffectTone.accent => tokens.colors.accentInk,
      OxChatEffectTone.secondary => tokens.colors.contentSecondary,
    };
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _EffectParticles(_progress, effect.mode, color),
                ),
                Align(
                  alignment: const Alignment(0, -0.35),
                  child: AnimatedBuilder(
                    animation: _progress,
                    child: Text(
                      effect.glyph,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: tokens.typography.cardTitle.copyWith(color: color),
                    ),
                    builder: (context, label) {
                      final t = _progress.value;
                      final fade = math
                          .min(t * 6, (1 - t) * 2.8)
                          .clamp(0.0, 1.0);
                      final offset = effect.mode == OxChatEffectMode.fall
                          ? Offset(0, 38 * t - 16)
                          : Offset(0, -20 * Curves.easeOutCubic.transform(t));
                      return Transform.translate(
                        offset: offset,
                        child: Opacity(opacity: 0.85 * fade, child: label),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EffectParticles extends CustomPainter {
  _EffectParticles(this.progress, this.mode, this.color)
    : super(repaint: progress);

  final Animation<double> progress;
  final OxChatEffectMode mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final fade = math.min(t * 5, (1 - t) * 2.6).clamp(0.0, 1.0);
    final paint = Paint()..color = color.withValues(alpha: 0.46 * fade);
    final center = Offset(size.width * 0.5, size.height * 0.34);
    final radius = size.shortestSide * 0.23 * Curves.easeOutCubic.transform(t);
    const count = 9;
    for (var i = 0; i < count; i++) {
      final angle = (i + 0.4) * math.pi * 2 / count;
      final point = mode == OxChatEffectMode.fall
          ? Offset(
              size.width * ((i + 1) / (count + 1)) +
                  9 * math.sin(angle + t * 4),
              size.height * (0.08 + t * (0.27 + (i % 3) * 0.09)) - i * 5,
            )
          : center + Offset(math.cos(angle), math.sin(angle)) * radius;
      final side = i.isEven ? 2.6 : 1.6;
      canvas.drawPath(
        Path()
          ..moveTo(point.dx, point.dy - side * 1.5)
          ..lineTo(point.dx + side, point.dy)
          ..lineTo(point.dx, point.dy + side * 1.5)
          ..lineTo(point.dx - side, point.dy)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EffectParticles oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.mode != mode ||
      oldDelegate.color != color;
}
