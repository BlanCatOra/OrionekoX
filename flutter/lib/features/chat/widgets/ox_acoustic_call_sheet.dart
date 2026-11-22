import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 实时声波传输通话全屏浮层（编辑级排版 × 多股谐波声轨 × 渐隐双语实时转写）。
class OxAcousticCallSheet extends StatefulWidget {
  const OxAcousticCallSheet({
    super.key,
    required this.agentName,
    this.callSequence = 1,
    this.initialTranscripts = const <OxCallTranscriptLine>[],
    this.onBookmark,
  });

  final String agentName;
  final int callSequence;
  final List<OxCallTranscriptLine> initialTranscripts;
  final VoidCallback? onBookmark;

  static Future<void> show(
    BuildContext context, {
    required String agentName,
    int callSequence = 1,
    List<OxCallTranscriptLine> initialTranscripts = const <OxCallTranscriptLine>[],
    VoidCallback? onBookmark,
  }) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: OxMotionSpec.pageTransitionDuration,
        reverseTransitionDuration: OxMotionSpec.pageTransitionDuration,
        pageBuilder: (_, _, _) => OxAcousticCallSheet(
          agentName: agentName,
          callSequence: callSequence,
          initialTranscripts: initialTranscripts,
          onBookmark: onBookmark,
        ),
        transitionsBuilder: (context, anim, _, child) {
          final motion = OxMotionScope.of(context);
          if (!motion.physicsEnabled) {
            return FadeTransition(opacity: anim, child: child);
          }
          final curved = CurvedAnimation(
            parent: anim,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.05),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<OxAcousticCallSheet> createState() => _OxAcousticCallSheetState();
}

@immutable
class OxCallTranscriptLine {
  const OxCallTranscriptLine({
    required this.timestamp,
    required this.speaker,
    required this.primaryText,
    required this.secondaryText,
  });

  final String timestamp;
  final String speaker;
  final String primaryText;
  final String secondaryText;
}

class _OxAcousticCallSheetState extends State<OxAcousticCallSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  Timer? _clockTimer;
  int _elapsedSec = 49;
  bool _muted = false;
  bool _bookmarked = false;
  double _scrubProgress = 0.28;
  bool _userScrubbed = false;

  late final List<OxCallTranscriptLine> _lines;

  static const List<double> _turnAmplitudes = <double>[
    0.45, 0.72, 0.35, 0.88, 0.60, 0.42, 0.94, 0.78, 0.50, 0.65,
    0.84, 0.38, 0.90, 0.56, 0.44, 0.76, 0.62, 0.82, 0.48, 0.34,
    0.68, 0.54, 0.40, 0.70, 0.58, 0.46, 0.32, 0.52, 0.66, 0.44,
  ];

