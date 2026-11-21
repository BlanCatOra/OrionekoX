import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_cassette_archive_deck.dart';

class SessionListPage extends StatefulWidget {
  const SessionListPage({super.key, this.onOpenSession, this.runtime});

  final void Function(String sessionId)? onOpenSession;

  /// 聊天运行时；传入后显示真实会话列表，为空时保持原有演示数据。
  final OxChatRuntimeController? runtime;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  String _groupBy = '时间';
  String _query = '';
  bool _batchMode = false;
  bool _cassetteView = false;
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

  /// 真实会话列表；没有 runtime 时退回演示数据。
  List<Map<String, String>> get _sessions {
    final runtime = widget.runtime;
    if (runtime == null) return _demoSessions;
    return runtime.sessions
        .map(
          (s) => <String, String>{
            'id': s.id,
            'title': s.title,
            'agent': runtime.agentLabelOf(s.agentId),
            'time': s.updatedAt,
          },
        )
        .toList();
  }

  static const List<Map<String, String>> _demoSessions = <Map<String, String>>[
    <String, String>{
      'id': 's9',
      'title': '项目资料与生活记录',
      'agent': '架构审阅者',
      'time': '今天 19:00',
    },
    <String, String>{
      'id': 's8',
      'title': '《百花狂想曲》事件链梳理',
      'agent': '叙事策划助手',
      'time': '昨天',
    },
    <String, String>{
      'id': 's7',
      'title': 'AGPL-3.0 合规条款核对',
      'agent': '文献与综述助手',
      'time': '3 天前',
    },
  ];

  /// 删除选中会话。有 runtime 时走真实删除，否则只清本地选择。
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
    final filtered = _sessions
        .where((s) =>
            _query.isEmpty ||
            s['title']!.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return OxPageScaffold(
      title: '全部会话',
      subtitle: '按$_groupBy分组 · ${filtered.length} 条',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_batchMode && _selected.isNotEmpty) ...[
            OxButton(
              label: '删除 ${_selected.length}',
              tone: OxButtonTone.ghost,
              onPressed: _deleteSelected,
            ),
            SizedBox(width: sp.xs),
          ] else if (!_batchMode) ...[
            OxButton(
              label: _cassetteView ? '列表视图' : '磁带归档',
              icon: _cassetteView
                  ? Icons.view_list_rounded
                  : Icons.album_outlined,
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: () => setState(() {
                _cassetteView = !_cassetteView;
                if (_cassetteView) {
                  _batchMode = false;
                  _selected.clear();
                }
              }),
            ),
            SizedBox(width: sp.xs),
          ],
          OxButton(
            label: _batchMode ? '完成' : '批量',
            tone: _batchMode ? OxButtonTone.primary : OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: () => setState(() {
              _batchMode = !_batchMode;
              if (_batchMode) _cassetteView = false;
              _selected.clear();
            }),
          ),
        ],
      ),
      children: [
        OxTextField(
          hint: '搜索会话标题…',
          prefixIcon: Icons.search_rounded,
          onChanged: (v) => setState(() => _query = v),
        ),
        SizedBox(height: sp.sm),
        OxChoiceChipGroup<String>(
          scrollable: true,
          compact: true,
          fadeRightEdge: false,
          items: const <OxSegmentItem<String>>[
            OxSegmentItem(value: '时间', label: '按时间'),
            OxSegmentItem(value: 'Agent', label: '按 Agent'),
            OxSegmentItem(value: '活跃度', label: '按活跃度'),
          ],
          selectedValue: _groupBy,
          onChanged: (g) => setState(() => _groupBy = g),
        ),
        SizedBox(height: sp.md),
        if (_cassetteView && !_batchMode) ...[
          OxCassetteArchiveDeck(
            tracks: filtered
                .map(
                  (s) => OxCassetteTrack(
                    id: s['id']!,
                    title: s['title']!,
                    agent: s['agent']!,
                    timestamp: s['time']!,
                  ),
                )
                .toList(),
            onOpenTrack: (id) {
              widget.onOpenSession?.call(id);
            },
          ),
          SizedBox(height: sp.md),
          OxCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 16,
                      color: t.colors.contentSecondary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'C-60 磁带容量与本地索引',
                        style: t.typography.label.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: t.colors.contentPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${filtered.length} / 60 MIN',
                      style: t.typography.mono.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: t.colors.contentSecondary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // 精确比例 C-60 磁带时长进度条 + 6 段 10 MIN 刻度分界
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 7,
                    child: Stack(
                      children: <Widget>[
                        Container(
                          decoration: BoxDecoration(
                            color: t.colors.surfaceMuted,
                            border: Border.all(
                              color: t.colors.borderDefault.withValues(
                                alpha: 0.65,
                              ),
                              width: 0.6,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: filtered.isEmpty
                              ? 0.0
                              : (filtered.length / 60.0).clamp(0.035, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: t.colors.brandPrimary,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        Row(
                          children: <Widget>[
                            for (var tick = 0; tick < 6; tick++)
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: tick == 5
                                        ? null
                                        : Border(
                                            right: BorderSide(
                                              color: t.colors.surface
                                                  .withValues(alpha: 0.65),
                                              width: 1.0,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '全部会话存于本机工作区；点击音轨即可恢复上下文，切至列表可批量整理。',
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: 12.5,
                    height: 1.55,
                    color: t.colors.contentPrimary.withValues(
                      alpha: t.brightness == Brightness.dark ? 0.76 : 0.72,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else
          OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: filtered.map((s) {
              final id = s['id']!;
              final checked = _selected.contains(id);
              return OxListTile(
                title: s['title']!,
                subtitle: '${s['agent']} · ${s['time']}',
                trailing: _batchMode
                    ? Icon(
                        checked
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        size: 20,
                        color: checked ? t.colors.accent : t.colors.inkMuted,
                      )
                    : Icon(Icons.chevron_right, size: 18, color: t.colors.inkMuted),
                onTap: () {
                  if (_batchMode) {
                    setState(() {
                      checked ? _selected.remove(id) : _selected.add(id);
                    });
                  } else {
                    widget.onOpenSession?.call(id);
                  }
                },
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
