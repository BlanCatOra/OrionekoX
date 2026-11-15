import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ExternalConnectionsPage extends StatelessWidget {
  const ExternalConnectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '外部连接',
      subtitle: '局域网主机与设备配对',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: 'home-server.local:8080',
            subtitle: '已配对 · mTLS 校验通过',
            trailing: const OxBadge(label: '已连接', tone: OxBadgeTone.success),
            onTap: () {},
          ),
        ),
      ],
    );
  }
}
