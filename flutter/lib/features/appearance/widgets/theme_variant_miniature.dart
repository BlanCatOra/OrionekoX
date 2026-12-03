import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';

class ThemeVariantMiniature extends StatelessWidget {
  const ThemeVariantMiniature({
    super.key,
    required this.variant,
    required this.dark,
  });

  final OxThemeVariant variant;
  final bool dark;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _MiniaturePainter(
        variant,
        OxThemes.of(variant, dark: dark).colors,
      ),
      size: Size.infinite,
    ),
  );
}

class _MiniaturePainter extends CustomPainter {
  const _MiniaturePainter(this.variant, this.colors);

  static const _art = Size(84, 42);
  final OxThemeVariant variant;
  final OxColorTokens colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.canvas);
    final scale = math.min(size.width / _art.width, size.height / _art.height);
    canvas.save();
    canvas.translate(
      (size.width - _art.width * scale) / 2,
      (size.height - _art.height * scale) / 2,
    );
    canvas.scale(scale);
    switch (variant) {
      case OxThemeVariant.paperInk:
        _paper(canvas);
      case OxThemeVariant.obsidianGlass:
        _glass(canvas);
      case OxThemeVariant.terminalMono:
        _terminal(canvas);
      case OxThemeVariant.orreryAstral:
        _orrery(canvas);
    }
    canvas.restore();
  }

  void _paper(Canvas canvas) {
    _panel(
      canvas,
      const Rect.fromLTWH(31, 6, 36, 27),
      3,
      colors.surfaceMuted,
      colors.borderStrong,
    );
    _panel(
      canvas,
      const Rect.fromLTWH(16, 11, 40, 26),
      3,
      colors.surfaceElevated,
      colors.borderStrong,
    );
    _line(
      canvas,
      const Offset(23, 18),
      const Offset(34, 18),
      colors.brandPrimary,
      2,
    );
    _line(
      canvas,
      const Offset(23, 24),
      const Offset(48, 24),
      colors.contentSecondary,
      1.4,
    );
    _line(
      canvas,
      const Offset(23, 29),
      const Offset(42, 29),
      colors.inkMuted,
      1.4,
    );
  }

  void _glass(Canvas canvas) {
    _panel(
      canvas,
      const Rect.fromLTWH(13, 6, 38, 24),
      8,
      colors.brandPrimary.withValues(alpha: 0.32),
      colors.brandPrimary.withValues(alpha: 0.68),
    );
    _panel(
      canvas,
      const Rect.fromLTWH(33, 13, 38, 24),
      8,
      colors.glassTint.withValues(alpha: 0.58),
      colors.borderStrong,
    );
    _line(
      canvas,
      const Offset(40, 18),
      const Offset(61, 18),
      colors.glassHighlight.withValues(alpha: 0.85),
      1.4,
    );
  }

  void _terminal(Canvas canvas) {
    _panel(
      canvas,
      const Rect.fromLTWH(8, 6, 68, 30),
      3,
      colors.surfaceElevated,
      colors.borderStrong,
    );
    _line(
      canvas,
      const Offset(9, 13),
      const Offset(75, 13),
      colors.borderDefault,
      1,
    );
    canvas.drawPath(
      Path()
        ..moveTo(17, 18)
        ..lineTo(21, 22)
        ..lineTo(17, 26),
      Paint()
        ..color = colors.brandPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    _line(
      canvas,
      const Offset(27, 22),
      const Offset(52, 22),
      colors.contentPrimary,
      1.5,
    );
    _line(
      canvas,
      const Offset(57, 24),
      const Offset(63, 24),
      colors.brandPrimary,
      1.8,
    );
    _line(
      canvas,
      const Offset(27, 29),
      const Offset(45, 29),
      colors.inkMuted,
      1.3,
    );
  }

  void _orrery(Canvas canvas) {
    const center = Offset(30, 21);
    _line(
      canvas,
      const Offset(12, 21),
      const Offset(48, 21),
      colors.borderStrong,
      1,
    );
    _line(
      canvas,
      const Offset(30, 4),
      const Offset(30, 38),
      colors.borderStrong,
      1,
    );
    final orbit = Paint()
      ..color = colors.contentPrimary
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, 12, orbit);
    canvas.drawCircle(center, 7, orbit..color = colors.contentSecondary);
    canvas.drawCircle(
      const Offset(39, 13),
      2.6,
      Paint()..color = colors.brandPrimary,
    );
    _line(
      canvas,
      const Offset(54, 13),
      const Offset(70, 13),
      colors.contentSecondary,
      1.4,
    );
    _line(
      canvas,
      const Offset(54, 22),
      const Offset(65, 22),
      colors.borderStrong,
      1,
    );
    _line(
      canvas,
      const Offset(54, 30),
      const Offset(73, 30),
      colors.borderStrong,
      1,
    );
  }

  void _panel(
    Canvas canvas,
    Rect rect,
    double radius,
    Color fill,
    Color border,
  ) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(shape, Paint()..color = fill);
    canvas.drawRRect(
      shape,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _line(
    Canvas canvas,
    Offset start,
    Offset end,
    Color color,
    double width,
  ) {
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MiniaturePainter oldDelegate) =>
      variant != oldDelegate.variant || colors != oldDelegate.colors;
}
