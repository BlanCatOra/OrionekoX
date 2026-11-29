part of 'ox_phone_display_page.dart';

class _PhoneDisplayPreview extends StatefulWidget {
  const _PhoneDisplayPreview({
    super.key,
    required this.session,
    required this.frame,
    required this.agentGesture,
    required this.agentName,
    required this.problem,
    required this.reserveShortcuts,
    this.fillAvailable = false,
    this.onTap,
    this.onLongPress,
    this.onSwipe,
    this.onPinch,
  });

  final OxPhoneDisplaySession session;
  final ValueListenable<ui.Image?> frame;
  final ValueNotifier<_PhoneDisplayGestureTrace?> agentGesture;
  final String agentName;
  final String? problem;
  final bool reserveShortcuts;
  final bool fillAvailable;
  final ValueChanged<Offset>? onTap;
  final ValueChanged<Offset>? onLongPress;
  final void Function(Offset from, Offset to)? onSwipe;
  final void Function(OxPhoneDisplayContacts from, OxPhoneDisplayContacts to)?
  onPinch;

  @override
  State<_PhoneDisplayPreview> createState() => _PhoneDisplayPreviewState();
}

class _PhoneDisplayPreviewState extends State<_PhoneDisplayPreview> {
  Offset? _dragStart;
  final _contacts = <int, Offset>{};
  OxPhoneDisplayContacts? _pinchStart, _pinchEnd;
  bool _multipleContacts = false;
  List<Offset> _pulsePoints = const [];
  int _pulseSequence = 0;

  Offset _normalize(Offset point, Size size) => Offset(
    (point.dx / size.width).clamp(0.0, 1.0),
    (point.dy / size.height).clamp(0.0, 1.0),
  );

  void _onDragStart(DragStartDetails details) {
    _dragStart = details.localPosition;
  }

  void _onDragEnd(DragEndDetails details, Size size) {
    final start = _dragStart;
    _dragStart = null;
    if (_multipleContacts || start == null || widget.frame.value == null) {
      return;
    }
    widget.onSwipe?.call(
      _normalize(start, size),
      _normalize(details.localPosition, size),
    );
  }

  OxPhoneDisplayContacts get _pair =>
      (first: _contacts.values.first, second: _contacts.values.last);

  void _pointerDown(PointerDownEvent event) {
    if (_contacts.isEmpty) _multipleContacts = false;
    if (event.kind != ui.PointerDeviceKind.touch || widget.onPinch == null) {
      return;
    }
    _contacts[event.pointer] = event.localPosition;
    if (_contacts.length < 2) return;
    _pinchStart = !_multipleContacts && _contacts.length == 2 ? _pair : null;
    _pinchEnd = null;
    _multipleContacts = true;
  }

  void _pointerMove(PointerMoveEvent event) {
    if (_contacts.containsKey(event.pointer)) {
      _contacts[event.pointer] = event.localPosition;
    }
  }

  void _pointerUp(PointerUpEvent event, Size size, OxMotionConfig motion) {
    if (!_contacts.containsKey(event.pointer)) return;
    _contacts[event.pointer] = event.localPosition;
    if (_contacts.length == 2) _pinchEnd = _pair;
    _contacts.remove(event.pointer);
    if (_contacts.isNotEmpty) return;

    final start = _pinchStart;
    final end = _pinchEnd;
    _pinchStart = _pinchEnd = null;
    final pinch = widget.onPinch;
    if (start == null ||
        end == null ||
        pinch == null ||
        widget.frame.value == null) {
      return;
    }
    final from = (
      first: _normalize(start.first, size),
      second: _normalize(start.second, size),
    );
    final to = (
      first: _normalize(end.first, size),
      second: _normalize(end.second, size),
    );
    final startSpan = (start.first - start.second).distance;
    final endSpan = (end.first - end.second).distance;
    if ((startSpan - endSpan).abs() < 8 ||
        from.first == from.second ||
        to.first == to.second) {
      return;
    }
    _pulse([to.first, to.second], motion);
    pinch(from, to);
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (_contacts.remove(event.pointer) == null) return;
    _pinchStart = _pinchEnd = null;
    _multipleContacts = true;
  }

  void _pulse(List<Offset> points, OxMotionConfig motion) {
    if (!motion.isReduced) {
      setState(() {
        _pulsePoints = points;
        _pulseSequence++;
      });
    }
    OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
  }

