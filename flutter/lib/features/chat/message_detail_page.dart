import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MessageDetailPage extends StatefulWidget {
  const MessageDetailPage({super.key});

  @override
  State<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends State<MessageDetailPage> {
  bool _showRawMarkdown = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '消息详情',
      subtitle: 'msg_094 · gemini-2.5-pro · 1.84s',
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Agent 当时做了什么与花了多少', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              const Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OxBadge(label: '输入 1,420 tok', tone: OxBadgeTone.neutral),
                  OxBadge(label: '输出 386 tok', tone: OxBadgeTone.accent),
                  OxBadge(label: '耗时 1.84s', tone: OxBadgeTone.success),
                ],
              ),
              SizedBox(height: sp.sm),
              Text(
                '1. 接收系统指令与 3 条置顶记忆\n2. 调用 workspace_reader 读取 ox_tokens.dart\n3. 生成最终结构化回复',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('正文内容', style: t.typography.sectionTitle)),
                  OxButton(
                    label: _showRawMarkdown ? '渲染视图' : '原始 Markdown',
                    tone: OxButtonTone.ghost,
                    onPressed: () =>
                        setState(() => _showRawMarkdown = !_showRawMarkdown),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Text(
                _showRawMarkdown
                    ? '## 校验结果\n- 已迁移至 `material_ui`\n- 360dp 窄屏无溢出'
                    : '校验结果：已迁移至 material_ui，360dp 窄屏无溢出。',
                style: _showRawMarkdown ? t.typography.mono : t.typography.body,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        const OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '工具调用：workspace_reader',
                subtitle: '读取 lib/core/design_tokens/ox_tokens.dart · 42ms',
                trailing: OxBadge(label: '成功', tone: OxBadgeTone.success),
              ),
              OxListTile(
                title: '采样参数',
                subtitle: 'temperature=0.3 · thinking=medium',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
