import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class CredentialsPage extends StatelessWidget {
  const CredentialsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '凭据管理',
      subtitle: '仅存留于本机安全存储',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: 'Google Gemini Key',
                subtitle: 'AIza••••7F2A · 最后使用 10 分钟前',
                trailing: OxButton(
                  label: '测试',
                  tone: OxButtonTone.ghost,
                  onPressed: () {},
                ),
              ),
              OxListTile(
                title: 'Anthropic Key',
                subtitle: 'sk-ant••••91C0 · 最后使用 2 天前',
                trailing: OxButton(
                  label: '测试',
                  tone: OxButtonTone.ghost,
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
