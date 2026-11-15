import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ShortcutsPage extends StatelessWidget {
  const ShortcutsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const OxPageScaffold(
      title: '键盘快捷键',
      subtitle: '桌面与外接键盘支持',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(title: '全局搜索', trailing: OxBadge(label: '⌘K')),
              OxListTile(title: '新建会话', trailing: OxBadge(label: '⌘N')),
              OxListTile(title: '切换主题', trailing: OxBadge(label: '⌘⇧T')),
              OxListTile(title: '发送消息', trailing: OxBadge(label: '⌘Enter')),
            ],
          ),
        ),
      ],
    );
  }
}
