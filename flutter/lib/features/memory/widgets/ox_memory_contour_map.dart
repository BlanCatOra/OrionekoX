import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

/// 记忆海图等高线峰值节点数据模型。
@immutable
class OxContourPeak {
  const OxContourPeak({
    required this.id,
    required this.code,
    required this.label,
    required this.count,
    required this.elevationMeters,
    required this.coordLabel,
    required this.normPosition,
    required this.excerpts,
    this.seed = 17,
  });

  final String id;
  final String code;
  final String label;
  final int count;
  final int elevationMeters;
  final String coordLabel;

  /// 归一化海图坐标（x, y 均在 0.16..0.84 范围内）。
  final Offset normPosition;
  final List<String> excerpts;
  final int seed;
}

/// 等高线记忆海图画布（统一高斯密度场 + Marching Squares 等值线 + 经纬分划网格 + 可点选记忆峰标）。
///
/// 通过统一连续标量场生成严格不相交、自然汇合鞍部的等高闭合曲线，
/// 每个峰标配备引线与浅色底板注记，避免等高线穿透文字。
class OxMemoryContourMap extends StatefulWidget {
  const OxMemoryContourMap({
    super.key,
    required this.totalCount,
    required this.peaks,
    this.onSelectPeak,
  });

  final int totalCount;
  final List<OxContourPeak> peaks;
  final ValueChanged<OxContourPeak>? onSelectPeak;

  @override
  State<OxMemoryContourMap> createState() => _OxMemoryContourMapState();
}

