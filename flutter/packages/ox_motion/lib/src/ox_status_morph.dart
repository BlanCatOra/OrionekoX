import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 由调用方提供的状态。符号和粒子均随当前状态更新。
enum OxStatusPhase {
  idle,
  thinking,
  running,
  waitingApproval,
  success,
  failure,
  blocked,
  unconfirmed,
  cancelled,
}

/// 行内状态符号，状态切换时播放一次粒子形变。
///
/// 减少动态效果、暂停页面动效或进入后台时直接显示当前状态。
/// 已有状态文字的调用方可省略 [semanticLabel]。
class OxStatusMorph extends StatefulWidget {
  const OxStatusMorph({
    super.key,
    required this.phase,
    required this.color,
    this.size = 16,
    this.semanticLabel,
  });

  final OxStatusPhase phase;
  final Color color;
  final double size;
  final String? semanticLabel;

  @override
  State<OxStatusMorph> createState() => _OxStatusMorphState();
}

class _OxStatusMorphState extends State<OxStatusMorph>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AnimationController? _morph;
  List<Offset>? _origin;
  bool _firstBuild = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = _duration;
    if (duration <= Duration.zero) _settle();
    if (!_firstBuild) return;
    _firstBuild = false;
    if (duration > Duration.zero &&
        (widget.phase == OxStatusPhase.thinking ||
            widget.phase == OxStatusPhase.running)) {
      _start(_anchors(OxStatusPhase.idle), duration);
    }
  }

  @override
  void didUpdateWidget(covariant OxStatusMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase == widget.phase) return;
    final duration = _duration;
    if (duration <= Duration.zero) {
      _settle();
      return;
    }
    final previous = _anchors(oldWidget.phase);
    final progress = _morph?.value ?? 1.0;
    if (progress >= 1.0) {
      _start(previous, duration);
      return;
    }
    final eased = OxMotionSpec.inPageMoveCurve.transform(progress);
    _start([
      for (var i = 0; i < previous.length; i++)
        _particleAt(_origin![i], previous[i], eased),
    ], duration);
  }

  static bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  Duration get _duration {
    final motion = OxMotionScope.of(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    return tickerEnabled &&
            _isForeground(WidgetsBinding.instance.lifecycleState)
        ? motion.scale(OxMotionSpec.moveDuration)
        : Duration.zero;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isForeground(state)) _settle();
  }

  void _start(List<Offset> origin, Duration duration) {
    _origin = origin;
    final morph = _morph ??= AnimationController(vsync: this);
    morph
      ..duration = duration
      ..forward(from: 0);
  }

  void _settle() {
    final morph = _morph;
    if (morph != null && morph.isAnimating) morph.value = 1;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _morph?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = _anchors(widget.phase);
    final glyph = switch (widget.phase) {
      OxStatusPhase.idle => Icons.auto_awesome_outlined,
      OxStatusPhase.thinking => null,
      OxStatusPhase.running => Icons.sync_rounded,
      OxStatusPhase.waitingApproval => Icons.shield_outlined,
      OxStatusPhase.success => Icons.check_circle_outline_rounded,
      OxStatusPhase.failure => Icons.error_outline_rounded,
      OxStatusPhase.blocked => Icons.lock_outline_rounded,
      OxStatusPhase.unconfirmed => Icons.help_outline_rounded,
      OxStatusPhase.cancelled => Icons.stop_circle_outlined,
    };
    final icon = glyph == null
        ? null
        : Icon(
            glyph,
            size: widget.size,
            color: widget.color,
            applyTextScaling: false,
          );
    final indicator = SizedBox.square(
      dimension: widget.size,
      child: _morph == null && icon != null
          ? icon
          : RepaintBoundary(
              child: CustomPaint(
                painter: _StatusParticlePainter(
                  progress: _morph ?? const AlwaysStoppedAnimation(1.0),
                  origin: _origin ?? target,
                  target: target,
                  color: widget.color,
                  drawConstellation: icon == null,
                  highContrast: MediaQuery.highContrastOf(context),
                ),
                child: icon,
              ),
            ),
    );
    if (widget.semanticLabel case final label?) {
      return Semantics(label: label, excludeSemantics: true, child: indicator);
    }
    return ExcludeSemantics(child: indicator);
  }
}

