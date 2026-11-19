import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 分段控件单项定义。
@immutable
class OxSegmentItem<T> {
  const OxSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 统一带弹簧滑块动效的分段切换控件。
///
/// 选项数量 <= 4 且窄屏不发生文字截断时显示连续滑动弹簧胶囊栏；
/// 选项较多或大字号窄屏下自动切换为等高圆角包裹标签组，确保零溢出且完整可读。
class OxSegmentedControl<T> extends StatefulWidget {
  const OxSegmentedControl({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.allowSlidingBar = true,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final bool allowSlidingBar;

  @override
  State<OxSegmentedControl<T>> createState() => _OxSegmentedControlState<T>();
}

class _OxSegmentedControlState<T> extends State<OxSegmentedControl<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideCtrl;
  double _fromIndex = 0.0;
  double _toIndex = 0.0;

  int get _activeIndex {
    final idx =
        widget.items.indexWhere((element) => element.value == widget.selectedValue);
    return idx >= 0 ? idx : 0;
  }

  @override
  void initState() {
    super.initState();
    _fromIndex = _activeIndex.toDouble();
    _toIndex = _fromIndex;
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(OxSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIdx = _activeIndex.toDouble();
    if ((nextIdx - _toIndex).abs() > 0.001) {
      final motion = OxMotionScope.of(context);
      _fromIndex = _currentIndex;
      _toIndex = nextIdx;
      final duration = motion.scale(const Duration(milliseconds: 240));
      if (duration == Duration.zero) {
        _slideCtrl.value = 1.0;
      } else {
        _slideCtrl.duration = duration;
        _slideCtrl.forward(from: 0.0);
      }
    }
  }

  double get _currentIndex {
    final v = Curves.easeOutBack.transform(_slideCtrl.value.clamp(0.0, 1.0));
    return ui.lerpDouble(_fromIndex, _toIndex, v) ?? _toIndex;
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  bool _canFitSlidingBar(
    BuildContext context,
    OxThemeTokens t,
    double maxWidth,
  ) {
    if (!widget.allowSlidingBar ||
        widget.items.isEmpty ||
        widget.items.length > 4 ||
        !maxWidth.isFinite) {
      return false;
    }
    const double innerPad = 6.0;
    final double slotWidth = (maxWidth - innerPad) / widget.items.length;
    if (slotWidth < 68.0) return false;

    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection dir = Directionality.of(context);
    final TextStyle probeStyle = t.typography.body.copyWith(
      fontSize: 13.0,
      fontWeight: FontWeight.w600,
    );

    for (final item in widget.items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: probeStyle),
        maxLines: 1,
        textScaler: scaler,
        textDirection: dir,
      )..layout();
      final double needed = painter.width + (item.icon != null ? 24.0 : 14.0);
      painter.dispose();
      if (needed > slotWidth) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final t = OxThemeScope.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (_canFitSlidingBar(context, t, constraints.maxWidth)) {
          return _buildSlidingBar(context, t, constraints.maxWidth);
        }
        return OxChoiceChipGroup<T>(
          items: widget.items,
          selectedValue: widget.selectedValue,
          onChanged: widget.onChanged,
        );
      },
    );
  }

