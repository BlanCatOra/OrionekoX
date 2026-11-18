import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

/// 统一 24x24 视口（光学包围盒 4..20）、1.5px 圆角线宽的自绘线性图标。
enum OxIconGlyph {
  navChat,
  navMemory,
  navLife,
  navWorkspace,
  navSettings,
  navTerminal,
  navDevices,
  send,
  attach,
  more,
  back,
  close,
  search,
  settings,
  delete,
  copy,
  edit,
  add,
  chevronDown,
  chevronRight,
  sparkle,
}

class OxIcon extends StatelessWidget {
  const OxIcon(
    this.glyph, {
    super.key,
    this.size = 20,
    this.color,
    this.filled = false,
    this.strokeWidth = 1.5,
  });

  final OxIconGlyph glyph;
  final double size;
  final Color? color;
  final bool filled;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? OxThemeScope.of(context).colors.inkPrimary;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _OxIconPainter(
          glyph: glyph,
          color: resolvedColor,
          filled: filled,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _OxIconPainter extends CustomPainter {
  const _OxIconPainter({
    required this.glyph,
    required this.color,
    required this.filled,
    required this.strokeWidth,
  });

  final OxIconGlyph glyph;
  final Color color;
  final bool filled;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    switch (glyph) {
      case OxIconGlyph.navChat:
        // 统一 4.5..19.5 包围盒与单条居中短线，降低对话气泡视觉重量
        final p = Path()
          ..moveTo(4.5, 7)
          ..quadraticBezierTo(4.5, 4.5, 7, 4.5)
          ..lineTo(17, 4.5)
          ..quadraticBezierTo(19.5, 4.5, 19.5, 7)
          ..lineTo(19.5, 14)
          ..quadraticBezierTo(19.5, 16.5, 17, 16.5)
          ..lineTo(9.5, 16.5)
          ..lineTo(6, 19.5)
          ..lineTo(6, 16.5)
          ..quadraticBezierTo(4.5, 16.5, 4.5, 14)
          ..close();
        if (filled) canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
        canvas.drawLine(const Offset(9, 10.5), const Offset(15, 10.5), stroke);
        break;
      case OxIconGlyph.navMemory:
        final outer = Path()
          ..moveTo(12, 4)
          ..lineTo(19, 8)
          ..lineTo(12, 12)
          ..lineTo(5, 8)
          ..close();
        if (filled) canvas.drawPath(outer, fill);
        canvas.drawPath(outer, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(5, 12.2)
            ..lineTo(12, 16.2)
            ..lineTo(19, 12.2),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(5, 16.4)
            ..lineTo(12, 20.4)
            ..lineTo(19, 16.4),
          stroke,
        );
        break;
      case OxIconGlyph.navLife:
        // 四角星统一 4..20 包围盒，增加中心圆点平衡视觉重量
        final star = Path()
          ..moveTo(12, 4)
          ..lineTo(14.3, 9.7)
          ..lineTo(20, 12)
          ..lineTo(14.3, 14.3)
          ..lineTo(12, 20)
          ..lineTo(9.7, 14.3)
          ..lineTo(4, 12)
          ..lineTo(9.7, 9.7)
          ..close();
        if (filled) canvas.drawPath(star, fill);
        canvas.drawPath(star, stroke);
        canvas.drawCircle(const Offset(12, 12), 1.3, Paint()..color = color);
        break;
      case OxIconGlyph.navWorkspace:
        final r1 = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 4.5, 6.2, 6.2),
          const Radius.circular(1.8),
        );
        final r2 = RRect.fromRectAndRadius(
          const Rect.fromLTWH(13.3, 4.5, 6.2, 6.2),
          const Radius.circular(1.8),
        );
        final r3 = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 13.3, 6.2, 6.2),
          const Radius.circular(1.8),
        );
        final r4 = RRect.fromRectAndRadius(
          const Rect.fromLTWH(13.3, 13.3, 6.2, 6.2),
          const Radius.circular(1.8),
        );
        if (filled) {
          canvas.drawRRect(r1, fill);
          canvas.drawRRect(r4, fill);
        }
        canvas.drawRRect(r1, stroke);
        canvas.drawRRect(r2, stroke);
        canvas.drawRRect(r3, stroke);
        canvas.drawRRect(r4, stroke);
        break;
      case OxIconGlyph.navSettings:
      case OxIconGlyph.settings:
        if (filled) canvas.drawCircle(const Offset(12, 12), 4.2, fill);
        canvas.drawCircle(const Offset(12, 12), 3.2, stroke);
        for (final pt in const [
          [Offset(12, 3), Offset(12, 5.2)],
          [Offset(12, 18.8), Offset(12, 21)],
          [Offset(3, 12), Offset(5.2, 12)],
          [Offset(18.8, 12), Offset(21, 12)],
          [Offset(5.6, 5.6), Offset(7.2, 7.2)],
          [Offset(16.8, 16.8), Offset(18.4, 18.4)],
          [Offset(18.4, 5.6), Offset(16.8, 7.2)],
          [Offset(7.2, 16.8), Offset(5.6, 18.4)],
        ]) {
          canvas.drawLine(pt[0], pt[1], stroke);
        }
        break;
      case OxIconGlyph.navTerminal:
        final termRect = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 4.5, 17, 15),
          const Radius.circular(3.0),
        );
        if (filled) canvas.drawRRect(termRect, fill);
        canvas.drawRRect(termRect, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(7.5, 9.5)
            ..lineTo(10.5, 12.2)
            ..lineTo(7.5, 14.9),
          stroke,
        );
        canvas.drawLine(
          const Offset(12.5, 15),
          const Offset(16.5, 15),
          stroke,
        );
        break;
      case OxIconGlyph.navDevices:
        final rackTop = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 5.0, 17, 5.8),
          const Radius.circular(2.0),
        );
        final rackBot = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 13.2, 17, 5.8),
          const Radius.circular(2.0),
        );
        if (filled) {
          canvas.drawRRect(rackTop, fill);
          canvas.drawRRect(rackBot, fill);
        }
        canvas.drawRRect(rackTop, stroke);
        canvas.drawRRect(rackBot, stroke);
        final dotPaint = Paint()..color = color;
        canvas.drawCircle(const Offset(7.2, 7.9), 1.1, dotPaint);
        canvas.drawCircle(const Offset(7.2, 16.1), 1.1, dotPaint);
        break;
      case OxIconGlyph.send:
        final arrow = Path()
          ..moveTo(4.5, 12)
          ..lineTo(19.5, 5)
          ..lineTo(14.5, 19.5)
          ..lineTo(11.5, 13.5)
          ..close();
        if (filled) canvas.drawPath(arrow, fill);
        canvas.drawPath(arrow, stroke);
        canvas.drawLine(const Offset(11.5, 13.5), const Offset(19.5, 5), stroke);
        break;
      case OxIconGlyph.attach:
        canvas.drawPath(
          Path()
            ..moveTo(15.5, 7.5)
            ..lineTo(8.5, 14.5)
            ..arcToPoint(const Offset(12, 18), radius: const Radius.circular(2.5))
            ..lineTo(19, 11)
            ..arcToPoint(const Offset(13.5, 5.5), radius: const Radius.circular(3.9))
            ..lineTo(6.5, 12.5)
            ..arcToPoint(const Offset(14, 20), radius: const Radius.circular(5.3)),
          stroke,
        );
        break;
      case OxIconGlyph.more:
        final dot = Paint()..color = color;
        canvas.drawCircle(const Offset(6, 12), 1.3, dot);
        canvas.drawCircle(const Offset(12, 12), 1.3, dot);
        canvas.drawCircle(const Offset(18, 12), 1.3, dot);
        break;
      case OxIconGlyph.back:
        canvas.drawLine(const Offset(19, 12), const Offset(5.5, 12), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(11, 6.5)
            ..lineTo(5.5, 12)
            ..lineTo(11, 17.5),
          stroke,
        );
        break;
      case OxIconGlyph.close:
        canvas.drawLine(const Offset(6, 6), const Offset(18, 18), stroke);
        canvas.drawLine(const Offset(18, 6), const Offset(6, 18), stroke);
        break;
      case OxIconGlyph.search:
        canvas.drawCircle(const Offset(10.5, 10.5), 6, stroke);
        canvas.drawLine(const Offset(15, 15), const Offset(19.5, 19.5), stroke);
        break;
      case OxIconGlyph.delete:
        canvas.drawLine(const Offset(4.5, 6.5), const Offset(19.5, 6.5), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(9, 6.5)
            ..lineTo(9, 4.5)
            ..lineTo(15, 4.5)
            ..lineTo(15, 6.5),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 6.5)
            ..lineTo(7.5, 19.5)
            ..lineTo(16.5, 19.5)
            ..lineTo(17.5, 6.5),
          stroke,
        );
        break;
      case OxIconGlyph.copy:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 8, 11.5, 11.5),
            const Radius.circular(2),
          ),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(16, 8)
            ..lineTo(16, 5.5)
            ..lineTo(5.5, 5.5)
            ..lineTo(5.5, 16)
            ..lineTo(8, 16),
          stroke,
        );
        break;
      case OxIconGlyph.edit:
        canvas.drawPath(
          Path()
            ..moveTo(4.5, 19.5)
            ..lineTo(8.5, 18.5)
            ..lineTo(18.5, 8.5)
            ..lineTo(15.5, 5.5)
            ..lineTo(5.5, 15.5)
            ..close(),
          stroke,
        );
        break;
      case OxIconGlyph.add:
        canvas.drawLine(const Offset(12, 5), const Offset(12, 19), stroke);
        canvas.drawLine(const Offset(5, 12), const Offset(19, 12), stroke);
        break;
      case OxIconGlyph.chevronDown:
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 9.5)
            ..lineTo(12, 15)
            ..lineTo(17.5, 9.5),
          stroke,
        );
        break;
      case OxIconGlyph.chevronRight:
        canvas.drawPath(
          Path()
            ..moveTo(9.5, 6.5)
            ..lineTo(15, 12)
            ..lineTo(9.5, 17.5),
          stroke,
        );
        break;
      case OxIconGlyph.sparkle:
        final sp = Path()
          ..moveTo(12, 3)
          ..lineTo(13.9, 10.1)
          ..lineTo(21, 12)
          ..lineTo(13.9, 13.9)
          ..lineTo(12, 21)
          ..lineTo(10.1, 13.9)
          ..lineTo(3, 12)
          ..lineTo(10.1, 10.1)
          ..close();
        if (filled) canvas.drawPath(sp, fill);
        canvas.drawPath(sp, stroke);
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_OxIconPainter oldDelegate) {
    return oldDelegate.glyph != glyph ||
        oldDelegate.color != color ||
        oldDelegate.filled != filled ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
