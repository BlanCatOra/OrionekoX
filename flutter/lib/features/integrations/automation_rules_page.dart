import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AutomationRulesPage extends StatefulWidget {
  const AutomationRulesPage({super.key});

  @override
  State<AutomationRulesPage> createState() => _AutomationRulesPageState();
}

class _AutomationRulesPageState extends State<AutomationRulesPage> {
  bool _morningDigest = true;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '自动化规则',
      subtitle: '定时与事件触发动作链',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: '每日 08:30 晨间摘要',
            subtitle: '触发：Cron -> 读取待办 -> 推送通知',
            trailing: Switch(
              value: _morningDigest,
              activeThumbColor: t.colors.accent,
              onChanged: (v) => setState(() => _morningDigest = v),
            ),
          ),
        ),
      ],
    );
  }
}
