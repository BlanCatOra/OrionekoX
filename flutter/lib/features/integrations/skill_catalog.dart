part of 'skills_manage_page.dart';

typedef _SkillCatalogEntry = ({
  String project,
  String author,
  String repository,
  String license,
  String description,
  String setup,
});

const _skillCatalog = <_SkillCatalogEntry>[
  (
    project: 'nuwa-skill',
    author: '花叔',
    repository: 'alchaincyf/nuwa-skill',
    license: 'MIT',
    description: '整理公开资料，提炼人物的思考与决策方法。',
    setup: '按上游说明安装到支持 Agent Skills 的 Host。',
  ),
  (
    project: 'last30days-skill',
    author: 'Matt Van Horn',
    repository: 'mvanhorn/last30days-skill',
    license: 'MIT',
    description: '汇总最近 30 天的公开讨论和研究资料。',
    setup: 'Host 需要 Python 3.12 或更高版本，按所选数据源配置访问。',
  ),
  (
    project: 'social-media-research-skills',
    author: 'ScrapeCreators',
    repository: 'ScrapeCreators/social-media-research-skills',
    license: 'MIT',
    description: '查找热门帖子，分析评论和视频转录。',
    setup: '运行环境需要 ScrapeCreators API Key（SCRAPECREATORS_API_KEY）。',
  ),
  (
    project: 'muse-grok-x-search',
    author: 'kgmkm',
    repository: 'kgmkm/muse-grok-x-search',
    license: 'MIT',
    description: '为 Muse 搜索 X 上的公开帖子与回复。',
    setup: '在支持 shell 的 Host 安装 Grok Build，用支持的账户或 XAI_API_KEY 授权。',
  ),
  (
    project: 'Scrapling',
    author: 'Karim Shoair（D4Vinci）',
    repository: 'D4Vinci/Scrapling',
    license: 'BSD-3-Clause',
    description: '提取网页内容，可通过 MCP 提供给 Agent。',
    setup: '在 Host 配置 Python 3.10 或更高版本，并安装 Scrapling 的 MCP 扩展。',
  ),
  (
    project: 'Concat',
    author: 'jub0t',
    repository: 'jub0t/Concat',
    license: 'AGPL-3.0-or-later',
    description: '可通过 MCP 编辑项目、素材和时间线的桌面视频剪辑应用。',
    setup: '安装桌面版，在其运行环境中通过 concat --mcp 接入。',
  ),
  (
    project: 'muse-skills',
    author: 'jasonbitsmith',
    repository: 'jasonbitsmith/muse-skills',
    license: '授权待确认',
    description: '面向 Muse 的中文工作和生活提示词。',
    setup: '从上游取得授权内容并整理成 SKILL.md 后导入。',
  ),
  (
    project: 'MuseAI-Skills',
    author: 'win4r',
    repository: 'win4r/MuseAI-Skills',
    license: '授权待确认',
    description: '记录 Muse / Hatch 工作流和技能文件结构的环境快照。',
    setup: '从上游取得获授权的 SKILL.md，按对应环境说明配置。',
  ),
];

class _SkillCatalogSheet extends StatelessWidget {
  const _SkillCatalogSheet({required this.canImport});

  final bool canImport;

  Future<void> _openSource(BuildContext context, String repository) async {
    try {
      if (await launchUrl(
        Uri.https('github.com', '/$repository'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // 外部应用不可用时保留目录。
    }
    if (context.mounted) OxToast.show(context, '无法打开技能来源网页。');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView.builder(
            key: const ValueKey('skill-catalog-list'),
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: _skillCatalog.length,
            itemBuilder: (context, index) {
              final entry = _skillCatalog[index];
              return OxListTile(
                title: entry.project,
                wrapTitle: true,
                subtitle:
                    '${entry.author} · ${entry.license}\n'
                    '${entry.description}\n${entry.setup}',
                subtitleMaxLines: null,
                showDivider: index + 1 < _skillCatalog.length,
                trailing: OxButton(
                  label: '来源',
                  semanticLabel: '打开 ${entry.project} 的来源',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () => _openSource(context, entry.repository),
                ),
              );
            },
          ),
        ),
        if (canImport) ...[
          SizedBox(height: t.spacing.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OxButton(
              label: '导入 SKILL.md',
              semanticLabel: '从技能目录导入本地 SKILL.md',
              tone: OxButtonTone.secondary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ),
        ],
      ],
    );
  }
}
