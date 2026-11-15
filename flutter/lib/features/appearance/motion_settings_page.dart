import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MotionSettingsPage extends StatefulWidget {
  const MotionSettingsPage({super.key});

  @override
  State<MotionSettingsPage> createState() => _MotionSettingsPageState();
}

class _MotionSettingsPageState extends State<MotionSettingsPage> {
  bool _enabled = true;
  bool _reduceMotion = false;
  double _durationScale = 1.0;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);

    return OxPageScaffold(
      title: '动效设置',
      subtitle: _reduceMotion ? '已启用减弱动态' : '标准微动效',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '界面过渡动画',
                subtitle: '页面切换与列表入场',
                trailing: Switch(
                  value: _enabled,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _enabled = v),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                subtitle: '将位移与淡入降为零延迟',
                trailing: Switch(
                  value: _reduceMotion,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _reduceMotion = v),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '时长倍率：${_durationScale.toStringAsFixed(1)}x',
                style: t.typography.label,
              ),
              Slider(
                value: _durationScale,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _durationScale = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
