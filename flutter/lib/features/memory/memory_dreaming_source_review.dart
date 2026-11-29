import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'memory_dreaming_revision_sheet.dart';
import 'memory_editor_sheet.dart';
import 'memory_labels.dart';

typedef _SourceReading = ({
  OxMemoryRecord? record,
  OxChatReadingSource? chat,
  OxDreamingTurn? checked,
});

class MemoryDreamingSourceReview extends StatefulWidget {
  MemoryDreamingSourceReview({
    required this.providers,
    required this.record,
    this.runtime,
    this.history,
    this.libraryScoped = false,
    this.showVersion = true,
    this.onOpenMessage,
    this.chatSource,
    this.allowRevision = true,
  }) : super(
         key: ValueKey((
           record.agentId,
           record.layer,
           record.id,
           (history ?? record.currentVersion).number,
           history != null,
         )),
       );

  final OxAppProviders providers;
  final OxMemoryRecord record;
  final OxChatRuntimeController? runtime;
  final OxMemoryVersion? history;
  final bool libraryScoped;
  final bool showVersion;
  final bool allowRevision;
  final OxDreamingChatSource? Function()? chatSource;
  final void Function(String agent, String session, String message)?
  onOpenMessage;

  OxMemoryVersion get _version => history ?? record.currentVersion;

  OxDreamingChatSource? get _chatSource =>
      chatSource?.call() ?? runtime?.dreamingChatSource(record.agentId);

  @override
  State<MemoryDreamingSourceReview> createState() =>
      _MemoryDreamingSourceReviewState();
}

