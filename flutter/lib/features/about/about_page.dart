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
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '关于 OrionekoX',
      subtitle: '$oxAppVersionLabel · AGPL-3.0-or-later',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.25),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'OX',
                      style: t.typography.mono.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: c.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'OrionekoX 客户端',
                          style: t.typography.cardTitle,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '本地优先智能体工作台',
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: 12.0,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const OxBadge(label: '离线可读', tone: OxBadgeTone.success),
                ],
              ),
              SizedBox(height: sp.sm),
              Divider(height: 1, color: c.borderDefault.withValues(alpha: 0.6)),
              SizedBox(height: sp.sm),
              Text(
                '构建环境：Flutter 3.50 · Dart 3.14 · 状态管理 ChangeNotifier',
                style: t.typography.bodyMuted.copyWith(fontSize: 12.5),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text('版本与支持', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.system_update_alt_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '检查更新',
                subtitle: '当前版本 $oxAppVersionLabel',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const UpdateCheckPage(),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.keyboard_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '快捷键速查',
                subtitle: '终端物理按键与快捷键盘映射',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ShortcutsPage(),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.bug_report_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '反馈与日志',
                subtitle: '打包自动脱敏的本地诊断报告',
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
        Text('开源与组件声明', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxListTile(
                leading: Icon(
                  Icons.gavel_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实际使用的第三方组件',
                      style: t.typography.label.copyWith(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w600,
                        color: c.contentSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'material_ui · sqlite3',
                      style: t.typography.mono.copyWith(
                        fontSize: 12.0,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '内部模块',
                      style: t.typography.label.copyWith(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w600,
                        color: c.contentSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'core/design_tokens · core/services · features',
                      style: t.typography.mono.copyWith(
                        fontSize: 11.5,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '致谢',
                      style: t.typography.label.copyWith(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w600,
                        color: c.contentSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '感谢开源社区与全部参与测试、审阅的贡献者。',
                      style: t.typography.bodyMuted.copyWith(fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
