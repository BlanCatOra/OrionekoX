import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FileTransferPage extends StatelessWidget {
  const FileTransferPage({super.key});

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '容器文件传输',
      subtitle: '手机 <-> /workspace',
      children: [
        const OxLoadingState(
          title: '上传 ox_tokens.dart 到容器',
          progress: 0.78,
        ),
        const SizedBox(height: 12),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: '下载 render_report.json',
            subtitle: '已完成 · 184 KB',
            trailing: const OxBadge(label: '完成', tone: OxBadgeTone.success),
            onTap: () {},
          ),
        ),
      ],
    );
  }
}
