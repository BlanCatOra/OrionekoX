import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AttachmentsPage extends StatefulWidget {
  const AttachmentsPage({super.key});

  @override
  State<AttachmentsPage> createState() => _AttachmentsPageState();
}

class _AttachmentsPageState extends State<AttachmentsPage> {
  final List<Map<String, String>> _items = <Map<String, String>>[
    <String, String>{'name': '项目资料.md', 'meta': '文本 · 2.1 KB'},
    <String, String>{'name': 'layout_overflow_360dp.png', 'meta': '图片 · 420 KB'},
    <String, String>{'name': 'voice_note_1712.m4a', 'meta': '录音 · 00:34'},
  ];

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '会话附件',
      subtitle: '共 ${_items.length} 个文件',
      children: [
        if (_items.isEmpty)
          OxEmptyState(
            title: '当前会话暂无附件',
            actionHint: '在聊天输入框粘贴图片或文档即可附加到会话。',
            actionLabel: '返回会话',
            onAction: () => Navigator.of(context).maybePop(),
          )
        else
          ..._items.map(
            (item) => Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                padding: EdgeInsets.zero,
                child: OxListTile(
                  title: item['name']!,
                  subtitle: item['meta'],
                  trailing: OxButton(
                    label: '删除',
                    tone: OxButtonTone.ghost,
                    onPressed: () => setState(() => _items.remove(item)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
