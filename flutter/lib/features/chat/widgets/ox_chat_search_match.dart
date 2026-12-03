import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart'
    show MatrixUtils, RenderAbstractViewport, RenderOffstage, RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';

/// 标出从搜索打开的正文，用排版后的字框定位命中。
class OxChatSearchMatch extends StatefulWidget {
  const OxChatSearchMatch({
    super.key,
    required this.query,
    required this.layoutKey,
    required this.insets,
    required this.color,
    required this.takeReveal,
    required this.child,
  });

  final String query;
  final Object layoutKey;
  final EdgeInsets insets;
  final Color color;
  final bool Function() takeReveal;
  final Widget child;

  @override
  State<OxChatSearchMatch> createState() => _OxChatSearchMatchState();
}

class _OxChatSearchMatchState extends State<OxChatSearchMatch> {
  List<Rect> _boxes = const [];
  bool _measurementScheduled = false;
  bool _revealPending = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.textScalerOf(context);
    Directionality.maybeOf(context);
    _scheduleMeasurement();
  }

  @override
  void didUpdateWidget(OxChatSearchMatch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query ||
        oldWidget.layoutKey != widget.layoutKey ||
        (_revealPending && oldWidget.insets != widget.insets)) {
      _scheduleMeasurement();
    }
  }

  void _scheduleMeasurement() {
    if (_measurementScheduled) return;
    _measurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementScheduled = false;
      if (!mounted) return;
      final body = context.findRenderObject();
      if (body is! RenderBox || !body.attached || !body.hasSize) return;
      final boxes = _matchingBoxes(body);
      if (!listEquals(_boxes, boxes)) setState(() => _boxes = boxes);
      if (_revealPending && boxes.isNotEmpty) _revealMatch(body, boxes);
    });
  }

  List<Rect> _matchingBoxes(RenderBox body) {
    final pattern = OxSearchText.literal(widget.query);
    List<Rect>? result;

    void visit(RenderObject object) {
      // 内嵌滚动区有独立的阅读位置。
      if (result != null ||
          (object is RenderOffstage && object.offstage) ||
          object is RenderAbstractViewport) {
        return;
      }
      if (object is RenderParagraph && object.hasSize) {
        final text = object.text.toPlainText(includeSemanticsLabels: false);
        final match = pattern.firstMatch(text);
        if (match != null) {
          final transform = object.getTransformTo(body);
          final boxes = object
              .getBoxesForSelection(
                TextSelection(baseOffset: match.start, extentOffset: match.end),
              )
              .map((box) => MatrixUtils.transformRect(transform, box.toRect()))
              .where((box) => box.isFinite && !box.isEmpty)
              .toList(growable: false);
          if (boxes.isNotEmpty) {
            result = boxes;
            return;
          }
        }
      }
      object.visitChildren(visit);
    }

    body.visitChildren(visit);
    return result ?? const [];
  }

  void _revealMatch(RenderBox body, List<Rect> boxes) {
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(body);
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (viewport is! RenderBox ||
        !viewport.hasSize ||
        position == null ||
        !position.hasContentDimensions ||
        position.axisDirection != AxisDirection.down) {
      return;
    }
    final top = widget.insets.top;
    final bottom = viewport.size.height - widget.insets.bottom;
    if (bottom <= top) return;
    final toViewport = body.getTransformTo(viewport);
    final bounds = MatrixUtils.transformRect(
      toViewport,
      boxes.reduce((first, next) => first.expandToInclude(next)),
    );
    // 命中超过一屏时从第一行开始阅读。
    final focus = bounds.height <= bottom - top
        ? bounds
        : MatrixUtils.transformRect(toViewport, boxes.first);
    if (!focus.isFinite) return;
    _revealPending = false;
    if (!widget.takeReveal() ||
        position.isScrollingNotifier.value ||
        (focus.top >= top && focus.bottom <= bottom)) {
      return;
    }
    final offset = (position.pixels + focus.center.dy - (top + bottom) / 2)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((position.pixels - offset).abs() > 0.5) position.jumpTo(offset);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scheduleMeasurement();
          return false;
        },
        child: CustomPaint(
          foregroundPainter: _boxes.isEmpty
              ? null
              : _SearchMatchPainter(_boxes, widget.color),
          child: SizeChangedLayoutNotifier(child: widget.child),
        ),
      );
}

class _SearchMatchPainter extends CustomPainter {
  const _SearchMatchPainter(this.boxes, this.color);

  final List<Rect> boxes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final box in boxes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SearchMatchPainter oldDelegate) =>
      color != oldDelegate.color || !listEquals(boxes, oldDelegate.boxes);
}
