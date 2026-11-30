import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show MatrixUtils, RenderAbstractViewport;
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

typedef OxShimmerOutline = ({BorderRadius radius, Color color, double width});

/// 斜向扫光和可选的边缘流光共用一条时间轴。
///
/// 应用进入后台、占位离开视口或关闭动效时保留占位内容，暂停流光。
class OxSkeletonShimmer extends StatefulWidget {
  const OxSkeletonShimmer({
    super.key,
    required this.child,
    required this.baseColor,
    required this.highlightColor,
    this.period = const Duration(milliseconds: 1450),
    this.pauseBetweenSweeps = Duration.zero,
    this.enabled = true,
    this.outline,
  });

  final Widget child;
  final Color baseColor;
  final Color highlightColor;
  final Duration period;
  final Duration pauseBetweenSweeps;
  final bool enabled;
  final OxShimmerOutline? outline;

  @override
  State<OxSkeletonShimmer> createState() => _OxSkeletonShimmerState();
}

class _OxSkeletonShimmerState extends State<OxSkeletonShimmer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _phase = AnimationController(vsync: this)
    ..addStatusListener(_scheduleNextSweep);
  Timer? _nextSweep;
  late bool _foreground;
  ScrollPosition? _position;
  ScrollNotificationObserverState? _observer;
  bool _inViewport = false;
  bool _checkScheduled = false;
  Duration _period = Duration.zero;
  Duration _pause = Duration.zero;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _foreground = _isForeground(binding.lifecycleState);
    binding.addObserver(this);
  }

  static bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _isForeground(state);
    if (_foreground == foreground) return;
    setState(() {
      _foreground = foreground;
      _syncAnimation();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    final observer = position == null
        ? null
        : ScrollNotificationObserver.maybeOf(context);
    if (_position != position || _observer != observer) {
      _removeScrollListener();
      _position = position;
      _observer = observer;
      _inViewport = false;
      if (observer != null) {
        observer.addListener(_onScroll);
      } else {
        position?.addListener(_checkAfterLayout);
      }
    }
    _syncAnimation();
    _checkAfterLayout();
  }

  @override
  void didUpdateWidget(covariant OxSkeletonShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period ||
        oldWidget.pauseBetweenSweeps != widget.pauseBetweenSweeps ||
        oldWidget.enabled != widget.enabled) {
      _syncAnimation();
      _checkAfterLayout();
    }
  }

  void _syncAnimation() {
    final motion = OxMotionScope.of(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final period =
        widget.enabled &&
            tickerEnabled &&
            _foreground &&
            (_position == null || _inViewport)
        ? motion.scale(widget.period)
        : Duration.zero;
    final pause = period > Duration.zero
        ? motion.scale(widget.pauseBetweenSweeps)
        : Duration.zero;
    if (_period == period && _pause == pause) return;
    _period = period;
    _pause = pause;
    _nextSweep?.cancel();
    _nextSweep = null;
    _phase.stop();
    if (period <= Duration.zero) return;
    if (pause > Duration.zero) {
      _startSweep();
    } else {
      _phase.repeat(period: period);
    }
  }

  void _scheduleNextSweep(AnimationStatus status) {
    if (status == AnimationStatus.completed && _pause > Duration.zero) {
      _nextSweep = Timer(_pause, _startSweep);
    }
  }

  void _startSweep() {
    _nextSweep = null;
    _phase.duration = _period;
    _phase.forward(from: 0);
  }

  void _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.context == _position?.context.notificationContext) {
      _checkAfterLayout();
    }
  }

  void _checkAfterLayout() {
    if (_position == null || _checkScheduled) return;
    _checkScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        Offset.zero & box.size,
      );
      final visible =
          rect.isFinite && !rect.isEmpty && rect.overlaps(viewport.paintBounds);
      if (_inViewport == visible) return;
      setState(() {
        _inViewport = visible;
        _syncAnimation();
      });
    });
    binding.ensureVisualUpdate();
  }

  void _removeScrollListener() {
    if (_observer case final observer?) {
      observer.removeListener(_onScroll);
    } else {
      _position?.removeListener(_checkAfterLayout);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeScrollListener();
    _nextSweep?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = _period > Duration.zero ? _buildShimmer() : widget.child;
    if (_position == null) return content;
    return LayoutBuilder(
      builder: (context, constraints) {
        _checkAfterLayout();
        return content;
      },
    );
  }

  Widget _buildShimmer() {
    final outline = widget.outline;
    final shimmer = AnimatedBuilder(
      animation: _phase,
      child: widget.child,
      builder: (context, child) {
        final slide = -1.4 + _phase.value * 2.8;
        final clear = widget.baseColor.withValues(alpha: 0);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.53, -0.32),
            end: Alignment(slide + 0.53, 0.32),
            colors: [clear, widget.highlightColor, clear],
            stops: const [0.12, 0.5, 0.88],
          ).createShader(bounds),
          child: child,
        );
      },
    );
    return RepaintBoundary(
      child: outline == null
          ? shimmer
          : CustomPaint(
              foregroundPainter: _OxShimmerOutlinePainter(_phase, outline),
              child: shimmer,
            ),
    );
  }
}

class _OxShimmerOutlinePainter extends CustomPainter {
  _OxShimmerOutlinePainter(this.phase, this.outline) : super(repaint: phase);

  final Animation<double> phase;
  final OxShimmerOutline outline;
  Size? _lastSize;
  ui.PathMetric? _perimeter;
  late RRect _rim;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= outline.width || outline.width <= 0) return;
    if (size != _lastSize) {
      _lastSize = size;
      _rim = outline.radius
          .toRRect(Offset.zero & size)
          .deflate(outline.width / 2);
      _perimeter = (Path()..addRRect(_rim)).computeMetrics().firstOrNull;
    }
    final edge = _perimeter;
    final point = edge?.getTangentForOffset(edge.length * phase.value);
    if (point == null) return;
    final radius = math.min(68.0, size.shortestSide * 0.32);
    final color = outline.color;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = outline.width
      ..shader = ui.Gradient.radial(
        point.position,
        radius,
        [
          color,
          color.withValues(alpha: color.a * 0.38),
          color.withValues(alpha: 0),
        ],
        [0, 0.5, 1],
      );
    canvas.drawRRect(_rim, paint);
  }

  @override
  bool shouldRepaint(covariant _OxShimmerOutlinePainter oldDelegate) =>
      oldDelegate.outline != outline || oldDelegate.phase != phase;
}
