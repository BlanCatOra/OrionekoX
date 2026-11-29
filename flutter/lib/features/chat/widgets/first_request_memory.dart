import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_dreaming_revision_sheet.dart';
import 'package:orionekox/features/memory/memory_message_source.dart';

class FirstRequestMemory extends StatefulWidget {
  const FirstRequestMemory(this.runtime, this.message, {super.key});
  final OxChatRuntimeController runtime;
  final OxChatMessage message;

  @override
  State<FirstRequestMemory> createState() => _FirstRequestMemoryState();
}

class _FirstRequestMemoryState extends State<FirstRequestMemory> {
  final _expanded = <_MemoryReceiptKind>{};
  final _expandedSent = <(_MemoryReceiptKind, OxMemoryLayer, String)>{};

  @override
  void didUpdateWidget(FirstRequestMemory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message ||
        oldWidget.runtime != widget.runtime) {
      _expanded.clear();
      _expandedSent.clear();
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
                _expandedSent.removeWhere((row) => row.$1 == kind);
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

  Widget _row(_MemoryReceiptKind kind, OxMemoryReceiptRow row) {
    final key = (kind, row.source.layer, row.source.id);
    final expanded = _expandedSent.contains(key);
    final sent = row.sent;
    return _MemorySourceRow(
      row,
      expanded: expanded,
      sentOrigin: expanded && sent != null
          ? _sentOrigin(kind, row, sent)
          : null,
      onToggle: () => setState(() {
        if (expanded) {
          _expandedSent.remove(key);
        } else {
          _expandedSent.add(key);
        }
      }),
    );
  }

  List<OxMemoryReceiptRow>? _inspect(_MemoryReceiptKind kind) => switch (kind) {
    _MemoryReceiptKind.core => widget.runtime.inspectFirstCoreMemory(
      widget.message,
    ),
    _MemoryReceiptKind.related => widget.runtime.inspectFirstRecallMemory(
      widget.message,
    ),
    _MemoryReceiptKind.harness => widget.runtime.inspectHarnessMemory(
      widget.message,
    ),
  };

  Widget _sentOrigin(
    _MemoryReceiptKind kind,
    OxMemoryReceiptRow row,
    OxMemorySentBody sent,
  ) {
    final style = OxThemeScope.of(context).typography.bodyMuted;
    final origin = sent.origin;
    if (origin == null) return Text('旧回执仅含正文校验。', style: style);

    final runtime = widget.runtime;
    final providers = runtime.appProviders;
    final reply = widget.message;
    final replySession = runtime.activeSessionId;
    final owner = runtime.activeSession.agentId;
    if (owner.isEmpty ||
        providers == null ||
        providers.currentAgentId != owner) {
      return Text(memoryMessageUnavailable, style: style);
    }

    OxChatReadingSource? locate(String session, String turn) =>
        locateMemoryMessageSource(
          providers,
          runtime,
          agent: owner,
          session: session,
          turn: turn,
        );

    VoidCallback read(OxChatReadingSource opened, {OxDreamingSource? ref}) {
      final (session, turn) = (opened.session.id, opened.message.id);
      return () {
        if (!mounted) return;
        unawaited(
          showMemoryMessageSource(
            context,
            providers: providers,
            runtime: runtime,
            opened: opened,
            resolve: () {
              if (!mounted ||
                  !identical(widget.runtime, runtime) ||
                  !identical(widget.message, reply) ||
                  !identical(runtime.appProviders, providers) ||
                  runtime.activeSessionId != replySession ||
                  providers.currentAgentId != owner) {
                return null;
              }
              final current = _inspect(kind)
                  ?.where((item) => identical(item.source, row.source))
                  .singleOrNull
                  ?.sent
                  ?.origin;
              if (current == null) return null;
              final verified = ref == null
                  ? current.dreaming.isEmpty &&
                        (current.session, current.turn) == (session, turn)
                  : current.dreaming.contains(ref);
              return verified ? locate(session, turn) : null;
            },
          ),
        );
      };
    }

    if (origin.dreaming.isNotEmpty) {
      return MemoryDreamingReferences(
        sources: origin.dreaming,
        openSource: (ref) {
          final source = locate(ref.session, ref.turn);
          return source == null ? null : read(source, ref: ref);
        },
      );
    }
    if (origin.turn.isNotEmpty) {
      final source = locate(origin.session, origin.turn);
      return source == null
          ? Text(memoryMessageUnavailable, style: style)
          : OxListTile(
              title: memoryMessageAction(source),
              subtitle: source.session.title,
              horizontalPadding: 0,
              showDivider: false,
              showChevron: true,
              onTap: read(source),
            );
    }
    if (origin.session.isEmpty) {
      return Text('这条记忆没有关联到具体消息。', style: style);
    }
    final title =
        runtime.memoryChatTitles(owner)[origin.session] ?? origin.session;
    return Text('发送时来源 · $title', style: style);
  }

  Widget _firstRequest(
    BuildContext context,
    _MemoryReceiptKind kind,
    OxCoreMemoryReceipt receipt,
  ) => _section(kind, () {
    final t = OxThemeScope.of(context);
    final related = kind == _MemoryReceiptKind.related;
    final rows = _inspect(kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows == null)
          Text(
            related ? '当前无法查看相关记忆。' : '当前无法查看常驻记忆。',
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
              child: _row(kind, row),
            ),
        ],
      ],
    );
  });

  Widget _harness(BuildContext context, OxHarnessMemoryReceipt receipt) =>
      _section(_MemoryReceiptKind.harness, () {
        final t = OxThemeScope.of(context);
        final rows = _inspect(_MemoryReceiptKind.harness);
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
                        (
                          source: source,
                          state: '',
                          current: null,
                          sent: null,
                          sentUnavailable: null,
                        ),
                    ])
              Padding(
                padding: EdgeInsets.only(top: t.spacing.sm),
                child: _row(_MemoryReceiptKind.harness, row),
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
            ),
          if (related case final receipt? when receipt.owner == owner)
            _firstRequest(
              context,
              _MemoryReceiptKind.related,
              receipt,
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

class _MemorySourceRow extends StatelessWidget {
  const _MemorySourceRow(
    this.row, {
    required this.expanded,
    required this.onToggle,
    this.sentOrigin,
  });

  final OxMemoryReceiptRow row;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? sentOrigin;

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
              Text(row.state, style: t.typography.bodyMuted),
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
        if (row.sentUnavailable case final reason?)
          Padding(
            padding: EdgeInsets.only(top: t.spacing.xs),
            child: Text(reason, style: t.typography.bodyMuted),
          ),
        if (row.sent case final sent?) ...[
          Semantics(
            expanded: expanded,
            child: OxListTile(
              title: expanded ? '收起发送时版本' : '查看发送时版本',
              horizontalPadding: 0,
              showDivider: false,
              trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              onTap: onToggle,
            ),
          ),
          OxAnimatedSize(
            duration: OxMotionSpec.expandCollapseDuration,
            reverseDuration: OxMotionSpec.exitDuration,
            child: expanded
                ? _sentBody(context, sent)
                : const SizedBox.shrink(),
          ),
        ],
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

  Widget _sentBody(BuildContext context, OxMemorySentBody sent) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(row.source.excerpt ? '发送时节选' : '发送时正文', style: t.typography.label),
        SelectableText(
          sent.text,
          minLines: 1,
          maxLines: 6,
          style: t.typography.resolvedBodyReading,
        ),
        ?sentOrigin,
      ],
    );
  }
}
