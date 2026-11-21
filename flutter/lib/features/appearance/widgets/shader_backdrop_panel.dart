import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class ShaderBackdropPanel extends StatelessWidget {
  const ShaderBackdropPanel({
    super.key,
    required this.config,
    required this.onChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;

  String _shaderLabel(OxShaderMaterialKind kind) {
    switch (kind) {
      case OxShaderMaterialKind.none:
        return '关闭着色器';
      case OxShaderMaterialKind.meshGradient:
        return 'Mesh 流体';
      case OxShaderMaterialKind.filmGrain:
        return 'Grain 胶片颗粒';
      case OxShaderMaterialKind.ditherMatrix:
        return 'Dither 抖动网点';
      case OxShaderMaterialKind.liquidMetal:
        return 'Liquid Metal';
    }
  }

  String _tierLabel(OxGlassPerformanceTier tier) {
    switch (tier) {
      case OxGlassPerformanceTier.highLive:
        return '实时 60fps (Impeller)';
      case OxGlassPerformanceTier.balancedStatic:
        return '静态烘焙 (省电)';
      case OxGlassPerformanceTier.offFallback:
        return '纯色降级 (Linux GL 安全)';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('玻璃材质与背景着色器', style: t.typography.sectionTitle),
              ),
              const OxBadge(label: 'FragmentProgram', tone: OxBadgeTone.accent),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            '采用纯背景无缝循环着色器替代 BackdropFilter 抓帧，避免 Linux OpenGL 吞内容问题。',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: sp.sm),
          OxChoiceChipGroup<OxShaderMaterialKind>(
            items: OxShaderMaterialKind.values
                .map(
                  (kind) => OxSegmentItem<OxShaderMaterialKind>(
                    value: kind,
                    label: _shaderLabel(kind),
                  ),
                )
                .toList(),
            selectedValue: config.shaderMaterial,
            onChanged: (kind) =>
                onChanged(config.copyWith(shaderMaterial: kind)),
          ),
          SizedBox(height: sp.md),
          OxParameterSlider(
            label: '玻璃强度',
            value: config.glassStrength.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            defaultValue: 0.65,
            valueLabel: '${(config.glassStrength * 100).round()}%',
            description: '调整半透明浮层与底色背景的融合通透度',
            lowHint: '实底 0%',
            highHint: '通透 100%',
            onChanged: (v) => onChanged(config.copyWith(glassStrength: v)),
          ),
          Text('性能与降级档位', style: t.typography.label),
          SizedBox(height: sp.xs),
          OxSegmentedControl<OxGlassPerformanceTier>(
            items: OxGlassPerformanceTier.values
                .map(
                  (tier) => OxSegmentItem<OxGlassPerformanceTier>(
                    value: tier,
                    label: _tierLabel(tier),
                  ),
                )
                .toList(),
            selectedValue: config.glassTier,
            onChanged: (tier) =>
                onChanged(config.copyWith(glassTier: tier)),
          ),
        ],
      ),
    );
  }
}
