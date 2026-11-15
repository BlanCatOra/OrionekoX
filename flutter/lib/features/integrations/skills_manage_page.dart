import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class SkillsManagePage extends StatefulWidget {
  const SkillsManagePage({super.key});

  @override
  State<SkillsManagePage> createState() => _SkillsManagePageState();
}

class _SkillsManagePageState extends State<SkillsManagePage> {
  bool _reportSkill = true;
  bool _sheetsSkill = true;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: 'Skills 管理',
      subtitle: '已安装 2 个技能包',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: 'report-writing',
                subtitle: '来源：本地技能目录 · v1.2',
                trailing: Switch(
                  value: _reportSkill,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _reportSkill = v),
                ),
              ),
              OxListTile(
                title: 'google-sheets',
                subtitle: '来源：官方扩展 · v2.0',
                trailing: Switch(
                  value: _sheetsSkill,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _sheetsSkill = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
