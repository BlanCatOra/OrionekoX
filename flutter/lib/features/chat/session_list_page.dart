import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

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

  List<
      ({
        String id,
        String title,
        String agentId,
        String agentName,
        String avatarSpec,
        String time,
        int count,
        String preview,
        bool isActive,
      })> get _sessions {
    final runtime = widget.runtime;
    if (runtime == null) return const [];
    final pv = widget.providers;
    return runtime.sessions.map((s) {
      final msgs = runtime.messagesOf(s.id);
      final lastMsg = msgs.isEmpty ? null : msgs.last;
      final text = lastMsg?.text ?? '';
      final excerpt = _query.trim().isEmpty ? text.characters.take(140).toString() : text;
      final preview = excerpt.replaceAll(RegExp(r'\s+'), ' ').trim();
      final resolved = pv?.resolveAgent(s.agentId);
      return (
        id: s.id,
        title: s.title,
        agentId: s.agentId,
        agentName: resolved?.name ?? runtime.agentLabelOf(s.agentId),
        avatarSpec: resolved?.avatar ?? '',
        time: s.updatedAt,
        count: msgs.length,
        preview: preview,
        isActive: s.id == runtime.activeSessionId,
      );
    }).toList();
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
    final agentId = runtime.activeSession.agentId;
    final agentName = runtime.agentLabelOf(agentId);
    setState(() => _importing = true);
    try {
      final doc = await OxImportedTranscript.open();
      if (!mounted || doc == null) return;
      final existing = runtime.importedTranscriptSession(agentId, doc.digest);
      final theme = OxThemeScope.of(context);
      var title = doc.title.trim().isEmpty ? '导入的对话' : doc.title;
      final confirmed = await OxSheet.show<bool>(
        context,
        title: '导入对话',
        child: StatefulBuilder(
          builder: (context, update) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('归属 Agent · $agentName', style: theme.typography.body),
              SizedBox(height: theme.spacing.xs),
              Text(
                '文件中有 ${doc.rows.length} 条消息',
                style: theme.typography.bodyMuted,
              ),
              SizedBox(height: theme.spacing.md),
              if (existing == null)
                OxTextField(
                  label: '会话标题',
                  initialValue: title,
                  onChanged: (value) => update(() => title = value),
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
                    ? () => Navigator.pop(context, true)
                    : null,
              ),
              OxButton(
                label: '取消',
                tone: OxButtonTone.ghost,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      );
      if (!mounted || confirmed != true) return;
      if (existing != null &&
          runtime.importedTranscriptSession(agentId, doc.digest) != existing) {
        throw const FormatException('已有会话发生变化，请重新选择文件。');
      }
      final session = runtime.importTranscript(
        doc,
        agentId: agentId,
        title: title,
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
              ? '无法读取对话文件，请选择不超过 16 MiB 的 JSON 文件。'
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
    final q = _query.trim().toLowerCase();
    final filtered = _sessions
        .where(
          (s) =>
              q.isEmpty ||
              s.title.toLowerCase().contains(q) ||
              s.agentName.toLowerCase().contains(q) ||
              s.preview.toLowerCase().contains(q),
        )
        .toList();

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
