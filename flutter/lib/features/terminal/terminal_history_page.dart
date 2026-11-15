import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class TerminalHistoryPage extends StatelessWidget {
  const TerminalHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '终端会话历史',
      subtitle: '已关闭会话的输出归档',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: 'flutter analyze && flutter test',
                subtitle: '今天 19:01 · 退出码 0',
                trailing: const OxBadge(label: '成功', tone: OxBadgeTone.success),
                onTap: () => OxSheet.show<void>(
                  context,
                  title: '输出回放',
                  child: Text('No issues found! All 33 nodes verified.',
                      style: t.typography.mono),
                ),
              ),
              OxListTile(
                title: 'docker ps -a',
                subtitle: '昨天 22:14 · 退出码 0',
                trailing: const OxBadge(label: '成功', tone: OxBadgeTone.success),
                onTap: () {},
              ),
            ],
          ),
        ),
      ],
    );
  }
}