// 坐标以符号中心为原点，单位为符号边长。
List<Offset> _anchors(OxStatusPhase phase) => switch (phase) {
  OxStatusPhase.idle => const [
    Offset(-0.25, 0),
    Offset(0, -0.29),
    Offset(0, 0),
    Offset(0, 0.29),
    Offset(0.25, 0),
  ],
  OxStatusPhase.thinking => const [
    Offset(-0.27, 0.04),
    Offset(-0.11, -0.22),
    Offset(0, 0),
    Offset(0.12, 0.22),
    Offset(0.26, -0.06),
  ],
  OxStatusPhase.running => const [
    Offset(-0.27, -0.11),
    Offset(-0.07, -0.31),
    Offset(0.25, -0.13),
    Offset(0.24, 0.15),
    Offset(-0.05, 0.31),
  ],
  OxStatusPhase.waitingApproval => const [
    Offset(-0.26, -0.16),
    Offset(0, -0.29),
    Offset(0.26, -0.16),
    Offset(0.17, 0.17),
    Offset(0, 0.29),
  ],
  OxStatusPhase.success => const [
    Offset(-0.26, 0.03),
    Offset(-0.12, 0.17),
    Offset(0, 0.06),
    Offset(0.13, -0.06),
    Offset(0.26, -0.18),
  ],
  OxStatusPhase.failure => const [
    Offset(0, -0.25),
    Offset(0, -0.12),
    Offset(0, 0),
    Offset(0, 0.18),
    Offset(0.27, 0.06),
  ],
  OxStatusPhase.blocked => const [
    Offset(-0.24, 0.16),
    Offset(-0.14, -0.17),
    Offset(0, -0.29),
    Offset(0.14, -0.17),
    Offset(0.24, 0.16),
  ],
  OxStatusPhase.unconfirmed => const [
    Offset(-0.16, -0.19),
    Offset(0.02, -0.28),
    Offset(0.16, -0.16),
    Offset(0.02, 0),
    Offset(0.02, 0.2),
  ],
  OxStatusPhase.cancelled => const [
    Offset(-0.21, -0.21),
    Offset(0.21, -0.21),
    Offset(0, 0),
    Offset(-0.21, 0.21),
    Offset(0.21, 0.21),
  ],
};

Offset _particleAt(Offset origin, Offset target, double progress) =>
    Offset.lerp(origin, target, progress)! +
    target * (0.8 * progress * (1 - progress));

class _StatusParticlePainter extends CustomPainter {
  _StatusParticlePainter({
    required this.progress,
    required this.origin,
    required this.target,
    required this.color,
    required this.drawConstellation,
    required this.highContrast,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final List<Offset> origin;
  final List<Offset> target;
  final Color color;
  final bool drawConstellation;
  final bool highContrast;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || (!drawConstellation && progress.value >= 1)) return;
    final edge = size.shortestSide;
    final center = size.center(Offset.zero);
    final eased = OxMotionSpec.inPageMoveCurve.transform(progress.value);
    final pulse = 4 * eased * (1 - eased);
    if (pulse > 0) {
      final dot = Paint()
        ..color = color.withValues(alpha: color.a * pulse * .65);
      final halo = Paint()
        ..color = color.withValues(alpha: color.a * pulse * .13);
      for (var i = 0; i < target.length; i++) {
        final position =
            center + _particleAt(origin[i], target[i], eased) * edge;
        if (!highContrast) canvas.drawCircle(position, edge * .12, halo);
        canvas.drawCircle(position, edge * .05, dot);
      }
    }
    if (drawConstellation) {
      final dot = Paint()..color = color;
      for (final point in target) {
        final radius = point == Offset.zero ? .09 : .057;
        canvas.drawCircle(center + point * edge, edge * radius, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StatusParticlePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.origin != origin ||
      oldDelegate.target != target ||
      oldDelegate.color != color ||
      oldDelegate.drawConstellation != drawConstellation ||
      oldDelegate.highContrast != highContrast;
}
