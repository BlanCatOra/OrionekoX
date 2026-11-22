import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

/// 星仪记忆簇数据模型。
@immutable
class OxOrreryCluster {
  const OxOrreryCluster({
    required this.id,
    required this.romanIndex,
    required this.code,
    required this.label,
    required this.count,
    required this.excerpts,
    this.orbitAngle = 0.0,
    this.orbitRadiusFraction = 0.55,
  });

  final String id;
  final String romanIndex;
  final String code;
  final String label;
  final int count;
  final List<String> excerpts;
  final double orbitAngle;
  final double orbitRadiusFraction;
}

/// 雕版星图里程碑节点数据模型。
@immutable
class OxConstellationEntry {
  const OxConstellationEntry({
    required this.romanNumeral,
    required this.dateTag,
    required this.title,
    required this.description,
    required this.seed,
    this.metaNote,
  });

  final String romanNumeral;
  final String dateTag;
  final String title;
  final String description;
  final int seed;
  final String? metaNote;
}

/// 星仪投影与交互月球检视画布（参考天文仪标本编排美学）。
///
/// 底部机械投影仪向上投射柔和光锥，承载各记忆层级对应的轨道星球；
/// 点击任意星球进入可手指旋转的月球检视态，松手按物理阻尼自然减速。
class OxOrreryProjectorCanvas extends StatefulWidget {
  const OxOrreryProjectorCanvas({
    super.key,
    required this.totalCount,
    required this.sinceLabel,
    required this.clusters,
    this.onSelectCluster,
  });

  final int totalCount;
  final String sinceLabel;
  final List<OxOrreryCluster> clusters;
  final ValueChanged<OxOrreryCluster>? onSelectCluster;

  @override
  State<OxOrreryProjectorCanvas> createState() =>
      _OxOrreryProjectorCanvasState();
}

