import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FeedbackLogsPage extends StatelessWidget {
  const FeedbackLogsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '反馈与日志',
      subtitle: '导出前自动脱敏',
      children: [
        const OxTextField(
          label: '问题描述',
          hint: '描述复现步骤与页面名称…',
          maxLines: 4,
        ),
        const SizedBox(height: 12),
        OxButton(
          label: '打包脱敏日志并反馈',
          expanded: true,
          onPressed: () {},
        ),
      ],
    );
  }
}
