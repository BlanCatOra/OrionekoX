import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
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

/// 等高线记忆海图画布（过程式等高线地形曲线 + 经纬分划网格 + 可点选记忆峰标）。
///
/// 按各记忆簇的引用权重与密度渲染柔和嵌套等高线环，点击任意峰标即可高亮
/// 对应坐标与摘要切片；所有绘制均为纯矢量曲线，不依赖外部图片且无高开销离屏裁剪。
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
                opacity: isDark ? 0.025 : 0.036,
                grainColor: c.contentPrimary,
                density: 150,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'MEMORY TOPOGRAPHY · SEA CHART',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: 10.0,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 1.4,
                                color: c.contentSecondary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '记忆等高海图',
                              style: t.typography.sectionTitle.copyWith(
                                fontSize: 20.0,
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.borderDefault, width: 0.8),
                        ),
                        child: Text(
                          '${widget.totalCount} SLICES',
                          style: t.typography.mono.copyWith(
                            fontSize: 10.0,
                            fontWeight: FontWeight.w600,
                            color: c.contentSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: t.radius.controlBorderRadius,
                    child: Container(
                      height: 228,
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: t.radius.controlBorderRadius,
                        border: Border.all(color: c.borderDefault, width: 0.85),
                      ),
                      child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (context, _) {
                            return Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _TopographicContourPainter(
                                      peaks: peaks,
                                      selectedIdx: safeIdx,
                                      pulse: _pulseCtrl.value,
                                      inkColor: c.contentPrimary,
                                      mutedColor: c.contentSecondary,
                                      borderColor: c.borderDefault,
                                      accentColor: c.brandPrimary,
                                    ),
                                  ),
                                ),
                                for (var i = 0; i < peaks.length; i++)
                                  _buildPeakMarker(
                                    t: t,
                                    peak: peaks[i],
                                    size: size,
                                    selected: i == safeIdx,
                                    onTap: () => _selectPeak(i),
                                  ),
                                Positioned(
                                  left: 10,
                                  bottom: 8,
                                  child: IgnorePointer(
                                    child: Text(
                                      'SCALE 1:2400 · ISO-DENSITY',
                                      style: t.typography.mono.copyWith(
                                        fontSize: 8.5,
                                        letterSpacing: 1.0,
                                        color: c.contentSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                  ),
                  OxLuminousDivider(
                    color: c.borderDefault,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  if (activePeak != null) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${activePeak.code} · ${activePeak.coordLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: 10.0,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.0,
                              color: c.contentSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'ELEV +${activePeak.elevationMeters}m',
                          maxLines: 1,
                          style: t.typography.mono.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activePeak.label,
                      style: t.typography.sectionTitle.copyWith(
                        fontSize: 17.0,
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    for (final excerpt in activePeak.excerpts.take(2))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          excerpt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: 12.5,
                            height: 1.45,
                            color: c.contentSecondary,
                          ),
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

  Widget _buildPeakMarker({
    required OxThemeTokens t,
    required OxContourPeak peak,
    required Size size,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final c = t.colors;
    final px = (peak.normPosition.dx * size.width).clamp(28.0, size.width - 28.0);
    final py = (peak.normPosition.dy * size.height).clamp(26.0, size.height - 28.0);

    return Positioned(
      left: px - 22,
      top: py - 22,
      width: 44,
      height: 44,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${peak.label}，海拔 ${peak.elevationMeters} 米',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: AnimatedContainer(
              duration: OxMotionScope.of(context).microDuration,
              width: selected ? 14 : 9,
              height: selected ? 14 : 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? c.brandPrimary : c.surface,
                border: Border.all(
                  color: selected ? c.brandPrimary : c.contentPrimary,
                  width: selected ? 2.0 : 1.4,
                ),
                boxShadow: selected
                    ? <BoxShadow>[
                        BoxShadow(
                          color: c.brandPrimary.withValues(alpha: 0.25),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopographicContourPainter extends CustomPainter {
  const _TopographicContourPainter({
    required this.peaks,
    required this.selectedIdx,
    required this.pulse,
    required this.inkColor,
    required this.mutedColor,
    required this.borderColor,
    required this.accentColor,
  });

  final List<OxContourPeak> peaks;
  final int selectedIdx;
  final double pulse;
  final Color inkColor;
  final Color mutedColor;
  final Color borderColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. 经纬分划微网格
    final gridPaint = Paint()
      ..color = borderColor.withValues(alpha: 0.45)
      ..strokeWidth = 0.6;
    const cols = 6;
    const rows = 4;
    for (var i = 1; i < cols; i++) {
      final x = size.width * (i / cols);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var j = 1; j < rows; j++) {
      final y = size.height * (j / rows);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // 2. 围绕每个记忆峰值绘制有机嵌套等高线闭合环
    for (var pIdx = 0; pIdx < peaks.length; pIdx++) {
      final peak = peaks[pIdx];
      final isSelected = pIdx == selectedIdx;
      final cx = peak.normPosition.dx * size.width;
      final cy = peak.normPosition.dy * size.height;
      final rings = isSelected ? 5 : 4;
      final baseR = 16.0 + (peak.elevationMeters / 160.0).clamp(0.2, 1.0) * 14.0;

      for (var rIdx = 1; rIdx <= rings; rIdx++) {
        final radius = baseR * (0.55 + rIdx * 0.46);
        final path = _buildOrganicContourRing(
          center: Offset(cx, cy),
          radiusX: radius * 1.18,
          radiusY: radius * 0.78,
          seed: peak.seed + rIdx * 11,
          phase: isSelected ? pulse * 0.16 : 0.0,
        );
        final fade = 1.0 - (rIdx / (rings + 1.2));
        final strokeColor = isSelected
            ? accentColor.withValues(alpha: (0.14 + fade * 0.28).clamp(0.08, 0.46))
            : inkColor.withValues(alpha: (0.09 + fade * 0.18).clamp(0.06, 0.30));
        canvas.drawPath(
          path,
          Paint()
            ..color = strokeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = (isSelected && rIdx == 1) ? 1.25 : 0.85,
        );
      }

      // 选中峰值的柔和呼吸测绘光环
      if (isSelected) {
        canvas.drawCircle(
          Offset(cx, cy),
          14.0 + pulse * 6.0,
          Paint()
            ..color = accentColor.withValues(alpha: 0.14 * (1.0 - pulse * 0.5))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1,
        );
      }

      // 峰标简短代码注记（按水平位置左右避让，防止标签相互遮挡）
      final tp = TextPainter(
        text: TextSpan(
          text: '${peak.label} +${peak.elevationMeters}m',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? inkColor : mutedColor,
            letterSpacing: 0.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final placeLeft = peak.normPosition.dx > 0.56;
      final placeBelow = peak.normPosition.dy > 0.62;
      final rawX = placeLeft ? cx - tp.width - 10 : cx + 10;
      final rawY = placeBelow ? cy + 8 : cy - tp.height - 6;
      final labelX = rawX.clamp(8.0, size.width - tp.width - 8.0);
      final labelY = rawY.clamp(6.0, size.height - tp.height - 18.0);
      tp.paint(canvas, Offset(labelX, labelY));
      tp.dispose();
    }

    // 3. 峰值之间的微弱航路连线
    if (peaks.length >= 2) {
      final routePaint = Paint()
        ..color = mutedColor.withValues(alpha: 0.28)
        ..strokeWidth = 0.8;
      for (var i = 0; i < peaks.length - 1; i++) {
        final a = Offset(
          peaks[i].normPosition.dx * size.width,
          peaks[i].normPosition.dy * size.height,
        );
        final b = Offset(
          peaks[i + 1].normPosition.dx * size.width,
          peaks[i + 1].normPosition.dy * size.height,
        );
        canvas.drawLine(a, b, routePaint);
      }
    }
  }

  Path _buildOrganicContourRing({
    required Offset center,
    required double radiusX,
    required double radiusY,
    required int seed,
    required double phase,
  }) {
    const segments = 36;
    final pts = <Offset>[];
    final a1 = (seed % 7) * 0.45 + phase;
    final a2 = ((seed * 3) % 11) * 0.31 - phase * 0.6;
    for (var i = 0; i < segments; i++) {
      final theta = (i / segments) * 2.0 * math.pi;
      final warp = 1.0 +
          0.11 * math.sin(theta * 2.0 + a1) +
          0.07 * math.cos(theta * 3.0 + a2);
      pts.add(
        Offset(
          center.dx + math.cos(theta) * radiusX * warp,
          center.dy + math.sin(theta) * radiusY * warp,
        ),
      );
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length; i++) {
      final curr = pts[i];
      final next = pts[(i + 1) % pts.length];
      final mid = Offset((curr.dx + next.dx) / 2, (curr.dy + next.dy) / 2);
      path.quadraticBezierTo(curr.dx, curr.dy, mid.dx, mid.dy);
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(_TopographicContourPainter oldDelegate) =>
      oldDelegate.selectedIdx != selectedIdx ||
      oldDelegate.pulse != pulse ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.peaks.length != peaks.length;
}
