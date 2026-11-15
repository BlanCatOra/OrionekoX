import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AgentTemplatePage extends StatefulWidget {
  const AgentTemplatePage({super.key});

  @override
  State<AgentTemplatePage> createState() => _AgentTemplatePageState();
}

class _AgentTemplatePageState extends State<AgentTemplatePage> {
  String _selected = '代码审阅者';

  static const List<Map<String, String>> _templates = <Map<String, String>>[
    <String, String>{'name': '代码审阅者', 'desc': '只读工作区 + 静态分析 + 最小补丁建议'},
    <String, String>{'name': '文献综述助手', 'desc': '强制来源链接 + 不推测未检索数据'},
    <String, String>{'name': '从现有「默认助手」复制', 'desc': '保留当前工具白名单与记忆范围'},
  ];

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
                  Text(tpl['name']!, style: t.typography.cardTitle),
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
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}
