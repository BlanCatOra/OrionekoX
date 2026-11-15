import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class QuoteForwardPage extends StatefulWidget {
  const QuoteForwardPage({super.key});

  @override
  State<QuoteForwardPage> createState() => _QuoteForwardPageState();
}

class _QuoteForwardPageState extends State<QuoteForwardPage> {
  String _targetSession = '架构审阅会话';
  final TextEditingController _noteController = TextEditingController(
    text: '请基于这段令牌约束继续检查生活模块。',
  );

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '引用与转发',
      subtitle: '选择片段并发送到目标会话',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('已选引用片段', style: t.typography.label),
              SizedBox(height: sp.xs),
              Text(
                '“OxGlassSurface 的 tier 必须是 OxGlassBlurTier 枚举，不能传整数。”',
                style: t.typography.body,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: OxTextField(
            label: '附加说明',
            controller: _noteController,
            maxLines: 3,
          ),
        ),
        SizedBox(height: sp.md),
        Text('目标会话', style: t.typography.sectionTitle),
        SizedBox(height: sp.sm),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <String>['架构审阅会话', '日常整理会话', '新开独立会话'].map((s) {
              final selected = s == _targetSession;
              return OxListTile(
                title: s,
                trailing: selected
                    ? const OxBadge(label: '已选', tone: OxBadgeTone.accent)
                    : null,
                onTap: () => setState(() => _targetSession = s),
              );
            }).toList(),
          ),
        ),
        SizedBox(height: sp.lg),
        OxButton(
          label: '转发到「$_targetSession」',
          expanded: true,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}
