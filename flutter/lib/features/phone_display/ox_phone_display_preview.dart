part of 'ox_phone_display_page.dart';

class _PhoneDisplayPreview extends StatefulWidget {
  const _PhoneDisplayPreview({
    super.key,
    required this.session,
    required this.frame,
    required this.problem,
    this.onTap,
    this.onSwipe,
  });

  final OxPhoneDisplaySession session;
  final ValueListenable<ui.Image?> frame;
  final String? problem;
  final ValueChanged<Offset>? onTap;
  final void Function(Offset from, Offset to)? onSwipe;

  @override
  State<_PhoneDisplayPreview> createState() => _PhoneDisplayPreviewState();
}

class _PhoneDisplayPreviewState extends State<_PhoneDisplayPreview> {
  Offset? _dragStart;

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
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final ratio = widget.session.width / widget.session.height;
    final maxHeight = (MediaQuery.sizeOf(context).height * 0.62).clamp(
      200.0,
      640.0,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth, maxHeight * ratio);
        final size = Size(width, width / ratio);
        return Center(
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
                            onVerticalDragStart: onDragStart,
                            onVerticalDragEnd: onDragEnd,
                            onHorizontalDragStart: onDragStart,
                            onHorizontalDragEnd: onDragEnd,
                            child: RawImage(image: frame, fit: BoxFit.fill),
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
      },
    );
  }
}
