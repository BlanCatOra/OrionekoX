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
    required this.description,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: t.typography.label.copyWith(color: c.contentPrimary),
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
            Container(
              padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: 2),
              decoration: BoxDecoration(
                color: c.surfaceMuted,
                borderRadius: t.radius.chipBorderRadius,
                border: Border.all(color: c.borderSubtle),
              ),
              child: Text(
                valueLabel,
                style: t.typography.mono.copyWith(
                  fontSize: 11.5,
                  color: c.contentPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          description,
          style: t.typography.topBarSubtitle.copyWith(
            color: c.contentSecondary,
            height: 1.35,
          ),
        ),
        Slider(
          key: sliderKey,
          value: clamped,
          min: min,
          max: max,
          divisions: divisions,
          activeColor: activeColor ?? c.brandPrimary,
          inactiveColor: c.controlTrack,
          onChanged: onChanged,
        ),
        if (lowHint != null || highHint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: <Widget>[
                if (lowHint != null)
                  Text(
                    lowHint!,
                    style: t.typography.topBarSubtitle.copyWith(
                      fontSize: 10.5,
                      color: c.inkMuted,
                    ),
                  ),
                const Spacer(),
                if (highHint != null)
                  Text(
                    highHint!,
                    style: t.typography.topBarSubtitle.copyWith(
                      fontSize: 10.5,
                      color: c.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
