import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 带语义说明、可选渐变轨道与默认值重置能力的统一参数滑块控件。
///
/// 避免仅暴露裸露数字：始终展示参数名称、等宽对齐格式化数值与人类可读的作用说明，
/// 可选提供「重置默认」快捷操作（≥36dp 视觉 / ≥44dp 触控高度）以及光谱/渐变轨道。
class OxParameterSlider extends StatelessWidget {
  const OxParameterSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    String? valueLabel,
    this.formatValue,
    this.onChangeEnd,
    this.description = '',
    this.divisions,
    this.defaultValue,
    this.sliderKey,
    this.activeColor,
    this.trackGradient,
    this.lowHint,
    this.highHint,
  }) : _valueLabel = valueLabel,
       assert(valueLabel != null || formatValue != null);

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  /// 当前数值的格式化展示文本（如 `0.30`、`1.20x`、`14dp`）。
  final String? _valueLabel;
  final String Function(double)? formatValue;
  String get valueLabel =>
      formatValue?.call(value.clamp(min, max)) ?? _valueLabel!;

  /// 参数作用的简短说明（支持随当前值动态生成）。
  final String description;

  final int? divisions;

  /// 若提供且当前值偏离默认值，显示一键重置为默认值按钮。
  final double? defaultValue;

  /// 透传至内部 [Slider] 的 key，便于测试或状态定位。
  final Key? sliderKey;

  final Color? activeColor;

  /// 可选全轨道渐变（如色相彩虹条、饱和度/亮度滑块）。
  final LinearGradient? trackGradient;

  final String? lowHint;
  final String? highHint;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final clamped = value.clamp(min, max).toDouble();
    final canReset =
        defaultValue != null && (clamped - defaultValue!).abs() > 0.005;

    void reset() {
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      final next = defaultValue!.clamp(min, max).toDouble();
      onChanged(next);
      onChangeEnd?.call(next);
    }

    final sliderAccent =
        activeColor ??
        (t.id == 'obsidian_glass'
            ? Color.lerp(c.brandPrimary, c.accentInk, 0.35)!
            : c.brandPrimary);

    final double bodySize = t.typography.body.fontSize ?? 15.0;
    final double labelFontSize = (bodySize * 0.90).clamp(12.0, 20.0);
    final double valueFontSize = (t.typography.mono.fontSize ?? 13.0).clamp(
      11.5,
      19.0,
    );
    final double hintFontSize =
        ((t.typography.topBarSubtitle.fontSize ?? 12.0) * 1.02).clamp(
          11.0,
          17.0,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  label,
                  style: t.typography.label.copyWith(
                    fontSize: labelFontSize,
                    fontWeight: FontWeight.w600,
                    color: c.contentPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (defaultValue != null) ...[
              IgnorePointer(
                ignoring: !canReset,
                child: AnimatedOpacity(
                  opacity: canReset ? 1.0 : 0.0,
                  duration: motion.microDuration,
                  curve: OxMotionSpec.enterCurve,
                  child: Semantics(
                    button: canReset,
                    container: true,
                    excludeSemantics: true,
                    onTap: canReset ? reset : null,
                    hidden: !canReset,
                    label: '重置$label为默认值',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: canReset ? reset : null,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 36.0),
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: sp.sm,
                              vertical: sp.xs,
                            ),
                            child: Text(
                              '重置默认',
                              style: t.typography.topBarSubtitle.copyWith(
                                color: c.accentInk,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: sp.xs),
            ],
            // 固定右侧数值占位宽度，确保纵向排布的所有滑块「重置默认」与数值基线绝对齐平
            SizedBox(
              width: 64.0,
              child: Align(
                alignment: Alignment.centerRight,
                child: ExcludeSemantics(
                  child: Text(
                    valueLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: t.typography.mono.copyWith(
                      fontSize: valueFontSize,
                      fontWeight: FontWeight.w600,
                      color: c.contentPrimary,
                      height: 1.2,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (description.isNotEmpty) ...<Widget>[
          const SizedBox(height: 3),
          ExcludeSemantics(
            child: Text(
              description,
              style: t.typography.topBarSubtitle.copyWith(
                fontSize: hintFontSize,
                height: 1.4,
                color: c.contentSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 2),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            padding: const EdgeInsets.symmetric(
              horizontal: 11.0,
              vertical: 6.0,
            ),
            trackHeight: trackGradient != null ? 8.0 : 4.5,
            tickMarkShape: SliderTickMarkShape.noTickMark,
            trackShape: trackGradient != null
                ? _OxGradientSliderTrackShape(
                    gradient: trackGradient!,
                    borderColor: c.borderStrong.withValues(alpha: 0.35),
                  )
                : const RoundedRectSliderTrackShape(),
            thumbShape: _OxRingSliderThumbShape(
              radius: trackGradient != null ? 9.5 : 8.5,
              ringColor: Color.alphaBlend(c.surface, c.canvas),
              ringWidth: 2.5,
              shadowColor: sliderAccent.withValues(alpha: 0.26),
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 17.0),
            activeTrackColor: sliderAccent,
            inactiveTrackColor: c.controlTrack,
            thumbColor: sliderAccent,
            overlayColor: sliderAccent.withValues(alpha: 0.14),
          ),
          child: MergeSemantics(
            child: Semantics(
              label: label,
              hint: description.isEmpty ? null : description,
              child: Slider(
                key: sliderKey,
                semanticFormatterCallback:
                    formatValue ??
                    (next) =>
                        next == clamped ? valueLabel : next.toStringAsFixed(2),
                value: clamped,
                min: min,
                max: max,
                divisions: divisions,
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
          ),
        ),
        if (lowHint != null || highHint != null)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: lowHint == null
                        ? const SizedBox.shrink()
                        : Text(
                            lowHint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: t.typography.topBarSubtitle.copyWith(
                              fontSize: hintFontSize,
                              fontWeight: FontWeight.w500,
                              color: c.contentPrimary.withValues(
                                alpha: t.brightness == Brightness.dark
                                    ? 0.80
                                    : 0.78,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: highHint == null
                        ? const SizedBox.shrink()
                        : Text(
                            highHint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: t.typography.topBarSubtitle.copyWith(
                              fontSize: hintFontSize,
                              fontWeight: FontWeight.w500,
                              color: c.contentPrimary.withValues(
                                alpha: t.brightness == Brightness.dark
                                    ? 0.80
                                    : 0.78,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _OxGradientSliderTrackShape extends SliderTrackShape
    with BaseSliderTrackShape {
  const _OxGradientSliderTrackShape({
    required this.gradient,
    required this.borderColor,
  });

  final LinearGradient gradient;
  final Color borderColor;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (trackRect.width <= 0 || trackRect.height <= 0) return;
    final rrect = RRect.fromRectAndRadius(
      trackRect,
      Radius.circular(trackRect.height / 2),
    );
    final fillPaint = Paint()
      ..shader = gradient.createShader(trackRect)
      ..style = PaintingStyle.fill;
    context.canvas.drawRRect(rrect, fillPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    context.canvas.drawRRect(rrect, borderPaint);
  }
}

class _OxRingSliderThumbShape extends SliderComponentShape {
  const _OxRingSliderThumbShape({
    required this.radius,
    required this.ringColor,
    required this.ringWidth,
    required this.shadowColor,
  });

  final double radius;
  final Color ringColor;
  final double ringWidth;
  final Color shadowColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius + ringWidth);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final outerR = radius + ringWidth;
    final shadowPath = Path()
      ..addOval(
        Rect.fromCircle(center: center + const Offset(0, 1.0), radius: outerR),
      );
    canvas.drawShadow(shadowPath, const Color(0x1F000000), 1.5, true);
    canvas.drawCircle(center, outerR, Paint()..color = ringColor);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = sliderTheme.thumbColor ?? const Color(0xFF9E3B24),
    );
  }
}
