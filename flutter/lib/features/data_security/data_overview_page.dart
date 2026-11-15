import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DataOverviewPage extends StatelessWidget {
  const DataOverviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const OxPageScaffold(
      title: '数据概览',
      subtitle: '本地总占用 18.4 MB',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(title: '会话记录', subtitle: '4.8 MB · 28 个会话'),
              OxListTile(title: '长期记忆库', subtitle: '1.2 MB · 64 条记忆'),
              OxListTile(title: '附件与图片缓存', subtitle: '9.6 MB'),
              OxListTile(title: 'SQLite 索引库', subtitle: '2.8 MB'),
            ],
          ),
        ),
      ],
    );
  }
}
