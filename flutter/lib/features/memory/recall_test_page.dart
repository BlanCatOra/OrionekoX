import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class RecallTestPage extends StatefulWidget {
  const RecallTestPage({super.key});

  @override
  State<RecallTestPage> createState() => _RecallTestPageState();
}

class _RecallTestPageState extends State<RecallTestPage> {
  final TextEditingController _queryCtrl =
      TextEditingController(text: '窄屏顶栏标题应该多大？');

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '召回测试',
      subtitle: '验证命中理由与相关度',
      children: [
        OxTextField(
          label: '测试问题',
          controller: _queryCtrl,
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: sp.md),
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(child: Text('命中 m3 · 360dp 窄屏布局规则')),
                  OxBadge(label: '相关度 0.94', tone: OxBadgeTone.success),
                ],
              ),
              SizedBox(height: sp.xs),
              Text(
                '命中原因：关键词“窄屏 / 顶栏标题”匹配 L2 结构化索引。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
