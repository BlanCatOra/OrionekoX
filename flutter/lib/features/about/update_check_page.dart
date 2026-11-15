import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class UpdateCheckPage extends StatelessWidget {
  const UpdateCheckPage({super.key});

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '检查更新',
      subtitle: '当前 v0.9.4',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(child: Text('已是最新版本 v0.9.4')),
                  OxBadge(label: '最新', tone: OxBadgeTone.success),
                ],
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '立即检查',
                expanded: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ],
    );
  }
}