class _OxOrreryProjectorCanvasState extends State<OxOrreryProjectorCanvas>
    with TickerProviderStateMixin {
  late final AnimationController _orbitCtrl;
  late final AnimationController _orbitNudgeCtrl;
  late final AnimationController _spinCtrl;
  int _selectedIdx = 0;
  bool _inspectingMoon = false;

  @override
  void initState() {
    super.initState();
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    );
    _orbitNudgeCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _spinCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (OxMotionScope.of(context).physicsEnabled) {
        _orbitCtrl.repeat();
      }
    });
  }

  @override
  void dispose() {
    _orbitCtrl.dispose();
    _orbitNudgeCtrl.dispose();
    _spinCtrl.dispose();
    super.dispose();
  }

  void _onOrbitDragUpdate(DragUpdateDetails d) {
    _orbitNudgeCtrl.stop();
    _orbitNudgeCtrl.value += d.delta.dx * 0.016;
  }

  void _onOrbitDragEnd(DragEndDetails d) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return;
    final velocity = ((d.primaryVelocity ?? 0.0) * 0.010).clamp(-14.0, 14.0);
    if (velocity.abs() > 0.25) {
      _orbitNudgeCtrl.animateWith(
        FrictionSimulation(0.28, _orbitNudgeCtrl.value, velocity),
      );
    }
  }

  void _handleSelectCluster(int idx) {
    if (idx < 0 || idx >= widget.clusters.length) return;
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    setState(() {
      if (_selectedIdx == idx) {
        _inspectingMoon = !_inspectingMoon;
      } else {
        _selectedIdx = idx;
        _inspectingMoon = true;
      }
    });
    widget.onSelectCluster?.call(widget.clusters[idx]);
  }

  void _onMoonDragUpdate(DragUpdateDetails d) {
    _spinCtrl.value += d.delta.dx * 0.012;
  }

  void _onMoonDragEnd(DragEndDetails d) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return;
    final velocity = (d.primaryVelocity ?? 0.0) * 0.008;
    _spinCtrl.animateWith(
      FrictionSimulation(0.24, _spinCtrl.value, velocity),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final motion = OxMotionScope.of(context);
    if (motion.physicsEnabled && !_orbitCtrl.isAnimating) {
      _orbitCtrl.repeat();
    } else if (!motion.physicsEnabled && _orbitCtrl.isAnimating) {
      _orbitCtrl.stop();
    }

    final clusters = widget.clusters;
    final safeIdx = clusters.isEmpty
        ? 0
        : _selectedIdx.clamp(0, clusters.length - 1);
    final activeCluster = clusters.isEmpty ? null : clusters[safeIdx];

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
                density: 160,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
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
                              'KEPT IN MIND',
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(11.5, max: 15.9),
                                letterSpacing: 1.6,
                                fontWeight: FontWeight.w700,
                                color: c.contentPrimary.withValues(alpha: 0.80),
                              ),
                            ),
                            const SizedBox(height: 6),
                            OxRollingCounter(
                              value: widget.totalCount,
                              style: t.typography.display.copyWith(
                                fontFamily: displayFontFamily,
                                fontFamilyFallback: serifCjkFallback,
                                fontSize: 40.0,
                                height: 1.04,
                                fontWeight: FontWeight.w400,
                                color: c.contentPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.sinceLabel,
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(11.0, max: 15.2),
                                letterSpacing: 0.9,
                                fontWeight: FontWeight.w500,
                                color: c.contentSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _inspectingMoon = !_inspectingMoon),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 36),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceSubtle,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: c.borderStrong.withValues(alpha: 0.56),
                                width: 0.95,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  _inspectingMoon
                                      ? Icons.track_changes_outlined
                                      : Icons.dark_mode_rounded,
                                size: 14,
                                color: c.contentPrimary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _inspectingMoon ? '返回星仪' : '月球检视',
                                style: t.typography.label.copyWith(
                                  fontSize: t.typography.sp(11.5, max: 15.9),
                                  fontWeight: FontWeight.w600,
                                  color: c.contentPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 196,
                    child: AnimatedSwitcher(
                      duration: motion.expandDuration,
                      child: _inspectingMoon && activeCluster != null
                          ? _buildMoonInspector(t, activeCluster)
                          : _buildOrbitalProjector(t, clusters, safeIdx),
                    ),
                  ),
                  OxLuminousDivider(
                    color: c.borderDefault,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  if (activeCluster != null) ...<Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${activeCluster.romanIndex} · ${activeCluster.code}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: t.typography.sp(11.0, max: 15.2),
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w600,
                              color: c.contentSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          activeCluster.count == 1
                              ? '1 条记忆'
                              : '${activeCluster.count} 条记忆',
                          maxLines: 1,
                          style: t.typography.mono.copyWith(
                            fontSize: t.typography.sp(12.0, max: 16.6),
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary.withValues(alpha: 0.80),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activeCluster.label,
                      style: t.typography.sectionTitle.copyWith(
                        fontSize: t.typography.sp(18.0, max: 23.8),
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final excerpt in activeCluster.excerpts.take(2))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          excerpt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: t.typography.sp(12.5, max: 17.2),
                            height: 1.45,
                            color: c.contentSecondary,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  _LunarPhaseStrip(
                    inkColor: c.contentPrimary,
                    mutedColor: c.contentSecondary,
                    monoStyle: t.typography.mono,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Every moment, a world.',
                    textAlign: TextAlign.center,
                    style: t.typography.resolvedBodyReading.copyWith(
                      fontSize: t.typography.sp(12.0, max: 16.6),
                      fontStyle: FontStyle.italic,
                      color: c.contentSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrbitalProjector(
    OxThemeTokens t,
    List<OxOrreryCluster> clusters,
    int selectedIdx,
  ) {
    final c = t.colors;
    return LayoutBuilder(
      key: const ValueKey<String>('orrery_projector'),
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final maxCount = clusters.fold<int>(
          1,
          (m, e) => e.count > m ? e.count : m,
        );

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: _onOrbitDragUpdate,
          onHorizontalDragEnd: _onOrbitDragEnd,
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[_orbitCtrl, _orbitNudgeCtrl]),
            builder: (context, _) {
              final phase =
                  _orbitCtrl.value * 2.0 * math.pi + _orbitNudgeCtrl.value;
              final positions = _computeSpherePositions(size, clusters, phase);
              final depths = _computeSphereDepths(clusters, phase);
              final drawOrder = List<int>.generate(clusters.length, (i) => i)
                ..sort((a, b) => positions[a].dy.compareTo(positions[b].dy));

              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _OrreryProjectorPainter(
                          inkColor: c.contentPrimary,
                          mutedColor: c.inkMuted,
                          borderColor: c.borderDefault,
                          positions: positions,
                          selectedIdx: selectedIdx,
                          phase: phase,
                          isDark: t.brightness == Brightness.dark,
                        ),
                      ),
                    ),
                  ),
                  for (final i in drawOrder)
                    _buildSphereHitNode(
                      t: t,
                      cluster: clusters[i],
                      center: positions[i],
                      radius: (15.0 + (clusters[i].count / maxCount) * 12.0) *
                          depths[i],
                      selected: i == selectedIdx,
                      onTap: () => _handleSelectCluster(i),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  static const List<double> _orbitRings = <double>[0.45, 0.75, 1.0];

  double _snappedOrbitFactor(double raw) {
    double best = _orbitRings.first;
    double bestDiff = (raw - best).abs();
    for (final ring in _orbitRings.skip(1)) {
      final d = (raw - ring).abs();
      if (d < bestDiff) {
        best = ring;
        bestDiff = d;
      }
    }
    return best;
  }

  List<double> _computeSphereDepths(
    List<OxOrreryCluster> clusters,
    double phase,
  ) {
    return List<double>.generate(clusters.length, (i) {
      final cl = clusters[i];
      final angle = cl.orbitAngle + phase * (0.28 + i * 0.05);
      final normalizedDepth = (math.sin(angle) + 1.0) * 0.5;
      return 0.84 + 0.30 * normalizedDepth;
    });
  }

  List<Offset> _computeSpherePositions(
    Size size,
    List<OxOrreryCluster> clusters,
    double phase,
  ) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.42;
    final rx = math.min(size.width * 0.43, 152.0);
    final ry = math.min(size.height * 0.34, 70.0);
    return List<Offset>.generate(clusters.length, (i) {
      final cl = clusters[i];
      final angle = cl.orbitAngle + phase * (0.28 + i * 0.05);
      final r = _snappedOrbitFactor(cl.orbitRadiusFraction);
      return Offset(
        cx + math.cos(angle) * rx * r,
        cy + math.sin(angle) * ry * r,
      );
    });
  }

  Widget _buildSphereHitNode({
    required OxThemeTokens t,
    required OxOrreryCluster cluster,
    required Offset center,
    required double radius,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final c = t.colors;
    final hitSize = math.max(44.0, radius * 2.0 + 14.0);
    return Positioned(
      left: center.dx - hitSize / 2,
      top: center.dy - hitSize / 2,
      width: hitSize,
      height: hitSize,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${cluster.label}，${cluster.count} 条记忆',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: CustomPaint(
              size: Size.square(radius * 2 + 8),
              painter: _LunarOrbPainter(
                inkColor: c.contentPrimary,
                surfaceColor: c.surface,
                selected: selected,
                spinAngle: cluster.orbitAngle,
                seed: cluster.id.hashCode,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoonInspector(OxThemeTokens t, OxOrreryCluster cluster) {
    final c = t.colors;
    return GestureDetector(
      key: const ValueKey<String>('orrery_moon_inspector'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _onMoonDragUpdate,
      onHorizontalDragEnd: _onMoonDragEnd,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            'DRAG TO TURN · 360°',
            style: t.typography.mono.copyWith(
              fontSize: t.typography.sp(10.5, max: 14.5),
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: c.contentPrimary.withValues(
                alpha: t.brightness == Brightness.dark ? 0.74 : 0.68,
              ),
            ),
          ),
          const SizedBox(height: 6),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _spinCtrl,
              builder: (context, _) {
                return CustomPaint(
                  size: const Size.square(138),
                  painter: _LunarOrbPainter(
                    inkColor: c.contentPrimary,
                    surfaceColor: c.surface,
                    selected: true,
                    spinAngle: _spinCtrl.value,
                    seed: cluster.id.hashCode,
                    detailed: true,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '左右轻拨旋转球面 · 再次点击顶部可切回星仪全览',
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(11.5, max: 15.9),
              color: c.contentSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrreryProjectorPainter extends CustomPainter {
  const _OrreryProjectorPainter({
    required this.inkColor,
    required this.mutedColor,
    required this.borderColor,
    required this.positions,
    required this.selectedIdx,
    required this.phase,
    required this.isDark,
  });

  final Color inkColor;
  final Color mutedColor;
  final Color borderColor;
  final List<Offset> positions;
  final int selectedIdx;
  final double phase;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final baseCenter = Offset(size.width * 0.5, size.height - 16);
    final nozzle = Offset(size.width * 0.5, size.height - 32);

    // 1. 无硬边体积上投光锥（自投影镜头圆心精确射出，在轨道顶沿前自然归零，杜绝顶边接缝）
    final lensCenter = Offset(nozzle.dx, nozzle.dy + 1.2);
    final conePath = Path()
      ..moveTo(lensCenter.dx - 4.0, lensCenter.dy)
      ..lineTo(size.width * 0.08, 0.0)
      ..lineTo(size.width * 0.92, 0.0)
      ..lineTo(lensCenter.dx + 4.0, lensCenter.dy)
      ..close();
    canvas.drawPath(
      conePath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            inkColor.withValues(alpha: isDark ? 0.22 : 0.14),
            inkColor.withValues(alpha: isDark ? 0.085 : 0.055),
            inkColor.withValues(alpha: 0.0),
            inkColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.38, 0.74, 1.0],
        ).createShader(
          Rect.fromLTWH(0, 0, size.width, lensCenter.dy),
        ),
    );

    // 2. 清晰同心椭圆轨道细线（展宽至卡片 86% 宽，增强天文仪纵深）
    final orbitCenter = Offset(size.width * 0.5, size.height * 0.42);
    for (final factor in const <double>[0.45, 0.75, 1.0]) {
      final rx = math.min(size.width * 0.43, 152.0) * factor;
      final ry = math.min(size.height * 0.34, 70.0) * factor;
      canvas.drawOval(
        Rect.fromCenter(center: orbitCenter, width: rx * 2, height: ry * 2),
        Paint()
          ..color = inkColor.withValues(alpha: factor == 1.0 ? 0.34 : 0.24)
          ..style = PaintingStyle.stroke
          ..strokeWidth = factor == 1.0 ? 1.15 : 0.95,
      );
    }

    // 3. 投影仪至每颗星球的精密细射线（统一线宽，当前聚焦射线适度提亮）
    final rayPaint = Paint()
      ..color = mutedColor.withValues(alpha: 0.42)
      ..strokeWidth = 0.95;
    for (var i = 0; i < positions.length; i++) {
      final p = positions[i];
      canvas.drawLine(
        nozzle,
        p,
        i == selectedIdx
            ? (Paint()
              ..color = inkColor.withValues(alpha: 0.62)
              ..strokeWidth = 1.15)
            : rayPaint,
      );
    }

    // 4. 接地阴影 + 底座精密微型天文投影仪雕版（1.3x 体量双层阶梯底座 + 光学腔 + 聚焦镜环 + 顶面棱光）
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(baseCenter.dx, baseCenter.dy + 8.5),
        width: 72,
        height: 10,
      ),
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            inkColor.withValues(alpha: 0.16),
            inkColor.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCenter(
            center: Offset(baseCenter.dx, baseCenter.dy + 8.5),
            width: 72,
            height: 10,
          ),
        ),
    );
    final mechFill = Paint()..color = inkColor.withValues(alpha: 0.09);
    final mechPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.80)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    // 光锥双边精密外沿线（精确收束于镜片上沿）
    final beamEdgePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.14)
      ..strokeWidth = 0.9;
    canvas.drawLine(
      Offset(nozzle.dx - 6.0, nozzle.dy + 1.0),
      Offset(size.width * 0.14, 14),
      beamEdgePaint,
    );
    canvas.drawLine(
      Offset(nozzle.dx + 6.0, nozzle.dy + 1.0),
      Offset(size.width * 0.86, 14),
      beamEdgePaint,
    );
    // 下层宽脚座
    final plinthRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(baseCenter.dx, baseCenter.dy + 3.5),
        width: 58,
        height: 6.5,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(plinthRect, mechFill);
    canvas.drawRRect(plinthRect, mechPaint);
    // 上层机身壳体
    final baseRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(baseCenter.dx, baseCenter.dy - 2.5),
        width: 44,
        height: 9.0,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(baseRect, Paint()..color = inkColor.withValues(alpha: 0.06));
    canvas.drawRRect(baseRect, mechPaint);
    // 机身分件线与顶面棱光
    canvas.drawLine(
      Offset(baseCenter.dx - 17, baseCenter.dy - 5.2),
      Offset(baseCenter.dx + 17, baseCenter.dy - 5.2),
      Paint()
        ..color = const Color(0xFFFFFFFF).withValues(alpha: isDark ? 0.28 : 0.65)
        ..strokeWidth = 0.9,
    );
    // 光学聚光锥筒 + 双层镜筒刻线
    final turretPath = Path()
      ..moveTo(baseCenter.dx - 12.0, baseCenter.dy - 7.0)
      ..lineTo(nozzle.dx - 6.4, nozzle.dy)
      ..lineTo(nozzle.dx + 6.4, nozzle.dy)
      ..lineTo(baseCenter.dx + 12.0, baseCenter.dy - 7.0)
      ..close();
    canvas.drawPath(turretPath, Paint()..color = inkColor.withValues(alpha: 0.08));
    canvas.drawPath(turretPath, mechPaint);
    canvas.drawLine(
      Offset(nozzle.dx - 8.4, nozzle.dy + 5.5),
      Offset(nozzle.dx + 8.4, nozzle.dy + 5.5),
      Paint()
        ..color = inkColor.withValues(alpha: 0.44)
        ..strokeWidth = 0.9,
    );
    // 聚焦镜片组
    canvas.drawCircle(
      Offset(nozzle.dx, nozzle.dy + 1.2),
      5.8,
      Paint()..color = inkColor.withValues(alpha: 0.14),
    );
    canvas.drawCircle(Offset(nozzle.dx, nozzle.dy + 1.2), 5.8, mechPaint);
    canvas.drawCircle(
      Offset(nozzle.dx, nozzle.dy + 1.2),
      2.3,
      Paint()..color = inkColor.withValues(alpha: 0.84),
    );
  }

  @override
  bool shouldRepaint(_OrreryProjectorPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.selectedIdx != selectedIdx ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.isDark != isDark;
}

class _LunarOrbPainter extends CustomPainter {
  const _LunarOrbPainter({
    required this.inkColor,
    required this.surfaceColor,
    required this.selected,
    required this.spinAngle,
    required this.seed,
    this.detailed = false,
  });

  final Color inkColor;
  final Color surfaceColor;
  final bool selected;
  final double spinAngle;
  final int seed;
  final bool detailed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide * 0.42;

    if (selected) {
      canvas.drawCircle(
        center,
        r + (detailed ? 9.0 : 4.5),
        Paint()
          ..color = inkColor.withValues(alpha: detailed ? 0.26 : 0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85,
      );
      if (detailed) {
        // 外圈天文分度刻度（每 15° 精细刻度）
        final tickPaint = Paint()
          ..color = inkColor.withValues(alpha: 0.32)
          ..strokeWidth = 0.8
          ..strokeCap = StrokeCap.round;
        for (var d = 0; d < 24; d++) {
          final a = d * math.pi / 12.0 + spinAngle * 0.15;
          final isMajor = d % 6 == 0;
          final r0 = r + 6.5;
          final r1 = r + (isMajor ? 12.0 : 9.2);
          canvas.drawLine(
            Offset(center.dx + math.cos(a) * r0, center.dy + math.sin(a) * r0),
            Offset(center.dx + math.cos(a) * r1, center.dy + math.sin(a) * r1),
            tickPaint,
          );
        }
      }
    }

    // 球体光影渐变（左上主光源，右下柔和阴面过渡）
    final orbRect = Rect.fromCircle(center: center, radius: r);
    final orbPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.36, -0.36),
        radius: 1.08,
        colors: <Color>[
          surfaceColor,
          Color.lerp(surfaceColor, inkColor, detailed ? 0.10 : 0.16)!,
          Color.lerp(surfaceColor, inkColor, detailed ? 0.28 : 0.38)!,
        ],
        stops: const <double>[0.0, 0.56, 1.0],
      ).createShader(orbRect);
    canvas.drawCircle(center, r, orbPaint);

    // 裁剪球体内部：绘制旋转经纬雕版线、真实陨石坑双边光影与天文月相明暗交界线
    canvas.save();
    canvas.clipPath(Path()..addOval(orbRect));

    if (detailed) {
      // 精细纬线（赤道与南北回归线）
      final gridPaint = Paint()
        ..color = inkColor.withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      for (final latFrac in const <double>[-0.48, 0.0, 0.48]) {
        final y = center.dy + r * latFrac;
        final halfW = math.sqrt(math.max(0.0, 1.0 - latFrac * latFrac)) * r;
        canvas.drawLine(
          Offset(center.dx - halfW, y),
          Offset(center.dx + halfW, y),
          gridPaint,
        );
      }
      // 随手指旋转的经线弧
      for (var m = 0; m < 4; m++) {
        final lon = spinAngle + m * (math.pi / 4.0);
        final rx = math.cos(lon) * r;
        canvas.drawOval(
          Rect.fromCenter(center: center, width: rx.abs() * 2, height: r * 2),
          gridPaint,
        );
      }
    }

    // 球面旋转月海与双边光影陨石坑（凹面阴影 + 亮侧细高光沿）
    final rng = math.Random(seed);
    final craterCount = detailed ? 14 : 7;
    for (var i = 0; i < craterCount; i++) {
      final lon = rng.nextDouble() * 2.0 * math.pi + spinAngle;
      final lat = (rng.nextDouble() - 0.5) * 1.25;
      final vis = math.cos(lon);
      if (vis < 0.08) continue;
      final rawDx = math.sin(lon) * math.cos(lat) * r * 0.72;
      final rawDy = math.sin(lat) * r * 0.68;
      final dist = math.sqrt(rawDx * rawDx + rawDy * rawDy);
      final maxCr = math.max(0.0, r * 0.88 - dist);
      final desiredCr = r *
          (detailed
              ? 0.055 + rng.nextDouble() * 0.105
              : 0.095 + rng.nextDouble() * 0.105);
      final cr = math.min(desiredCr, maxCr);
      if (cr < 1.1) continue;
      final visClamped = vis.clamp(0.0, 1.0);
      final crRect = Rect.fromCenter(
        center: Offset(center.dx + rawDx, center.dy + rawDy),
        width: cr * 2 * (0.45 + 0.55 * visClamped),
        height: cr * 2,
      );
      canvas.drawOval(
        crRect,
        Paint()..color = inkColor.withValues(alpha: visClamped * (detailed ? 0.16 : 0.15)),
      );
      if (detailed) {
        canvas.drawArc(
          crRect,
          math.pi * 0.75,
          math.pi * 0.85,
          false,
          Paint()
            ..color = inkColor.withValues(alpha: visClamped * 0.28)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85,
        );
        canvas.drawArc(
          crRect,
          -math.pi * 0.20,
          math.pi * 0.80,
          false,
          Paint()
            ..color = surfaceColor.withValues(alpha: visClamped * 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8,
        );
      }
    }

    if (detailed) {
      // 真实球面明暗交界线（柔和羽化曲面经线阴影，呈现真实立体受光球体而非硬边贴纸）
      final shadowPath = Path()
        ..arcTo(orbRect.inflate(4.0), -math.pi / 2, math.pi, false)
        ..quadraticBezierTo(
          center.dx + r * 0.58,
          center.dy,
          center.dx,
          center.dy - r - 4.0,
        )
        ..close();
      canvas.drawPath(
        shadowPath,
        Paint()
          ..color = inkColor.withValues(alpha: 0.24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.5),
      );
      canvas.drawPath(
        shadowPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: <Color>[
              inkColor.withValues(alpha: 0.0),
              inkColor.withValues(alpha: 0.14),
              inkColor.withValues(alpha: 0.34),
            ],
            stops: const <double>[0.18, 0.56, 1.0],
          ).createShader(orbRect),
      );
    }

    canvas.restore();

    // 精细外轮廓 + 亮侧边缘高光
    canvas.drawArc(
      orbRect.deflate(0.8),
      -math.pi * 0.92,
      math.pi * 0.65,
      false,
      Paint()
        ..color = surfaceColor.withValues(alpha: 0.58)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = inkColor.withValues(alpha: selected ? 0.52 : 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = detailed ? 1.05 : 0.85,
    );
  }

  @override
  bool shouldRepaint(_LunarOrbPainter oldDelegate) =>
      oldDelegate.spinAngle != spinAngle ||
      oldDelegate.selected != selected ||
      oldDelegate.inkColor != inkColor;
}

class _LunarPhaseStrip extends StatelessWidget {
  const _LunarPhaseStrip({
    required this.inkColor,
    required this.mutedColor,
    required this.monoStyle,
  });

  final Color inkColor;
  final Color mutedColor;
  final TextStyle monoStyle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        SizedBox(
          height: 16,
          width: double.infinity,
          child: CustomPaint(
            painter: _LunarPhasesPainter(
              inkColor: inkColor,
              mutedColor: mutedColor,
              surfaceColor: OxThemeScope.of(context).colors.surface,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Text(
              '30 DAYS AGO',
              style: monoStyle.copyWith(
                fontSize: 10.5,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w500,
                color: mutedColor,
              ),
            ),
            Expanded(
              child: Text(
                '最近三十晚 · 月相',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: mutedColor,
                ),
              ),
            ),
            Text(
              'TONIGHT',
              style: monoStyle.copyWith(
                fontSize: 10.5,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600,
                color: inkColor,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LunarPhasesPainter extends CustomPainter {
  const _LunarPhasesPainter({
    required this.inkColor,
    required this.mutedColor,
    required this.surfaceColor,
  });

  final Color inkColor;
  final Color mutedColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 13;
    // 13 阶等径宽距完整月相周期（左右两端严格对齐 30 DAYS AGO 与 TONIGHT 边缘）
    final r = math.min(5.2, (size.width / count) * 0.26);
    final edgeInset = r + 2.2;
    final usableW = math.max(1.0, size.width - edgeInset * 2);
    final step = usableW / (count - 1);
    final cy = size.height / 2;

    for (var i = 0; i < count; i++) {
      final cx = edgeInset + i * step;
      final t = i / (count - 1); // 0.0 -> 1.0
      final phase = 0.14 + t * 0.86;
      final center = Offset(cx, cy);
      final isTonight = i == count - 1;

      // 1. 轻盈暗面底盘（保留干净圆形边界而不堆成黑块）
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = inkColor.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );

      // 2. 精确明暗分界线（右侧半圆弧 + 中央椭圆分界弧）
      final litPath = Path();
      final rect = Rect.fromCircle(center: center, radius: r);
      litPath.arcTo(rect, -math.pi / 2, math.pi, false);
      final termFactor = (phase * 2.0 - 1.0).clamp(-1.0, 1.0);
      final termRx = termFactor.abs() * r;
      if (termRx < 0.25) {
        litPath.lineTo(cx, cy - r);
      } else {
        final termRect = Rect.fromCenter(
          center: center,
          width: termRx * 2,
          height: r * 2,
        );
        litPath.arcTo(
          termRect,
          math.pi / 2,
          termFactor > 0 ? math.pi : -math.pi,
          false,
        );
      }
      litPath.close();

      canvas.drawPath(
        litPath,
        Paint()
          ..color = inkColor.withValues(alpha: isTonight ? 0.90 : (0.56 + t * 0.24))
          ..style = PaintingStyle.fill,
      );

      // 3. 统一细轮廓环 + 今晚细聚焦环（保持圆盘本身等径）
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = inkColor.withValues(alpha: isTonight ? 0.94 : 0.62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isTonight ? 1.1 : 0.95,
      );
      if (isTonight) {
        canvas.drawCircle(
          center,
          r + 2.0,
          Paint()
            ..color = inkColor.withValues(alpha: 0.36)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.75,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LunarPhasesPainter oldDelegate) =>
      oldDelegate.inkColor != inkColor ||
      oldDelegate.mutedColor != mutedColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

/// 雕版星图里程碑时间线视图（左右交错星图连线 + 7s 缓速主星呼吸光芒）。
class OxConstellationTimelineView extends StatefulWidget {
  const OxConstellationTimelineView({
    super.key,
    required this.entries,
  });

  final List<OxConstellationEntry> entries;

  @override
  State<OxConstellationTimelineView> createState() =>
      _OxConstellationTimelineViewState();
}

class _OxConstellationTimelineViewState
    extends State<OxConstellationTimelineView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (OxMotionScope.of(context).physicsEnabled) {
        _shimmerCtrl.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    if (motion.physicsEnabled && !_shimmerCtrl.isAnimating) {
      _shimmerCtrl.repeat(reverse: true);
    } else if (!motion.physicsEnabled && _shimmerCtrl.isAnimating) {
      _shimmerCtrl.stop();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.borderDefault, width: 0.9),
        boxShadow: t.resolvedCardShadows,
      ),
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
                      'MILESTONE · CONSTELLATION',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(
                        fontSize: t.typography.sp(10.5, max: 14.5),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.3,
                        color: c.contentPrimary.withValues(
                          alpha: t.brightness == Brightness.dark ? 0.72 : 0.68,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '星图时间线',
                      style: t.typography.cardTitle.copyWith(
                        fontSize: t.typography.sp(17.5, max: 24.1),
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: c.borderDefault.withValues(alpha: 0.75),
                    width: 0.75,
                  ),
                ),
                child: Text(
                  '${widget.entries.length} 组星图',
                  maxLines: 1,
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(10.5, max: 14.5),
                    fontWeight: FontWeight.w600,
                    color: c.contentPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < widget.entries.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                height: 16,
                thickness: 0.8,
                color: c.borderDefault,
              ),
            _buildRow(t, widget.entries[i], leftText: i.isEven),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(
    OxThemeTokens t,
    OxConstellationEntry entry, {
    required bool leftText,
  }) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final compactMeta = entry.metaNote?.replaceFirst('ID ', '');
    final isExpired = entry.dateTag.contains('过期');
    final metaAccent = isExpired ? c.statusWarning : c.brandPrimary;
    final compactDateTag = isExpired
        ? entry.dateTag.replaceFirst(RegExp(r'\s*·\s*过期$'), '')
        : entry.dateTag;
    final cleanDesc = entry.description.replaceAll('相关度 ', '相关度\u00A0');
    final textCol = Expanded(
      flex: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 6.0,
                height: 6.0,
                decoration: BoxDecoration(
                  color: metaAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  compactMeta == null
                      ? '${entry.romanNumeral} · $compactDateTag'
                      : '${entry.romanNumeral} · $compactDateTag · $compactMeta',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(11.2, max: 15.5),
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: isExpired ? c.statusWarning : c.contentSecondary,
                  ),
                ),
              ),
              if (isExpired) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5.5,
                    vertical: 1.0,
                  ),
                  decoration: BoxDecoration(
                    color:
                        c.statusWarning.withValues(alpha: isDark ? 0.22 : 0.14),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: c.statusWarning.withValues(alpha: 0.45),
                      width: 0.75,
                    ),
                  ),
                  child: Text(
                    '已过期',
                    style: t.typography.label.copyWith(
                      fontSize: t.typography.sp(9.8, max: 13.5),
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? Color.lerp(
                              c.statusWarning,
                              const Color(0xFFFFFFFF),
                              0.18,
                            )!
                          : Color.lerp(
                              c.statusWarning,
                              const Color(0xFF000000),
                              0.30,
                            )!,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            entry.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.typography.cardTitle.copyWith(
              fontSize: t.typography.sp(15.5, max: 21.4),
              fontWeight: isExpired ? FontWeight.w500 : FontWeight.w600,
              color: isExpired
                  ? c.contentSecondary
                  : c.contentPrimary,
              decoration: isExpired ? TextDecoration.lineThrough : null,
              decorationColor: c.statusWarning.withValues(alpha: 0.60),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            cleanDesc,
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(13.0, max: 17.9),
              height: 1.48,
              color: c.contentSecondary,
            ),
          ),
        ],
      ),
    );

    final starChart = Expanded(
      flex: 9,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: SizedBox(
          height: 92,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _shimmerCtrl,
              builder: (context, _) {
                return CustomPaint(
                  painter: _ConstellationDiagramPainter(
                    seed: entry.seed,
                    roman: entry.romanNumeral,
                    inkColor: c.contentPrimary,
                    mutedColor: c.contentSecondary,
                    shimmer: _shimmerCtrl.value,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: leftText
          ? <Widget>[textCol, const SizedBox(width: 12), starChart]
          : <Widget>[starChart, const SizedBox(width: 12), textCol],
    );
  }
}

class _ConstellationDiagramPainter extends CustomPainter {
  const _ConstellationDiagramPainter({
    required this.seed,
    required this.roman,
    required this.inkColor,
    required this.mutedColor,
    required this.shimmer,
  });

  final int seed;
  final String roman;
  final Color inkColor;
  final Color mutedColor;
  final double shimmer;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed * 97 + 13);
    const starCount = 6;
    final pts = List<Offset>.generate(starCount, (i) {
      if (i == 2) {
        // 主星固定在黄金分割构图锚点（左上 1/3 偏中），四组星图语义一致
        return Offset(
          size.width * (0.42 + (rng.nextDouble() - 0.5) * 0.08),
          size.height * (0.44 + (rng.nextDouble() - 0.5) * 0.08),
        );
      }
      final frac = i / (starCount - 1);
      final x = size.width * (0.14 + frac * 0.72 + (rng.nextDouble() - 0.5) * 0.07);
      final y = size.height * (0.22 + rng.nextDouble() * 0.56);
      return Offset(x.clamp(12, size.width - 12), y.clamp(14, size.height - 14));
    });

    // 渐隐收尾星轨弧线（两端自然消融，永不硬裁切）
    final arcCenter = Offset(size.width * 0.50, size.height * 0.50);
    final arcR = math.min(size.width * 0.36, size.height * 0.38);
    final arcRect = Rect.fromCircle(center: arcCenter, radius: arcR);
    canvas.drawArc(
      arcRect,
      -math.pi * 0.80,
      math.pi * 1.15,
      false,
      Paint()
        ..shader = SweepGradient(
          startAngle: -math.pi * 0.80,
          endAngle: math.pi * 0.35,
          colors: <Color>[
            mutedColor.withValues(alpha: 0.0),
            mutedColor.withValues(alpha: 0.24),
            mutedColor.withValues(alpha: 0.24),
            mutedColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.22, 0.78, 1.0],
        ).createShader(arcRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..strokeCap = StrokeCap.round,
    );

    // 统一克制线宽的雕版星座连线（高对比雕版墨线，在 420dpi 实机上清晰锐利）
    final mainLinePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.76)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    final subLinePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.54)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < pts.length - 1; i++) {
      canvas.drawLine(
        pts[i],
        pts[i + 1],
        (i == 1 || i == 2) ? mainLinePaint : subLinePaint,
      );
    }
    if (pts.length >= 4) {
      canvas.drawLine(pts[1], pts[3], subLinePaint);
    }

    // 多层柔和径向星冕光晕 + 实心主星核（避免生硬装饰同心圆环）
    final primary = pts[2];
    const coronaRadius = 24.0;
    canvas.drawCircle(
      primary,
      coronaRadius,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            inkColor.withValues(alpha: 0.24 + shimmer * 0.06),
            inkColor.withValues(alpha: 0.10 + shimmer * 0.03),
            inkColor.withValues(alpha: 0.03),
            inkColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.36, 0.70, 1.0],
        ).createShader(Rect.fromCircle(center: primary, radius: coronaRadius)),
    );
    canvas.drawCircle(
      primary,
      2.6,
      Paint()..color = inkColor.withValues(alpha: 0.92),
    );

    // 精致 6 向铜版星芒（与连线统一 1.15px 线宽、圆头收口，杜绝毛糙）
    final angleRad = (shimmer * 2.0 - 1.0) * (8.0 * math.pi / 180.0);
    canvas.save();
    canvas.translate(primary.dx, primary.dy);
    canvas.rotate(angleRad);
    final rayPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.78 + shimmer * 0.10)
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 3; k++) {
      final a = k * math.pi / 3.0;
      final len = k == 0 ? 9.5 : 7.5;
      canvas.drawLine(
        Offset(-math.cos(a) * len, -math.sin(a) * len),
        Offset(math.cos(a) * len, math.sin(a) * len),
        rayPaint,
      );
    }
    canvas.restore();

    // 三级星等节点（主星 4.0dp + 辅主星 3.0dp + 微星 2.2dp，带内高光核）
    for (var i = 0; i < pts.length; i++) {
      final isMain = i == 2;
      final isSecondary = i == 1 || i == 3;
      final r = isMain ? 4.0 : (isSecondary ? 3.0 : 2.2);
      canvas.drawCircle(
        pts[i],
        r,
        Paint()..color = inkColor.withValues(alpha: isMain ? 0.96 : (isSecondary ? 0.84 : 0.68)),
      );
      if (isMain || isSecondary) {
        canvas.drawCircle(
          pts[i],
          isMain ? 1.2 : 0.8,
          Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.80),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ConstellationDiagramPainter oldDelegate) =>
      oldDelegate.shimmer != shimmer ||
      oldDelegate.seed != seed ||
      oldDelegate.inkColor != inkColor;
}
