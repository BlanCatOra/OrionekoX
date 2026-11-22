import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class SkillsManagePage extends StatefulWidget {
  const SkillsManagePage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实技能包与启用状态。
  final OxAppProviders? providers;

  @override
  State<SkillsManagePage> createState() => _SkillsManagePageState();
}

class _SkillsManagePageState extends State<SkillsManagePage> {
  /// 演示开关：仅在没有 providers 时使用。
  bool _demoReportSkill = true;
  bool _demoSheetsSkill = true;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    _seedIfEmpty();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 首次进入时登记两个内置技能，避免空表。
  void _seedIfEmpty() {
    final store = widget.providers?.skillStore;
    if (store == null || store.skills.isNotEmpty) return;
    store.upsert(
      const OxSkillEntry(
        name: 'report-writing',
        source: OxSkillSource.local,
        version: 'v1.2',
        description: '结构化报告与文档写作',
      ),
    );
    store.upsert(
      const OxSkillEntry(
        name: 'google-sheets',
        source: OxSkillSource.official,
        version: 'v2.0',
        description: '表格读写与公式',
      ),
    );
  }

  /// 真实技能列表；没有 providers 时为空。
  List<OxSkillEntry> get _liveSkills =>
      widget.providers?.skillStore.skills ?? const <OxSkillEntry>[];

  /// 切换启用状态：真实技能写回存储。
  void _toggle(String name, bool enabled) {
    final providers = widget.providers;
    if (providers != null) {
      providers.skillStore.setEnabled(name, enabled);
      providers.persistNow();
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      if (name == 'report-writing') _demoReportSkill = enabled;
      if (name == 'google-sheets') _demoSheetsSkill = enabled;
    });
  }

  IconData _iconForSkill(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('report') || lower.contains('doc')) {
      return Icons.description_outlined;
    }
    if (lower.contains('sheet') || lower.contains('table')) {
      return Icons.table_chart_outlined;
    }
    return Icons.extension_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final skills = _liveSkills;
    final enabledCount = providers == null
        ? (_demoReportSkill ? 1 : 0) + (_demoSheetsSkill ? 1 : 0)
        : providers.skillStore.enabledSkills.length;
    final totalCount = providers == null ? 2 : skills.length;

    return OxPageScaffold(
      title: 'Skills 管理',
      subtitle: providers == null
          ? '工作区能力扩展 · 已安装 2 个技能包'
          : '工作区能力扩展 · 已安装 ${skills.length} 个',
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '已安装技能包',
                style: t.typography.label.copyWith(
                  fontSize: t.typography.sp(12.5, max: 17.2),
                  fontWeight: FontWeight.w600,
                  color: c.contentSecondary,
                ),
              ),
            ),
            Text(
              '已启用 $enabledCount / $totalCount',
              style: t.typography.mono.copyWith(
                fontSize: t.typography.sp(11.5, max: 15.9),
                fontWeight: FontWeight.w600,
                color: c.contentSecondary,
              ),
            ),
          ],
        ),
        SizedBox(height: sp.xs),
        if (providers == null)
          // 演示数据：仅在没有 providers 时使用。
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  leading: Icon(
                    Icons.description_outlined,
                    size: 20,
                    color: _demoReportSkill ? c.accent : c.contentSecondary,
                  ),
                  title: 'report-writing',
                  subtitle: '来源：本地技能目录 · v1.2 · 结构化报告与文档写作',
                  trailing: OxSwitch(
                    value: _demoReportSkill,
                    semanticLabel: 'report-writing',
                    onChanged: (v) => _toggle('report-writing', v),
                  ),
                ),
                OxListTile(
                  leading: Icon(
                    Icons.table_chart_outlined,
                    size: 20,
                    color: _demoSheetsSkill ? c.accent : c.contentSecondary,
                  ),
                  title: 'google-sheets',
                  subtitle: '来源：官方扩展 · v2.0 · 表格读写与公式计算',
                  showDivider: false,
                  trailing: OxSwitch(
                    value: _demoSheetsSkill,
                    semanticLabel: 'google-sheets',
                    onChanged: (v) => _toggle('google-sheets', v),
                  ),
                ),
              ],
            ),
          )
        else if (skills.isEmpty)
          OxEmptyState(
            title: '尚无已安装技能',
            actionHint: '技能包放入本地技能目录后会自动出现在这里。',
            actionLabel: '返回',
            onAction: () => Navigator.of(context).maybePop(),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < skills.length; i++)
                  OxListTile(
                    leading: Icon(
                      _iconForSkill(skills[i].name),
                      size: 20,
                      color: skills[i].enabled ? c.accent : c.contentSecondary,
                    ),
                    title: skills[i].name,
                    subtitle: [
                      '来源：${skills[i].source.label}',
                      if (skills[i].version.isNotEmpty) skills[i].version,
                      if (skills[i].description.isNotEmpty)
                        skills[i].description,
                    ].join(' · '),
                    showDivider: i < skills.length - 1,
                    trailing: OxSwitch(
                      value: skills[i].enabled,
                      semanticLabel: skills[i].name,
                      onChanged: (v) => _toggle(skills[i].name, v),
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(height: sp.md),
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.folder_special_outlined,
                  size: 19,
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('本地技能目录说明', style: t.typography.cardTitle),
                    SizedBox(height: sp.xxs),
                    Text(
                      '技能包保存在本机工作区 skills 目录；启用后仅在会话上下文内按需加载说明与脚本，不自动上传外部目录。',
                      style: t.typography.bodyMuted,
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
