import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 圆形波纹主题切换控制器。
///
/// 配合 [OxRadialThemeReveal] 使用：调用 [revealFrom] 后先捕获当前界面快照，
/// 再执行主题切换回调，随后以点击坐标为圆心平滑扩散揭晓新主题（减少动态模式下直接切换）。
class OxRadialThemeRevealController {
  Future<void> Function(Offset globalOrigin, VoidCallback applyChange)?
  _handler;

  /// 从 [globalOrigin] 发起圆形扩散揭示并执行 [applyChange]。
  Future<void> revealFrom(Offset globalOrigin, VoidCallback applyChange) async {
    final handler = _handler;
    if (handler == null) {
      applyChange();
      return;
    }
    await handler(globalOrigin, applyChange);
  }
}

/// 圆形波纹扩散主题切换宿主容器。
///
/// 切换主题时，旧主题画面留在顶层快照中并以点击位置为圆心向外掏空（或反演扩散），
/// 使新主题像墨滴或光波一样从手指落点自然铺满全屏。
class OxRadialThemeReveal extends StatefulWidget {
  const OxRadialThemeReveal({
    super.key,
    required this.controller,
    required this.child,
    this.duration = const Duration(milliseconds: 480),
  });

  final OxRadialThemeRevealController controller;
  final Widget child;
  final Duration duration;

  @override
  State<OxRadialThemeReveal> createState() => _OxRadialThemeRevealState();
}

class _OxRadialThemeRevealState extends State<OxRadialThemeReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _anim;
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  int _requestRevision = 0;

  Duration get _motionDuration =>
      OxMotionScope.of(context).scale(widget.duration);

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _clearSnapshot();
        }
      });
    widget.controller._handler = _handleReveal;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_motionDuration == Duration.zero) {
      _anim.stop(canceled: false);
      _clearSnapshot();
    }
  }

  @override
  void didUpdateWidget(OxRadialThemeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._handler = null;
      widget.controller._handler = _handleReveal;
      _requestRevision++;
      _anim.stop(canceled: false);
      _clearSnapshot();
    }
  }

  @override
  void dispose() {
    if (widget.controller._handler == _handleReveal) {
      widget.controller._handler = null;
    }
    _snapshot?.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _clearSnapshot() {
    final old = _snapshot;
    if (old == null) return;
    setState(() => _snapshot = null);
    old.dispose();
  }

  Future<void> _handleReveal(
    Offset globalOrigin,
    VoidCallback applyChange,
  ) async {
    final request = ++_requestRevision;
    // 先停在当前波纹，再捕获屏幕上的组合画面，避免新波纹回到上一目标整帧。
    _anim.stop(canceled: false);
    if (_motionDuration == Duration.zero) {
      _clearSnapshot();
      applyChange();
      return;
    }

    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize || boundary.size.isEmpty) {
      _clearSnapshot();
      applyChange();
      return;
    }

    ui.Image? captured;
    try {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
      captured = await boundary.toImage(pixelRatio: dpr.clamp(1.0, 2.0));
    } catch (_) {
      captured = null;
    }

    if (!mounted || request != _requestRevision) {
      captured?.dispose();
      return;
    }

    final duration = _motionDuration;
    if (captured == null || duration == Duration.zero) {
      captured?.dispose();
      _clearSnapshot();
      applyChange();
      return;
    }

    final localOrigin = boundary.globalToLocal(globalOrigin);
    final old = _snapshot;
    setState(() {
      _snapshot = captured;
      _origin = localOrigin;
    });
    old?.dispose();

    applyChange();
    _anim.duration = duration;
    try {
      await _anim.forward(from: 0.0).orCancel;
    } on TickerCanceled {
      // 页面退出时，进行中的过渡随控制器一同释放。
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return RepaintBoundary(
      key: _boundaryKey,
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          RepaintBoundary(child: widget.child),
          if (snapshot != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _anim,
                  builder: (context, _) {
                    final t = Curves.easeOutCubic.transform(_anim.value);
                    return CustomPaint(
                      painter: _InvertedCircularRevealPainter(
                        snapshot: snapshot,
                        origin: _origin,
                        progress: t,
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InvertedCircularRevealPainter extends CustomPainter {
  const _InvertedCircularRevealPainter({
    required this.snapshot,
    required this.origin,
    required this.progress,
  });

  final ui.Image snapshot;
  final Offset origin;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    double maxRadius = 0.0;
    for (final corner in corners) {
      final d = (corner - origin).distance;
      if (d > maxRadius) maxRadius = d;
    }
    final radius = maxRadius * progress;

    final clipPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));

    canvas.save();
    canvas.clipPath(clipPath);
    final src = Rect.fromLTWH(
      0,
      0,
      snapshot.width.toDouble(),
      snapshot.height.toDouble(),
    );
    final dst = Offset.zero & size;
    canvas.drawImageRect(
      snapshot,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    // 波纹前沿一圈极细高光，强化空间穿透感。
    if (progress > 0.02 && progress < 0.96) {
      final rimAlpha = ((1.0 - progress) * 0.24).clamp(0.0, 0.24);
      canvas.drawCircle(
        origin,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Color.fromRGBO(255, 255, 255, rimAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(_InvertedCircularRevealPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.origin != origin ||
      oldDelegate.snapshot != snapshot;
}
