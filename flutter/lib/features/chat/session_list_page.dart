import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

typedef _SessionRow = ({
  String id,
  String title,
  String agentId,
  String agentName,
  String avatarSpec,
  String time,
  int count,
  String preview,
  bool isActive,
});

class SessionListPage extends StatefulWidget {
  const SessionListPage({
    super.key,
    this.onOpenSession,
    this.runtime,
    this.providers,
  });

  final void Function(String sessionId)? onOpenSession;
  final OxChatRuntimeController? runtime;
  final OxAppProviders? providers;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  String _groupBy = '时间';
  String _query = '';
  bool _batchMode = false;
  bool _importing = false;
  final Set<String> _selected = <String>{};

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

  List<_SessionRow> _sessions(String query) {
    final runtime = widget.runtime;
    if (runtime == null) return const [];
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = <_SessionRow>[];
    for (final session in runtime.sessions) {
      final messages = runtime.messagesOf(session.id);
      final text = messages.lastOrNull?.visibleTextAt(now) ?? '';
      final agent = widget.providers?.resolveAgent(session.agentId);
      final name = agent?.name ?? runtime.agentLabelOf(session.agentId);
      final match = pattern?.firstMatch(text);
      if (pattern != null && match == null &&
          !pattern.hasMatch(session.title) && !pattern.hasMatch(name)) {
        continue;
      }
      final excerpt = match == null
          ? text.characters.take(140).toString()
          : OxSearchText.snippet(text, match);
      rows.add((
        id: session.id,
        title: session.title,
        agentId: session.agentId,
        agentName: name,
        avatarSpec: agent?.avatar ?? '',
        time: session.updatedAt,
        count: messages.length,
        preview: excerpt.replaceAll(RegExp(r'\s+'), ' ').trim(),
        isActive: session.id == runtime.activeSessionId,
      ));
    }
    return rows;
  }

  void _deleteSelected() {
    final runtime = widget.runtime;
    if (runtime != null) {
      for (final id in _selected.toList()) {
        runtime.deleteSession(id);
      }
    }
    setState(() {
      _selected.clear();
      _batchMode = false;
    });
  }

  Future<void> _renameSession(String sessionId, String currentTitle) async {
    final rt = widget.runtime;
    if (rt == null) return;
    final next = await OxDialog.prompt(
      context,
      title: '重命名对话',
      label: '会话标题',
      initialValue: currentTitle,
      confirmLabel: '保存',
    );
    if (next == null || next.trim().isEmpty || !mounted) return;
    rt.renameSession(sessionId, next.trim());
    OxToast.show(context, '已更新对话标题', tone: OxToastTone.success);
  }

