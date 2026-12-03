import 'dart:math' as math;

import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_horizontal_scroll_fade.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';

/// 用于在同一页面内切换内容视图。
class OxNavigationTabs<T> extends StatefulWidget {
  const OxNavigationTabs({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;

  @override
  State<OxNavigationTabs<T>> createState() => _OxNavigationTabsState<T>();
}

class _OxNavigationTabsState<T> extends State<OxNavigationTabs<T>> {
  final _scroll = ScrollController();
  ({double start, double width, double viewport})? _selectedBounds;
  final _labelWidths = <String, double>{};
  (TextStyle, TextScaler, TextDirection, Locale?)? _fontSettings;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  void _fontsChanged() {
    setState(_labelWidths.clear);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _revealSelected(double start, double width, double viewport) {
    final bounds = (start: start, width: width, viewport: viewport);
    if (_selectedBounds == bounds) return;
    _selectedBounds = bounds;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectedBounds != bounds || !_scroll.hasClients) {
        return;
      }
      final position = _scroll.position;
      final end = start + width;
      final visibleEnd = position.pixels + position.viewportDimension;
      final offset = start < position.pixels
          ? start
          : end > visibleEnd
          ? end - position.viewportDimension
          : position.pixels;
      final target = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - target).abs() < 0.5) return;
      final motion = OxMotionScope.of(context);
      final duration = motion.scale(OxMotionSpec.moveDuration);
      if (duration == Duration.zero || !TickerMode.valuesOf(context).enabled) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: duration,
          curve: OxMotionSpec.standardCurve,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      _selectedBounds = null;
      _labelWidths.clear();
      return const SizedBox.shrink();
    }
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = t.typography.label.copyWith(fontWeight: FontWeight.w600);
    final locale = Localizations.maybeLocaleOf(context);
    final settings = (style, scaler, direction, locale);
    if (_fontSettings != settings) {
      _fontSettings = settings;
      _labelWidths.clear();
    }
    final labels = {for (final item in widget.items) item.label};
    _labelWidths.removeWhere((label, _) => !labels.contains(label));
    for (final label in labels) {
      _labelWidths.putIfAbsent(label, () {
        final painter = TextPainter(
          text: TextSpan(text: label, style: style),
          textScaler: scaler,
          textDirection: direction,
          locale: locale,
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble();
        painter.dispose();
        return width;
      });
    }
    final padding = t.spacing.sm;
    final height = math.max(
      44.0,
      scaler.scale(style.fontSize ?? 14) * 1.4 + padding * 2,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = <double>[];
        var total = 0.0;
        double? selectedStart, selectedWidth;
        for (final item in widget.items) {
          final width = math.min(
            constraints.maxWidth,
            math.max(
              44.0,
              _labelWidths[item.label]! +
                  padding * 2 +
                  (item.icon == null ? 0 : 20),
            ),
          );
          if (item.value == widget.selectedValue) {
            selectedStart = total;
            selectedWidth = width;
          }
          widths.add(width);
          total += width;
        }
        if (selectedStart != null) {
          _revealSelected(selectedStart, selectedWidth!, constraints.maxWidth);
        }

        return OxHorizontalScrollFade(
          controller: _scroll,
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, item) in widget.items.indexed)
                        Semantics(
                          button: true,
                          selected: item.value == widget.selectedValue,
                          child: InkWell(
                            onTap: () {
                              if (item.value == widget.selectedValue) return;
                              OxHaptics.trigger(
                                OxHapticKind.select,
                                enabled: motion.hapticsEnabled,
                              );
                              widget.onChanged(item.value);
                            },
                            child: SizedBox(
                              width: widths[index],
                              height: height,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: padding,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (item.icon != null) ...[
                                      Icon(
                                        item.icon,
                                        size: 16,
                                        color: t.colors.contentSecondary,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: style.copyWith(
                                          color:
                                              item.value == widget.selectedValue
                                              ? t.colors.contentPrimary
                                              : t.colors.contentSecondary,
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
                  if (selectedStart != null)
                    _OxElasticUnderline(
                      start: selectedStart + padding,
                      end: selectedStart + selectedWidth! - padding,
                      color: t.colors.brandPrimary,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OxElasticUnderline extends StatefulWidget {
  const _OxElasticUnderline({
    required this.start,
    required this.end,
    required this.color,
  });

  final double start;
  final double end;
  final Color color;

  @override
  State<_OxElasticUnderline> createState() => _OxElasticUnderlineState();
}

class _OxElasticUnderlineState extends State<_OxElasticUnderline>
    with TickerProviderStateMixin {
  late final _start = AnimationController.unbounded(
    vsync: this,
    value: widget.start,
  );
  late final _end = AnimationController.unbounded(
    vsync: this,
    value: widget.end,
  );
  late final _edges = Listenable.merge([_start, _end]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!OxMotionScope.of(context).physicsEnabled) {
      _start.value = widget.start;
      _end.value = widget.end;
    }
  }

  @override
  void didUpdateWidget(covariant _OxElasticUnderline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.start == widget.start && oldWidget.end == widget.end) return;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _start.value = widget.start;
      _end.value = widget.end;
      return;
    }
    final forward = widget.start + widget.end >= _start.value + _end.value;
    void move(AnimationController edge, double target, {required bool leads}) {
      final spring = motion.scaleSpring(
        leads ? OxMotionSpec.tactileSpring : OxMotionSpec.gentleSpring,
      );
      edge.animateWith(
        ScrollSpringSimulation(spring, edge.value, target, edge.velocity),
      );
    }

    move(_start, widget.start, leads: !forward);
    move(_end, widget.end, leads: forward);
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _edges,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
    builder: (context, child) => PositionedDirectional(
      bottom: 0,
      start: _start.value,
      width: math.max(0.0, _end.value - _start.value),
      height: 2,
      child: child!,
    ),
  );
}
