import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_dreaming_scheduler.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_dreaming_revision_sheet.dart';

class MemoryBackgroundPanel extends StatefulWidget {
  const MemoryBackgroundPanel({
    super.key,
    required this.providers,
    required this.review,
    required this.active,
    required this.refresh,
    this.chatSource,
    this.onReadConversation,
  });
  final OxAppProviders providers;
  final OxDreamingReview review;
  final bool Function() active;
  final VoidCallback refresh;
  final OxDreamingChatSource? Function()? chatSource;
  final ValueChanged<OxMemoryRecord>? onReadConversation;

  @override
  State<MemoryBackgroundPanel> createState() => _MemoryBackgroundPanelState();
}

class _MemoryBackgroundPanelState extends State<MemoryBackgroundPanel> {
  bool _busy = false;
  String? _error;
  String? _selectedDigest;
  String? _references;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    _selectedDigest = widget.review.background.drafts.firstOrNull?.digest;
  }

  @override
  void didUpdateWidget(covariant MemoryBackgroundPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final drafts = widget.review.background.drafts;
    if (drafts.any((draft) => draft.digest == _selectedDigest)) return;
    if (_references == _selectedDigest) _references = null;
    _selectedDigest = drafts.firstOrNull?.digest;
  }

  bool _activeFor(OxAppProviders providers, String owner) =>
      mounted &&
      identical(widget.providers, providers) &&
      widget.review.owner == owner &&
      widget.active();

  Future<void> _change(Future<void> Function() task) async {
    if (!mounted || _busy || !widget.active()) return;
    final providers = widget.providers;
    final owner = widget.review.owner;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } on OxMemoryStorageException catch (error) {
      if (_activeFor(providers, owner)) _error = error.message;
    } on PlatformException catch (error) {
      if (_activeFor(providers, owner)) {
        _error = error.message ?? '系统未能更新后台任务。';
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_activeFor(providers, owner)) widget.refresh();
      }
    }
  }

  Future<void> _changeDraft(
    String owner,
    OxDreamingSuggestion draft,
    Future<void> Function() task,
  ) async {
    if (widget.review.owner != owner || _selectedDigest != draft.digest) return;
    await _change(task);
  }

  Future<void> _toggle(bool on) => _change(() async {
    final store = widget.providers.memoryStore;
    final opened = widget.review;
    if (on) {
      await OxDreamingScheduler.configure(true);
      try {
        if (mounted && widget.active() && widget.review.owner == opened.owner) {
          store.configureBackgroundDreaming(
            opened.owner,
            opened,
            enabled: true,
          );
        }
      } finally {
        if (store.backgroundDreamingOwners.isEmpty) {
          await OxDreamingScheduler.configure(false);
        }
      }
    } else {
      store.configureBackgroundDreaming(opened.owner, opened, enabled: false);
      await OxDreamingScheduler.configure(
        store.backgroundDreamingOwners.isNotEmpty,
      );
    }
  });

  Future<void> _edit(
    OxDreamingReview opened,
    OxDreamingSuggestion draft,
    String text,
  ) => _changeDraft(opened.owner, draft, () async {
    final providers = widget.providers;
    var body = text;
    String? error;
    await OxSheet.show<void>(
      context,
      title: '编辑草稿',
      child: StatefulBuilder(
        builder: (sheet, redraw) {
          final t = OxThemeScope.of(sheet);
          void save() {
            if (ModalRoute.isCurrentOf(sheet) != true) return;
            try {
              if (!_activeFor(providers, opened.owner)) {
                throw const OxMemoryStorageException('已切换 Agent，请关闭编辑器。');
              }
              providers.memoryStore.editBackgroundDraft(
                opened.owner,
                opened,
                draft.digest,
                body,
              );
              Navigator.of(sheet).pop();
            } on OxMemoryStorageException catch (failure) {
              redraw(() => error = failure.message);
            }
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '正文',
                initialValue: text,
                minLines: 2,
                maxLines: 7,
                errorText: error,
                onChanged: (value) {
                  body = value;
                  if (error != null) redraw(() => error = null);
                },
              ),
              SizedBox(height: t.spacing.md),
              OxButton(label: '保存草稿', onPressed: save),
            ],
          );
        },
      ),
    );
  });

  OxDreamingTurn? _sourceFor(
    String owner,
    OxDreamingSource ref,
    OxDreamingChatSource? chatSource, {
    String? digest,
  }) {
    final source = chatSource?.call(ref.chatRecord(owner));
    return source != null &&
            source.session == ref.session &&
            source.turn == ref.turn &&
            (digest == null || oxDreamingDigest(source.text) == digest)
        ? source
        : null;
  }

  String? _draftText(
    String owner,
    OxDreamingSuggestion draft,
    OxDreamingChatSource? chatSource,
  ) =>
      draft.editedText ??
      _sourceFor(
        owner,
        draft.sources.first,
        chatSource,
        digest: draft.digest,
      )?.text;

  Future<void> _chooseDraft(OxDreamingReview opened, BuildContext trigger) =>
      _change(() async {
        final providers = widget.providers;
        final store = providers.memoryStore;
        final owner = opened.owner;
        if (!_activeFor(providers, owner)) return;
        final selected = await OxSheet.show<String>(
          context,
          title: '待审核草稿',
          trigger: trigger,
          bodyHandlesScroll: true,
          child: ListenableBuilder(
            listenable: providers,
            builder: (sheet, _) {
              if (!_activeFor(providers, owner)) {
                return const Text('此 Agent 的记忆库已不可用。请关闭面板。');
              }
              try {
                final drafts = store.dreamingReview(owner).background.drafts;
                if (drafts.isEmpty) return const Text('没有待审核草稿。');
                final chatSource = widget.chatSource?.call();
                return ListView.builder(
                  itemCount: drafts.length,
                  itemBuilder: (row, index) {
                    final draft = drafts[index];
                    final chosen = draft.digest == _selectedDigest;
                    return OxListTile(
                      key: ValueKey(draft.digest),
                      title: '草稿 ${index + 1}',
                      subtitle:
                          _draftText(owner, draft, chatSource) ?? '原文当前不可用',
                      selected: chosen,
                      trailing: chosen ? const Icon(Icons.check_rounded) : null,
                      onTap: () {
                        if (_activeFor(providers, owner) &&
                            ModalRoute.isCurrentOf(row) == true) {
                          Navigator.of(row).pop(draft.digest);
                        }
                      },
                    );
                  },
                );
              } on OxMemoryStorageException catch (error) {
                return Text(error.message);
              }
            },
          ),
        );
        if (selected == null || !_activeFor(providers, owner)) return;
        final latest = store.dreamingReview(owner).background;
        if (latest.epoch != opened.background.epoch ||
            !latest.drafts.any((draft) => draft.digest == selected)) {
          throw const OxMemoryStorageException('这条草稿已处理。');
        }
        if (_selectedDigest != selected) {
          _selectedDigest = selected;
          _references = null;
        }
      });

  @override
  Widget build(BuildContext context) {
    final opened = widget.review;
    final owner = opened.owner;
    final bg = opened.background;
    if (!OxDreamingScheduler.supported && bg.epoch.isEmpty) {
      return const SizedBox.shrink();
    }
    final t = OxThemeScope.of(context);
    final providers = widget.providers;
    final store = providers.memoryStore;
    final reports = bg.batch?.reports ?? bg.lastReports;
    final draft = bg.drafts
        .where((item) => item.digest == _selectedDigest)
        .firstOrNull;
    final chatSource = widget.chatSource?.call();

    Widget links(
      String key,
      List<OxDreamingSource> sources, {
      String? digest,
    }) => Column(
      children: [
        OxListTile(
          horizontalPadding: 0,
          showDivider: false,
          title: _references == key ? '收起对话来源' : '查看 ${sources.length} 个对话来源',
          trailing: Icon(
            _references == key ? Icons.expand_less : Icons.expand_more,
            color: t.colors.contentSecondary,
          ),
          onTap: () =>
              setState(() => _references = _references == key ? null : key),
        ),
        if (_references == key)
          for (var i = 0; i < sources.length; i++)
            Builder(
              builder: (context) {
                final ref = sources[i];
                final record = ref.chatRecord(owner);
                final row = _sourceFor(owner, ref, chatSource, digest: digest);
                final read = widget.onReadConversation;
                return OxListTile(
                  title: row == null ? '来源 ${i + 1} 当前不可用' : '来源 ${i + 1}',
                  subtitle: row?.text ?? ref.session,
                  showChevron: row != null && read != null,
                  onTap: row == null || read == null
                      ? null
                      : () {
                          if (!_activeFor(providers, owner) ||
                              (digest != null && digest != _selectedDigest)) {
                            return;
                          }
                          if (widget.chatSource?.call()?.call(record) != row) {
                            widget.refresh();
                            OxToast.show(context, '此来源已变化，请重新查看。');
                            return;
                          }
                          read(record.copyWith(content: row.text));
                        },
                );
              },
            ),
      ],
    );
    final body = draft == null ? null : _draftText(owner, draft, chatSource);
    return Padding(
      padding: EdgeInsets.only(top: t.spacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxSectionHeader(
            title: '后台整理',
            trailing: bg.epoch.isEmpty
                ? null
                : OxIconButton(
                    icon: Icons.refresh_rounded,
                    semanticLabel: '刷新进度',
                    tooltip: '刷新进度',
                    onPressed: _busy ? null : widget.refresh,
                  ),
          ),
          OxCard(
            padding: EdgeInsets.symmetric(
              horizontal: t.spacing.cardPadding,
              vertical: t.spacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: t.spacing.xs,
              children: [
                if (OxDreamingScheduler.supported)
                  OxListTile(
                    title: '为当前 Agent 启用',
                    subtitle: '每完成 50 个新轮次，充电、闲置且电量高于 30% 时生成草稿。',
                    subtitleMaxLines: null,
                    horizontalPadding: 0,
                    showDivider: false,
                    trailing: OxSwitch(
                      value: bg.enabled,
                      onChanged: _busy ? null : _toggle,
                      semanticLabel: '后台整理',
                    ),
                  ),
                if (_error case final error?)
                  Text(
                    error,
                    style: t.typography.body.copyWith(color: t.colors.statusError),
                  ),
                if (bg.epoch.isNotEmpty) ...[
                  if (!bg.enabled)
                    Text('已暂停后台整理', style: t.typography.bodyMuted)
                  else if (bg.batch == null && bg.lastReports.isEmpty)
                    Text('等待满足后台整理条件', style: t.typography.bodyMuted),
                  if (bg.batch != null) ...[
                    Text('已记录 ${bg.batch!.stage} / 6 个阶段', style: t.typography.body),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OxButton(
                        label: '取消这一批',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: _busy
                            ? null
                            : () => _change(() async {
                                store.cancelBackgroundBatch(owner, opened);
                              }),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          if (draft != null) ...[
            SizedBox(height: t.spacing.sm),
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Builder(
                    builder: (trigger) => OxListTile(
                      horizontalPadding: 0,
                      title: '待审核草稿 ${bg.drafts.length} 条',
                      subtitle: bg.drafts.length > 1
                          ? '第 ${bg.drafts.indexOf(draft) + 1} 条'
                          : null,
                      showChevron: true,
                      onTap: _busy ? null : () => _chooseDraft(opened, trigger),
                    ),
                  ),
                  SizedBox(height: t.spacing.sm),
                  Text(body ?? '原文当前不可用', style: t.typography.body),
                  links(draft.digest, draft.sources, digest: draft.digest),
                  SizedBox(height: t.spacing.sm),
                  OxButton(
                    label: '采用草稿并存为 L2',
                    onPressed: _busy
                        ? null
                        : () => _changeDraft(owner, draft, () async {
                            store.decideDreaming(
                              owner,
                              opened,
                              draft.digest,
                              accept: true,
                              background: true,
                              chatSource: widget.chatSource?.call(),
                            );
                            providers.notifyMemoryChanged();
                          }),
                  ),
                  if (store.hasDreamingUpdateTargets(owner)) ...[
                    SizedBox(height: t.spacing.xs),
                    OxButton(
                      label: '用草稿更新已有记忆',
                      tone: OxButtonTone.secondary,
                      onPressed: _busy
                          ? null
                          : () => _changeDraft(
                              owner,
                              draft,
                              () => showDreamingRevisionSheet(
                                context,
                                providers: providers,
                                review: opened,
                                suggestion: draft,
                                active: () => _activeFor(providers, owner),
                                chatSource: () => widget.chatSource?.call(),
                                onReadConversation: widget.onReadConversation,
                                background: true,
                              ),
                            ),
                    ),
                  ],
                  SizedBox(height: t.spacing.xs),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: t.spacing.sm,
                    children: [
                      OxButton(
                        label: '编辑草稿',
                        tone: OxButtonTone.ghost,
                        onPressed: _busy
                            ? null
                            : () => _edit(opened, draft, body ?? ''),
                      ),
                      OxButton(
                        label: '忽略草稿',
                        tone: OxButtonTone.ghost,
                        onPressed: _busy
                            ? null
                            : () => _changeDraft(owner, draft, () async {
                                store.decideDreaming(
                                  owner,
                                  opened,
                                  draft.digest,
                                  accept: false,
                                  background: true,
                                );
                              }),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (reports.isNotEmpty) ...[
            SizedBox(height: t.spacing.sm),
            OxListTile(
              horizontalPadding: 0,
              showDivider: false,
              title: _showDetails ? '收起整理过程' : '查看整理过程',
              trailing: Icon(
                _showDetails ? Icons.expand_less : Icons.expand_more,
                color: t.colors.contentSecondary,
              ),
              onTap: () => setState(() => _showDetails = !_showDetails),
            ),
            if (_showDetails)
              for (final line in reports)
                Padding(
                  padding: EdgeInsets.only(bottom: t.spacing.xs),
                  child: Text(line, style: t.typography.bodyMuted),
                ),
          ],
          if (bg.conflicts.isNotEmpty) ...[
            SizedBox(height: t.spacing.md),
            Text('需要核对的来源冲突', style: t.typography.label),
            links('conflicts', bg.conflicts.map((r) => r.source).toList()),
          ],
          if (bg.topics.isNotEmpty) ...[
            SizedBox(height: t.spacing.md),
            Text('本批原文索引', style: t.typography.label),
            for (final topic in bg.topics) ...[
              Text(topic.title, style: t.typography.body),
              links(
                'topic-${topic.title}',
                topic.sources.map((r) => r.source).toList(),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
