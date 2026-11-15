import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FontSettingsPage extends StatefulWidget {
  const FontSettingsPage({super.key});

  @override
  State<FontSettingsPage> createState() => _FontSettingsPageState();
}

class _FontSettingsPageState extends State<FontSettingsPage> {
  double _scale = 1.0;
  double _lineHeight = 1.45;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '字体设置',
      subtitle: '缩放 ${_scale.toStringAsFixed(2)}x · 行高 ${_lineHeight.toStringAsFixed(2)}',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '正文预览：保持简洁与可读性。',
                style: t.typography.body.copyWith(
                  fontSize: 14 * _scale,
                  height: _lineHeight,
                ),
              ),
              SizedBox(height: sp.sm),
              Text(
                'code_preview: OxThemeScope.of(context);',
                style: t.typography.mono.copyWith(fontSize: 12.5 * _scale),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('字号缩放', style: t.typography.label),
              Slider(
                value: _scale,
                min: 0.85,
                max: 1.3,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _scale = v),
              ),
              Text('行高倍率', style: t.typography.label),
              Slider(
                value: _lineHeight,
                min: 1.2,
                max: 1.8,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _lineHeight = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
