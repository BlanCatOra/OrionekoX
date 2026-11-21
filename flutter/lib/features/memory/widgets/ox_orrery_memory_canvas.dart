import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
    _spinCtrl.dispose();
    super.dispose();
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
                              'KEPT IN MIND',
                              style: t.typography.mono.copyWith(
                                fontSize: 10.0,
                                letterSpacing: 1.8,
                                fontWeight: FontWeight.w500,
                                color: c.contentSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            OxRollingCounter(
                              value: widget.totalCount,
                              style: t.typography.display.copyWith(
                                fontSize: 38.0,
                                height: 1.05,
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.sinceLabel,
                              style: t.typography.mono.copyWith(
                                fontSize: 10.0,
                                letterSpacing: 1.1,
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
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: c.borderStrong.withValues(alpha: 0.45),
                              width: 0.9,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                _inspectingMoon
                                    ? Icons.track_changes_outlined
                                    : Icons.public_outlined,
                                size: 13.5,
                                color: c.contentPrimary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _inspectingMoon ? '返回星仪' : '月球检视',
                                style: t.typography.label.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.contentPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 236,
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
                              fontSize: 10.0,
                              letterSpacing: 1.2,
                              color: c.contentSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          activeCluster.count == 1
                              ? '1 MEMORY'
                              : '${activeCluster.count} MEMORIES',
                          maxLines: 1,
                          style: t.typography.mono.copyWith(
                            fontSize: 10.0,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 1.1,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activeCluster.label,
                      style: t.typography.sectionTitle.copyWith(
                        fontSize: 18.0,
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
                            fontSize: 12.5,
                            height: 1.45,
                            color: c.contentSecondary,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  _LunarPhaseStrip(
                    inkColor: c.contentPrimary,
                    mutedColor: c.inkMuted,
                    monoStyle: t.typography.mono,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Every moment, a world.',
                    textAlign: TextAlign.center,
                    style: t.typography.resolvedBodyReading.copyWith(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: c.inkMuted,
                      height: 1.3,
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

        return AnimatedBuilder(
          animation: _orbitCtrl,
          builder: (context, _) {
            final phase = _orbitCtrl.value * 2.0 * math.pi;
            final positions = _computeSpherePositions(size, clusters, phase);

            return Stack(
              children: <Widget>[
                Positioned.fill(
                  child: CustomPaint(
                    painter: _OrreryProjectorPainter(
                      inkColor: c.contentPrimary,
                      mutedColor: c.inkMuted,
                      borderColor: c.borderDefault,
                      positions: positions,
                      selectedIdx: selectedIdx,
                      phase: phase,
                    ),
                  ),
                ),
                for (var i = 0; i < clusters.length; i++)
                  _buildSphereHitNode(
                    t: t,
                    cluster: clusters[i],
                    center: positions[i],
                    radius:
                        15.0 + (clusters[i].count / maxCount) * 14.0,
                    selected: i == selectedIdx,
                    onTap: () => _handleSelectCluster(i),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  List<Offset> _computeSpherePositions(
    Size size,
    List<OxOrreryCluster> clusters,
    double phase,
  ) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.43;
    final rx = math.min(size.width * 0.43, 152.0);
    final ry = math.min(size.height * 0.35, 76.0);
    return List<Offset>.generate(clusters.length, (i) {
      final cl = clusters[i];
      final angle = cl.orbitAngle + phase * (0.28 + i * 0.05);
      final r = cl.orbitRadiusFraction;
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
            'DRAG TO TURN · ${cluster.code}',
            style: t.typography.mono.copyWith(
              fontSize: 9.5,
              letterSpacing: 1.6,
              color: c.inkMuted,
            ),
          ),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _spinCtrl,
            builder: (context, _) {
              return CustomPaint(
                size: const Size.square(156),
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
          const SizedBox(height: 10),
          Text(
            '左右轻拨旋转球面 · 再次点击顶部可切回星仪全览',
            style: t.typography.bodyMuted.copyWith(
              fontSize: 11.5,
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
  });

  final Color inkColor;
  final Color mutedColor;
  final Color borderColor;
  final List<Offset> positions;
  final int selectedIdx;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final baseCenter = Offset(size.width * 0.5, size.height - 16);
    final nozzle = Offset(size.width * 0.5, size.height - 32);

    // 1. 柔和上投光锥
    final conePath = Path()
      ..moveTo(nozzle.dx - 4, nozzle.dy)
      ..lineTo(size.width * 0.14, 16)
      ..lineTo(size.width * 0.86, 16)
      ..lineTo(nozzle.dx + 4, nozzle.dy)
      ..close();
    canvas.drawPath(
      conePath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            inkColor.withValues(alpha: 0.08),
            inkColor.withValues(alpha: 0.025),
            inkColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Offset.zero & size),
    );

    // 2. 同心椭圆轨道细线（展宽至卡片 86% 宽，增强天文仪纵深）
    final orbitCenter = Offset(size.width * 0.5, size.height * 0.43);
    final orbitPaint = Paint()
      ..color = borderColor.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    for (final factor in const <double>[0.45, 0.75, 1.0]) {
      final rx = math.min(size.width * 0.43, 152.0) * factor;
      final ry = math.min(size.height * 0.35, 76.0) * factor;
      canvas.drawOval(
        Rect.fromCenter(center: orbitCenter, width: rx * 2, height: ry * 2),
        orbitPaint,
      );
    }

    // 3. 投影仪至每颗星球的精密细射线
    final rayPaint = Paint()
      ..color = mutedColor.withValues(alpha: 0.34)
      ..strokeWidth = 0.9;
    for (var i = 0; i < positions.length; i++) {
      final p = positions[i];
      canvas.drawLine(
        nozzle,
        p,
        i == selectedIdx
            ? (Paint()
              ..color = inkColor.withValues(alpha: 0.52)
              ..strokeWidth = 1.15)
            : rayPaint,
      );
    }

    // 4. 底座精密微型天文投影仪雕版（底盘 + 光学腔 + 聚焦镜片）
    final mechFill = Paint()..color = inkColor.withValues(alpha: 0.08);
    final mechPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.74)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    final baseRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: baseCenter, width: 34, height: 9),
      const Radius.circular(3),
    );
    canvas.drawRRect(baseRect, mechFill);
    canvas.drawRRect(baseRect, mechPaint);
    canvas.drawLine(
      Offset(baseCenter.dx - 8, baseCenter.dy - 4.5),
      Offset(nozzle.dx - 4, nozzle.dy),
      mechPaint,
    );
    canvas.drawLine(
      Offset(baseCenter.dx + 8, baseCenter.dy - 4.5),
      Offset(nozzle.dx + 4, nozzle.dy),
      mechPaint,
    );
    canvas.drawCircle(
      Offset(nozzle.dx, nozzle.dy + 2.5),
      4.2,
      Paint()..color = inkColor.withValues(alpha: 0.16),
    );
    canvas.drawCircle(Offset(nozzle.dx, nozzle.dy + 2.5), 4.2, mechPaint);
    canvas.drawCircle(
      Offset(nozzle.dx, nozzle.dy + 2.5),
      1.6,
      Paint()..color = inkColor.withValues(alpha: 0.65),
    );
  }

  @override
  bool shouldRepaint(_OrreryProjectorPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.selectedIdx != selectedIdx ||
      oldDelegate.inkColor != inkColor;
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
        r + 4.5,
        Paint()
          ..color = inkColor.withValues(alpha: 0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85,
      );
    }

    // 球体光影渐变
    final orbPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.34),
        radius: 1.05,
        colors: <Color>[
          surfaceColor,
          Color.lerp(surfaceColor, inkColor, detailed ? 0.14 : 0.18)!,
          Color.lerp(surfaceColor, inkColor, detailed ? 0.34 : 0.40)!,
        ],
        stops: const <double>[0.0, 0.58, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, orbPaint);

    // 球面旋转月海与微陨石坑纹理（全部星球共享统一材质语言，按半径比例自适应细节密度）
    final rng = math.Random(seed);
    final craterCount = detailed ? 14 : 7;
    for (var i = 0; i < craterCount; i++) {
      final lon = rng.nextDouble() * 2.0 * math.pi + spinAngle;
      final lat = (rng.nextDouble() - 0.5) * 1.25;
      final vis = math.cos(lon);
      if (vis < 0.08) continue;
      final rawDx = math.sin(lon) * math.cos(lat) * r * 0.70;
      final rawDy = math.sin(lat) * r * 0.66;
      final dist = math.sqrt(rawDx * rawDx + rawDy * rawDy);
      final maxCr = math.max(0.0, r * 0.88 - dist);
      final desiredCr = r *
          (detailed
              ? 0.06 + rng.nextDouble() * 0.11
              : 0.10 + rng.nextDouble() * 0.11);
      final cr = math.min(desiredCr, maxCr);
      if (cr < 1.1) continue;
      final alpha = (vis.clamp(0.0, 1.0) * (detailed ? 0.19 : 0.17));
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(center.dx + rawDx, center.dy + rawDy),
          width: cr * 2 * (0.45 + 0.55 * vis.clamp(0.0, 1.0)),
          height: cr * 2,
        ),
        Paint()..color = inkColor.withValues(alpha: alpha),
      );
    }

    // 精细外轮廓
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = inkColor.withValues(alpha: selected ? 0.42 : 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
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
          height: 14,
          width: double.infinity,
          child: CustomPaint(
            painter: _LunarPhasesPainter(
              inkColor: inkColor,
              mutedColor: mutedColor,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: <Widget>[
            Text(
              '30 DAYS AGO',
              style: monoStyle.copyWith(
                fontSize: 9.0,
                letterSpacing: 0.8,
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
                  fontSize: 9.5,
                  color: mutedColor,
                ),
              ),
            ),
            Text(
              'TONIGHT',
              style: monoStyle.copyWith(
                fontSize: 9.0,
                letterSpacing: 0.8,
                color: mutedColor,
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
  });

  final Color inkColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 18;
    final step = size.width / count;
    final r = math.min(4.8, step * 0.34);
    final cy = size.height / 2;

    // 单调递增盈亏月相序列：左侧 30 天前为细弦月，向右逐步盈满至今晚满月
    for (var i = 0; i < count; i++) {
      final cx = (i + 0.5) * step;
      final t = i / (count - 1); // 0.0 -> 1.0
      final center = Offset(cx, cy);
      final isTonight = i == count - 1;

      // 盈满圆盘底色（随时间向今晚单调递增可读度，无中段断裂）
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = inkColor.withValues(alpha: 0.14 + t * 0.70)
          ..style = PaintingStyle.fill,
      );

      // 亮面弦弧装饰（前 75% 绘制渐缩暗侧，体现真实盈亏几何）
      if (t < 0.85) {
        final shadowSpan = (1.0 - t / 0.85) * r * 1.45;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx - r * 0.28, cy),
            width: shadowSpan,
            height: r * 1.85,
          ),
          Paint()
            ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.42 * (1.0 - t))
            ..style = PaintingStyle.fill,
        );
      }

      // 清晰外环轮廓与今晚强调光环
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = inkColor.withValues(alpha: isTonight ? 0.92 : 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isTonight ? 1.1 : 0.75,
      );
      if (isTonight) {
        canvas.drawCircle(
          center,
          r + 2.4,
          Paint()
            ..color = inkColor.withValues(alpha: 0.28)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LunarPhasesPainter oldDelegate) =>
      oldDelegate.inkColor != inkColor || oldDelegate.mutedColor != mutedColor;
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
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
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
            children: <Widget>[
              Expanded(
                child: Text(
                  'MILESTONE · CONSTELLATION',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.mono.copyWith(
                    fontSize: 10.0,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.4,
                    color: c.contentSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${widget.entries.length} 组星图',
                maxLines: 1,
                style: t.typography.mono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: c.contentSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < widget.entries.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                height: 22,
                thickness: 0.8,
                color: c.borderDefault,
              ),
            _buildRow(t, widget.entries[i], leftText: i.isEven),
          ],
          const SizedBox(height: 12),
          Text(
            'Day by day, we became a river.',
            textAlign: TextAlign.center,
            style: t.typography.resolvedBodyReading.copyWith(
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
              color: c.contentSecondary,
            ),
          ),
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
    final textCol = Expanded(
      flex: 11,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${entry.romanNumeral} · ${entry.dateTag}',
            style: t.typography.mono.copyWith(
              fontSize: 10.0,
              fontWeight: FontWeight.w500,
              letterSpacing: 1.1,
              color: c.contentSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            entry.title,
            style: t.typography.cardTitle.copyWith(
              fontSize: 15.0,
              fontWeight: FontWeight.w600,
              color: c.contentPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            entry.description,
            style: t.typography.bodyMuted.copyWith(
              fontSize: 12.5,
              height: 1.5,
              color: c.contentSecondary,
            ),
          ),
          if (entry.metaNote != null) ...<Widget>[
            const SizedBox(height: 5),
            Text(
              entry.metaNote!,
              style: t.typography.mono.copyWith(
                fontSize: 10.0,
                color: c.contentSecondary,
              ),
            ),
          ],
        ],
      ),
    );

    final starChart = Expanded(
      flex: 9,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: SizedBox(
          height: 92,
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
      final frac = i / (starCount - 1);
      final x = size.width * (0.16 + frac * 0.68 + (rng.nextDouble() - 0.5) * 0.08);
      final y = size.height * (0.24 + rng.nextDouble() * 0.52);
      return Offset(x.clamp(14, size.width - 14), y.clamp(16, size.height - 16));
    });

    // 背景细星轨弧线（完整留白内缩，不贴边）
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(size.width * 0.50, size.height * 0.52),
        radius: size.shortestSide * 0.39,
      ),
      -math.pi * 0.85,
      math.pi * 1.15,
      false,
      Paint()
        ..color = mutedColor.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // 清晰雕版星座连线
    final linePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.42)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < pts.length - 1; i++) {
      canvas.drawLine(pts[i], pts[i + 1], linePaint);
    }
    if (pts.length >= 4) {
      canvas.drawLine(pts[1], pts[3], linePaint);
    }

    // 主星（第 2 颗）两层径向呼吸光晕 + 缓慢 ±12° 往复雕版星芒
    final primary = pts[2];
    canvas.drawCircle(
      primary,
      14.5 + shimmer * 3.0,
      Paint()..color = inkColor.withValues(alpha: 0.08 + shimmer * 0.05),
    );
    canvas.drawCircle(
      primary,
      7.5 + shimmer * 1.5,
      Paint()..color = inkColor.withValues(alpha: 0.14 + shimmer * 0.08),
    );
    final angleRad = (shimmer * 2.0 - 1.0) * (12.0 * math.pi / 180.0);
    canvas.save();
    canvas.translate(primary.dx, primary.dy);
    canvas.rotate(angleRad);
    final rayPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.56 + shimmer * 0.24)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-10, 0), const Offset(10, 0), rayPaint);
    canvas.drawLine(const Offset(0, -10), const Offset(0, 10), rayPaint);
    canvas.drawLine(const Offset(-5.5, -5.5), const Offset(5.5, 5.5), rayPaint);
    canvas.drawLine(const Offset(-5.5, 5.5), const Offset(5.5, -5.5), rayPaint);
    canvas.restore();

    // 各节点星点（主星 3.4dp、辅星 2.2dp）
    for (var i = 0; i < pts.length; i++) {
      final isMain = i == 2;
      canvas.drawCircle(
        pts[i],
        isMain ? 3.4 : 2.2,
        Paint()..color = inkColor.withValues(alpha: isMain ? 0.92 : 0.68),
      );
    }
  }

  @override
  bool shouldRepaint(_ConstellationDiagramPainter oldDelegate) =>
      oldDelegate.shimmer != shimmer ||
      oldDelegate.seed != seed ||
      oldDelegate.inkColor != inkColor;
}
