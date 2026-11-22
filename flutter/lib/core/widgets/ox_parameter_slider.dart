import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 带语义说明与默认值重置能力的统一参数滑块控件。
///
/// 避免仅暴露裸露数字：始终展示参数名称、格式化数值与人类可读的作用说明，
/// 可选提供「恢复默认」快捷操作。
class OxParameterSlider extends StatelessWidget {
  const OxParameterSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.valueLabel,
    this.description = '',
    this.divisions,
    this.defaultValue,
    this.sliderKey,
    this.activeColor,
    this.lowHint,
    this.highHint,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  /// 当前数值的格式化展示文本（如 `0.30`、`1.20x`、`14dp`）。
  final String valueLabel;

  /// 参数作用的简短说明（支持随当前值动态生成）。
  final String description;

  final int? divisions;

  /// 若提供且当前值偏离默认值，显示一键重置为默认值按钮。
  final double? defaultValue;

  /// 透传至内部 [Slider] 的 key，便于测试或状态定位。
  final Key? sliderKey;

  final Color? activeColor;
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

    final sliderAccent = activeColor ??
        (t.id == 'obsidian_glass'
            ? Color.lerp(c.brandPrimary, c.accentInk, 0.35)!
            : c.brandPrimary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: t.typography.label.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: c.contentPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (canReset) ...[
              Semantics(
                button: true,
                label: '重置$label为默认值',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    OxHaptics.trigger(
                      OxHapticKind.select,
                      enabled: motion.hapticsEnabled,
                    );
                    onChanged(defaultValue!.clamp(min, max).toDouble());
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: sp.xs + 2,
                      vertical: sp.xxs,
                    ),
                    child: Text(
                      '重置默认',
                      style: t.typography.topBarSubtitle.copyWith(
                        color: c.accentInk,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: sp.xs),
            ],
            // 只读数值改用无容器等宽数字呈现，避免与页面真实可点按钮产生交互暗示混淆
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                valueLabel,
                style: t.typography.mono.copyWith(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w600,
                  color: c.contentPrimary,
                  height: 1.2,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (description.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            description,
            style: t.typography.bodyMuted.copyWith(
              color: c.contentSecondary,
            ),
          ),
        ],
        const SizedBox(height: 2),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 11.0, vertical: 6.0),
            trackHeight: 4.5,
            thumbShape: _OxRingSliderThumbShape(
              radius: 8.5,
              ringColor: Color.alphaBlend(c.surface, c.canvas),
              ringWidth: 2.5,
              shadowColor: sliderAccent.withValues(alpha: 0.26),
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16.0),
            activeTrackColor: sliderAccent,
            inactiveTrackColor: c.controlTrack,
            thumbColor: sliderAccent,
            overlayColor: sliderAccent.withValues(alpha: 0.14),
          ),
          child: Slider(
            key: sliderKey,
            value: clamped,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        if (lowHint != null || highHint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Row(
              children: <Widget>[
                if (lowHint != null)
                  Text(
                    lowHint!,
                    style: t.typography.topBarSubtitle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: c.contentPrimary.withValues(
                        alpha: t.brightness == Brightness.dark ? 0.80 : 0.78,
                      ),
                    ),
                  ),
                const Spacer(),
                if (highHint != null)
                  Text(
                    highHint!,
                    style: t.typography.topBarSubtitle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: c.contentPrimary.withValues(
                        alpha: t.brightness == Brightness.dark ? 0.80 : 0.78,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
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
      ..addOval(Rect.fromCircle(center: center + const Offset(0, 1.0), radius: outerR));
    canvas.drawShadow(shadowPath, const Color(0x1F000000), 1.5, true);
    canvas.drawCircle(center, outerR, Paint()..color = ringColor);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = sliderTheme.thumbColor ?? const Color(0xFF9E3B24),
    );
  }
}