  @override
  void initState() {
    super.initState();
    _lines = widget.initialTranscripts.isNotEmpty
        ? widget.initialTranscripts
        : <OxCallTranscriptLine>[
            const OxCallTranscriptLine(
              timestamp: '00:38',
              speaker: 'OX',
              primaryText: '本地语音通道已连接，随时可以直接开口。',
              secondaryText: 'Listening on local channel.',
            ),
            const OxCallTranscriptLine(
              timestamp: '00:43',
              speaker: 'YOU',
              primaryText: '帮我整理今晚要跟进的三件事。',
              secondaryText: 'Summarize the three items for tonight.',
            ),
            const OxCallTranscriptLine(
              timestamp: '00:46',
              speaker: 'OX',
              primaryText: '已记录到记忆工作台，需要现在逐条核对吗？',
              secondaryText: 'Logged locally. Ready to walk through them.',
            ),
          ];

    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (OxMotionScope.of(context).physicsEnabled) {
        _waveCtrl.repeat();
      }
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _elapsedSec += 1;
        _scrubProgress = ((_elapsedSec % 180) / 180.0).clamp(0.05, 0.95);
      });
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _waveCtrl.dispose();
    super.dispose();
  }

  String _formatTimer(int totalSec) {
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final motion = OxMotionScope.of(context);
    if (motion.physicsEnabled && !_waveCtrl.isAnimating) {
      _waveCtrl.repeat();
    } else if (!motion.physicsEnabled && _waveCtrl.isAnimating) {
      _waveCtrl.stop();
    }
    final focusedTurnIdx = _lines.isEmpty
        ? 0
        : (_userScrubbed
            ? (_scrubProgress * _lines.length)
                .floor()
                .clamp(0, _lines.length - 1)
            : _lines.length - 1);

    return Scaffold(
      backgroundColor: c.canvas,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
            ),
          ),
          if (isDark)
            Positioned.fill(
              child: OxAmbientHaloBackdrop(
                color: c.brandPrimary,
                diameter: 360,
                peakOpacity: 0.14,
                alignment: const Alignment(0.0, -0.25),
                offset: Offset.zero,
              ),
            ),
          Positioned.fill(
            child: OxPaperNoiseOverlay(
              opacity: isDark ? 0.025 : 0.038,
              grainColor: c.contentPrimary,
              density: 180,
            ),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                12,
                24,
                math.max(18.0, media.padding.bottom + 8.0),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // 顶栏：悬浮柔影圆钮 + 居中衬线标题
                  Row(
                    children: <Widget>[
                      _FloatingOrbIconButton(
                        icon: Icons.chevron_left_rounded,
                        semanticLabel: '返回对话',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          widget.agentName,
                          textAlign: TextAlign.center,
                          style: t.typography.topBarTitle.copyWith(
                            fontSize: 19.0,
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                        ),
                      ),
                      _FloatingOrbIconButton(
                        icon: _bookmarked
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        semanticLabel: '收藏本次通话记录',
                        onTap: () {
                          OxHaptics.trigger(
                            OxHapticKind.select,
                            enabled: motion.hapticsEnabled,
                          );
                          setState(() => _bookmarked = !_bookmarked);
                          widget.onBookmark?.call();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  // 计量顶区：三行严格共享水平基线网格（眉标行 / 主数值基线 / 频道与方向基线）
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'ON THE LINE · N° ${widget.callSequence.toString().padLeft(2, '0')}',
                              style: t.typography.mono.copyWith(
                                fontSize: 11.0,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                                color: c.contentSecondary,
                              ),
                            ),
                          ),
                          Text(
                            'LEVEL',
                            style: t.typography.mono.copyWith(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: c.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              _formatTimer(_elapsedSec),
                              style: t.typography.display.copyWith(
                                fontSize: 44.0,
                                height: 1.04,
                                fontWeight: FontWeight.w700,
                                color: c.contentPrimary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          AnimatedBuilder(
                            animation: _waveCtrl,
                            builder: (context, _) {
                              final db = _muted
                                  ? '-- dB'
                                  : '\u2212${(22 + (math.sin(_waveCtrl.value * 4 * math.pi) * 6).round()).abs()} dB';
                              return Text(
                                db,
                                style: t.typography.mono.copyWith(
                                  fontSize: 18.0,
                                  fontWeight: FontWeight.w600,
                                  color: c.contentPrimary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'LOCAL VOICE CHANNEL · REAL-TIME',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 1.0,
                                color: c.contentSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'OX → YOU',
                            style: t.typography.mono.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.0,
                              color: c.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  OxLuminousDivider(
                    color: c.borderDefault,
                    margin: const EdgeInsets.only(top: 14, bottom: 6),
                  ),
                  // 核心视觉：双抛物面线描收发器 + 多股谐波声波丝带（静音时平滑阻尼衰减至静息载波）
                  SizedBox(
                    height: 144,
                    child: RepaintBoundary(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: _muted ? 0.06 : 1.0),
                        duration: motion.expandDuration,
                        curve: Curves.easeOutCubic,
                        builder: (context, dampedAmp, _) {
                          return AnimatedBuilder(
                            animation: _waveCtrl,
                            builder: (context, _) {
                              return CustomPaint(
                                painter: _AcousticFlightPainter(
                                  phase: _waveCtrl.value * 2.0 * math.pi,
                                  amplitude: dampedAmp,
                                  inkColor: c.contentPrimary,
                                  mutedColor: c.contentSecondary,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  Row(
                    children: <Widget>[
                      Text(
                        widget.agentName.toUpperCase(),
                        style: t.typography.mono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: c.contentPrimary.withValues(alpha: 0.86),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: c.borderDefault,
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: _muted
                                    ? c.contentSecondary
                                    : c.statusSuccess,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _muted ? 'MUTED · STANDBY' : '3 SEC IN FLIGHT',
                              style: t.typography.mono.copyWith(
                                fontSize: 10.0,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.0,
                                color: c.contentSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'YOU',
                        style: t.typography.mono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: c.contentPrimary.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                  ),
                  OxLuminousDivider(
                    color: c.borderDefault,
                    margin: const EdgeInsets.only(top: 14, bottom: 10),
                  ),
                  // 顶部锚定双语实时转写区（紧接示波器分隔线，彻底消除中段空白死区）
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (var index = 0; index < _lines.length; index++) ...<Widget>[
                              if (index > 0) const SizedBox(height: 24),
                              Builder(
                                builder: (_) {
                                  final line = _lines[index];
                                  final isLatest = index == _lines.length - 1;
                                  final isFocused = index == focusedTurnIdx;
                                  final bodyAlpha = isFocused
                                      ? 1.0
                                      : (isLatest ? 0.94 : 0.82);
                                  return AnimatedContainer(
                                    duration: motion.microDuration,
                                    padding: isFocused
                                        ? const EdgeInsets.only(left: 11)
                                        : EdgeInsets.zero,
                                    decoration: isFocused
                                        ? BoxDecoration(
                                            border: Border(
                                              left: BorderSide(
                                                color: c.contentPrimary,
                                                width: 2.2,
                                              ),
                                            ),
                                          )
                                        : null,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Row(
                                          children: <Widget>[
                                            Text(
                                              '${line.timestamp} · ${line.speaker}',
                                              style: t.typography.mono.copyWith(
                                                fontSize: 10.8,
                                                fontWeight: FontWeight.w600,
                                                letterSpacing: 0.85,
                                                color: c.contentSecondary,
                                              ),
                                            ),
                                            if (isLatest) ...<Widget>[
                                              const SizedBox(width: 7),
                                              Container(
                                                width: 5,
                                                height: 5,
                                                decoration: BoxDecoration(
                                                  color: c.statusSuccess,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'LIVE',
                                                style: t.typography.mono
                                                    .copyWith(
                                                  fontSize: 9.8,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.9,
                                                  color: c.contentPrimary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          line.primaryText,
                                          style: t.typography.resolvedBodyReading
                                              .copyWith(
                                            fontSize: 16.0,
                                            height: 1.42,
                                            fontWeight: isLatest
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: c.contentPrimary
                                                .withValues(alpha: bodyAlpha),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          line.secondaryText,
                                          style: t.typography.bodyMuted.copyWith(
                                            fontSize: 13.0,
                                            height: 1.4,
                                            fontWeight: FontWeight.w400,
                                            color: c.contentSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 底部轮次刻度波形条（支持拖波形调进度）
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'THIS CALL · TURN BY TURN',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.mono.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.1,
                            color: c.contentSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_lines.length} TURNS',
                        maxLines: 1,
                        style: t.typography.mono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: c.contentPrimary.withValues(alpha: 0.80),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  OxWaveformScrubBar(
                    amplitudes: _turnAmplitudes,
                    progress: _scrubProgress,
                    activeColor: c.contentPrimary,
                    inactiveColor: c.contentSecondary.withValues(alpha: 0.36),
                    height: 36,
                    groupCount: _lines.length,
                    onChanged: (v) => setState(() {
                      _scrubProgress = v;
                      _userScrubbed = true;
                    }),
                  ),
                  const SizedBox(height: 14),
                  // 极简底部静音与挂断操作（挂断使用高识别实心红底白图标）
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: <Widget>[
                      Semantics(
                        button: true,
                        toggled: _muted,
                        label: _muted ? '取消静音' : '静音麦克风',
                        child: OxPressScale(
                          onTap: () {
                            OxHaptics.trigger(
                              OxHapticKind.tap,
                              enabled: motion.hapticsEnabled,
                            );
                            setState(() => _muted = !_muted);
                          },
                          child: Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _muted
                                  ? c.contentPrimary
                                  : (isDark
                                      ? c.surfaceElevated
                                      : const Color(0xFFFFFFFF)),
                              border: Border.all(
                                color: _muted
                                    ? c.contentPrimary
                                    : (isDark
                                        ? c.contentPrimary.withValues(alpha: 0.34)
                                        : c.borderStrong.withValues(alpha: 0.62)),
                                width: 1.25,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.32 : 0.10,
                                  ),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                Icon(
                                  _muted
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded,
                                  size: 22,
                                  color: _muted ? c.surface : c.contentPrimary,
                                ),
                                if (!_muted)
                                  Positioned(
                                    right: -3,
                                    top: -2,
                                    child: Container(
                                      width: 6.5,
                                      height: 6.5,
                                      decoration: BoxDecoration(
                                        color: c.statusSuccess,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isDark
                                              ? c.surfaceElevated
                                              : const Color(0xFFFFFFFF),
                                          width: 1.2,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: '结束通话',
                        child: OxPressScale(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFFC0392B),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: const Color(0xFFC0392B)
                                      .withValues(alpha: 0.28),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.call_end_rounded,
                              size: 23,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingOrbIconButton extends StatelessWidget {
  const _FloatingOrbIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: OxPressScale(
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDark ? c.surfaceElevated : const Color(0xFFFBFAF6),
            border: Border.all(
              color: c.contentPrimary.withValues(alpha: isDark ? 0.18 : 0.12),
              width: 1.0,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 22, color: c.contentPrimary),
        ),
      ),
    );
  }
}

class _AcousticFlightPainter extends CustomPainter {
  const _AcousticFlightPainter({
    required this.phase,
    required this.amplitude,
    required this.inkColor,
    required this.mutedColor,
  });

  final double phase;
  final double amplitude;
  final Color inkColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.45;
    final leftX = 50.0;
    final rightX = size.width - 50.0;
    final leftBaseX = leftX - 10.0;
    final rightBaseX = rightX + 10.0;

    final linePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.74)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final innerDetailPaint = Paint()
      ..color = inkColor.withValues(alpha: 0.50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round;

    // 左侧听筒发声喇叭线描
    canvas.drawOval(
      Rect.fromCenter(center: Offset(leftBaseX - 28, midY), width: 7, height: 24),
      linePaint,
    );
    canvas.drawLine(
      Offset(leftBaseX - 25, midY - 11),
      Offset(leftBaseX - 2, midY - 21),
      linePaint,
    );
    canvas.drawLine(
      Offset(leftBaseX - 25, midY + 11),
      Offset(leftBaseX - 2, midY + 21),
      linePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(leftBaseX, midY), width: 10, height: 42),
      linePaint,
    );
    canvas.drawLine(
      Offset(leftBaseX, midY + 21),
      Offset(leftBaseX, midY + 41),
      linePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(leftBaseX, midY + 43), width: 30, height: 7),
      linePaint,
    );

    // 右侧同构双壁闭合抛物面收声碟 + 馈源探针 + 同规格椭圆底座（与左侧统一 1.25px 光学线宽）
    final dishTopX = rightBaseX + 1.0;
    final dishBackX = rightBaseX + 19.0;
    final dishPath = Path()
      ..moveTo(dishTopX, midY - 24)
      ..quadraticBezierTo(dishBackX, midY, dishTopX, midY + 24)
      ..lineTo(dishTopX - 4.5, midY + 22)
      ..quadraticBezierTo(dishBackX - 6.0, midY, dishTopX - 4.5, midY - 22)
      ..close();
    canvas.drawPath(dishPath, Paint()..color = inkColor.withValues(alpha: 0.04));
    canvas.drawPath(dishPath, linePaint);
    // 抛物面内膛焦轴与馈源探针
    canvas.drawLine(
      Offset(dishBackX - 5.0, midY),
      Offset(rightBaseX - 5.5, midY),
      innerDetailPaint,
    );
    canvas.drawCircle(
      Offset(rightBaseX - 5.5, midY),
      2.6,
      Paint()..color = inkColor.withValues(alpha: 0.78),
    );
    canvas.drawLine(
      Offset(rightBaseX + 2.0, midY + 21),
      Offset(rightBaseX + 2.0, midY + 41),
      linePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(rightBaseX + 2.0, midY + 43), width: 30, height: 7),
      linePaint,
    );

    // 底部 3 秒刻度基准线：严格起于左底座右沿、收于右底座左沿
    final rulerY = midY + 43;
    final rulerStart = leftBaseX + 16;
    final rulerEnd = rightBaseX - 16;
    final rulerSpan = math.max(20.0, rulerEnd - rulerStart);
    final rulerPaint = Paint()
      ..color = mutedColor.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(rulerStart, rulerY), Offset(rulerEnd, rulerY), rulerPaint);
    for (var i = 0; i <= 8; i++) {
      final tx = rulerStart + rulerSpan * (i / 8);
      final major = i == 0 || i == 4 || i == 8;
      canvas.drawLine(
        Offset(tx, rulerY - (major ? 4.2 : 2.6)),
        Offset(tx, rulerY + (major ? 4.2 : 2.6)),
        rulerPaint,
      );
    }

    // 9 股镜像收束谐波声波丝带（左右两端对称从喇叭焦口与抛物面馈源收束起笔）
    final ribbonStart = leftBaseX + 5.0;
    final ribbonEnd = rightBaseX - 6.5;
    final ribbonSpan = math.max(40.0, ribbonEnd - ribbonStart);
    const strands = 9;
    for (var s = 0; s < strands; s++) {
      final normS = (s / (strands - 1)) * 2.0 - 1.0; // -1 .. +1
      final isEdge = s == 0 || s == strands - 1;
      final path = Path();
      const steps = 64;
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = ribbonStart + u * ribbonSpan;
        final window = math.pow(math.sin(u * math.pi), 1.45).toDouble();
        final env =
            (0.32 +
                0.34 * math.sin(u * 5.0 - phase * 1.0 + 0.5).abs() +
                0.34 * math.sin(u * 11.0 - phase * 1.7).abs()) *
            window *
            amplitude;
        final y = midY + normS * env * 36.0;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = inkColor.withValues(alpha: isEdge ? 0.50 : 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isEdge ? 1.0 : 0.65,
      );
    }
  }

  @override
  bool shouldRepaint(_AcousticFlightPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.inkColor != inkColor;
}