class _OxMemoryContourMapState extends State<OxMemoryContourMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  int _selectedIdx = 0;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (OxMotionScope.of(context).physicsEnabled) {
        _pulseCtrl.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _selectPeak(int idx) {
    if (idx < 0 || idx >= widget.peaks.length) return;
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    setState(() => _selectedIdx = idx);
    widget.onSelectPeak?.call(widget.peaks[idx]);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final motion = OxMotionScope.of(context);

    if (motion.physicsEnabled && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if (!motion.physicsEnabled && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }

    final peaks = widget.peaks;
    final safeIdx = peaks.isEmpty ? 0 : _selectedIdx.clamp(0, peaks.length - 1);
    final activePeak = peaks.isEmpty ? null : peaks[safeIdx];

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.borderDefault, width: 0.9),
        boxShadow: t.resolvedCardShadows,
      ),
      child: ClipRRect(
        borderRadius: t.radius.cardBorderRadius,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: OxPaperNoiseOverlay(
                opacity: isDark ? 0.024 : 0.032,
                grainColor: c.contentPrimary,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'MEMORY TOPOGRAPHY',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(10.5, max: 14.5),
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w600,
                                color: c.contentSecondary,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '记忆等高海图',
                              style: t.typography.resolvedPageTitle.copyWith(
                                fontSize: t.typography.sp(21, max: 27.7),
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                                height: 1.15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.borderDefault, width: 0.85),
                        ),
                        child: Text(
                          widget.totalCount > 0
                              ? '${widget.totalCount} 条记忆'
                              : '结构拓扑预演 · ${peaks.length} 锚点',
                          style: t.typography.mono.copyWith(
                            fontSize: t.typography.sp(11.0, max: 15.2),
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 248,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(constraints.maxWidth, 248);
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            decoration: BoxDecoration(
                              color: c.surfaceSubtle.withValues(
                                alpha: isDark ? 0.55 : 0.72,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: c.borderDefault,
                                width: 0.85,
                              ),
                            ),
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: <Widget>[
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: AnimatedBuilder(
                                      animation: _pulseCtrl,
                                      builder: (context, _) {
                                        return CustomPaint(
                                          painter: _MarchingSquaresContourPainter(
                                            peaks: peaks,
                                            selectedIndex: safeIdx,
                                            pulse: _pulseCtrl.value,
                                            inkPrimary: c.contentPrimary,
                                            inkSecondary: c.contentSecondary,
                                            accent: c.brandPrimary,
                                            surface: c.surface,
                                            mapBg: c.surfaceSubtle,
                                            gridColor: c.borderDefault,
                                            isDark: isDark,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                for (var i = 0; i < peaks.length; i++)
                                  Positioned(
                                    left: size.width * peaks[i].normPosition.dx -
                                        24,
                                    top: size.height *
                                            _mapY(peaks[i].normPosition.dy) -
                                        24,
                                    width: 48,
                                    height: 48,
                                    child: Semantics(
                                      button: true,
                                      selected: i == safeIdx,
                                      label:
                                          '${peaks[i].label}，海拔 ${peaks[i].elevationMeters} 米',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _selectPeak(i),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (activePeak != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '坐标 · ${activePeak.coordLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: t.typography.sp(11.5, max: 15.9),
                              letterSpacing: 0.6,
                              color: c.contentPrimary.withValues(
                                alpha: isDark ? 0.72 : 0.68,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.totalCount > 0
                              ? 'ELEV +${activePeak.elevationMeters}m'
                              : 'PRE-INDEX · W ${(activePeak.elevationMeters / 128.0).toStringAsFixed(2)}',
                          style: t.typography.mono.copyWith(
                            fontSize: t.typography.sp(11.5, max: 15.9),
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Container(
                          width: 3.5,
                          height: 17,
                          decoration: BoxDecoration(
                            color: c.brandPrimary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            activePeak.label,
                            style: t.typography.cardTitle.copyWith(
                              fontSize: t.typography.sp(17.5, max: 24.1),
                              fontWeight: FontWeight.w600,
                              color: c.contentPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: c.borderDefault,
                              width: 0.75,
                            ),
                          ),
                          child: Text(
                            '当前峰点',
                            style: t.typography.label.copyWith(
                              fontSize: t.typography.sp(10.5, max: 14.5),
                              fontWeight: FontWeight.w600,
                              color: c.contentPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      activePeak.excerpts.isEmpty
                          ? '该海域尚待沉淀新的长期记忆切片。'
                          : activePeak.excerpts.first,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: t.typography.sp(13.0, max: 17.9),
                        height: 1.5,
                        color: c.contentSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 将原始峰点 Y 坐标微调至画布光学居中带（0.24..0.76），消除底部留白失衡。
double _mapY(double rawY) => 0.50 + (rawY - 0.50) * 0.88 + 0.015;

class _MarchingSquaresContourPainter extends CustomPainter {
  const _MarchingSquaresContourPainter({
    required this.peaks,
    required this.selectedIndex,
    required this.pulse,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.accent,
    required this.surface,
    required this.mapBg,
    required this.gridColor,
    required this.isDark,
  });

  final List<OxContourPeak> peaks;
  final int selectedIndex;
  final double pulse;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color accent;
  final Color surface;
  final Color mapBg;
  final Color gridColor;
  final bool isDark;

  static const int _cols = 46;
  static const int _rows = 32;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. 细腻经纬测绘网格
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.22 : 0.42)
      ..strokeWidth = 0.6;
    for (var i = 1; i < 6; i++) {
      final x = size.width * (i / 6);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var j = 1; j < 4; j++) {
      final y = size.height * (j / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (peaks.isEmpty) return;

    // 2. 构建统一连续 2D 高斯密度标量场（确保所有等高线严格拓扑嵌套、永不相交）
    final aspect = size.width / math.max(1.0, size.height);
    final peakCenters = <Offset>[
      for (final p in peaks)
        Offset(p.normPosition.dx, _mapY(p.normPosition.dy)),
    ];
    final peakWeights = <double>[
      for (var i = 0; i < peaks.length; i++)
        (0.56 + (peaks[i].elevationMeters / 160.0).clamp(0.15, 0.95)) *
            (i == selectedIndex ? 1.08 : 1.0),
    ];
    final peakSigmas = <double>[
      for (var i = 0; i < peaks.length; i++)
        0.098 + (peaks[i].elevationMeters / 1800.0).clamp(0.01, 0.036),
    ];

    final field = List<double>.filled((_cols + 1) * (_rows + 1), 0.0);
    double maxVal = 0.001;
    for (var r = 0; r <= _rows; r++) {
      final ny = r / _rows;
      for (var col = 0; col <= _cols; col++) {
        final nx = col / _cols;
        double v = 0.0;
        for (var k = 0; k < peaks.length; k++) {
          final dx = (nx - peakCenters[k].dx) * aspect;
          final dy = ny - peakCenters[k].dy;
          final s = peakSigmas[k];
          final distSq = dx * dx + dy * dy;
          v += peakWeights[k] * math.exp(-distSq / (2.0 * s * s));
        }
        // 充裕边缘衰减，确保最外层闭合环与画框四边留出清晰呼吸区
        final edgeX = math.min(nx, 1.0 - nx);
        final edgeY = math.min(ny, 1.0 - ny);
        final margin = math.min(edgeX, edgeY);
        final edgeFade = ((margin - 0.055) / 0.11).clamp(0.0, 1.0);
        v *= edgeFade;
        field[r * (_cols + 1) + col] = v;
        if (v > maxVal) maxVal = v;
      }
    }

    // 3. 制图级两级等值线（计曲线 1.38px 深墨 + 首曲线 0.62px 淡墨，呈现真实地形立体纵深）
    const levels = <double>[0.14, 0.24, 0.36, 0.48, 0.60, 0.72, 0.83, 0.92];
    final cellW = size.width / _cols;
    final cellH = size.height / _rows;

    for (var li = 0; li < levels.length; li++) {
      final threshold = maxVal * levels[li];
      final isIndexContour = li == 1 || li == 4 || li == 7;
      final lineAlpha = isIndexContour
          ? (isDark ? 0.60 : 0.56)
          : (isDark ? 0.25 : 0.23);
      final paint = Paint()
        ..color = inkPrimary.withValues(alpha: lineAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isIndexContour ? 1.38 : 0.62
        ..strokeCap = StrokeCap.round;

      final path = Path();
      for (var r = 0; r < _rows; r++) {
        final rowOffset = r * (_cols + 1);
        final nextRowOffset = (r + 1) * (_cols + 1);
        final y0 = r * cellH;
        final y1 = (r + 1) * cellH;

        for (var col = 0; col < _cols; col++) {
          final v0 = field[rowOffset + col]; // TL
          final v1 = field[rowOffset + col + 1]; // TR
          final v2 = field[nextRowOffset + col + 1]; // BR
          final v3 = field[nextRowOffset + col]; // BL

          final mask = (v0 >= threshold ? 8 : 0) |
              (v1 >= threshold ? 4 : 0) |
              (v2 >= threshold ? 2 : 0) |
              (v3 >= threshold ? 1 : 0);
          if (mask == 0 || mask == 15) continue;

          final x0 = col * cellW;
          final x1 = (col + 1) * cellW;

          Offset top() => Offset(
                x0 + _interp(v0, v1, threshold) * cellW,
                y0,
              );
          Offset right() => Offset(
                x1,
                y0 + _interp(v1, v2, threshold) * cellH,
              );
          Offset bottom() => Offset(
                x0 + _interp(v3, v2, threshold) * cellW,
                y1,
              );
          Offset left() => Offset(
                x0,
                y0 + _interp(v0, v3, threshold) * cellH,
              );

          void seg(Offset a, Offset b) {
            path
              ..moveTo(a.dx, a.dy)
              ..lineTo(b.dx, b.dy);
          }

          switch (mask) {
            case 1:
            case 14:
              seg(left(), bottom());
              break;
            case 2:
            case 13:
              seg(bottom(), right());
              break;
            case 3:
            case 12:
              seg(left(), right());
              break;
            case 4:
            case 11:
              seg(top(), right());
              break;
            case 5:
              final centerVal = (v0 + v1 + v2 + v3) * 0.25;
              if (centerVal >= threshold) {
                seg(top(), left());
                seg(bottom(), right());
              } else {
                seg(top(), right());
                seg(left(), bottom());
              }
              break;
            case 6:
            case 9:
              seg(top(), bottom());
              break;
            case 7:
            case 8:
              seg(top(), left());
              break;
            case 10:
              final centerVal = (v0 + v1 + v2 + v3) * 0.25;
              if (centerVal >= threshold) {
                seg(top(), right());
                seg(left(), bottom());
              } else {
                seg(top(), left());
                seg(bottom(), right());
              }
              break;
          }
        }
      }
      canvas.drawPath(path, paint);
    }

    // 4. 峰点微弱航线连线
    if (peaks.length >= 2) {
      final linkPaint = Paint()
        ..color = inkPrimary.withValues(alpha: isDark ? 0.14 : 0.12)
        ..strokeWidth = 0.75;
      for (var i = 0; i < peaks.length - 1; i++) {
        final a = Offset(
          size.width * peakCenters[i].dx,
          size.height * peakCenters[i].dy,
        );
        final b = Offset(
          size.width * peakCenters[i + 1].dx,
          size.height * peakCenters[i + 1].dy,
        );
        canvas.drawLine(a, b, linkPaint);
      }
    }

    // 5. 峰点标记、呼吸定位环 + 严格零碰撞注记避让算法（避让全部标签与全部峰点圆环）
    final peakPixelCenters = <Offset>[
      for (final pc in peakCenters)
        Offset(size.width * pc.dx, size.height * pc.dy),
    ];
    final peakZones = <Rect>[
      for (final p in peakPixelCenters)
        Rect.fromCircle(center: p, radius: 13.5),
    ];
    final placedLabelRects = <Rect>[];
    for (var i = 0; i < peaks.length; i++) {
      final peak = peaks[i];
      final center = peakPixelCenters[i];
      final selected = i == selectedIndex;

      if (selected) {
        final haloR = 13.5 + pulse * 4.0;
        canvas.drawCircle(
          center,
          haloR,
          Paint()..color = accent.withValues(alpha: 0.16 - pulse * 0.05),
        );
        canvas.drawCircle(
          center,
          10.2,
          Paint()
            ..color = accent.withValues(alpha: 0.68)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      } else {
        canvas.drawCircle(
          center,
          6.8,
          Paint()
            ..color = inkPrimary.withValues(alpha: 0.14)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.7,
        );
      }

      canvas.drawCircle(
        center,
        selected ? 5.2 : 3.3,
        Paint()..color = selected ? accent : surface,
      );
      if (selected) {
        canvas.drawCircle(
          center,
          1.6,
          Paint()..color = surface,
        );
      } else {
        canvas.drawCircle(
          center,
          3.3,
          Paint()
            ..color = inkPrimary.withValues(alpha: 0.66)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25,
        );
      }

      // 制图注记：柔和羽化纸光晕替代硬边白块，让等高线自然隐退而不被锐利切断
      final labelPainter = TextPainter(
        text: TextSpan(
          text: '${peak.label} +${peak.elevationMeters}m',
          style: TextStyle(
            fontSize: selected ? 10.8 : 9.8,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected
                ? inkPrimary
                : inkPrimary.withValues(alpha: isDark ? 0.76 : 0.72),
            letterSpacing: 0.15,
            height: 1.1,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();

      const padH = 5.0;
      const padV = 2.5;
      final pillW = labelPainter.width + padH * 2;
      final pillH = labelPainter.height + padV * 2;

      // 8 方位候选偏移（严格避让所有峰点圆与已落位标签，杜绝任何相交或贴边）
      final candidates = <Offset>[
        if (peakCenters[i].dx < 0.38 && peakCenters[i].dy < 0.45) ...<Offset>[
          Offset(center.dx - 16, center.dy - pillH - 16),
          Offset(center.dx + 16, center.dy - pillH - 14),
          Offset(center.dx - 14, center.dy + 16),
          Offset(center.dx + 16, center.dy + 12),
        ] else if (peakCenters[i].dx > 0.60 && peakCenters[i].dy < 0.45) ...<Offset>[
          Offset(center.dx - pillW + 14, center.dy - pillH - 16),
          Offset(center.dx - pillW + 12, center.dy + 16),
          Offset(center.dx - pillW - 16, center.dy - pillH / 2),
          Offset(center.dx - pillW - 14, center.dy + 14),
        ] else if (peakCenters[i].dy > 0.62 && peakCenters[i].dx < 0.45) ...<Offset>[
          Offset(center.dx - 14, center.dy + 16),
          Offset(center.dx + 16, center.dy + 12),
          Offset(center.dx + 16, center.dy - pillH - 14),
        ] else if (peakCenters[i].dy > 0.62 && peakCenters[i].dx >= 0.45) ...<Offset>[
          Offset(center.dx - pillW + 14, center.dy + 16),
          Offset(center.dx - pillW - 16, center.dy - pillH / 2),
          Offset(center.dx - pillW - 14, center.dy - pillH - 14),
        ] else ...<Offset>[
          Offset(center.dx + 16, center.dy - pillH / 2),
          Offset(center.dx - pillW - 16, center.dy - pillH / 2),
          Offset(center.dx - pillW / 2, center.dy - pillH - 16),
          Offset(center.dx - pillW / 2, center.dy + 16),
        ],
        // 兜底四向候选
        Offset(center.dx - pillW / 2, center.dy - pillH - 18),
        Offset(center.dx - pillW / 2, center.dy + 18),
        Offset(center.dx + 18, center.dy - pillH / 2),
        Offset(center.dx - pillW - 18, center.dy - pillH / 2),
      ];

      Rect chosen = Rect.fromLTWH(
        candidates.first.dx.clamp(8.0, math.max(8.0, size.width - pillW - 8.0)),
        candidates.first.dy
            .clamp(8.0, math.max(8.0, size.height - pillH - 24.0)),
        pillW,
        pillH,
      );
      for (final cand in candidates) {
        final r = Rect.fromLTWH(
          cand.dx.clamp(8.0, math.max(8.0, size.width - pillW - 8.0)),
          cand.dy.clamp(8.0, math.max(8.0, size.height - pillH - 24.0)),
          pillW,
          pillH,
        );
        final hitsLabel = placedLabelRects.any(
          (other) => other.inflate(6.0).overlaps(r),
        );
        final hitsPeak = peakZones.any((zone) => zone.overlaps(r));
        if (!hitsLabel && !hitsPeak) {
          chosen = r;
          break;
        }
      }
      placedLabelRects.add(chosen);

      // 细引导短线（统一峰点 -> 注记边缘锚点，所有峰点采用同一制图注记规范）
      final anchorX = center.dx.clamp(chosen.left + 6, chosen.right - 6);
      final anchorY = center.dy < chosen.top
          ? chosen.top
          : (center.dy > chosen.bottom ? chosen.bottom : center.dy);
      final leaderDir = Offset(anchorX - center.dx, anchorY - center.dy);
      final leaderLen = leaderDir.distance;
      if (leaderLen > 4.5) {
        final ux = leaderDir.dx / leaderLen;
        final uy = leaderDir.dy / leaderLen;
        final start = Offset(center.dx + ux * 6.5, center.dy + uy * 6.5);
        final end = Offset(anchorX, anchorY);
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = (selected ? accent : inkSecondary)
                .withValues(alpha: selected ? 0.80 : 0.56)
            ..strokeWidth = selected ? 1.05 : 0.85,
        );
        canvas.drawCircle(
          end,
          1.7,
          Paint()
            ..color = (selected ? accent : inkSecondary)
                .withValues(alpha: selected ? 0.85 : 0.62),
        );
      }

      // 统一制图注记胶囊：纸面光晕隔断等高线 + 一致细描边，五个峰点视觉语言完全统一
      final haloBase = Color.lerp(mapBg, surface, isDark ? 0.30 : 0.52)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(chosen.inflate(2.0), const Radius.circular(7)),
        Paint()
          ..color = mapBg.withValues(alpha: isDark ? 0.86 : 0.90)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chosen, const Radius.circular(6)),
        Paint()
          ..color = (selected
                  ? Color.lerp(mapBg, surface, isDark ? 0.52 : 0.82)!
                  : haloBase)
              .withValues(alpha: isDark ? 0.94 : 0.96),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chosen, const Radius.circular(6)),
        Paint()
          ..color = selected
              ? accent.withValues(alpha: 0.72)
              : inkSecondary.withValues(alpha: isDark ? 0.38 : 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected ? 1.05 : 0.75,
      );

      labelPainter.paint(canvas, Offset(chosen.left + padH, chosen.top + padV));
    }

    // 6. 左下角测绘比例尺注记（提深至 WCAG AA+）
    final scalePainter = TextPainter(
      text: TextSpan(
        text: 'SCALE 1:2400 · ISO-DENSITY',
        style: TextStyle(
          fontSize: 9.8,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
          color: inkSecondary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scalePainter.paint(canvas, Offset(10, size.height - 17));
  }

  double _interp(double a, double b, double threshold) {
    final diff = b - a;
    if (diff.abs() < 1e-6) return 0.5;
    return ((threshold - a) / diff).clamp(0.0, 1.0);
  }

  @override
  bool shouldRepaint(_MarchingSquaresContourPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.pulse != pulse ||
      oldDelegate.inkPrimary != inkPrimary ||
      oldDelegate.accent != accent ||
      oldDelegate.isDark != isDark;
}
