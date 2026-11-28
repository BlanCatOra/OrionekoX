import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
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
  final _expanded = <_MemoryReceiptKind>{};

  @override
  void didUpdateWidget(FirstRequestMemory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message ||
        oldWidget.runtime != widget.runtime) {
      _expanded.clear();
    }
  }

  Widget _section(_MemoryReceiptKind kind, Widget Function() details) {
    final expanded = _expanded.contains(kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          child: OxListTile(
            title: kind.title,
            horizontalPadding: 0,
            showDivider: false,
            trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() {
              if (expanded) {
                _expanded.remove(kind);
              } else {
                _expanded.add(kind);
              }
            }),
          ),
        ),
        OxAnimatedSize(
          duration: OxMotionSpec.expandCollapseDuration,
          reverseDuration: OxMotionSpec.exitDuration,
          child: expanded ? details() : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _firstRequest(
    BuildContext context,
    _MemoryReceiptKind kind,
    OxCoreMemoryReceipt receipt,
    List<OxMemoryReceiptRow>? Function() inspect,
  ) => _section(kind, () {
    final t = OxThemeScope.of(context);
    final related = kind == _MemoryReceiptKind.related;
    final rows = inspect();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows == null)
          Text(
            related ? '当前无法查看相关记忆。' : '当前 Agent 的记忆读取已关闭',
            style: t.typography.bodyMuted,
          )
        else ...[
          if (rows.isEmpty && !receipt.uncertain)
            Text(
              related ? '本次请求未使用相关记忆。' : '本次未使用 L3 常驻记忆',
              style: t.typography.bodyMuted,
            ),
          if (receipt.uncertain)
            Text(
              related ? '部分相关记忆在预处理后无法确认来源。' : '部分预处理内容的来源无法确认',
              style: t.typography.bodyMuted,
            ),
          for (final row in rows)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.sm),
              child: related ? _MemorySourceRow(row) : _CoreMemoryRow(row),
            ),
        ],
      ],
    );
  });

  Widget _harness(BuildContext context, OxHarnessMemoryReceipt receipt) =>
      _section(_MemoryReceiptKind.harness, () {
        final t = OxThemeScope.of(context);
        final rows = widget.runtime.inspectHarnessMemory(widget.message);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('发送时范围 · ${receipt.scope.label}', style: t.typography.label),
            if (rows == null)
              Padding(
                padding: EdgeInsets.only(top: t.spacing.xs),
                child: Text('当前无法查看记忆正文。', style: t.typography.bodyMuted),
              ),
            for (final row
                in rows ??
                    [
                      for (final source in receipt.sources)
                        (source: source, state: '', current: null),
                    ])
              Padding(
                padding: EdgeInsets.only(top: t.spacing.sm),
                child: _MemorySourceRow(row),
              ),
          ],
        );
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.runtime, widget.runtime.appProviders]),
    builder: (context, _) {
      final runtime = widget.runtime;
      final message = widget.message;
      final core = message.firstCoreMemory;
      final related = message.firstRecallMemory;
      final harness = runtime.harnessMemoryReceiptFor(message);
      if (harness == null &&
          ((core == null && related == null) ||
              !runtime.messages.contains(message))) {
        return const SizedBox.shrink();
      }
      final owner = runtime.activeSession.agentId;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (core case final receipt? when receipt.owner == owner)
            _firstRequest(
              context,
              _MemoryReceiptKind.core,
              receipt,
              () => runtime.inspectFirstCoreMemory(message),
            ),
          if (related case final receipt? when receipt.owner == owner)
            _firstRequest(
              context,
              _MemoryReceiptKind.related,
              receipt,
              () => runtime.inspectFirstRecallMemory(message),
            ),
          if (harness != null) _harness(context, harness),
        ],
      );
    },
  );
}

enum _MemoryReceiptKind {
  core('首次请求常驻记忆'),
  related('首次请求相关记忆'),
  harness('本轮共享记忆');

  const _MemoryReceiptKind(this.title);
  final String title;
}

class _CoreMemoryRow extends StatelessWidget {
  const _CoreMemoryRow(this.row);

  final OxMemoryReceiptRow row;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'L3 · ${row.source.id} · v${row.source.version} · ${row.state}${row.state == '已编辑' ? ' · 当前 v${row.current!.version}' : ''}',
          style: t.typography.label,
        ),
        if (row.current case final record?)
          SelectableText(
            record.content,
            minLines: 1,
            maxLines: 6,
            style: t.typography.body,
          ),
      ],
    );
  }
}

class _MemorySourceRow extends StatelessWidget {
  const _MemorySourceRow(this.row);

  final OxMemoryReceiptRow row;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final source = row.source;
    final current = row.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${source.layer.key} · ${source.layer.label}',
              style: t.typography.label,
            ),
            if (source.semantic)
              const OxBadge(label: '语义匹配', tone: OxBadgeTone.neutral),
            if (row.state.isNotEmpty && row.state != '发送时版本')
              OxBadge(label: row.state, tone: OxBadgeTone.neutral),
          ],
        ),
        SizedBox(height: t.spacing.xs),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            Text(
              '发送时 v${source.version}${source.excerpt ? ' · 预算节选' : ''}',
              semanticsLabel:
                  '发送时版本 ${source.version}${source.excerpt ? '，按预算节选' : ''}',
              style: t.typography.bodyMuted,
            ),
            if (current != null)
              Text(
                '当前 v${current.version}',
                semanticsLabel: '当前版本 ${current.version}',
                style: t.typography.bodyMuted,
              ),
          ],
        ),
        if (current != null) ...[
          SizedBox(height: t.spacing.sm),
          Text('当前正文', style: t.typography.label),
          SelectableText(
            current.content,
            minLines: 1,
            maxLines: 6,
            style: t.typography.resolvedBodyReading,
          ),
        ],
        SizedBox(height: t.spacing.xs),
        Tooltip(
          message: source.id,
          excludeFromSemantics: true,
          child: Text(
            '记录 ${source.id}',
            semanticsLabel: '记忆记录编号 ${source.id}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.typography.topBarSubtitle,
          ),
        ),
      ],
    );
  }
}