  Future<void> _importTranscript() async {
    final runtime = widget.runtime;
    if (runtime == null || _importing) return;
    var agentId = runtime.activeSession.agentId;
    setState(() => _importing = true);
    try {
      final documents = await OxImportedTranscript.open();
      if (!mounted || documents == null) return;
      var selected = documents.indexWhere((d) => d.unavailable.isEmpty);
      if (selected < 0) selected = 0;
      final titles = <String, String>{};
      final agents = widget.providers?.agents ?? const <OxAgentSummary>[];
      final theme = OxThemeScope.of(context);
      OxChatSessionMeta? confirmedExisting;
      final confirmed = await OxSheet.show<bool>(
        context,
        title: '导入对话',
        child: StatefulBuilder(
          builder: (context, update) {
            final doc = documents[selected];
            final firstMessage = doc.rows.where((row) => row.user).firstOrNull ?? doc.rows.firstOrNull;
            final existing = runtime.importedTranscriptSession(
              agentId,
              doc.digest,
            );
            final title =
                titles[doc.digest] ??
                (doc.title.trim().isEmpty ? '导入的对话' : doc.title);
            final owner = '归属 Agent · ${runtime.agentLabelOf(agentId)}';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (documents.length > 1)
                  OxButton(
                    label:
                        '选择会话 · ${selected + 1}/${documents.length} · ${doc.title}',
                    tone: OxButtonTone.secondary,
                    onPressed: () async {
                      final index = await _chooseTranscriptItem(
                        context,
                        title: '选择要导入的会话',
                        count: documents.length,
                        selected: selected,
                        label: (i) => documents[i].title,
                        detail: (i) => documents[i].unavailable.isEmpty
                            ? '${documents[i].rows.length} 条消息'
                            : documents[i].unavailable,
                      );
                      if (context.mounted && index != null) {
                        update(() => selected = index);
                      }
                    },
                  ),
                if (agents.length > 1)
                  OxButton(
                    label: owner,
                    tone: OxButtonTone.ghost,
                    onPressed: () async {
                      final index = await _chooseTranscriptItem(
                        context,
                        title: '选择归属 Agent',
                        count: agents.length,
                        selected: agents.indexWhere((a) => a.id == agentId),
                        label: (i) => agents[i].name,
                      );
                      if (context.mounted && index != null) {
                        update(() => agentId = agents[index].id);
                      }
                    },
                  )
                else
                  Text(owner, style: theme.typography.body),
                SizedBox(height: theme.spacing.xs),
                if (doc.unavailable.isNotEmpty)
                  Text(doc.unavailable, style: theme.typography.body)
                else ...[
                  Text(
                    doc.operit
                        ? '所选会话有 ${doc.rows.length} 条记录'
                        : '文件中有 ${doc.rows.length} 条消息',
                    style: theme.typography.bodyMuted,
                  ),
                  if (firstMessage != null && existing == null) ...[
                    SizedBox(height: theme.spacing.xs),
                    Text(
                      firstMessage.text.characters.take(120).toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body,
                    ),
                  ],
                  if (doc.previewNote.isNotEmpty)
                    Text(doc.previewNote, style: theme.typography.bodyMuted),
                  if (doc.alternatives > 0)
                    Text(
                      '仅导入当时显示的回复，另有 ${doc.alternatives} 个备选版本。',
                      style: theme.typography.bodyMuted,
                    ),
                  if (doc.emptyMessages > 0)
                    Text(
                      '已略过 ${doc.emptyMessages} 条无可见正文的消息。',
                      style: theme.typography.bodyMuted,
                    ),
                  SizedBox(height: theme.spacing.md),
                  if (existing == null)
                    OxTextField(
                      key: ValueKey(doc.digest),
                      label: '会话标题',
                      initialValue: title,
                      onChanged: (value) =>
                          update(() => titles[doc.digest] = value),
                    )
                  else
                    Text(
                      '此文件已导入到「${existing.title}」。',
                      style: theme.typography.body,
                    ),
                  SizedBox(height: theme.spacing.md),
                  OxButton(
                    label: existing == null ? '导入并打开' : '打开已有会话',
                    onPressed: existing != null || title.trim().isNotEmpty
                        ? () {
                            confirmedExisting = existing;
                            Navigator.pop(context, true);
                          }
                        : null,
                  ),
                ],
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            );
          },
        ),
      );
      if (!mounted || confirmed != true) return;
      final doc = documents[selected];
      if (confirmedExisting != null &&
          runtime.importedTranscriptSession(agentId, doc.digest) !=
              confirmedExisting) {
        throw const FormatException('已有会话发生变化，请重新选择文件。');
      }
      final session = runtime.importTranscript(
        doc,
        agentId: agentId,
        title: titles[doc.digest] ?? doc.title,
      );
      (widget.onOpenSession ?? runtime.switchSession)(session.id);
    } on FormatException catch (error) {
      if (mounted) {
        OxToast.show(context, error.message, tone: OxToastTone.error);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        OxToast.show(
          context,
          error.code == 'TRANSCRIPT_DOCUMENT'
              ? '无法读取对话文件。JSON 和 Markdown 限 16 MiB，ZIP 或 SQLite 备份限 64 MiB。'
              : '无法打开文件选择器，请重试。',
          tone: OxToastTone.error,
        );
      }
    } catch (_) {
      if (mounted) {
        OxToast.show(context, '无法导入对话，请检查文件和本机存储。', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final filtered = _sessions(_query.trim());

    if (_groupBy == '智能体') {
      filtered.sort((a, b) => a.agentName.compareTo(b.agentName));
    }

    return OxPageScaffold(
      title: '会话历史',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_batchMode && widget.runtime != null) ...[
            Tooltip(
              message: '导入对话',
              child: OxButton(
                label: '导入',
                size: OxButtonSize.compact,
                tone: OxButtonTone.secondary,
                onPressed: _importing ? null : _importTranscript,
              ),
            ),
            SizedBox(width: sp.xs),
          ],
          if (_batchMode && _selected.isNotEmpty) ...[
            OxButton(
              label: '删除 ${_selected.length}',
              tone: OxButtonTone.danger,
              size: OxButtonSize.compact,
              onPressed: _deleteSelected,
            ),
            SizedBox(width: sp.xs),
          ],
          OxButton(
            label: _batchMode ? '完成' : '多选',
            tone: _batchMode ? OxButtonTone.primary : OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: () => setState(() {
              _batchMode = !_batchMode;
              _selected.clear();
            }),
          ),
        ],
      ),
      children: [
        OxTextField(
          hint: '搜索会话标题、助手或内容摘要',
          prefixIcon: Icons.search_rounded,
          showClearButton: true,
          onChanged: (v) => setState(() => _query = v),
        ),
        SizedBox(height: sp.sm),
        OxChoiceChipGroup<String>(
          scrollable: false,
          compact: true,
          items: const <OxSegmentItem<String>>[
            OxSegmentItem(value: '时间', label: '按时间'),
            OxSegmentItem(value: '智能体', label: '按智能体'),
          ],
          selectedValue: _groupBy,
          onChanged: (g) => setState(() => _groupBy = g),
        ),
        SizedBox(height: sp.md),
        if (filtered.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  '暂无会话记录',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < filtered.length; i++)
                  GestureDetector(
                    onLongPress: _batchMode
                        ? null
                        : () => _renameSession(
                              filtered[i].id,
                              filtered[i].title,
                            ),
                    child: OxListTile(
                      leading: OxAvatar(
                        name: filtered[i].agentName,
                        avatarSpec: filtered[i].avatarSpec,
                        size: 34,
                        isAssistant: true,
                      ),
                      title: filtered[i].title,
                      subtitle: filtered[i].preview.isEmpty
                          ? '${filtered[i].agentName} · ${filtered[i].count} 条消息 · ${filtered[i].time}'
                          : '${filtered[i].agentName} · ${filtered[i].count} 条 · ${filtered[i].time}\n${filtered[i].preview}',
                      showDivider: i < filtered.length - 1,
                      trailing: _batchMode
                          ? Icon(
                              _selected.contains(filtered[i].id)
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 20,
                              color: _selected.contains(filtered[i].id)
                                  ? t.colors.brandPrimary
                                  : t.colors.inkMuted,
                            )
                          : (filtered[i].isActive
                              ? const OxBadge(
                                  label: '当前',
                                  tone: OxBadgeTone.accent,
                                )
                              : null),
                      showChevron: !_batchMode && !filtered[i].isActive,
                      onTap: () {
                        final id = filtered[i].id;
                        if (_batchMode) {
                          setState(() {
                            _selected.contains(id)
                                ? _selected.remove(id)
                                : _selected.add(id);
                          });
                        } else {
                          widget.onOpenSession?.call(id);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

Future<int?> _chooseTranscriptItem(
  BuildContext context, {
  required String title,
  required int count,
  required int selected,
  required String Function(int) label,
  String Function(int)? detail,
}) {
  final theme = OxThemeScope.of(context);
  var shown = List<int>.generate(count, (i) => i);
  return OxSheet.show<int>(
    context,
    title: title,
    child: StatefulBuilder(
      builder: (context, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 8)
            OxTextField(
              label: '搜索',
              onChanged: (value) => update(() {
                final query = value.trim().toLowerCase();
                shown = [
                  for (var i = 0; i < count; i++)
                    if (label(i).toLowerCase().contains(query)) i,
                ];
              }),
            ),
          if (shown.isEmpty)
            Text('没有匹配项', style: theme.typography.bodyMuted)
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .44,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: shown.length,
                  itemBuilder: (context, pos) {
                    final i = shown[pos];
                    return ListTile(
                      title: Text(label(i)),
                      subtitle: detail == null ? null : Text(detail(i)),
                      selected: i == selected,
                      trailing: i == selected ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(context, i),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
