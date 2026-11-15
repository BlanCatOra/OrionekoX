import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class SessionListPage extends StatefulWidget {
  const SessionListPage({super.key, this.onOpenSession});

  final void Function(String sessionId)? onOpenSession;

  @override
  State<SessionListPage> createState() => _SessionListPageState();
}

class _SessionListPageState extends State<SessionListPage> {
  String _groupBy = '时间';
  String _query = '';
  bool _batchMode = false;
  final Set<String> _selected = <String>{};

  static const List<Map<String, String>> _sessions = <Map<String, String>>[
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
      showBack: false,
      trailing: OxButton(
        label: _batchMode ? '完成' : '批量',
        tone: OxButtonTone.ghost,
        onPressed: () => setState(() {
          _batchMode = !_batchMode;
          _selected.clear();
        }),
      ),
      children: [
        OxTextField(
          hint: '搜索会话标题…',
          onChanged: (v) => setState(() => _query = v),
        ),
        SizedBox(height: sp.sm),
        Wrap(
          spacing: sp.sm,
          children: <String>['时间', 'Agent', '活跃度'].map((g) {
            return OxButton(
              label: '按$g',
              tone: _groupBy == g ? OxButtonTone.primary : OxButtonTone.secondary,
              onPressed: () => setState(() => _groupBy = g),
            );
          }).toList(),
        ),
        SizedBox(height: sp.md),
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
