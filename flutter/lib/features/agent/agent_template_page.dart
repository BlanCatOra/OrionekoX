import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AgentTemplatePage extends StatefulWidget {
  const AgentTemplatePage({super.key, this.providers});

  /// 全局状态容器；传入后「创建」会真实写入 Agent。
  final OxAppProviders? providers;

  @override
  State<AgentTemplatePage> createState() => _AgentTemplatePageState();
}

class _AgentTemplatePageState extends State<AgentTemplatePage> {
  String _selected = '代码审阅者';

  static const List<Map<String, String>> _templates = <Map<String, String>>[
    <String, String>{
      'name': '代码审阅者',
      'desc': '只读工作区 + 静态分析 + 最小补丁建议',
      'prompt': '你负责审阅代码。只读工作区，给出静态分析与最小补丁建议，'
          '不修改文件，不臆测未读到的实现。',
    },
    <String, String>{
      'name': '文献综述助手',
      'desc': '强制来源链接 + 不推测未检索数据',
      'prompt': '你负责整理文献。每条结论必须附来源链接；检索不到的内容明确'
          '标注为未检索，不推测。',
    },
    <String, String>{
      'name': '从当前 Agent 复制',
      'desc': '保留当前工具白名单、模型与记忆范围',
      'prompt': '',
    },
  ];

  /// 生成不冲突的 Agent 标识。
  String _newAgentId() {
    final providers = widget.providers;
    final base = 'ag_${DateTime.now().millisecondsSinceEpoch}';
    if (providers == null) return base;
    var candidate = base;
    var seq = 0;
    while (providers.agents.any((a) => a.id == candidate)) {
      seq++;
      candidate = '${base}_$seq';
    }
    return candidate;
  }

  /// 基于选中模板创建 Agent。
  void _create() {
    final providers = widget.providers;
    if (providers == null) {
      Navigator.of(context).maybePop();
      return;
    }
    // 选择项与模板列表失配时退回第一个模板，不让一次状态错位崩掉创建流程。
    final tpl = _templates.firstWhere(
      (t) => t['name'] == _selected,
      orElse: () => _templates.first,
    );
    final isCopy = tpl['name']!.startsWith('从当前');
    // 复制模板以当前 Agent 为源；源不可用时退回空白 Agent。
    final source = isCopy
        ? providers.resolveAgent(providers.currentAgentId)
        : null;
    providers.upsertAgent(
      source != null
          ? OxAgentSummary(
              id: _newAgentId(),
              name: '${source.name} 副本',
              providerId: source.providerId,
              model: source.model,
              systemPrompt: source.systemPrompt,
              promptModules: source.promptModules,
              disabledTools: Set<String>.unmodifiable(source.disabledTools),
              harness: source.harness,
              harnessEndpoint: source.harnessEndpoint,
              harnessAuthType: source.harnessAuthType,
              harnessCwd: source.harnessCwd,
              harnessModel: source.harnessModel,
              harnessAgent: source.harnessAgent,
              temperature: source.temperatureOverride,
              maxTokens: source.maxTokensOverride,
              topPOverride: source.topPOverride,
              topKOverride: source.topKOverride,
              toolPolicy: source.toolPolicy,
            )
          : OxAgentSummary(
              id: _newAgentId(),
              name: tpl['name']!,
              systemPrompt: tpl['prompt'] ?? '',
              model: '',
              harness: '',
              harnessEndpoint: '',
            ),
    );
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '复制与模板创建',
      subtitle: '选择起点快速派生 Agent',
      children: [
        ..._templates.map((tpl) {
          final active = tpl['name'] == _selected;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => setState(() => _selected = tpl['name']!),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(tpl['name']!, style: t.typography.cardTitle),
                      ),
                      if (active)
                        const OxBadge(label: '已选', tone: OxBadgeTone.accent),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  Text(tpl['desc']!, style: t.typography.bodyMuted),
                ],
              ),
            ),
          );
        }),
        SizedBox(height: sp.md),
        OxButton(
          label: '基于「$_selected」创建',
          expanded: true,
          onPressed: _create,
        ),
      ],
    );
  }
}