class _MemoryDreamingSourceReviewState
    extends State<MemoryDreamingSourceReview> {
  bool _expanded = false;

  bool _canRead(MemoryDreamingSourceReview opened) {
    final owner = opened.record.agentId;
    final providers = opened.providers;
    return mounted &&
        opened.key == widget.key &&
        opened._version == widget._version &&
        opened.libraryScoped == widget.libraryScoped &&
        identical(providers, widget.providers) &&
        identical(opened.runtime, widget.runtime) &&
        providers.canEditAgentMemory(
          owner,
          requireProfile: opened.libraryScoped,
        ) &&
        (opened.libraryScoped || providers.currentAgentId == owner);
  }

  _SourceReading _sourceReading(
    MemoryDreamingSourceReview opened,
    OxDreamingSource ref,
    List<OxMemoryRecord> rows,
    OxDreamingTurn? checked,
  ) {
    final owner = opened.record.agentId;
    final row = ref.fromChat
        ? null
        : rows
              .where(
                (row) =>
                    row.agentId == owner &&
                    row.id == ref.id &&
                    row.layer == ref.layer,
              )
              .singleOrNull;
    final record =
        row != null &&
            ((row.sourceSession, row.sourceTurnId) == (ref.session, ref.turn) ||
                checked != null)
        ? row
        : null;
    final chat = opened.providers.activeAgentById(owner) == null
        ? null
        : opened.runtime?.locateMessageForReading(
            agentId: owner,
            sessionId: ref.session,
            messageId: ref.turn,
          );
    return (record: record, chat: chat, checked: checked);
  }

  _SourceReading? _resolve(
    MemoryDreamingSourceReview opened,
    OxDreamingSource ref, {
    bool refresh = false,
  }) {
    if (!_canRead(opened)) return null;
    final owner = opened.record.agentId;
    final store = opened.providers.memoryStore;
    try {
      final rows = refresh
          ? store.readCurrentRecords(owner)
          : store.recordsOf(owner);
      final note = rows
          .where(
            (row) =>
                row.agentId == owner &&
                row.id == opened.record.id &&
                row.layer == opened.record.layer,
          )
          .singleOrNull;
      final version = opened._version;
      if (note == null ||
          (opened.history == null
              ? note.currentVersion != version
              : !note.history.contains(version))) {
        return null;
      }
      final evidence = OxDreamingEvidence(rows, opened._chatSource);
      return _sourceReading(
        opened,
        ref,
        rows,
        evidence.sourceFor(
          ref,
          owner: owner,
          reviewedDigest: version.dreaming?.digest,
        ),
      );
    } on OxMemoryStorageException {
      return null;
    }
  }

  String _sourceStatus(_SourceReading source, String digest) {
    if (source.checked case final checked?) {
      return oxDreamingDigest(checked.text) == digest ? '与审核时一致' : '原文已更改';
    }
    if (source.record?.sourceDeleted == true) return memorySourceDeletedLabel;
    if (source.record?.recallPaused == true) return memoryRecallPausedLabel;
    final message = source.chat?.message;
    final chatText = message == null
        ? null
        : message.text.isEmpty
        ? message.rawMarkdown
        : message.text;
    if ([
      source.record?.content,
      chatText,
    ].whereType<String>().any((text) => oxDreamingDigest(text) != digest)) {
      return '原文已更改';
    }
    return '来源当前不可用';
  }

  Future<void> _readSource(
    MemoryDreamingSourceReview opened,
    OxDreamingSource ref,
  ) async {
    if (!_canRead(opened) || ModalRoute.isCurrentOf(context) != true) return;
    final providers = opened.providers;
    final owner = opened.record.agentId;
    final digest = opened._version.dreaming!.digest;
    bool canJump(_SourceReading? source) =>
        source?.chat?.archived == false &&
        providers.currentAgentId == owner &&
        widget.onOpenMessage != null;

    final first = _resolve(opened, ref, refresh: true);
    if (first == null || (first.record == null && first.chat == null)) {
      providers.notifyMemoryChanged();
      if (mounted) OxToast.show(context, '此来源已变化，请重新查看。');
      return;
    }
    final jump = await OxSheet.show<bool>(
      context,
      title: first.record != null ? '来源记忆' : ref.layer.label,
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: Listenable.merge([providers, opened.runtime]),
        builder: (sheet, _) {
          final t = OxThemeScope.of(sheet);
          final source = _resolve(opened, ref);
          final chat = source?.chat;
          final record = source?.record;
          if (source == null || (record == null && chat == null)) {
            return Text('这条来源当前不可用。', style: t.typography.bodyMuted);
          }
          final canOpenChat = canJump(source);
          final message = chat?.message;
          final visible = message?.visibleTextAt(
                DateTime.now().millisecondsSinceEpoch,
              ) ??
              '';
          final canReadMarkdown = message != null &&
              message.text.isEmpty &&
              message.deliveryState == 'sent' &&
              !message.awaitingSegmentCommit;
          final text =
              record?.content ??
              (visible.isEmpty && canReadMarkdown
                  ? source.checked?.text ?? visible
                  : visible);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_sourceStatus(source, digest), style: t.typography.bodyMuted),
              SizedBox(height: t.spacing.sm),
              Flexible(
                child: OxExcerptReader(
                  text: text.isEmpty ? '这条来源没有可阅读的正文。' : text,
                  style: t.typography.body,
                  searchLabel: '查找来源原文',
                  footer: OxListTile(
                    title: canOpenChat
                        ? '定位来源消息'
                        : chat?.session.title ?? ref.session,
                    subtitle: chat?.archived == true
                        ? '压缩前原文'
                        : canOpenChat
                        ? chat?.session.title
                        : null,
                    showDivider: false,
                    showChevron: canOpenChat,
                    onTap: canOpenChat
                        ? () {
                            if (sheet.mounted &&
                                ModalRoute.isCurrentOf(sheet) == true) {
                              Navigator.of(sheet).pop(true);
                            }
                          }
                        : null,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (jump != true ||
        !mounted ||
        !_canRead(opened) ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final current = _resolve(opened, ref, refresh: true);
    if (canJump(current)) {
      widget.onOpenMessage!(owner, ref.session, ref.turn);
    } else {
      providers.notifyMemoryChanged();
      if (mounted) OxToast.show(context, '此来源已变化，请重新查看。');
    }
  }

  Future<void> _reviseSources(MemoryDreamingSourceReview opened) async {
    if (!_canRead(opened) || ModalRoute.isCurrentOf(context) != true) return;
    final providers = opened.providers;
    final owner = opened.record.agentId;
    final hadProfile = providers.activeAgentById(owner) != null;
    bool active() =>
        _canRead(opened) &&
        providers.canEditAgentMemory(owner, requireProfile: hadProfile);
    OxDreamingChatSource? chatSource() =>
        opened.runtime?.dreamingChatSource(owner);
    try {
      final edit = await showDreamingSourceRevisionSheet(
        context,
        providers: providers,
        record: opened.record,
        active: active,
        chatSource: chatSource,
        sourceChanges: opened.runtime,
        conversationRecords: () =>
            opened.runtime?.memoryConversationRecords(owner) ?? const [],
      );
      if (!mounted ||
          edit != true ||
          !active() ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      await showMemoryEditor(
        context,
        providers: providers,
        agentId: owner,
        existing: opened.record,
        validate: () => active() ? null : '记忆库已切换，请重新打开记忆。',
      );
    } on OxMemoryStorageException catch (error) {
      providers.notifyMemoryChanged();
      if (mounted) OxToast.show(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final opened = widget;
    final provenance = opened._version.dreaming;
    if (provenance == null || !_canRead(opened)) return const SizedBox.shrink();
    final owner = opened.record.agentId;
    final t = OxThemeScope.of(context);
    final rows = opened.providers.memoryStore.recordsOf(owner);
    final evidence = OxDreamingEvidence(rows, opened._chatSource);
    final current = opened.history == null;
    final verified =
        current &&
        OxCoreMemory.hasSource(opened.record, evidence.verifiesRecord);
    final eligible = verified && !opened.record.recallPaused;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (opened.history == null)
          Padding(
            padding: EdgeInsets.only(bottom: t.spacing.xs),
            child: Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (opened.showVersion)
                  Text(
                    '第 ${opened.record.version} 版',
                    style: t.typography.cardTitle,
                  ),
                OxBadge(
                  label: opened.record.recallPaused
                      ? memoryRecallPausedLabel
                      : eligible
                      ? '可参与自动召回'
                      : '当前不可自动召回',
                  tone: eligible ? OxBadgeTone.accent : OxBadgeTone.warning,
                ),
              ],
            ),
          ),
        OxListTile(
          title: _expanded
              ? '收起整理来源'
              : opened.history == null
              ? '核对 ${provenance.sources.length} 个整理来源'
              : '核对第 ${opened._version.number} 版的 ${provenance.sources.length} 个来源',
          trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          showDivider: _expanded,
          onTap: () {
            if (!_canRead(opened)) return;
            if (!_expanded) {
              try {
                opened.providers.memoryStore.readCurrentRecords(owner);
              } on OxMemoryStorageException catch (error) {
                OxToast.show(context, error.message);
                return;
              }
              opened.providers.notifyMemoryChanged();
            }
            setState(() => _expanded = !_expanded);
          },
        ),
        if (_expanded)
          for (final ref in provenance.sources)
            Builder(
              builder: (context) {
                final checked = evidence.sourceFor(
                  ref,
                  owner: owner,
                  reviewedDigest: provenance.digest,
                );
                final source = _sourceReading(opened, ref, rows, checked);
                final canOpen = source.record != null || source.chat != null;
                return OxListTile(
                  title:
                      '${ref.layer.key} · ${source.chat?.session.title ?? ref.session}',
                  subtitle:
                      '${_sourceStatus(source, provenance.digest)} · ${ref.turn}',
                  showChevron: canOpen,
                  onTap: canOpen ? () => _readSource(opened, ref) : null,
                );
              },
            ),
        if (opened.allowRevision &&
            current &&
            opened.record.isLongTerm &&
            !opened.record.sourceDeleted &&
            !verified)
          OxListTile(
            title: '复核并修订记忆',
            showDivider: false,
            showChevron: true,
            onTap: () => _reviseSources(opened),
          ),
      ],
    );
  }
}
