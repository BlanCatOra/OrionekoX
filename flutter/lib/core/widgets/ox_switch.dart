import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 物理弹簧胶囊开关（44x26dp 视觉轨道 + 按压拉伸与 1:1 拖拽拨动，外包 48x48dp 触控区）。
///
/// 底层委托至 [OxSpringSwitch]（`ox_motion`），全部颜色由语义令牌 [OxColorTokens] 驱动，
/// 减弱动态模式下取消过冲直接到位。
class OxSwitch extends StatelessWidget {
  const OxSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final offTrack = isDark
        ? Color.lerp(c.controlTrack, c.contentPrimary, 0.14)!
        : Color.lerp(c.controlTrack, c.contentPrimary, 0.08)!;
    final activeThumb =
        OxContrastAudit.contrastRatio(c.accentOn, c.brandPrimary) >
                OxContrastAudit.contrastRatio(c.controlThumb, c.brandPrimary)
            ? c.accentOn
            : c.controlThumb;

    return OxSpringSwitch(
      value: value,
      onChanged: onChanged,
      semanticLabel: semanticLabel,
      activeTrackColor: c.brandPrimary,
      inactiveTrackColor: offTrack,
      thumbColor: c.controlThumb,
      activeThumbColor: activeThumb,
      disabledTrackColor: c.disabledBg,
      disabledThumbColor: c.contentDisabled,
      activeBorderColor:
          c.contentPrimary.withValues(alpha: isDark ? 0.16 : 0.14),
      inactiveBorderColor:
          c.contentPrimary.withValues(alpha: isDark ? 0.24 : 0.28),
    );
  }
}