  Widget _buildSlidingBar(
    BuildContext context,
    OxThemeTokens t,
    double totalWidth,
  ) {
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isPaper = t.id == 'paper_ink';
    final int count = widget.items.length;
    const double trackPad = 3.0;
    const double visualTrackH = 38.0;
    final double innerW = math.max(0.0, totalWidth - trackPad * 2);
    final double slotW = innerW / count;

    final trackBg = isPaper ? const Color(0xFFEFE9DD) : c.surfaceSubtle;
    final trackBorder = isPaper ? const Color(0xFFE2D8C8) : c.border;
    final thumbBg = isPaper ? const Color(0xFFFFFCF7) : c.surfaceElevated;
    final thumbBorder = isPaper
        ? const Color(0x18241E18)
        : c.accent.withValues(alpha: 0.35);

    return Semantics(
      container: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44.0),
        child: Center(
          child: Container(
            width: totalWidth,
            height: visualTrackH + trackPad * 2,
            padding: const EdgeInsets.all(trackPad),
            decoration: BoxDecoration(
              color: trackBg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: trackBorder),
            ),
            child: Stack(
              children: [
                AnimatedBuilder(
                  animation: _slideCtrl,
                  builder: (context, _) {
                    final idx = _currentIndex.clamp(0.0, (count - 1).toDouble());
                    final travel = (_toIndex - _fromIndex).abs();
                    final stretch = math.sin(_slideCtrl.value * math.pi) *
                        math.min(10.0, travel * 4.5);
                    final double left = (idx * slotW - stretch * 0.5)
                        .clamp(0.0, math.max(0.0, innerW - slotW))
                        .toDouble();
                    final double pillW = (slotW + stretch)
                        .clamp(slotW, math.max(slotW, innerW - left))
                        .toDouble();
                    return Positioned(
                      left: left,
                      top: 0,
                      bottom: 0,
                      width: pillW,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: thumbBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: thumbBorder, width: 0.8),
                          boxShadow: [
                            BoxShadow(
                              color: isPaper
                                  ? const Color(0x142A2118)
                                  : const Color(0x2E000000),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                Row(
                  children: [
                    for (final item in widget.items)
                      Expanded(
                        child: _SegmentSlotButton(
                          label: item.label,
                          icon: item.icon,
                          selected: item.value == widget.selectedValue,
                          onTap: () {
                            if (item.value == widget.selectedValue) return;
                            OxHaptics.trigger(
                              OxHapticKind.select,
                              enabled: motion.hapticsEnabled,
                            );
                            widget.onChanged(item.value);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentSlotButton extends StatelessWidget {
  const _SegmentSlotButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 14,
                      color: selected ? c.accent : c.inkSecondary,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.body.copyWith(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? c.inkPrimary : c.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 多项单选胶囊组（用于协议列表、模型标签、Agent 选择等超过 4 项或需自适应换行的场景）。
class OxChoiceChipGroup<T> extends StatelessWidget {
  const OxChoiceChipGroup({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.trailing,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return Wrap(
      spacing: sp.sm,
      runSpacing: sp.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final item in items)
          _ChoiceChipItem(
            label: item.label,
            icon: item.icon,
            selected: item.value == selectedValue,
            onTap: () => onChanged(item.value),
          ),
        ?trailing,
      ],
    );
  }
}

class _ChoiceChipItem extends StatefulWidget {
  const _ChoiceChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ChoiceChipItem> createState() => _ChoiceChipItemState();
}

class _ChoiceChipItemState extends State<_ChoiceChipItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isPaper = t.id == 'paper_ink';

    final bg = widget.selected
        ? (isPaper ? const Color(0xFFFDF8F0) : c.accentSoft)
        : (isPaper ? const Color(0xFFF1EBE0) : c.surfaceSubtle);
    final borderColor = widget.selected
        ? c.accent.withValues(alpha: 0.72)
        : (isPaper ? const Color(0xFFE0D6C6) : c.border);
    final fg = widget.selected
        ? (isPaper ? const Color(0xFF7B311B) : c.accent)
        : c.inkPrimary;

    final scaleDur = _pressed
        ? motion.scale(const Duration(milliseconds: 90))
        : motion.scale(const Duration(milliseconds: 180));

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {
            OxHaptics.trigger(
              OxHapticKind.select,
              enabled: motion.hapticsEnabled,
            );
            widget.onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 42.0),
            child: Center(
              widthFactor: 1.0,
              child: AnimatedScale(
                scale: (_pressed && scaleDur > Duration.zero) ? 0.965 : 1.0,
                duration: scaleDur,
                curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
                child: AnimatedContainer(
                  duration: motion.scale(const Duration(milliseconds: 160)),
                  curve: Curves.easeOutCubic,
                  constraints: const BoxConstraints(minHeight: 34.0),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: borderColor,
                      width: 1.0,
                    ),
                    boxShadow: widget.selected
                        ? [
                            BoxShadow(
                              color: c.accent.withValues(alpha: 0.10),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(widget.icon, size: 14, color: fg),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.body.copyWith(
                            fontSize: 13.0,
                            height: 1.25,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: fg,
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
      ),
    );
  }
}
