import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class FirstRequestMemory extends StatefulWidget {
  const FirstRequestMemory(this.runtime, this.message, {super.key});
  final OxChatRuntimeController runtime;
  final OxChatMessage message;

  @override
  State<FirstRequestMemory> createState() => _FirstRequestMemoryState();
}

class _FirstRequestMemoryState extends State<FirstRequestMemory> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.runtime, widget.runtime.appProviders]),
    builder: (context, _) {
      final message = widget.message;
      final receipt = message.firstCoreMemory;
      if (receipt == null ||
          !widget.runtime.messages.contains(message) ||
          widget.runtime.activeSession.agentId != receipt.owner) {
        return const SizedBox.shrink();
      }
      final t = OxThemeScope.of(context);
      final rows = expanded
          ? widget.runtime.inspectFirstCoreMemory(message)
          : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            child: OxListTile(
              title: '首次请求常驻记忆',
              horizontalPadding: 0,
              showDivider: false,
              trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              onTap: () => setState(() => expanded = !expanded),
            ),
          ),
          if (expanded)
            if (rows == null)
              const Text('当前 Agent 的记忆读取已关闭')
            else ...[
              if (rows.isEmpty && !receipt.uncertain)
                const Text('本次未使用 L3 常驻记忆'),
              if (receipt.uncertain) const Text('部分预处理内容的来源无法确认'),
              for (final row in rows)
                Padding(
                  padding: EdgeInsets.only(top: t.spacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'L3 · ${row.source.id} · v${row.source.version} · ${row.state}${row.state == '已编辑' ? ' · 当前 v${row.current!.version}' : ''}',
                        style: t.typography.label,
                      ),
                      if (row.current case final record?)
                        SelectableText(
                          record.content,
                          maxLines: 6,
                          style: t.typography.body,
                        ),
                    ],
                  ),
                ),
            ],
        ],
      );
    },
  );
}
