import 'dart:math' as math;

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
  late final AnimationController _reelCtrl;
  bool _sideB = false;
  int _activeTrackIdx = 0;

  @override
  void initState() {
    super.initState();
    _reelCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
  }

  @override
  void dispose() {
    _reelCtrl.dispose();
    super.dispose();
  }

  void _spinReels() {
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    if (!motion.physicsEnabled) return;
    _reelCtrl.duration = motion.scale(const Duration(milliseconds: 720));
    _reelCtrl.forward(from: 0.0);
  }

  void _toggleSide(bool toSideB) {
    if (_sideB == toSideB) return;
    setState(() {
      _sideB = toSideB;
      _activeTrackIdx = 0;
    });
    _spinReels();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;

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
    final spoolRatio = currentTracks.isEmpty
        ? 0.28
        : (0.24 + (safeIdx / math.max(1, currentTracks.length)) * 0.52)
            .clamp(0.22, 0.78);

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
                                fontSize: 10.5,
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
                                fontSize: 15.0,
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          color: c.surfaceMuted,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: c.borderStrong.withValues(alpha: 0.35),
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _SidePill(
                              label: 'A 面',
                              active: !_sideB,
                              onTap: () => _toggleSide(false),
                            ),
                            _SidePill(
                              label: 'B 面',
                              active: _sideB,
                              onTap: () => _toggleSide(true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 磁带本体视窗与双齿轮卷盘
                  Container(
                    height: 118,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.borderDefault, width: 0.9),
                    ),
                    child: AnimatedBuilder(
                      animation: _reelCtrl,
                      builder: (context, _) {
                        final spin = Curves.easeOutCubic.transform(_reelCtrl.value) *
                            math.pi *
                            1.5;
                        return CustomPaint(
                          painter: _CassetteDeckPainter(
                            spinRadians: spin,
                            spoolRatio: spoolRatio,
                            sideLabel: _sideB ? 'B' : 'A',
                            inkColor: c.contentPrimary,
                            mutedColor: c.contentSecondary,
                            surfaceColor: c.surface,
                            accentColor: c.brandPrimary,
                          ),
                        );
                      },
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
                          fontSize: 13.0,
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
                          setState(() => _activeTrackIdx = i);
                          _spinReels();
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
                                  fontSize: 11.5,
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
                                        fontSize: 13.5,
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
                                        fontSize: 11.5,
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

class _SidePill extends StatelessWidget {
  const _SidePill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: OxMotionScope.of(context).microDuration,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? (isDark ? c.surfaceElevated : c.surface)
              : const Color(0x00000000),
          borderRadius: BorderRadius.circular(999),
          border: active
              ? Border.all(
                  color: isDark
                      ? c.accentInk.withValues(alpha: 0.68)
                      : c.borderStrong.withValues(alpha: 0.36),
                  width: isDark ? 1.1 : 0.8,
                )
              : null,
        ),
        child: Text(
          label,
          style: t.typography.label.copyWith(
            fontSize: 11.0,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? c.contentPrimary : c.contentSecondary,
          ),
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
    required this.inkColor,
    required this.mutedColor,
    required this.surfaceColor,
    required this.accentColor,
  });

  final double spinRadians;
  final double spoolRatio;
  final String sideLabel;
  final Color inkColor;
  final Color mutedColor;
  final Color surfaceColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final leftCenter = Offset(size.width * 0.28, size.height * 0.50);
    final rightCenter = Offset(size.width * 0.72, size.height * 0.50);
    final hubR = math.min(18.0, size.height * 0.21);

    // 磁带中心透明窗框（双级轮廓线宽 + 微染玻璃内腔，呈现精工实体层次）
    final winRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.50),
        width: size.width * 0.74,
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

    // 非对称物理带量缠绕（左供带盘丰满并含同心带纹、右收带盘轻薄，真实还原 C-60 走带）
    final outerGuideR = hubR + 15.0;
    final leftTapeR = hubR + 7.5 + (1.0 - spoolRatio) * 7.0;
    final rightTapeR = hubR + 3.2 + spoolRatio * 6.5;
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
    canvas.drawCircle(leftCenter, leftTapeR, tapeFillPaint);
    canvas.drawCircle(leftCenter, leftTapeR, tapeEdgePaint);
    // 左供带盘缠绕层纹（2 圈细腻同心磁带纹理）
    final windGroovePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    if (leftTapeR - hubR > 6.5) {
      canvas.drawCircle(leftCenter, hubR + (leftTapeR - hubR) * 0.42, windGroovePaint);
      canvas.drawCircle(leftCenter, hubR + (leftTapeR - hubR) * 0.74, windGroovePaint);
    }
    canvas.drawCircle(rightCenter, rightTapeR, tapeFillPaint);
    canvas.drawCircle(rightCenter, rightTapeR, tapeEdgePaint);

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

    // 绘制左右双齿轮卷盘
    _drawReel(canvas, leftCenter, hubR, spinRadians);
    _drawReel(canvas, rightCenter, hubR, spinRadians * 1.15);

    // 中央磁带规格刻印（避免与右上 A/B 面切换开关重复）
    final tp = TextPainter(
      text: TextSpan(
        text: 'C-60',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
          color: mutedColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(size.width * 0.5 - tp.width / 2, size.height * 0.5 - tp.height / 2),
    );
    tp.dispose();

    // 底部梯形磁头窗桥与四角实心定位销
    final bridgePath = Path()
      ..moveTo(size.width * 0.30, size.height - 1)
      ..lineTo(size.width * 0.34, size.height - 9)
      ..lineTo(size.width * 0.66, size.height - 9)
      ..lineTo(size.width * 0.70, size.height - 1);
    canvas.drawPath(
      bridgePath,
      Paint()
        ..color = inkColor.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
    final pinPaint = Paint()..color = mutedColor.withValues(alpha: 0.34);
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
      oldDelegate.inkColor != inkColor;
}
