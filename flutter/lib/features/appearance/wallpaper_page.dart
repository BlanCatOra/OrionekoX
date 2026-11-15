import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class WallpaperPage extends StatefulWidget {
  const WallpaperPage({super.key});

  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  double _blur = 20.0;
  double _dim = 0.25;
  String _preset = '宣纸纹理';

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '壁纸与背景',
      subtitle: _preset,
      children: [
        Wrap(
          spacing: sp.sm,
          runSpacing: sp.sm,
          children: <String>['宣纸纹理', '深空极光', '纯色无背景'].map((p) {
            return OxButton(
              label: p,
              tone: _preset == p ? OxButtonTone.primary : OxButtonTone.secondary,
              onPressed: () => setState(() => _preset = p),
            );
          }).toList(),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('模糊强度：${_blur.round()}', style: t.typography.label),
              Slider(
                value: _blur,
                min: 0,
                max: 40,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _blur = v),
              ),
              Text('暗化遮罩：${(_dim * 100).round()}%', style: t.typography.label),
              Slider(
                value: _dim,
                min: 0,
                max: 0.8,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _dim = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
