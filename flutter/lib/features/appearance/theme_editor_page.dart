import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ThemeEditorPage extends StatefulWidget {
  const ThemeEditorPage({super.key});

  @override
  State<ThemeEditorPage> createState() => _ThemeEditorPageState();
}

class _ThemeEditorPageState extends State<ThemeEditorPage> {
  String _mood = '暖纸朱砂';
  double _radius = 12.0;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '主题编辑器',
      subtitle: '按氛围而非调色盘微调',
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('实时预览 · $_mood', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text('圆角 ${_radius.round()}dp · 令牌驱动渲染', style: t.typography.bodyMuted),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Wrap(
          spacing: sp.sm,
          runSpacing: sp.sm,
          children: <String>['暖纸朱砂', '深空冰蓝', '荧光终端'].map((m) {
            return OxButton(
              label: m,
              tone: _mood == m ? OxButtonTone.primary : OxButtonTone.secondary,
              onPressed: () => setState(() => _mood = m),
            );
          }).toList(),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('卡片圆角：${_radius.round()}dp', style: t.typography.label),
              Slider(
                value: _radius,
                min: 2,
                max: 24,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _radius = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
