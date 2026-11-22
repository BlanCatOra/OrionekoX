import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 磁带归档音轨条目（映射真实会话元数据）。
@immutable
class OxCassetteTrack {
  const OxCassetteTrack({
    required this.id,
    required this.title,
    required this.agent,
    required this.timestamp,
  });

  final String id;
  final String title;
  final String agent;
  final String timestamp;
}

/// 复古双卷盘磁带会话归档视图（Side A 近期对话 / Side B 早期归档）。
///
/// 切换 A/B 面或点选音轨时，双齿轮卷盘按真实弹簧曲线顺滑旋转，
/// 兼顾编辑级平面美学与真实会话点击直达体验。
class OxCassetteArchiveDeck extends StatefulWidget {
  const OxCassetteArchiveDeck({
    super.key,
    required this.tracks,
    this.onOpenTrack,
  });

  final List<OxCassetteTrack> tracks;
  final ValueChanged<String>? onOpenTrack;

  @override
  State<OxCassetteArchiveDeck> createState() => _OxCassetteArchiveDeckState();
}

class _OxCassetteArchiveDeckState extends State<OxCassetteArchiveDeck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  bool _sideB = false;
  int _activeTrackIdx = 0;
  double _tapePosition = 0.24;
  bool _scrubbing = false;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  void _spinReels({double deltaRadians = math.pi * 1.5}) {
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    if (!motion.physicsEnabled) {
      _spinCtrl.value += deltaRadians * 0.25;
      return;
    }
    _spinCtrl.animateTo(
      _spinCtrl.value + deltaRadians,
      duration: motion.scale(const Duration(milliseconds: 720)),
      curve: Curves.easeOutCubic,
    );
  }

  void _toggleSide(bool toSideB) {
    if (_sideB == toSideB) return;
    setState(() {
      _sideB = toSideB;
      _activeTrackIdx = 0;
      _tapePosition = toSideB ? 0.64 : 0.24;
    });
    _spinReels(deltaRadians: toSideB ? math.pi * 1.8 : -math.pi * 1.8);
  }

  void _onCassetteDragStart(DragStartDetails _) {
    _spinCtrl.stop();
    setState(() => _scrubbing = true);
  }

  void _onCassetteDragUpdate(
    DragUpdateDetails details,
    int trackCount,
  ) {
    final dx = details.delta.dx;
    final nextPos = (_tapePosition + dx / 220.0).clamp(0.06, 0.94);
    final nextIdx = trackCount <= 1
        ? 0
        : (nextPos * trackCount).floor().clamp(0, trackCount - 1);
    final changedTrack = nextIdx != _activeTrackIdx;
    _spinCtrl.value += dx * 0.032;
    setState(() {
      _tapePosition = nextPos;
      _activeTrackIdx = nextIdx;
    });
    if (changedTrack) {
      final motion = OxMotionScope.of(context);
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    }
  }

  void _onCassetteDragEnd(DragEndDetails details) {
    setState(() => _scrubbing = false);
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return;
    final velocity = ((details.primaryVelocity ?? 0.0) * 0.012).clamp(-18.0, 18.0);
    if (velocity.abs() > 0.35) {
      _spinCtrl.animateWith(
        FrictionSimulation(0.22, _spinCtrl.value, velocity),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final motion = OxMotionScope.of(context);

    final all = widget.tracks;
    final split = (all.length / 2).ceil();
    final sideATracks = all.take(math.max(1, split)).toList();
    final sideBTracks = all.length > 1
        ? all.skip(split).toList()
        : const <OxCassetteTrack>[];
    final currentTracks = _sideB ? sideBTracks : sideATracks;
    final safeIdx = currentTracks.isEmpty
        ? 0
        : _activeTrackIdx.clamp(0, currentTracks.length - 1);
    final spoolRatio = _tapePosition.clamp(0.06, 0.94);
    final counterDigits = (spoolRatio * 600).round().clamp(0, 600).toString().padLeft(3, '0');

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: c.borderStrong.withValues(alpha: isDark ? 0.35 : 0.26),
          width: 1.0,
        ),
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
                density: 140,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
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
                              _sideB
                                  ? 'AUDIO ARCHIVE · EARLIER'
                                  : 'AUDIO ARCHIVE · RECENT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(10.5, max: 14.5),
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.1,
                                color: c.contentSecondary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '磁带会话归档 · C-60',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.cardTitle.copyWith(
                                fontSize: t.typography.sp(15.0, max: 20.7),
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 118,
                          maxWidth: 146,
                        ),
                        child: OxGlassSegmentedTrack<bool>(
                          options: const <OxGlassSegmentOption<bool>>[
                            OxGlassSegmentOption<bool>(
                              value: false,
                              label: 'A 面',
                            ),
                            OxGlassSegmentOption<bool>(
                              value: true,
                              label: 'B 面',
                            ),
                          ],
                          selectedValue: _sideB,
                          onChanged: _toggleSide,
                          trackTint: c.surfaceMuted,
                          trackFallbackColor: c.surfaceMuted,
                          trackBorderColor:
                              c.borderStrong.withValues(alpha: 0.35),
                          activePillColor: c.contentPrimary,
                          activeTextColor: isDark ? c.canvas : c.surface,
                          inactiveTextColor: c.contentSecondary,
                          blurTier: t.id == 'obsidian_glass'
                              ? OxGlassBlurTier.staticBlur
                              : OxGlassBlurTier.none,
                          height: 32,
                          outerRadius: 999,
                          inset: 2.5,
                          reduceMotion: !motion.physicsEnabled,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 磁带本体视窗与双齿轮卷盘（支持左右滑动走带，带量与齿轮物理联动）
                  Semantics(
                    label: '磁带走带视窗，当前计数 $counterDigits，左右滑动切换归档音轨',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: _onCassetteDragStart,
                      onHorizontalDragUpdate: (d) =>
                          _onCassetteDragUpdate(d, currentTracks.length),
                      onHorizontalDragEnd: _onCassetteDragEnd,
                      child: AnimatedContainer(
                        duration: motion.microDuration,
                        height: 124,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _scrubbing
                                ? c.brandPrimary.withValues(alpha: 0.62)
                                : c.borderDefault,
                            width: _scrubbing ? 1.15 : 0.9,
                          ),
                        ),
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _spinCtrl,
                            builder: (context, _) {
                              return CustomPaint(
                                painter: _CassetteDeckPainter(
                                  spinRadians: _spinCtrl.value,
                                  spoolRatio: spoolRatio,
                                  sideLabel: _sideB ? 'B' : 'A',
                                  counterDigits: counterDigits,
                                  scrubbing: _scrubbing,
                                  inkColor: c.contentPrimary,
                                  mutedColor: c.contentSecondary,
                                  surfaceColor: c.surface,
                                  accentColor: c.brandPrimary,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  OxLuminousDivider(
                    color: c.borderDefault,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  if (currentTracks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        _sideB ? 'B 面暂无更早归档会话' : '当前暂无已录制会话',
                        textAlign: TextAlign.center,
                        style: t.typography.bodyMuted.copyWith(
                          fontSize: t.typography.sp(13.0, max: 17.9),
                          color: c.contentSecondary,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < currentTracks.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(height: 1, color: c.borderSubtle),
                      OxPressScale(
                        pressedScale: 0.99,
                        onTap: () {
                          final targetPos = currentTracks.length <= 1
                              ? 0.30
                              : (0.18 +
                                      (i / (currentTracks.length - 1)) * 0.64)
                                  .clamp(0.14, 0.86);
                          final direction = targetPos >= _tapePosition ? 1.0 : -1.0;
                          setState(() {
                            _activeTrackIdx = i;
                            _tapePosition = targetPos;
                          });
                          _spinReels(deltaRadians: direction * math.pi * 1.45);
                          widget.onOpenTrack?.call(currentTracks[i].id);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 9,
                          ),
                          child: Row(
                            children: <Widget>[
                              Text(
                                (i + 1).toString().padLeft(2, '0'),
                                style: t.typography.mono.copyWith(
                                  fontSize: t.typography.sp(11.5, max: 15.9),
                                  fontWeight: FontWeight.w600,
                                  color: i == safeIdx
                                      ? c.brandPrimary
                                      : c.contentSecondary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      currentTracks[i].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.body.copyWith(
                                        fontSize: t.typography.sp(13.5, max: 18.6),
                                        fontWeight: i == safeIdx
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: c.contentPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${currentTracks[i].agent} · ${currentTracks[i].timestamp}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.bodyMuted.copyWith(
                                        fontSize: t.typography.sp(11.5, max: 15.9),
                                        color: c.contentSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 17,
                                color: c.contentSecondary,
                              ),
                            ],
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
}

class _CassetteDeckPainter extends CustomPainter {
  const _CassetteDeckPainter({
    required this.spinRadians,
    required this.spoolRatio,
    required this.sideLabel,
    required this.counterDigits,
    required this.scrubbing,
    required this.inkColor,
    required this.mutedColor,
    required this.surfaceColor,
    required this.accentColor,
  });

  final double spinRadians;
  final double spoolRatio;
  final String sideLabel;
  final String counterDigits;
  final bool scrubbing;
  final Color inkColor;
  final Color mutedColor;
  final Color surfaceColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final leftCenter = Offset(size.width * 0.27, size.height * 0.48);
    final rightCenter = Offset(size.width * 0.73, size.height * 0.48);
    final hubR = math.min(18.0, size.height * 0.205);

    // 磁带中心透明窗框（双级轮廓线宽 + 微染玻璃内腔，呈现精工实体层次）
    final winRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.48),
        width: size.width * 0.76,
        height: size.height * 0.68,
      ),
      const Radius.circular(10),
    );
    final isDarkCard = surfaceColor.computeLuminance() < 0.25;
    canvas.drawRRect(winRect, Paint()..color = surfaceColor);
    canvas.drawRRect(
      winRect,
      Paint()..color = inkColor.withValues(alpha: isDarkCard ? 0.06 : 0.035),
    );
    canvas.drawRRect(
      winRect,
      Paint()
        ..color = inkColor.withValues(alpha: isDarkCard ? 0.64 : 0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45,
    );

    // 非对称物理带量缠绕（左供带盘与右收带盘按 spoolRatio 守恒互补，双盘同心带纹动态显隐）
    final outerGuideR = hubR + 15.0;
    final leftTapeR = hubR + 3.0 + (1.0 - spoolRatio) * 11.5;
    final rightTapeR = hubR + 3.0 + spoolRatio * 11.5;
    final guideRingPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    canvas.drawCircle(leftCenter, outerGuideR, guideRingPaint);
    canvas.drawCircle(rightCenter, outerGuideR, guideRingPaint);

    final tapeFillPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.20)
      ..style = PaintingStyle.fill;
    final tapeEdgePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.68)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final windGroovePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;

    void drawTapePack(Offset center, double tapeR) {
      canvas.drawCircle(center, tapeR, tapeFillPaint);
      canvas.drawCircle(center, tapeR, tapeEdgePaint);
      final thickness = tapeR - hubR;
      if (thickness > 5.2) {
        canvas.drawCircle(center, hubR + thickness * 0.42, windGroovePaint);
      }
      if (thickness > 8.2) {
        canvas.drawCircle(center, hubR + thickness * 0.74, windGroovePaint);
      }
    }

    drawTapePack(leftCenter, leftTapeR);
    drawTapePack(rightCenter, rightTapeR);

    // 精确外公切线磁带路径（严格止于左右带盘外圆切点，绝不穿入圆内）
    final dist = math.max(1.0, rightCenter.dx - leftCenter.dx);
    final sinPhi = ((leftTapeR - rightTapeR) / dist).clamp(-0.92, 0.92);
    final cosPhi = math.sqrt(math.max(0.0, 1.0 - sinPhi * sinPhi));
    final tapePathPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.78)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    // 上外公切线
    canvas.drawLine(
      Offset(
        leftCenter.dx + leftTapeR * sinPhi,
        leftCenter.dy - leftTapeR * cosPhi,
      ),
      Offset(
        rightCenter.dx + rightTapeR * sinPhi,
        rightCenter.dy - rightTapeR * cosPhi,
      ),
      tapePathPaint,
    );
    // 下外公切线
    canvas.drawLine(
      Offset(
        leftCenter.dx + leftTapeR * sinPhi,
        leftCenter.dy + leftTapeR * cosPhi,
      ),
      Offset(
        rightCenter.dx + rightTapeR * sinPhi,
        rightCenter.dy + rightTapeR * cosPhi,
      ),
      tapePathPaint,
    );

    // 绘制左右双齿轮卷盘（按带盘半径反比分配角速度，符合恒定线速度走带物理）
    final rightSpeedFactor = (leftTapeR / math.max(1.0, rightTapeR)).clamp(0.68, 1.48);
    _drawReel(canvas, leftCenter, hubR, spinRadians);
    _drawReel(canvas, rightCenter, hubR, spinRadians * rightSpeedFactor);

    // 中央磁带规格刻印 + 实时机械三位数走带计数器窗
    final specTp = TextPainter(
      text: TextSpan(
        text: 'C-60 · $sideLabel',
        style: TextStyle(
          fontSize: 9.2,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
          color: mutedColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    specTp.paint(
      canvas,
      Offset(size.width * 0.5 - specTp.width / 2, size.height * 0.34 - specTp.height / 2),
    );
    specTp.dispose();

    final counterBox = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.56),
        width: 44,
        height: 19,
      ),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      counterBox,
      Paint()..color = inkColor.withValues(alpha: isDarkCard ? 0.14 : 0.08),
    );
    canvas.drawRRect(
      counterBox,
      Paint()
        ..color = (scrubbing ? accentColor : inkColor)
            .withValues(alpha: scrubbing ? 0.72 : 0.34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
    final counterTp = TextPainter(
      text: TextSpan(
        text: counterDigits,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
          color: scrubbing ? accentColor : inkColor,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    counterTp.paint(
      canvas,
      Offset(
        size.width * 0.5 - counterTp.width / 2,
        size.height * 0.56 - counterTp.height / 2,
      ),
    );
    counterTp.dispose();

    // 底部精密走带进度微尺（实时反映 _tapePosition，支持直观拖带）
    final railW = size.width * 0.44;
    final railY = size.height - 9.0;
    final railStart = (size.width - railW) * 0.5;
    final railEnd = railStart + railW;
    canvas.drawLine(
      Offset(railStart, railY),
      Offset(railEnd, railY),
      Paint()
        ..color = inkColor.withValues(alpha: 0.18)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    final cursorX = railStart + railW * spoolRatio;
    canvas.drawLine(
      Offset(railStart, railY),
      Offset(cursorX, railY),
      Paint()
        ..color = (scrubbing ? accentColor : inkColor)
            .withValues(alpha: scrubbing ? 0.86 : 0.56)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(cursorX, railY),
      scrubbing ? 3.2 : 2.3,
      Paint()..color = scrubbing ? accentColor : inkColor,
    );

    // 四角实心定位销
    final pinPaint = Paint()..color = mutedColor.withValues(alpha: 0.36);
    for (final pt in <Offset>[
      const Offset(8, 8),
      Offset(size.width - 8, 8),
      Offset(8, size.height - 8),
      Offset(size.width - 8, size.height - 8),
    ]) {
      canvas.drawCircle(pt, 2.2, pinPaint);
    }
  }

  void _drawReel(Canvas canvas, Offset center, double r, double angle) {
    canvas.drawCircle(center, r, Paint()..color = surfaceColor);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = inkColor.withValues(alpha: 0.76)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45,
    );
    canvas.drawCircle(
      center,
      r * 0.78,
      Paint()
        ..color = inkColor.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );
    canvas.drawCircle(
      center,
      r * 0.42,
      Paint()
        ..color = inkColor.withValues(alpha: 0.50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    final spokePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.72)
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final a = angle + i * (math.pi / 3.0);
      canvas.drawLine(
        Offset(
          center.dx + math.cos(a) * r * 0.46,
          center.dy + math.sin(a) * r * 0.46,
        ),
        Offset(
          center.dx + math.cos(a) * r * 0.88,
          center.dy + math.sin(a) * r * 0.88,
        ),
        spokePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_CassetteDeckPainter oldDelegate) =>
      oldDelegate.spinRadians != spinRadians ||
      oldDelegate.spoolRatio != spoolRatio ||
      oldDelegate.sideLabel != sideLabel ||
      oldDelegate.counterDigits != counterDigits ||
      oldDelegate.scrubbing != scrubbing ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.surfaceColor != surfaceColor;
}
