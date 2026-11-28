import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<bool?> showDreamingSourceRevisionSheet(
  BuildContext context, {
  required OxAppProviders providers,
  required OxMemoryRecord record,
  required bool Function() active,
  required OxDreamingChatSource? Function() chatSource,
  required Iterable<OxMemoryRecord> Function() conversationRecords,
  Listenable? sourceChanges,
}) {
  final store = providers.memoryStore;
  List<OxDreamingSourceRevision> preview() =>
      store.previewDreamingSourceRevisions(
        record,
        chatSource: chatSource(),
        conversationRecords: conversationRecords(),
      );
  var revisions = preview();
  OxDreamingSourceRevision? selected;
  var body = '';
  String? error;

  return OxSheet.show<bool>(
    context,
    title: '复核整理来源',
    bodyHandlesScroll: true,
    child: ListenableBuilder(
      listenable: Listenable.merge([providers, sourceChanges]),
      builder: (_, _) => StatefulBuilder(
        builder: (sheet, redraw) {
          final t = OxThemeScope.of(sheet);
          final sp = t.spacing;
          if (!active()) {
            return const Text('此记忆已变化或不可用。请重新打开记忆。');
          }
          bool canAct() => active() && ModalRoute.isCurrentOf(sheet) == true;
          final revision = selected;

          void refresh() {
            if (!canAct()) return;
            try {
              final next = preview();
              FocusScope.of(sheet).unfocus();
              redraw(() {
                revisions = next;
                selected = null;
                error = null;
              });
            } on OxMemoryStorageException catch (failure) {
              redraw(() => error = failure.message);
            }
          }

          void confirm() {
            if (revision == null || !canAct()) return;
            try {
              final result = store.saveDreamingSourceRevision(
                revision,
                content: body,
                chatSource: chatSource(),
              );
              Navigator.of(sheet).pop();
              providers.notifyMemoryChanged();
              if (!context.mounted) return;
              final version = result.saved.version;
              final moved = result.movedToLongTerm.length;
              OxToast.show(
                context,
                moved == 0
                    ? '已保存第 $version 版。'
                    : '已保存第 $version 版。$moved 条常驻记忆已移至 L2。',
              );
            } on OxMemoryStorageException catch (failure) {
              redraw(() => error = failure.message);
            }
          }

          return ListView(
            key: ValueKey(revision),
            children: [
              Text(
                '当前正文 · ${record.layer.key} · 第 ${record.version} 版',
                style: t.typography.cardTitle,
              ),
              SizedBox(height: sp.xs),
              Text(record.content, style: t.typography.body),
              SizedBox(height: sp.md),
              if (revision == null) ...[
                if (revisions.isEmpty)
                  Text(
                    '当前来源不足 ${OxDreamingProvenance.minimumSourceTurns} 个正文一致的独立轮次。',
                    style: t.typography.bodyMuted,
                  )
                else ...[
                  Text('选择要采用的一组来源', style: t.typography.cardTitle),
                  for (final option in revisions)
                    OxListTile(
                      title: option.original,
                      subtitle: '${option.provenance.sources.length} 个已核对来源',
                      showChevron: true,
                      onTap: () {
                        if (!canAct()) return;
                        redraw(() {
                          selected = option;
                          body = option.body;
                          error = null;
                        });
                      },
                    ),
                ],
              ] else ...[
                Text('当前来源原文', style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                SelectableText(revision.original, style: t.typography.body),
                MemoryDreamingReferences(sources: revision.provenance.sources),
                SizedBox(height: sp.sm),
                OxTextField(
                  key: ValueKey(revision),
                  label: '修订正文',
                  initialValue: revision.body,
                  minLines: 2,
                  maxLines: 6,
                  onChanged: (value) => redraw(() => body = value),
                ),
              ],
              if (error != null)
                Padding(
                  padding: EdgeInsets.only(top: sp.sm),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(error!, style: t.typography.body),
                  ),
                ),
              SizedBox(height: sp.sm),
              if (revision != null)
                OxButton(
                  label: '确认修订为新版本',
                  onPressed: body.trim().isEmpty ? null : confirm,
                ),
              OxButton(
                label: '重新核对来源',
                tone: OxButtonTone.ghost,
                onPressed: refresh,
              ),
              if (revision == null)
                OxButton(
                  label: '编辑记忆正文',
                  tone: OxButtonTone.ghost,
                  onPressed: () {
                    if (canAct()) Navigator.of(sheet).pop(true);
                  },
                ),
            ],
          );
        },
      ),
    ),
  );
}

