import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';

/// 关于页。
///
/// 版本取自唯一常量；组件清单只列代码里真实引用的包，
/// 不列 pubspec 里存在但未使用的依赖，也不编造内部模块名。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '关于 OrionekoX',
      subtitle: '$oxAppVersionLabel · AGPL-3.0-or-later',
      children: [
        OxCard(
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
                '构建环境：Flutter 3.50 · Dart 3.14 · 状态管理 ChangeNotifier',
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
                title: '检查更新',
                subtitle: oxAppVersionLabel,
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const UpdateCheckPage(),
                  ),
                ),
              ),
              OxListTile(
                title: '快捷键速查',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ShortcutsPage(),
                  ),
                ),
              ),
              OxListTile(
                title: '反馈与日志',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FeedbackLogsPage(),
                  ),
                ),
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
                showChevron: true,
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
                title: '实际使用的第三方组件',
                subtitle: 'material_ui · sqlite3',
              ),
              const OxListTile(
                title: '内部模块',
                subtitle: 'core/design_tokens · core/services · features',
              ),
              const OxListTile(
                title: '致谢',
                subtitle: '开源社区与全部参与测试、审阅的贡献者',
                showDivider: false,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
