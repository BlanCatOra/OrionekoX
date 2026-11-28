import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 在同一视窗内比较两幅图像或两份只读预览。
///
/// 调用方为控件提供有限的宽度和高度。两个子项采用相同尺寸，
/// 分隔线左侧显示 [before]，右侧显示 [after]。
class OxImageCompare extends StatefulWidget {
  const OxImageCompare({
    super.key,
    required this.before,
    required this.after,
    required this.semanticLabel,
    this.beforeLabel,
    this.afterLabel,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  final Widget before;
  final Widget after;
  final String semanticLabel;
  final String? beforeLabel;
  final String? afterLabel;
  final BorderRadius borderRadius;

  @override
  State<OxImageCompare> createState() => _OxImageCompareState();
}

class _OxImageCompareState extends State<OxImageCompare>
    with TickerProviderStateMixin {
  static const _step = 0.1;
  static const _flingVelocity = 850.0;

  final _focus = FocusNode();
  late final _position = AnimationController(vsync: this, value: 0.5);
  late final _bend = AnimationController.unbounded(vsync: this);
  late final _animation = Listenable.merge([_position, _bend]);
  late OxMotionConfig _motion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = OxMotionScope.of(context);
    if (!_motion.physicsEnabled) {
      _position.stop();
      _bend.value = 0;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _position.dispose();
    _bend.dispose();
    super.dispose();
  }

  void _setPosition(double fraction) {
    _position.value = fraction.clamp(0.0, 1.0);
    _bend.value = 0;
  }

  void _drag(double x, double width, double delta) {
    _position.value = (x / width).clamp(0.0, 1.0);
    if (!_motion.physicsEnabled) return;
    final impulse = (_bend.value + delta * 0.65).clamp(-22.0, 22.0);
    _bend.animateWith(
      SpringSimulation(
        _motion.scaleSpring(OxMotionSpec.softSpring),
        impulse,
        0,
        0,
      ),
    );
  }

  void _fling(double velocity, double width) {
    if (!_motion.physicsEnabled || velocity.abs() < _flingVelocity) return;
    final target = velocity > 0 ? 1.0 : 0.0;
    if (_position.value == target) return;
    _position.animateWith(
      ScrollSpringSimulation(
        _motion.scaleSpring(OxMotionSpec.settleSpring),
        _position.value,
        target,
        (velocity / width).clamp(-5.0, 5.0),
        tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
      ),
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => _position.value - _step,
      LogicalKeyboardKey.arrowRight => _position.value + _step,
      LogicalKeyboardKey.home => 0.0,
      LogicalKeyboardKey.end => 1.0,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    _setPosition(next);
    return KeyEventResult.handled;
  }

  String _describe(double fraction) {
    final before = (fraction * 100).round();
    final beforeLabel = widget.beforeLabel;
    final afterLabel = widget.afterLabel;
    if (beforeLabel == null || afterLabel == null) return '$before%';
    return '$beforeLabel $before%，$afterLabel ${100 - before}%';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final before = _CompareLayer(
      label: widget.beforeLabel,
      labelAlignment: Alignment.centerLeft,
      child: widget.before,
    );
    final after = _CompareLayer(
      label: widget.afterLabel,
      labelAlignment: Alignment.centerRight,
      child: widget.after,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        assert(size.isFinite, 'OxImageCompare 需要有限的宽度和高度');
        if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
        return Focus(
          focusNode: _focus,
          includeSemantics: false,
          onFocusChange: (_) => setState(() {}),
          onKeyEvent: _handleKey,
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, _) {
              final fraction = _position.value;
              final decrease = (fraction - _step).clamp(0.0, 1.0);
              final increase = (fraction + _step).clamp(0.0, 1.0);
              final center = size.width * fraction;
              final limit = math.min(center, size.width - center);
              final bend = _bend.value.clamp(-limit, limit);
              final divider = _CompareDivider(center: center, bend: bend);
              final handleSize = math.min(36.0, size.shortestSide);
              final handleLeft = (center - handleSize / 2).clamp(
                0.0,
                size.width - handleSize,
              );

              return Semantics(
                container: true,
                excludeSemantics: true,
                slider: true,
                focusable: true,
                focused: _focus.hasFocus,
                label: widget.semanticLabel,
                value: _describe(fraction),
                decreasedValue: fraction > 0 ? _describe(decrease) : null,
                increasedValue: fraction < 1 ? _describe(increase) : null,
                onDecrease: fraction > 0 ? () => _setPosition(decrease) : null,
                onIncrease: fraction < 1 ? () => _setPosition(increase) : null,
                onFocus: _focus.requestFocus,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (details) {
                      _focus.requestFocus();
                      _setPosition(details.localPosition.dx / size.width);
                    },
                    onHorizontalDragStart: (details) {
                      _focus.requestFocus();
                      _setPosition(details.localPosition.dx / size.width);
                    },
                    onHorizontalDragUpdate: (details) => _drag(
                      details.localPosition.dx,
                      size.width,
                      details.primaryDelta!,
                    ),
                    onHorizontalDragEnd: (details) =>
                        _fling(details.primaryVelocity!, size.width),
                    child: ClipRRect(
                      borderRadius: widget.borderRadius,
                      child: ExcludeFocus(
                        child: IgnorePointer(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipPath(
                                clipper: _CompareClipper(divider, left: true),
                                child: before,
                              ),
                              ClipPath(
                                clipper: _CompareClipper(divider, left: false),
                                child: after,
                              ),
                              CustomPaint(
                                painter: _CompareDividerPainter(divider),
                              ),
                              Positioned(
                                left: handleLeft,
                                top: (size.height - handleSize) / 2,
                                width: handleSize,
                                height: handleSize,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.surface,
                                    border: Border.all(
                                      width: _focus.hasFocus ? 2 : 1,
                                      color: _focus.hasFocus
                                          ? colors.primary
                                          : colors.onSurface,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.compare_arrows_rounded,
                                    size: handleSize * 0.6,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _CompareLayer extends StatelessWidget {
  const _CompareLayer({
    required this.child,
    required this.labelAlignment,
    this.label,
  });

  final Widget child;
  final String? label;
  final Alignment labelAlignment;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (label case final text?)
            Positioned(
              left: 8,
              right: 8,
              top: 8,
              child: Align(
                alignment: labelAlignment,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: colors.outline),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: colors.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CompareDivider {
  const _CompareDivider({required this.center, required this.bend});

  final double center;
  final double bend;

  Path path(Size size, {double? edge}) {
    final end = center - bend;
    final line = Path()
      ..moveTo(end, 0)
      ..quadraticBezierTo(center + bend, size.height / 2, end, size.height);
    if (edge != null) {
      line
        ..lineTo(edge, size.height)
        ..lineTo(edge, 0)
        ..close();
    }
    return line;
  }

  bool differsFrom(_CompareDivider other) =>
      center != other.center || bend != other.bend;
}

class _CompareClipper extends CustomClipper<Path> {
  const _CompareClipper(this.divider, {required this.left});

  final _CompareDivider divider;
  final bool left;

  @override
  Path getClip(Size size) => divider.path(size, edge: left ? 0 : size.width);

  @override
  bool shouldReclip(_CompareClipper oldClipper) =>
      left != oldClipper.left || divider.differsFrom(oldClipper.divider);
}

class _CompareDividerPainter extends CustomPainter {
  const _CompareDividerPainter(this.divider);

  final _CompareDivider divider;

  @override
  void paint(Canvas canvas, Size size) {
    final path = divider.path(size);
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas.drawPath(
      path,
      paint
        ..strokeWidth = 4
        ..color = const Color(0xA6000000),
    );
    canvas.drawPath(
      path,
      paint
        ..strokeWidth = 1.5
        ..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_CompareDividerPainter oldDelegate) =>
      divider.differsFrom(oldDelegate.divider);
}
