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
  String? _references;
  bool _showDetails = false;

  Future<void> _change(Future<void> Function() task) async {
    if (_busy || !widget.active()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } on OxMemoryStorageException catch (error) {
      _error = error.message;
    } on PlatformException catch (error) {
      _error = error.message ?? '系统未能更新后台任务。';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.refresh();
      }
    }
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

  Future<void> _edit(OxDreamingSuggestion draft, String text) =>
      _change(() async {
        final opened = widget.review;
        var body = text;
        String? error;
        await OxSheet.show<void>(
          context,
          title: '编辑草稿',
          child: StatefulBuilder(
            builder: (sheet, redraw) {
              final t = OxThemeScope.of(sheet);
              void save() {
                try {
                  if (!mounted ||
                      !widget.active() ||
                      widget.review.owner != opened.owner) {
                    throw const OxMemoryStorageException('已切换 Agent，请关闭编辑器。');
                  }
                  final store = widget.providers.memoryStore;
                  final latest = store.dreamingReview(opened.owner);
                  final current = latest.background.drafts
                      .where((item) => item.digest == draft.digest)
                      .firstOrNull;
                  if (current == null) {
                    throw const OxMemoryStorageException('这条草稿已处理。');
                  }
                  if (current.editedText != draft.editedText) {
                    throw const OxMemoryStorageException('草稿已更新，重新打开可查看最新正文。');
                  }
                  store.editBackgroundDraft(
                    opened.owner,
                    latest,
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

  @override
  Widget build(BuildContext context) {
    final opened = widget.review;
    final owner = opened.owner;
    final bg = opened.background;
    if (!OxDreamingScheduler.supported && bg.epoch.isEmpty) {
      return const SizedBox.shrink();
    }
    final t = OxThemeScope.of(context);
    final store = widget.providers.memoryStore;
    final reports = bg.batch?.reports ?? bg.lastReports;
    final draft = bg.drafts.firstOrNull;
    final chatSource = widget.chatSource?.call();
    OxDreamingTurn? sourceFor(OxDreamingSource ref, {String? digest}) {
      final source = chatSource?.call(ref.chatRecord(owner));
      return source != null &&
              (digest == null || oxDreamingDigest(source.text) == digest)
          ? source
          : null;
    }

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
                final row = sourceFor(ref, digest: digest);
                final read = widget.onReadConversation;
                return OxListTile(
                  title: row == null ? '来源 ${i + 1} 当前不可用' : '来源 ${i + 1}',
                  subtitle: row?.text ?? ref.session,
                  showChevron: row != null && read != null,
                  onTap: row == null || read == null
                      ? null
                      : () {
                          if (!widget.active() || widget.review.owner != owner) {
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
    final original = draft == null
        ? null
        : sourceFor(draft.sources.first, digest: draft.digest);
    return Padding(
      padding: EdgeInsets.only(top: t.spacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('后台整理', style: t.typography.cardTitle)),
              if (bg.epoch.isNotEmpty)
                OxIconButton(
                  icon: Icons.refresh_rounded,
                  semanticLabel: '刷新进度',
                  tooltip: '刷新进度',
                  onPressed: _busy ? null : widget.refresh,
                ),
            ],
          ),
          if (OxDreamingScheduler.supported)
            OxListTile(
              title: '为当前 Agent 启用',
              subtitle: '充电、设备闲置且电量高于 30% 时，每满 50 个新完成的对话轮次，在本机生成草稿。',
              showChevron: false,
              trailing: OxSwitch(
                value: bg.enabled,
                onChanged: _busy ? null : _toggle,
                semanticLabel: '后台整理',
              ),
            ),
          if (_error != null) Text(_error!, style: t.typography.body),
          if (bg.epoch.isNotEmpty) ...[
            if (bg.enabled && bg.batch == null && bg.lastReports.isEmpty)
              Text('等待满足后台整理条件', style: t.typography.body),
            if (bg.batch != null)
              Text('已记录 ${bg.batch!.stage} / 6 个阶段', style: t.typography.body),
            if (!bg.enabled) Text('已暂停后台整理', style: t.typography.body),
            if (bg.batch != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OxButton(
                  label: '取消这一批',
                  tone: OxButtonTone.ghost,
                  onPressed: _busy
                      ? null
                      : () => _change(() async {
                          store.cancelBackgroundBatch(owner, opened);
                        }),
                ),
              ),
          ],
          if (draft != null) ...[
            SizedBox(height: t.spacing.sm),
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '待审核草稿 ${bg.drafts.length} 条',
                    style: t.typography.label,
                  ),
                  SizedBox(height: t.spacing.sm),
                  Text(
                    draft.editedText ?? original?.text ?? '原文当前不可用',
                    style: t.typography.body,
                  ),
                  links(draft.digest, draft.sources, digest: draft.digest),
                  SizedBox(height: t.spacing.sm),
                  OxButton(
                    label: '采用草稿并存为 L2',
                    onPressed: _busy
                        ? null
                        : () => _change(() async {
                            store.decideDreaming(
                              owner,
                              opened,
                              draft.digest,
                              accept: true,
                              background: true,
                              chatSource: widget.chatSource?.call(),
                            );
                            widget.providers.notifyMemoryChanged();
                          }),
                  ),
                  if (store.hasDreamingUpdateTargets(owner)) ...[
                    SizedBox(height: t.spacing.xs),
                    OxButton(
                      label: '用草稿更新已有记忆',
                      tone: OxButtonTone.secondary,
                      onPressed: _busy
                          ? null
                          : () => _change(
                              () => showDreamingRevisionSheet(
                                context,
                                providers: widget.providers,
                                review: opened,
                                suggestion: draft,
                                active: () =>
                                    mounted &&
                                    widget.active() &&
                                    widget.review.owner == owner,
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
                            : () => _edit(
                                draft,
                                draft.editedText ?? original?.text ?? '',
                              ),
                      ),
                      OxButton(
                        label: '忽略草稿',
                        tone: OxButtonTone.ghost,
                        onPressed: _busy
                            ? null
                            : () => _change(() async {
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
