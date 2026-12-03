import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 屏幕内触发搜索的控件边界。
class OxSearchOrigin {
  OxSearchOrigin._(this.bounds, this.viewport);

  final Rect bounds;
  final Size viewport;
  bool _keepsToolbarPosition = false;

  bool get keepsToolbarPosition => _keepsToolbarPosition;

  void keepToolbarPosition() => _keepsToolbarPosition = true;

  static OxSearchOrigin? capture(
    BuildContext context, {
    double? leadingExtent,
  }) {
    final render = context.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) {
      return null;
    }
    final size = render.size;
    final width = math.min(leadingExtent ?? size.width, size.width);
    final start = Directionality.of(context) == TextDirection.rtl
        ? size.width - width
        : 0.0;
    final first = render.localToGlobal(Offset(start, 0));
    final last = render.localToGlobal(Offset(start + width, size.height));
    if (!first.isFinite || !last.isFinite) return null;
    final bounds = Rect.fromPoints(first, last);
    return bounds.isEmpty
        ? null
        : OxSearchOrigin._(bounds, MediaQuery.sizeOf(context));
  }
}

/// 展开过程中保持同一输入框、焦点和放大镜。
class OxSearchField extends StatefulWidget {
  const OxSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onEditingComplete,
    this.focusNode,
    this.autofocus = false,
    this.autofocusBlocked,
    this.origin,
    this.transition,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onEditingComplete;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueListenable<bool>? autofocusBlocked;
  final OxSearchOrigin? origin;
  final Animation<double>? transition;

  @override
  State<OxSearchField> createState() => _OxSearchFieldState();
}

class _OxSearchFieldState extends State<OxSearchField> {
  final _layout = GlobalKey();
  late final _localFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  bool _focusedOnOpen = false;

  @override
  void initState() {
    super.initState();
    widget.autofocusBlocked?.addListener(_requestAutofocus);
    _requestAutofocus();
  }

  @override
  void didUpdateWidget(OxSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autofocusBlocked != oldWidget.autofocusBlocked) {
      oldWidget.autofocusBlocked?.removeListener(_requestAutofocus);
      widget.autofocusBlocked?.addListener(_requestAutofocus);
    }
    _requestAutofocus();
  }

  void _requestAutofocus() {
    if (!widget.autofocus || _focusedOnOpen ||
        widget.autofocusBlocked?.value != false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.autofocus || _focusedOnOpen ||
          widget.autofocusBlocked?.value != false || !_focus.canRequestFocus) {
        return;
      }
      _focusedOnOpen = true;
      _focus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    widget.autofocusBlocked?.removeListener(_requestAutofocus);
    _localFocus.dispose();
    super.dispose();
  }

  Rect? _localOrigin(BuildContext context) {
    final origin = widget.origin;
    if (origin == null ||
        origin.keepsToolbarPosition ||
        origin.viewport != MediaQuery.sizeOf(context)) {
      return null;
    }
    final render = _layout.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) {
      return null;
    }
    return Rect.fromPoints(
      render.globalToLocal(origin.bounds.topLeft),
      render.globalToLocal(origin.bounds.bottomRight),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final colors = theme.colors;
    final motion = OxMotionScope.of(context);
    final body = theme.typography.body;
    final textSize = MediaQuery.textScalerOf(context)
        .scale(body.fontSize ?? 15);
    final height = math.max(44.0, textSize * 1.4 + 14);
    final controller = widget.controller;
    final entrance = motion.physicsEnabled ? widget.transition : null;
    final fill = theme.brightness == Brightness.light
        ? colors.surfaceSubtle
        : colors.surfaceMuted;
    return LayoutBuilder(
      builder: (context, constraints) {
        const iconWidth = 44.0;
        final target = Rect.fromLTWH(0, 0, constraints.maxWidth, height);
        return SizedBox(
          key: _layout,
          height: height,
          child: AnimatedBuilder(
            animation: Listenable.merge([entrance, controller, _focus]),
            child: TextField(
              controller: controller,
              focusNode: _focus,
              autofocus: widget.autofocus && widget.autofocusBlocked == null,
              textInputAction: TextInputAction.search,
              style: body.copyWith(color: colors.contentPrimary),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: widget.hint,
                hintMaxLines: 1,
                hintStyle: theme.typography.bodyMuted.copyWith(
                  color: colors.contentSecondary,
                ),
              ),
              onChanged: widget.onChanged,
              onEditingComplete: widget.onEditingComplete,
            ),
            builder: (context, field) {
              final p = entrance?.value.clamp(0.0, 1.0) ?? 1.0;
              final from = p < 1 ? _localOrigin(context) : null;
              final rect = from == null ? target : Rect.lerp(from, target, p)!;
              final showing = from == null ? 1.0 : p;
              final editable =
                  showing == 1 || (showing > 0.66 && rect.width > 92);
              final edge = _focus.hasFocus
                  ? colors.brandPrimary
                  : colors.borderDefault;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: Material(
                      color: fill.withValues(alpha: showing),
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: edge.withValues(alpha: showing * 0.8),
                          width: theme.components.borderThin,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          SizedBox(
                            width: math.min(iconWidth, rect.width),
                            height: rect.height,
                            child: InkWell(
                              onTap: editable ? _focus.requestFocus : null,
                              child: Icon(
                                Icons.search_rounded,
                                size: 21,
                                color: colors.contentOnCanvas.withValues(
                                  alpha: 0.78,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: IgnorePointer(
                              ignoring: !editable,
                              child: ExcludeSemantics(
                                excluding: !editable,
                                child: Opacity(
                                  opacity: editable
                                      ? ((showing - 0.66) / 0.34)
                                            .clamp(0, 1)
                                            .toDouble()
                                      : 0,
                                  child: Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 8,
                                    ),
                                    child: field,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (editable &&
                              rect.width >= 156 &&
                              controller.text.isNotEmpty)
                            IconButton(
                              tooltip: '清空搜索',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                controller.clear();
                                widget.onChanged('');
                                _focus.requestFocus();
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