Future<void> showDreamingRevisionSheet(
  BuildContext context, {
  required OxAppProviders providers,
  required OxDreamingReview review,
  required OxDreamingSuggestion suggestion,
  required bool Function() active,
  required OxDreamingChatSource? Function() chatSource,
  ValueChanged<OxMemoryRecord>? onReadConversation,
  ValueChanged<OxMemoryRecord>? onOpenSource,
  void Function(String agent, String session, String turn)? onOpenChat,
  bool background = false,
}) async {
  final store = providers.memoryStore;
  final owner = review.owner;
  final (:original, :body, :targets) = store.previewDreamingUpdate(
    owner,
    review,
    suggestion.digest,
    background: background,
    chatSource: chatSource(),
  );
  OxMemoryRecord? selected;
  var query = '';
  String? error;
  await OxSheet.show<void>(
    context,
    title: '更新已有记忆',
    bodyHandlesScroll: true,
    child: StatefulBuilder(
      builder: (sheet, redraw) {
        final t = OxThemeScope.of(sheet);
        final sp = t.spacing;
        final target = selected;
        if (target == null) {
          final needle = query.trim().toLowerCase();
          final matches = targets
              .where(
                (record) =>
                    needle.isEmpty ||
                    record.content.toLowerCase().contains(needle) ||
                    record.id.toLowerCase().contains(needle),
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '查找要更新的记忆',
                initialValue: query,
                prefixIcon: Icons.search_rounded,
                showClearButton: true,
                onChanged: (value) => redraw(() => query = value),
              ),
              SizedBox(height: sp.sm),
              Expanded(
                child: ListView.builder(
                  itemCount: matches.isEmpty ? 1 : matches.length,
                  itemBuilder: (_, index) {
                    if (matches.isEmpty) return const Text('没有匹配的记忆。');
                    final row = matches[index];
                    return OxListTile(
                      title: row.content,
                      subtitle:
                          '${row.layer.key} · ${row.effectiveSection.label} · 第 ${row.version} 版',
                      showChevron: true,
                      onTap: () {
                        if (!active() ||
                            ModalRoute.isCurrentOf(sheet) != true) {
                          return;
                        }
                        FocusScope.of(sheet).unfocus();
                        redraw(() {
                          selected = row;
                          error = null;
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          );
        }

        void confirm() {
          if (ModalRoute.isCurrentOf(sheet) != true) return;
          if (!active()) {
            redraw(() => error = '此 Agent 的记忆库已不可用。请关闭面板。');
            return;
          }
          try {
            final result = store.decideDreaming(
              owner,
              review,
              suggestion.digest,
              accept: true,
              background: background,
              chatSource: chatSource(),
              replacing: target,
            )!;
            Navigator.of(sheet).pop();
            providers.notifyMemoryChanged();
            if (!context.mounted) return;
            OxToast.show(
              context,
              result.movedToLongTerm.isEmpty
                  ? '已保存第 ${result.saved.version} 版。'
                  : '已更新记忆，${result.movedToLongTerm.length} 条常驻记忆退回 L2。',
            );
          } on OxMemoryStorageException catch (failure) {
            redraw(() => error = failure.message);
          }
        }

        VoidCallback? openSource(OxDreamingSource source) {
          if (source.fromChat
              ? onReadConversation == null && onOpenChat == null
              : onOpenSource == null) {
            return null;
          }
          return () {
            if (!active() || ModalRoute.isCurrentOf(sheet) != true) return;
            try {
              store.previewDreamingUpdate(
                owner,
                review,
                suggestion.digest,
                background: background,
                chatSource: chatSource(),
              );
              if (source.fromChat) {
                Navigator.of(sheet).pop();
                if (onReadConversation case final read?) {
                  read(source.chatRecord(owner).copyWith(content: original));
                } else {
                  onOpenChat!(owner, source.session, source.turn);
                }
              } else {
                final row = store
                    .recordsForLink(
                      owner,
                      id: source.id,
                      layer: source.layer.key,
                    )
                    .singleOrNull;
                if (row == null) {
                  throw const OxMemoryStorageException('此来源当前不可用。请重新核对。');
                }
                Navigator.of(sheet).pop();
                onOpenSource!(row);
              }
            } on OxMemoryStorageException catch (failure) {
              redraw(() => error = failure.message);
            }
          };
        }

        Widget passage(String title, String content) => OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(content, style: t.typography.body),
            ],
          ),
        );

        return ListView(
          children: [
            passage(
              '当前正文 · ${target.layer.key} · 第 ${target.version} 版',
              target.content,
            ),
            SizedBox(height: sp.sm),
            passage('拟采用的正文', body),
            if (body != original) ...[
              SizedBox(height: sp.sm),
              passage('来源原文', original),
            ],
            MemoryDreamingReferences(
              sources: suggestion.sources,
              original: original,
              openSource: openSource,
            ),
            if (target.layer == OxMemoryLayer.l3)
              Padding(
                padding: EdgeInsets.only(bottom: sp.sm),
                child: Text(
                  '超出常驻预算时，部分常驻记忆会退回 L2。',
                  style: t.typography.bodyMuted,
                ),
              ),
            if (error != null)
              Padding(
                padding: EdgeInsets.only(bottom: sp.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error!, style: t.typography.body),
                ),
              ),
            OxButton(
              label: '确认更新为新版本',
              onPressed: error == null ? confirm : null,
            ),
            SizedBox(height: sp.xs),
            OxButton(
              label: '重新选择记忆',
              tone: OxButtonTone.ghost,
              onPressed: () => redraw(() => selected = null),
            ),
          ],
        );
      },
    ),
  );
}

class MemoryDreamingReferences extends StatefulWidget {
  const MemoryDreamingReferences({
    super.key,
    required this.sources,
    this.original,
    this.openSource,
  });

  final List<OxDreamingSource> sources;
  final String? original;
  final VoidCallback? Function(OxDreamingSource)? openSource;

  @override
  State<MemoryDreamingReferences> createState() =>
      _MemoryDreamingReferencesState();
}

class _MemoryDreamingReferencesState extends State<MemoryDreamingReferences> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxListTile(
          title: _show ? '收起整理来源' : '核对 ${widget.sources.length} 个整理来源',
          trailing: Icon(_show ? Icons.expand_less : Icons.expand_more),
          showDivider: _show,
          onTap: () => setState(() => _show = !_show),
        ),
        if (_show)
          for (final source in widget.sources)
            Builder(
              builder: (context) {
                final open = widget.openSource?.call(source);
                return OxListTile(
                  title:
                      '${source.layer.key} · ${source.session} · ${source.turn}',
                  subtitle:
                      widget.original ??
                      (widget.openSource != null && open == null
                          ? '来源消息当前不可用'
                          : null),
                  showChevron: open != null,
                  onTap: open,
                );
              },
            ),
      ],
    );
  }
}