  @override
  void didUpdateWidget(_PhoneDisplayPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.controlEpoch != widget.session.controlEpoch ||
        oldWidget.session.width != widget.session.width ||
        oldWidget.session.height != widget.session.height) {
      _pulsePoints = const [];
      _dragStart = null;
      _pinchStart = _pinchEnd = null;
      _contacts.clear();
      _multipleContacts = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final ratio = widget.session.width / widget.session.height;
    final shortcutSpace = widget.reserveShortcuts
        ? _PhoneDisplayKeys.keySize + tokens.spacing.xl
        : 0.0;
    final maxHeight = (MediaQuery.sizeOf(context).height * 0.62 - shortcutSpace)
        .clamp(200.0, 640.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = widget.fillAvailable ? constraints.maxHeight : maxHeight;
        final width = math.min(constraints.maxWidth, height * ratio);
        if (width <= 0) return const SizedBox.shrink();
        final size = Size(width, width / ratio);
        final preview = Center(
          child: SizedBox.fromSize(
            size: size,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: tokens.radius.cardBorderRadius,
                border: Border.all(
                  color: tokens.colors.borderDefault,
                  width: tokens.components.borderThin,
                ),
              ),
              child: ClipRRect(
                borderRadius: tokens.radius.cardBorderRadius,
                child: ColoredBox(
                  color: tokens.colors.readingSurface,
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<ui.Image?>(
                      valueListenable: widget.frame,
                      builder: (context, frame, _) {
                        if (frame == null) {
                          return Padding(
                            padding: EdgeInsets.all(tokens.spacing.cardPadding),
                            child: Center(
                              child: Text(
                                widget.problem ?? '等待副屏画面',
                                textAlign: TextAlign.center,
                                style: tokens.typography.bodyMuted,
                              ),
                            ),
                          );
                        }
                        final onTap = widget.onTap;
                        final onLongPress = widget.onLongPress;
                        final onDragEnd = widget.onSwipe == null
                            ? null
                            : (DragEndDetails details) =>
                                  _onDragEnd(details, size);
                        final onDragStart = onDragEnd == null
                            ? null
                            : _onDragStart;
                        return Semantics(
                          image: true,
                          label: '手机副屏画面',
                          child: Listener(
                            onPointerDown: _pointerDown,
                            onPointerMove: _pointerMove,
                            onPointerCancel: _pointerCancel,
                            onPointerUp: (event) =>
                                _pointerUp(event, size, motion),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              dragStartBehavior: DragStartBehavior.down,
                              onTapUp: onTap == null
                                  ? null
                                  : (details) {
                                      if (_multipleContacts) return;
                                      onTap(
                                        _normalize(details.localPosition, size),
                                      );
                                    },
                              onLongPressStart: onLongPress == null
                                  ? null
                                  : (details) {
                                      if (_multipleContacts) return;
                                      final point = _normalize(
                                        details.localPosition,
                                        size,
                                      );
                                      _pulse([point], motion);
                                      onLongPress(point);
                                    },
                              onVerticalDragStart: onDragStart,
                              onVerticalDragEnd: onDragEnd,
                              onHorizontalDragStart: onDragStart,
                              onHorizontalDragEnd: onDragEnd,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  RawImage(image: frame, fit: BoxFit.fill),
                                  Positioned.fill(
                                    child: _PhoneDisplayAgentGestureMarker(
                                      gesture: widget.agentGesture,
                                      agentName: widget.agentName,
                                    ),
                                  ),
                                  if (_pulsePoints.isNotEmpty &&
                                      !motion.isReduced &&
                                      (onLongPress != null ||
                                          widget.onPinch != null))
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: TweenAnimationBuilder<double>(
                                          key: ValueKey(_pulseSequence),
                                          tween: Tween(begin: 0, end: 1),
                                          duration: motion.scale(
                                            OxMotionSpec.inPageMoveDuration,
                                          ),
                                          curve: OxMotionSpec.enterCurve,
                                          onEnd: () => setState(
                                            () => _pulsePoints = const [],
                                          ),
                                          builder: (context, progress, _) => Opacity(
                                            opacity: 1 - progress,
                                            child: Stack(
                                              children: [
                                                for (final point
                                                    in _pulsePoints)
                                                  Positioned(
                                                    left:
                                                        point.dx * size.width -
                                                        20,
                                                    top:
                                                        point.dy * size.height -
                                                        20,
                                                    child: Transform.scale(
                                                      scale:
                                                          0.55 +
                                                          0.45 * progress,
                                                      child: SizedBox.square(
                                                        dimension: 40,
                                                        child: DecoratedBox(
                                                          decoration: BoxDecoration(
                                                            shape:
                                                                BoxShape.circle,
                                                            border: Border.all(
                                                              color: tokens
                                                                  .colors
                                                                  .brandPrimary,
                                                              width: 2,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return AnimatedSize(
          alignment: Alignment.topCenter,
          duration: motion.expandDuration,
          curve: OxMotionSpec.expandCollapseCurve,
          child: preview,
        );
      },
    );
  }
}

class _PhoneDisplayAgentGestureMarker extends StatelessWidget {
  const _PhoneDisplayAgentGestureMarker({
    required this.gesture,
    required this.agentName,
  });

  final ValueNotifier<_PhoneDisplayGestureTrace?> gesture;
  final String agentName;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final tokens = OxThemeScope.of(context);
    const showDuration = Duration(milliseconds: 660);
    return IgnorePointer(
      child: ValueListenableBuilder<_PhoneDisplayGestureTrace?>(
        valueListenable: gesture,
        builder: (context, trace, _) {
          if (trace == null) return const SizedBox.shrink();
          final verb = switch (trace.event.kind) {
            'longPress' => '长按副屏',
            'swipe' => '滑动副屏',
            'pinch' => '双指缩放副屏',
            _ => '点按副屏',
          };
          final cursor = LayoutBuilder(
            builder: (context, constraints) {
              final point = trace.primary.last;
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final x = point.dx * width;
              final y = point.dy * height;
              final nameWidth = math.min(144.0, width - 12);
              final below = y < height * 0.77;
              final caption = tokens.typography.bodyMuted;
              return Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _PhoneDisplayTouchPainter(
                      primary: trace.primary,
                      secondary: trace.secondary,
                      ink: tokens.colors.brandPrimary,
                      outline: tokens.colors.glassHighlight,
                    ),
                  ),
                  if (nameWidth > 20)
                    Positioned(
                      left: (x + 14).clamp(6.0, width - nameWidth - 6),
                      top: below ? y + 14 : null,
                      bottom: below ? null : height - y + 10,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: nameWidth),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.colors.readingSurface.withValues(
                              alpha: 0.94,
                            ),
                            border: Border.all(
                              color: tokens.colors.borderDefault,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            child: Text(
                              agentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: caption.copyWith(
                                color: tokens.colors.contentPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
          return Semantics(
            container: true,
            label: '$agentName $verb',
            child: ExcludeSemantics(
              child: trace.event.phase == 'active'
                  ? cursor
                  : TweenAnimationBuilder<double>(
                      key: ValueKey(trace.event.operationId),
                      duration: motion.isReduced
                          ? showDuration
                          : motion.scale(showDuration),
                      tween: Tween(begin: 0, end: 1),
                      onEnd: () {
                        if (identical(gesture.value, trace)) {
                          gesture.value = null;
                        }
                      },
                      child: cursor,
                      builder: (context, time, child) => Opacity(
                        opacity: motion.isReduced
                            ? 1
                            : (1.35 * (1 - time)).clamp(0.0, 1.0),
                        child: child,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _PhoneDisplayTouchPainter extends CustomPainter {
  const _PhoneDisplayTouchPainter({
    required this.primary,
    required this.secondary,
    required this.ink,
    required this.outline,
  });

  final List<Offset> primary, secondary;
  final Color ink, outline;

  @override
  void paint(Canvas canvas, Size size) {
    Offset position(Offset point) =>
        Offset(point.dx * size.width, point.dy * size.height);
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.4;
    final edge = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4.8;
    for (final points in [primary, secondary]) {
      if (points.isEmpty) continue;
      final start = position(points.first);
      final path = Path()..moveTo(start.dx, start.dy);
      for (final point in points.skip(1)) {
        final next = position(point);
        path.lineTo(next.dx, next.dy);
      }
      canvas.drawPath(path, edge);
      canvas.drawPath(path, line);
      if (identical(points, secondary)) {
        final point = position(points.last);
        canvas.drawCircle(point, 8, edge);
        canvas.drawCircle(point, 8, line);
      }
    }
    final p = position(primary.last);
    final cursor = Path()
      ..moveTo(p.dx, p.dy)
      ..lineTo(p.dx + 17, p.dy + 12)
      ..lineTo(p.dx + 10, p.dy + 13)
      ..lineTo(p.dx + 8, p.dy + 20)
      ..close();
    canvas.drawPath(cursor, edge..strokeWidth = 3.5);
    canvas.drawPath(cursor, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_PhoneDisplayTouchPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.ink != ink ||
      oldDelegate.outline != outline;
}

class _PhoneDisplayKeys extends StatelessWidget {
  const _PhoneDisplayKeys({required this.onPress});

  final ValueChanged<OxPhoneDisplayKey>? onPress;
  static const keySize = 44.0;

  static const _keys = {
    OxPhoneDisplayKey.left: Icons.arrow_back_rounded,
    OxPhoneDisplayKey.right: Icons.arrow_forward_rounded,
    OxPhoneDisplayKey.up: Icons.arrow_upward_rounded,
    OxPhoneDisplayKey.down: Icons.arrow_downward_rounded,
    OxPhoneDisplayKey.backspace: Icons.backspace_outlined,
    OxPhoneDisplayKey.enter: Icons.keyboard_return_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final colors = tokens.colors;
    final ink = MediaQuery.highContrastOf(context)
        ? colors.contentPrimary
        : colors.brandPrimary;
    return Center(
      child: OxGlassSurface(
        borderRadius: tokens.radius.capsuleBorderRadius,
        blurSigma: 12,
        tintColor: colors.surface.withValues(alpha: 0.82),
        fallbackColor: colors.surface,
        borderColor: colors.borderDefault,
        padding: EdgeInsets.symmetric(horizontal: tokens.spacing.xs),
        child: Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final MapEntry(:key, :value) in _keys.entries)
              OxIconButton(
                icon: value,
                minSize: keySize,
                color: ink,
                semanticLabel: '副屏${key.label}',
                tooltip: key.label,
                onPressed: onPress == null ? null : () => onPress!(key),
              ),
          ],
        ),
      ),
    );
  }
}
