part of 'ox_phone_display_page.dart';

class _PhoneDisplayPreview extends StatefulWidget {
  const _PhoneDisplayPreview({
    super.key,
    required this.session,
    required this.frame,
    required this.problem,
    required this.reserveShortcuts,
    this.onTap,
    this.onLongPress,
    this.onSwipe,
  });

  final OxPhoneDisplaySession session;
  final ValueListenable<ui.Image?> frame;
  final String? problem;
  final bool reserveShortcuts;
  final ValueChanged<Offset>? onTap;
  final ValueChanged<Offset>? onLongPress;
  final void Function(Offset from, Offset to)? onSwipe;

  @override
  State<_PhoneDisplayPreview> createState() => _PhoneDisplayPreviewState();
}

class _PhoneDisplayPreviewState extends State<_PhoneDisplayPreview> {
  Offset? _dragStart;
  Offset? _holdPosition;
  int _holdSequence = 0;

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
    if (start == null || widget.frame.value == null) return;
    widget.onSwipe?.call(
      _normalize(start, size),
      _normalize(details.localPosition, size),
    );
  }

  @override
  void didUpdateWidget(_PhoneDisplayPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.controlEpoch != widget.session.controlEpoch) {
      _holdPosition = null;
      _dragStart = null;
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
        final width = math.min(constraints.maxWidth, maxHeight * ratio);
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
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            dragStartBehavior: DragStartBehavior.down,
                            onTapUp: onTap == null
                                ? null
                                : (details) => onTap(
                                    _normalize(details.localPosition, size),
                                  ),
                            onLongPressStart: onLongPress == null
                                ? null
                                : (details) {
                                    final point = _normalize(
                                      details.localPosition,
                                      size,
                                    );
                                    if (!motion.isReduced) {
                                      setState(() {
                                        _holdPosition = point;
                                        _holdSequence++;
                                      });
                                    }
                                    OxHaptics.trigger(
                                      OxHapticKind.tap,
                                      enabled: motion.hapticsEnabled,
                                    );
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
                                if (_holdPosition case final point?
                                    when !motion.isReduced &&
                                        onLongPress != null)
                                  Positioned(
                                    left: point.dx * size.width - 20,
                                    top: point.dy * size.height - 20,
                                    child: IgnorePointer(
                                      child: TweenAnimationBuilder<double>(
                                        key: ValueKey(_holdSequence),
                                        tween: Tween(begin: 0, end: 1),
                                        duration: motion.scale(
                                          OxMotionSpec.inPageMoveDuration,
                                        ),
                                        curve: OxMotionSpec.enterCurve,
                                        onEnd: () => setState(
                                          () => _holdPosition = null,
                                        ),
                                        builder: (context, progress, child) =>
                                            Opacity(
                                              opacity: 1 - progress,
                                              child: Transform.scale(
                                                scale: 0.55 + 0.45 * progress,
                                                child: child,
                                              ),
                                            ),
                                        child: SizedBox.square(
                                          dimension: 40,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color:
                                                    tokens.colors.brandPrimary,
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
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
