import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class AttachmentsPage extends StatefulWidget {
  const AttachmentsPage({super.key, this.runtime});

  /// 聊天运行时；传入后显示当前会话的真实附件。
  final OxChatRuntimeController? runtime;

  @override
  State<AttachmentsPage> createState() => _AttachmentsPageState();
}

class _AttachmentsPageState extends State<AttachmentsPage> {
  /// 演示数据：仅在没有 runtime 时使用。
  final List<Map<String, String>> _demoItems = <Map<String, String>>[
    <String, String>{'name': '项目资料.md', 'meta': '文本 · 2.1 KB'},
    <String, String>{'name': 'layout_overflow_360dp.png', 'meta': '图片 · 420 KB'},
    <String, String>{'name': 'voice_note_1712.m4a', 'meta': '录音 · 00:34'},
  ];

  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onRuntimeChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  /// 当前会话的真实附件：待发送附件 + 已发送消息的附件。
  List<OxChatAttachment> get _liveAttachments {
    final runtime = widget.runtime;
    if (runtime == null) return const <OxChatAttachment>[];
    final seen = <String>{};
    final result = <OxChatAttachment>[];
    for (final a in runtime.pendingAttachments) {
      if (seen.add(a.id)) result.add(a);
    }
    for (final m in runtime.messages) {
      for (final a in m.attachments) {
        if (seen.add(a.id)) result.add(a);
      }
    }
    return result;
  }

  /// 列表项：有 runtime 时用真实附件，否则用演示数据。
  List<Map<String, String>> get _items {
    final runtime = widget.runtime;
    if (runtime == null) return _demoItems;
    return _liveAttachments
        .map(
          (a) => <String, String>{
            'id': a.id,
            'name': a.name,
            'meta': '${a.kind.name} · ${a.sizeLabel}',
          },
        )
        .toList();
  }

  /// 删除：真实附件从待发送列表移除，演示项只从本地移除。
  void _remove(Map<String, String> item) {
    final runtime = widget.runtime;
    final id = item['id'];
    if (runtime != null && id != null) {
      runtime.removePendingAttachment(id);
    } else {
      setState(() => _demoItems.remove(item));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final items = _items;

    return OxPageScaffold(
      title: '会话附件',
      subtitle: '共 ${items.length} 个文件',
      children: [
        if (items.isEmpty)
          OxEmptyState(
            title: '当前会话暂无附件',
            actionHint: '在聊天输入框粘贴图片或文档即可附加到会话。',
            actionLabel: '返回会话',
            onAction: () => Navigator.of(context).maybePop(),
          )
        else
          ...items.map(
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
                    onPressed: () => _remove(item),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
