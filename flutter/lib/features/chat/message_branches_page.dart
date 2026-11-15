import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MessageBranchesPage extends StatefulWidget {
  const MessageBranchesPage({super.key});

  @override
  State<MessageBranchesPage> createState() => _MessageBranchesPageState();
}

class _MessageBranchesPageState extends State<MessageBranchesPage> {
  int _activeBranch = 1;

  static const List<String> _branches = <String>[
    '分支 A（17:04）：直接给出修改后的单文件片段，未附带说明。',
    '分支 B（17:06 · 当前）：给出完整令牌层与三套主题适配代码，通过 analyze 校验。',
    '分支 C（17:09）：精简版重构方案，仅保留核心颜色与字号令牌。',
  ];

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '消息分支对比',
      subtitle: '共 ${_branches.length} 个重新生成版本',
      children: [
        ...List<Widget>.generate(_branches.length, (i) {
          final active = i == _activeBranch;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => setState(() => _activeBranch = i),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '版本 ${String.fromCharCode(65 + i)}',
                          style: t.typography.cardTitle,
                        ),
                      ),
                      OxBadge(
                        label: active ? '当前主线' : '切换至此',
                        tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                      ),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  Text(_branches[i], style: t.typography.bodyMuted),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
