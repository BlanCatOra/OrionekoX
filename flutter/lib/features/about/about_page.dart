import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '关于 OrionekoX',
      subtitle: 'v0.1.0 · AGPL-3.0-or-later',
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(child: Text('OrionekoX 本地优先智能体客户端')),
                  OxBadge(label: '离线可读', tone: OxBadgeTone.success),
                ],
              ),
              SizedBox(height: sp.xs),
              Text(
                '构建环境：Flutter 3.50.0 · Dart 3.14.0 · 状态管理 Riverpod 3.5.0',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '开源协议',
                subtitle: 'GNU Affero General Public License v3.0 or later',
                onTap: () => OxSheet.show<void>(
                  context,
                  title: 'AGPL-3.0-or-later 摘要',
                  child: Text(
                    '依据 GNU AGPL v3.0 或更高版本发布。修改源码或通过网络提供派生服务时，需向用户提供对应完整源代码。',
                    style: t.typography.body,
                  ),
                ),
              ),
              const OxListTile(
                title: '第三方核心组件',
                subtitle: 'material_ui · cupertino_ui · xterm3 (AGPL-3.0) · sqlite3 · drift · go_router',
              ),
              const OxListTile(
                title: '内部模块',
                subtitle: 'ox_glass · ox_chat · ox_tokens',
              ),
              const OxListTile(
                title: '致谢',
                subtitle: '开源社区与全部参与测试、审阅的贡献者',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
