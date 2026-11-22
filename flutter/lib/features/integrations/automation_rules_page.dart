import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/external_connections_page.dart';

class AutomationRulesPage extends StatefulWidget {
  const AutomationRulesPage({super.key, this.providers});

  /// 全局状态容器；传入后透传至外部连接子页。
  final OxAppProviders? providers;

  @override
  State<AutomationRulesPage> createState() => _AutomationRulesPageState();
}

class _AutomationRulesPageState extends State<AutomationRulesPage> {
  bool _morningDigest = true;
  bool _workspaceAudit = false;
  bool _memoryArchive = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final activeCount = (_morningDigest ? 1 : 0) +
        (_workspaceAudit ? 1 : 0) +
        (_memoryArchive ? 1 : 0);

    return OxPageScaffold(
      title: '自动化规则',
      subtitle: '定时与事件触发动作链 · 已启用 $activeCount 项',
      children: [
        Text(
          '本机定时规则',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.wb_sunny_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '每日 08:30 晨间摘要',
                subtitle: '定时触发 → 读取待办与日程 → 本地通知',
                trailing: OxSwitch(
                  value: _morningDigest,
                  semanticLabel: '每日 08:30 晨间摘要',
                  onChanged: (v) => setState(() => _morningDigest = v),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.fact_check_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '工作区每日健康巡检',
                subtitle: '每日 21:00 → 校验附件完整性与索引状态',
                trailing: OxSwitch(
                  value: _workspaceAudit,
                  semanticLabel: '工作区每日健康巡检',
                  onChanged: (v) => setState(() => _workspaceAudit = v),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.auto_stories_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '每周记忆归档校准',
                subtitle: '每周日 22:00 → 归档过期切片并重建索引',
                showDivider: false,
                trailing: OxSwitch(
                  value: _memoryArchive,
                  semanticLabel: '每周记忆归档校准',
                  onChanged: (v) => setState(() => _memoryArchive = v),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text(
          '外部通道与集成',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            leading: Icon(
              Icons.cable_rounded,
              size: 20,
              color: c.contentSecondary,
            ),
            title: '外部连接与 Webhook',
            subtitle: '管理自定义回调端点与外部消息桥接',
            showChevron: true,
            showDivider: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ExternalConnectionsPage(providers: widget.providers),
              ),
            ),
          ),
        ),
        SizedBox(height: sp.md),
        const OxStatusBanner(
          title: '本地调度与静默边界',
          message:
              '执行位置：全部定时规则仅在设备本机按计划唤醒，不依赖云端中继。\n'
              '权限继承：自动化动作严格遵守你在「权限管理」中授予的最小能力范围。',
          tone: OxStatusTone.info,
        ),
      ],
    );
  }
}
