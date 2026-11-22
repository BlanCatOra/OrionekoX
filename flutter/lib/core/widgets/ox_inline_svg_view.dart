import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 轻量零依赖 SVG 矢量渲染视图，支持常见几何图元与 path 指令。
class OxInlineSvgView extends StatelessWidget {
  const OxInlineSvgView({
    super.key,
    required this.svg,
    this.fallbackColor = const Color(0xFF4A453F),
  });

  final String svg;
  final Color fallbackColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _OxSvgPainter(svg: svg, fallbackColor: fallbackColor),
      child: const SizedBox.expand(),
    );
  }
}

class _OxSvgPainter extends CustomPainter {
  const _OxSvgPainter({required this.svg, required this.fallbackColor});

  final String svg;
  final Color fallbackColor;

  static final RegExp _tagRegex = RegExp(
    r'<(circle|ellipse|rect|line|polygon|polyline|path)\b([^>]*)/?>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _attrRegex = RegExp(
    r'''([a-zA-Z_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  );
  static final RegExp _viewBoxRegex = RegExp(
    r'''viewBox\s*=\s*["']\s*([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)\s*["']''',
    caseSensitive: false,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    double vbX = 0;
    double vbY = 0;
    double vbW = 100;
    double vbH = 100;

    final vbMatch = _viewBoxRegex.firstMatch(svg);
    if (vbMatch != null) {
      vbX = double.tryParse(vbMatch.group(1) ?? '') ?? 0;
      vbY = double.tryParse(vbMatch.group(2) ?? '') ?? 0;
      vbW = (double.tryParse(vbMatch.group(3) ?? '') ?? 100).abs();
      vbH = (double.tryParse(vbMatch.group(4) ?? '') ?? 100).abs();
    }
    if (vbW <= 0) vbW = 100;
    if (vbH <= 0) vbH = 100;

    final scale = math.min(size.width / vbW, size.height / vbH);
    final offsetX = (size.width - vbW * scale) / 2.0 - vbX * scale;
    final offsetY = (size.height - vbH * scale) / 2.0 - vbY * scale;

    canvas.save();
    canvas.translate(offsetX, offsetY);
    canvas.scale(scale, scale);

    for (final m in _tagRegex.allMatches(svg)) {
      final tag = m.group(1)!.toLowerCase();
      final rawAttrs = m.group(2) ?? '';
      final attrs = <String, String>{};
      for (final am in _attrRegex.allMatches(rawAttrs)) {
        attrs[am.group(1)!.toLowerCase()] = am.group(2) ?? am.group(3) ?? '';
      }

      final opacity = (double.tryParse(attrs['opacity'] ?? '') ?? 1.0)
          .clamp(0.0, 1.0);
      final fillColor = _parseColor(
        attrs['fill'],
        defaultColor: tag == 'line' || tag == 'polyline' ? null : fallbackColor,
        opacity: opacity *
            (double.tryParse(attrs['fill-opacity'] ?? '') ?? 1.0)
                .clamp(0.0, 1.0),
      );
      final strokeColor = _parseColor(
        attrs['stroke'],
        defaultColor: null,
        opacity: opacity *
            (double.tryParse(attrs['stroke-opacity'] ?? '') ?? 1.0)
                .clamp(0.0, 1.0),
      );
      final strokeWidth =
          double.tryParse(attrs['stroke-width'] ?? '') ?? 1.5;

      void drawPath(Path path) {
        if (fillColor != null) {
          canvas.drawPath(
            path,
            Paint()
              ..color = fillColor
              ..style = PaintingStyle.fill
              ..isAntiAlias = true,
          );
        }
        if (strokeColor != null && strokeWidth > 0) {
          canvas.drawPath(
            path,
            Paint()
              ..color = strokeColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..isAntiAlias = true,
          );
        }
      }

      switch (tag) {
        case 'circle':
          final cx = double.tryParse(attrs['cx'] ?? '') ?? 0;
          final cy = double.tryParse(attrs['cy'] ?? '') ?? 0;
          final r = double.tryParse(attrs['r'] ?? '') ?? 0;
          if (r > 0) {
            drawPath(
              Path()
                ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
            );
          }
        case 'ellipse':
          final cx = double.tryParse(attrs['cx'] ?? '') ?? 0;
          final cy = double.tryParse(attrs['cy'] ?? '') ?? 0;
          final rx = double.tryParse(attrs['rx'] ?? '') ?? 0;
          final ry = double.tryParse(attrs['ry'] ?? '') ?? 0;
          if (rx > 0 && ry > 0) {
            drawPath(
              Path()
                ..addOval(
                  Rect.fromCenter(
                    center: Offset(cx, cy),
                    width: rx * 2,
                    height: ry * 2,
                  ),
                ),
            );
          }
        case 'rect':
          final x = double.tryParse(attrs['x'] ?? '') ?? 0;
          final y = double.tryParse(attrs['y'] ?? '') ?? 0;
          final w = double.tryParse(attrs['width'] ?? '') ?? 0;
          final h = double.tryParse(attrs['height'] ?? '') ?? 0;
          final rx = double.tryParse(attrs['rx'] ?? '') ?? 0;
          final ry = double.tryParse(attrs['ry'] ?? '') ?? rx;
          if (w > 0 && h > 0) {
            final rect = Rect.fromLTWH(x, y, w, h);
            drawPath(Path()..addRRect(RRect.fromRectXY(rect, rx, ry)));
          }
        case 'line':
          final x1 = double.tryParse(attrs['x1'] ?? '') ?? 0;
          final y1 = double.tryParse(attrs['y1'] ?? '') ?? 0;
          final x2 = double.tryParse(attrs['x2'] ?? '') ?? 0;
          final y2 = double.tryParse(attrs['y2'] ?? '') ?? 0;
          drawPath(
            Path()
              ..moveTo(x1, y1)
              ..lineTo(x2, y2),
          );
        case 'polygon':
        case 'polyline':
          final nums = _parseNumbers(attrs['points'] ?? '');
          if (nums.length >= 4) {
            final p = Path()..moveTo(nums[0], nums[1]);
            for (var i = 2; i + 1 < nums.length; i += 2) {
              p.lineTo(nums[i], nums[i + 1]);
            }
            if (tag == 'polygon') p.close();
            drawPath(p);
          }
        case 'path':
          final d = attrs['d'] ?? '';
          if (d.isNotEmpty) {
            drawPath(_parseSvgPath(d));
          }
      }
    }

    canvas.restore();
  }

  static List<double> _parseNumbers(String raw) {
    final matches =
        RegExp(r'-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?').allMatches(raw);
    return matches
        .map((m) => double.tryParse(m.group(0)!) ?? 0.0)
        .toList(growable: false);
  }

  static Path _parseSvgPath(String d) {
    final path = Path();
    final tokens = RegExp(
      r'[MmLlHhVvQqCcZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
    ).allMatches(d).map((m) => m.group(0)!).toList();

    double cx = 0;
    double cy = 0;
    double sx = 0;
    double sy = 0;
    String cmd = '';
    var i = 0;

    bool isCmd(String s) => s.length == 1 && RegExp(r'[A-Za-z]').hasMatch(s);
    double nextNum() =>
        i < tokens.length ? (double.tryParse(tokens[i++]) ?? 0) : 0;

    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i++];
        if (cmd == 'Z' || cmd == 'z') {
          path.close();
          cx = sx;
          cy = sy;
          continue;
        }
      }
      if (cmd.isEmpty) break;
      switch (cmd) {
        case 'M':
          cx = nextNum();
          cy = nextNum();
          sx = cx;
          sy = cy;
          path.moveTo(cx, cy);
          cmd = 'L';
        case 'm':
          cx += nextNum();
          cy += nextNum();
          sx = cx;
          sy = cy;
          path.moveTo(cx, cy);
          cmd = 'l';
        case 'L':
          cx = nextNum();
          cy = nextNum();
          path.lineTo(cx, cy);
        case 'l':
          cx += nextNum();
          cy += nextNum();
          path.lineTo(cx, cy);
        case 'H':
          cx = nextNum();
          path.lineTo(cx, cy);
        case 'h':
          cx += nextNum();
          path.lineTo(cx, cy);
        case 'V':
          cy = nextNum();
          path.lineTo(cx, cy);
        case 'v':
          cy += nextNum();
          path.lineTo(cx, cy);
        case 'Q':
          final x1 = nextNum();
          final y1 = nextNum();
          cx = nextNum();
          cy = nextNum();
          path.quadraticBezierTo(x1, y1, cx, cy);
        case 'q':
          final x1 = cx + nextNum();
          final y1 = cy + nextNum();
          cx += nextNum();
          cy += nextNum();
          path.quadraticBezierTo(x1, y1, cx, cy);
        case 'C':
          final x1 = nextNum();
          final y1 = nextNum();
          final x2 = nextNum();
          final y2 = nextNum();
          cx = nextNum();
          cy = nextNum();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
        case 'c':
          final x1 = cx + nextNum();
          final y1 = cy + nextNum();
          final x2 = cx + nextNum();
          final y2 = cy + nextNum();
          cx += nextNum();
          cy += nextNum();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
        default:
          i++;
      }
    }
    return path;
  }

  static Color? _parseColor(
    String? raw, {
    required Color? defaultColor,
    required double opacity,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return defaultColor?.withValues(alpha: defaultColor.a * opacity);
    }
    final v = raw.trim().toLowerCase();
    if (v == 'none' || v == 'transparent') return null;
    if (v.startsWith('#')) {
      var hex = v.substring(1);
      if (hex.length == 3) {
        hex = hex.split('').map((c) => '$c$c').join();
      }
      if (hex.length == 6) {
        final parsed = int.tryParse('FF$hex', radix: 16);
        if (parsed != null) {
          final c = Color(parsed);
          return c.withValues(alpha: c.a * opacity);
        }
      } else if (hex.length == 8) {
        final parsed = int.tryParse(hex, radix: 16);
        if (parsed != null) {
          final c = Color(parsed);
          return c.withValues(alpha: c.a * opacity);
        }
      }
    }
    const named = <String, int>{
      'black': 0xFF000000,
      'white': 0xFFFFFFFF,
      'red': 0xFFE53935,
      'green': 0xFF43A047,
      'blue': 0xFF1E88E5,
      'yellow': 0xFFFDD835,
      'orange': 0xFFFB8C00,
      'pink': 0xFFEC407A,
      'purple': 0xFF8E24AA,
      'gray': 0xFF757575,
      'grey': 0xFF757575,
      'brown': 0xFF6D4C41,
      'cyan': 0xFF00ACC1,
    };
    final matched = named[v];
    if (matched != null) {
      final c = Color(matched);
      return c.withValues(alpha: c.a * opacity);
    }
    return defaultColor?.withValues(alpha: defaultColor.a * opacity);
  }

  @override
  bool shouldRepaint(_OxSvgPainter oldDelegate) =>
      oldDelegate.svg != svg || oldDelegate.fallbackColor != fallbackColor;
}
