import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class SessionListPage extends StatefulWidget {
  const SessionListPage({super.key, this.onOpenSession, this.runtime});

  final void Function(String sessionId)? onOpenSession;
  final OxChatRuntimeController? runtime;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  String _groupBy = '时间';
  String _query = '';
  bool _batchMode = false;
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

  List<Map<String, String>> get _sessions {
    final runtime = widget.runtime;
    if (runtime == null) return const <Map<String, String>>[];
    return runtime.sessions
        .map(
          (s) => <String, String>{
            'id': s.id,
            'title': s.title,
            'agent': runtime.agentLabelOf(s.agentId),
            'time': s.updatedAt,
            'count': '${runtime.messagesOf(s.id).length}',
          },
        )
        .toList();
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

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final q = _query.trim().toLowerCase();
    final filtered = _sessions
        .where(
          (s) =>
              q.isEmpty ||
              s['title']!.toLowerCase().contains(q) ||
              s['agent']!.toLowerCase().contains(q),
        )
        .toList();

    if (_groupBy == '智能体') {
      filtered.sort((a, b) => a['agent']!.compareTo(b['agent']!));
    }

    return OxPageScaffold(
      title: '会话历史',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
          hint: '搜索会话标题或智能体',
          prefixIcon: Icons.search_rounded,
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
                  OxListTile(
                    title: filtered[i]['title']!,
                    subtitle:
                        '${filtered[i]['agent']} · ${filtered[i]['count']} 条消息 · ${filtered[i]['time']}',
                    showDivider: i < filtered.length - 1,
                    trailing: _batchMode
                        ? Icon(
                            _selected.contains(filtered[i]['id'])
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 20,
                            color: _selected.contains(filtered[i]['id'])
                                ? t.colors.brandPrimary
                                : t.colors.inkMuted,
                          )
                        : null,
                    showChevron: !_batchMode,
                    onTap: () {
                      final id = filtered[i]['id']!;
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
              ],
            ),
          ),
      ],
    );
  }
}
