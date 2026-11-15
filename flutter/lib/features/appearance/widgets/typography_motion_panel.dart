import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class TypographyMotionPanel extends StatelessWidget {
  const TypographyMotionPanel({
    super.key,
    required this.config,
    required this.onChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    final weight = config.fontWeightValue >= 600
        ? FontWeight.w600
        : (config.fontWeightValue >= 500 ? FontWeight.w500 : FontWeight.w400);

    return Column(
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('字体与排版', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(sp.sm),
                decoration: BoxDecoration(
                  color: t.colors.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实时排版示例（${config.uiFontFamily}）',
                      style: t.typography.body.copyWith(
                        fontSize: 14 * config.fontScale,
                        height: config.lineHeight,
                        fontWeight: weight,
                      ),
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      'code(${config.monoFontFamily}): OxThemeScope.of(context);',
                      style: t.typography.mono.copyWith(
                        fontSize: 12.5 * config.fontScale,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: <String>['System', 'Noto Sans SC', 'Noto Serif SC']
                    .map((f) {
                  return OxButton(
                    label: '界面: $f',
                    tone: config.uiFontFamily == f
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => onChanged(config.copyWith(uiFontFamily: f)),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.xs),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: <String>['JetBrains Mono', 'Fira Code', 'monospace']
                    .map((m) {
                  return OxButton(
                    label: '代码: $m',
                    tone: config.monoFontFamily == m
                        ? OxButtonTone.primary
                        : OxButtonTone.ghost,
                    onPressed: () =>
                        onChanged(config.copyWith(monoFontFamily: m)),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                children: <int>[400, 500, 600].map((w) {
                  return OxButton(
                    label: '字重 $w',
                    tone: config.fontWeightValue == w
                        ? OxButtonTone.primary
                        : OxButtonTone.ghost,
                    onPressed: () =>
                        onChanged(config.copyWith(fontWeightValue: w)),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.sm),
              Text('字号缩放：${config.fontScale.toStringAsFixed(2)}x',
                  style: t.typography.label),
              Slider(
                value: config.fontScale,
                min: 0.85,
                max: 1.35,
                activeColor: t.colors.accent,
                onChanged: (v) => onChanged(config.copyWith(fontScale: v)),
              ),
              Text('行高倍率：${config.lineHeight.toStringAsFixed(2)}',
                  style: t.typography.label),
              Slider(
                value: config.lineHeight,
                min: 1.2,
                max: 1.8,
                activeColor: t.colors.accent,
                onChanged: (v) => onChanged(config.copyWith(lineHeight: v)),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('动效控制', style: t.typography.sectionTitle),
              OxListTile(
                title: '启用交互动效',
                subtitle: '页面切换、展开折叠与弹层过渡',
                trailing: Switch(
                  value: config.motionEnabled,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => onChanged(config.copyWith(motionEnabled: v)),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                subtitle: '保留状态反馈，移除位移与缩放',
                trailing: Switch(
                  value: config.reduceMotion,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => onChanged(config.copyWith(reduceMotion: v)),
                ),
              ),
              Text('时长倍率：${config.motionScale.toStringAsFixed(1)}x',
                  style: t.typography.label),
              Slider(
                value: config.motionScale,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                activeColor: t.colors.accent,
                onChanged: (v) => onChanged(config.copyWith(motionScale: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
