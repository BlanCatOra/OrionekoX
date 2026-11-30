import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _LifeModule {
  todos,
  notes,
  thisWeek,
  records,
  letters,
  polaroid,
  journal,
  anniversary,
  together,
  weather,
  listening,
}

enum _LifeSortMode { newest, titleAsc }

class _LifeEntry {
  _LifeEntry({
    required this.id,
    required this.module,
    required this.title,
    required this.detail,
    required this.metaTag,
    required this.timestampLabel,
    this.done = false,
    this.agentProposal,
  });

  final String id;
  final _LifeModule module;
  String title;
  String detail;
  String metaTag;
  final String timestampLabel;
  bool done;
  String? agentProposal;
}

class LifeHubPage extends StatefulWidget {
  const LifeHubPage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实生活条目。
  final OxAppProviders? providers;

  @override
  State<LifeHubPage> createState() => _LifeHubPageState();
}

class _LifeHubPageState extends State<LifeHubPage> {
  _LifeModule _module = _LifeModule.todos;
  _LifeSortMode _sortMode = _LifeSortMode.newest;
  String _statusFilter = '全部';
  String _searchQuery = '';
  bool _multiSelect = false;
  final Set<String> _selectedIds = <String>{};
  final TextEditingController _searchCtrl = TextEditingController();
  bool _coActive = false;
  bool _coPlaying = false;
  String _coMode = '共读';
  String _coMaterial = '《存在与时间》第三章';
  String _coAgent = 'researcher';

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onProvidersChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onProvidersChanged() {
    if (mounted) setState(() {});
  }

  /// 真实生活条目：有 providers 时来自共享存储。
  List<_LifeEntry> get _liveEntries {
    final store = widget.providers?.lifeStore;
    if (store == null) return const <_LifeEntry>[];
    return store.entries
        .map(
          (e) => _LifeEntry(
            id: e.id,
            module: _moduleOf(e.module),
            title: e.title,
            detail: e.detail,
            metaTag: e.metaTag,
            timestampLabel: e.timestampLabel,
            done: e.done,
            agentProposal:
                e.agentProposal.isEmpty ? null : e.agentProposal,
          ),
        )
        .toList();
  }

  /// 存储模块映射到页面模块：两者枚举名一一对应。
  _LifeModule _moduleOf(OxLifeModule module) {
    return _LifeModule.values.firstWhere(
      (m) => m.name == module.name,
      orElse: () => _LifeModule.todos,
    );
  }

  /// 当前数据源。
  List<_LifeEntry> get _source =>
      widget.providers == null ? _entries : _liveEntries;

  final List<_LifeEntry> _entries = <_LifeEntry>[
    _LifeEntry(
      id: 'td_1',
      module: _LifeModule.todos,
      title: '核对本周书单批注',
      detail: '整理第三章关于记忆层级的读书笔记',
      metaTag: '上午',
      timestampLabel: '09:30',
      done: true,
    ),
    _LifeEntry(
      id: 'td_2',
      module: _LifeModule.todos,
      title: '整理旅行证件与车票',
      detail: '检查护照有效期与车次时间',
      metaTag: '高优',
      timestampLabel: '18:30',
      agentProposal: 'Agent 提议：补充「提前 2 小时出发」提醒并设为高优',
    ),
    _LifeEntry(
      id: 'nt_1',
      module: _LifeModule.notes,
      title: '阳台迷迭香',
      detail: '夜里降温，记得把花盆往室内挪一点。',
      metaTag: '琐事',
      timestampLabel: '今天',
    ),
    _LifeEntry(
      id: 'nt_2',
      module: _LifeModule.notes,
      title: '旧相机电池',
      detail: '下周二前充好电，顺便清一张空卡。',
      metaTag: '备忘',
      timestampLabel: '昨天',
      agentProposal: 'Agent 提议：转为待办并关联下周二日程',
    ),
    _LifeEntry(
      id: 'jr_1',
      module: _LifeModule.journal,
      title: '秋末整理与安静的下午',
      detail: '把零散的阅读批注重新归档了一遍，窗外风很轻，泡了一杯热茶继续写草稿。',
      metaTag: '平静',
      timestampLabel: '11 月 14 日',
      agentProposal: 'Agent 提议：提取摘要到本周复盘卡片',
    ),
    _LifeEntry(
      id: 'tg_1',
      module: _LifeModule.together,
      title: '在一起第 418 天',
      detail: '起始日：2025.09.22 · 下一个里程碑：500 天',
      metaTag: '纪念日',
      timestampLabel: '2025.09.22',
    ),
    _LifeEntry(
      id: 'wx_1',
      module: _LifeModule.weather,
      title: '东京 · 涩谷 · 16°C',
      detail: '晴间多云 · 最低 11°C / 最高 19°C',
      metaTag: '晴间多云',
      timestampLabel: '实时',
    ),
    _LifeEntry(
      id: 'wx_2',
      module: _LifeModule.weather,
      title: '香港 · 九龙 · 23°C',
      detail: '微风少云 · 湿度 62%',
      metaTag: '少云',
      timestampLabel: '10 分钟前',
    ),
    _LifeEntry(
      id: 'ls_1',
      module: _LifeModule.listening,
      title: 'Gymnopédie No. 1',
      detail: 'Erik Satie · 播放中',
      metaTag: '古典',
      timestampLabel: '正在播放',
    ),
  ];

  String _moduleLabel(_LifeModule m) {
    switch (m) {
      case _LifeModule.todos:
        return '待办';
      case _LifeModule.notes:
        return '便签';
      case _LifeModule.thisWeek:
        return '这周';
      case _LifeModule.records:
        return '记录';
      case _LifeModule.letters:
        return '信件';
      case _LifeModule.polaroid:
        return '拍立得';
      case _LifeModule.journal:
        return '日记';
      case _LifeModule.anniversary:
        return '纪念日';
      case _LifeModule.together:
        return '在一起';
      case _LifeModule.weather:
        return '天气';
      case _LifeModule.listening:
        return '最近在听';
    }
  }

  List<_LifeEntry> get _filteredEntries {
    final q = _searchQuery.trim().toLowerCase();
    final list = _source.where((e) {
      if (e.module != _module) return false;
      if (_module == _LifeModule.todos) {
        if (_statusFilter == '未完成' && e.done) return false;
        if (_statusFilter == '已完成' && !e.done) return false;
      } else if (_statusFilter == '有提议' && e.agentProposal == null) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q) ||
          e.detail.toLowerCase().contains(q) ||
          e.metaTag.toLowerCase().contains(q);
    }).toList();

    if (_sortMode == _LifeSortMode.titleAsc) {
      list.sort((a, b) => a.title.compareTo(b.title));
    }
    return list;
  }

  void _acceptProposal(_LifeEntry e) {
    setState(() {
      e.detail = '${e.detail}（已采纳：${e.agentProposal!.replaceFirst('Agent 提议：', '')}）';
      e.agentProposal = null;
    });
  }

  void _ignoreProposal(_LifeEntry e) {
    setState(() => e.agentProposal = null);
  }

  void _deleteEntry(String id) {
    final providers = widget.providers;
    if (providers != null) {
      providers.lifeStore.remove(id);
      providers.persistNow();
    }
    setState(() {
      if (providers == null) _entries.removeWhere((e) => e.id == id);
      _selectedIds.remove(id);
    });
  }

  void _toggleDone(_LifeEntry item) {
    final providers = widget.providers;
    if (providers != null) {
      providers.lifeStore.toggleDone(item.id);
      providers.persistNow();
    } else {
      item.done = !item.done;
    }
    setState(() {});
  }

  void _deleteSelected() {
    final providers = widget.providers;
    if (providers != null) {
      providers.lifeStore.removeAll(_selectedIds);
      providers.persistNow();
    }
    setState(() {
      if (providers == null) {
        _entries.removeWhere((e) => _selectedIds.contains(e.id));
      }
      _selectedIds.clear();
      _multiSelect = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final items = _filteredEntries;

    return OxPageScaffold(
      title: '生活中心',
      subtitle: '${_moduleLabel(_module)} · ${items.length} 条记录',
      trailing: items.isEmpty
          ? null
          : OxButton(
              label: '+ 新增',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => _openCreateOrEditSheet(),
            ),
      children: [
        _buildCoExperienceCard(t),
        SizedBox(height: sp.sm),
        _buildModuleSelector(t),
        SizedBox(height: sp.sm),
        OxTextField(
          controller: _searchCtrl,
          prefixIcon: Icons.search_rounded,
          hint: '搜索${_moduleLabel(_module)}标题、正文或标签…',
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        SizedBox(height: sp.sm),
        _buildFilterAndSortRow(t),
        if (_multiSelect) ...[
          SizedBox(height: sp.sm),
          _buildBatchBar(t),
        ],
        SizedBox(height: sp.md),
        if (items.isEmpty)
          OxEmptyState(
            title: '当前${_moduleLabel(_module)}暂无记录',
            actionHint: '点击下方按钮创建第一条${_moduleLabel(_module)}，或清空筛选条件。',
            actionLabel: '创建第一条${_moduleLabel(_module)}',
            onAction: () => _openCreateOrEditSheet(),
          )
        else
          ...items.map((item) => _buildDismissibleCard(t, item)),
      ],
    );
  }

  Widget _buildCoExperienceCard(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final statusDotColor = _coActive
        ? (_coPlaying ? c.statusSuccess : c.statusWarning)
        : c.contentSecondary;
    final statusLabel = _coActive ? (_coPlaying ? '进行中' : '已暂停') : '空闲';
    return OxCard(
      highlighted: _coActive,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _coActive ? '$_coMode中 · $_coMaterial' : '共读 / 一起听',
                      style: t.typography.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _coActive
                          ? '协作者 $_coAgent · 时区 UTC+8'
                          : '未开启 · 本地协作伴随 · UTC+8',
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: t.typography.sp(12.0, max: 16.6),
                        color: c.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusDotColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: t.typography.label.copyWith(
                        fontSize: t.typography.sp(12.0, max: 16.6),
                        fontWeight: FontWeight.w600,
                        color: _coActive ? c.contentPrimary : c.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: OxButton(
                  label: _coActive ? (_coPlaying ? '暂停' : '继续') : '开始共读',
                  tone:
                      _coActive ? OxButtonTone.primary : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => setState(() {
                    if (!_coActive) {
                      _coActive = true;
                      _coPlaying = true;
                    } else {
                      _coPlaying = !_coPlaying;
                    }
                  }),
                ),
              ),
              SizedBox(width: sp.xs + 2),
              Expanded(
                child: OxButton(
                  label: _coMode == '共读' ? '切一起听' : '切共读',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => setState(() {
                    _coMode = _coMode == '共读' ? '一起听' : '共读';
                    _coMaterial = _coMode == '共读'
                        ? '《存在与时间》第三章'
                        : 'Gymnopédie No. 1 · Erik Satie';
                  }),
                ),
              ),
              SizedBox(width: sp.xs + 2),
              Expanded(
                child: OxButton(
                  label: '换 Agent',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => setState(() {
                    _coAgent =
                        _coAgent == 'researcher' ? 'architect' : 'researcher';
                  }),
                ),
              ),
            ],
          ),
          if (_coActive) ...[
            SizedBox(height: sp.xs),
            OxButton(
              label: '退出并保存记录',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => setState(() {
                _entries.insert(
                  0,
                  _LifeEntry(
                    id: 'co_${DateTime.now().millisecondsSinceEpoch}',
                    module: _LifeModule.records,
                    title: '$_coMode记录：$_coMaterial',
                    detail: '协作者：$_coAgent · 时区 UTC+8',
                    metaTag: _coMode,
                    timestampLabel: '刚刚',
                  ),
                );
                _coActive = false;
                _coPlaying = false;
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModuleSelector(OxThemeTokens t) {
    return OxChoiceChipGroup<_LifeModule>(
      scrollable: true,
      compact: true,
      fadeRightEdge: true,
      items: _LifeModule.values
          .map(
            (m) => OxSegmentItem<_LifeModule>(
              value: m,
              label: _moduleLabel(m),
            ),
          )
          .toList(),
      selectedValue: _module,
      onChanged: (m) => setState(() {
        _module = m;
        _statusFilter = '全部';
        _multiSelect = false;
        _selectedIds.clear();
      }),
    );
  }

  Widget _buildFilterAndSortRow(OxThemeTokens t) {
    final filters = _module == _LifeModule.todos
        ? <String>['全部', '未完成', '已完成']
        : <String>['全部', '有提议'];

    return Row(
      children: [
        Expanded(
          child: OxChoiceChipGroup<String>(
            scrollable: true,
            compact: true,
            fadeRightEdge: false,
            items: filters
                .map((f) => OxSegmentItem<String>(value: f, label: f))
                .toList(),
            selectedValue: _statusFilter,
            onChanged: (f) => setState(() => _statusFilter = f),
          ),
        ),
        const SizedBox(width: 8),
        OxButton(
          label: _sortMode == _LifeSortMode.newest ? '按最新' : '按标题',
          icon: Icons.swap_vert_rounded,
          tone: OxButtonTone.secondary,
          size: OxButtonSize.compact,
          onPressed: () => setState(() {
            _sortMode = _sortMode == _LifeSortMode.newest
                ? _LifeSortMode.titleAsc
                : _LifeSortMode.newest;
          }),
        ),
      ],
    );
  }

  Widget _buildBatchBar(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      highlighted: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '多选模式 · 已选 ${_selectedIds.length} 项',
              style: t.typography.label.copyWith(color: t.colors.accent),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OxButton(
            label: '删除所选',
            tone: OxButtonTone.danger,
            onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '取消',
            tone: OxButtonTone.ghost,
            onPressed: () => setState(() {
              _multiSelect = false;
              _selectedIds.clear();
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildDismissibleCard(OxThemeTokens t, _LifeEntry item) {
    final sp = t.spacing;
    final selected = _selectedIds.contains(item.id);

    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: Dismissible(
        key: ValueKey<String>(item.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: EdgeInsets.symmetric(horizontal: sp.lg),
          decoration: BoxDecoration(
            color: t.colors.danger,
            borderRadius: t.radius.cardBorderRadius,
          ),
          child: Text(
            '删除',
            style: t.typography.label.copyWith(color: t.colors.accentOn),
          ),
        ),
        onDismissed: (_) => _deleteEntry(item.id),
        child: GestureDetector(
          onLongPress: () => setState(() {
            _multiSelect = true;
            _selectedIds.add(item.id);
          }),
          child: OxCard(
            highlighted: selected || item.agentProposal != null,
            onTap: () {
              if (_multiSelect) {
                setState(() {
                  selected
                      ? _selectedIds.remove(item.id)
                      : _selectedIds.add(item.id);
                });
              } else {
                _openCreateOrEditSheet(existing: item);
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_module == _LifeModule.todos)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _toggleDone(item),
                        child: Padding(
                          padding: EdgeInsets.only(right: sp.sm),
                          child: Icon(
                            item.done
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            size: 18,
                            color:
                                item.done ? t.colors.accent : t.colors.inkMuted,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        item.title,
                        style: t.typography.cardTitle.copyWith(
                          decoration: item.done
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    OxBadge(
                      label: item.metaTag,
                      tone: item.done ? OxBadgeTone.success : OxBadgeTone.neutral,
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Text(
                  item.detail,
                  style: t.typography.bodyMuted,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                if (item.agentProposal != null) ...[
                  SizedBox(height: sp.sm),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(sp.sm),
                    decoration: BoxDecoration(
                      color: t.colors.accentSoft,
                      borderRadius: t.radius.controlBorderRadius,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.agentProposal!,
                          style: t.typography.label.copyWith(
                            color: t.colors.accent,
                          ),
                        ),
                        SizedBox(height: sp.xs),
                        Wrap(
                          spacing: sp.sm,
                          children: [
                            OxButton(
                              label: '接受修改',
                              onPressed: () => _acceptProposal(item),
                            ),
                            OxButton(
                              label: '忽略',
                              tone: OxButtonTone.secondary,
                              onPressed: () => _ignoreProposal(item),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openCreateOrEditSheet({_LifeEntry? existing}) async {
    await OxSheet.show<void>(
      context,
      title: existing == null
          ? '新建${_moduleLabel(_module)}'
          : '编辑${_moduleLabel(_module)}',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.detail ?? ''),
          TextEditingController(text: existing?.metaTag ?? '日常'),
        ],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final detailCtrl = ctrls[1];
          final tagCtrl = ctrls[2];
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(label: '标题', controller: titleCtrl),
              const SizedBox(height: 10),
              OxTextField(label: '内容详情', controller: detailCtrl, maxLines: 3),
              const SizedBox(height: 10),
              OxTextField(label: '标签 / 状态', controller: tagCtrl),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (existing != null)
                    OxButton(
                      label: '删除',
                      tone: OxButtonTone.danger,
                      onPressed: () {
                        _deleteEntry(existing.id);
                        Navigator.of(sheetCtx).pop();
                      },
                    ),
                  const Spacer(),
                  OxButton(
                    label: '保存',
                    onPressed: () {
                      final title = titleCtrl.text.trim();
                      if (title.isEmpty) return;
                      final providers = widget.providers;
                      if (providers != null) {
                        final now = DateTime.now().millisecondsSinceEpoch;
                        final store = providers.lifeStore;
                        final original = store.entries
                            .where((entry) => entry.id == existing?.id)
                            .firstOrNull;
                        if (existing == null || original != null) {
                          final saved = original ?? OxLifeEntry(
                            id: 'life_${DateTime.now().microsecondsSinceEpoch}',
                            module: OxLifeModule.fromKey(_module.name),
                            title: title,
                            timestampLabel: '刚刚',
                            createdAtMs: now,
                          );
                          store.upsert(saved.copyWith(
                            title: title,
                            detail: detailCtrl.text.trim(),
                            metaTag: tagCtrl.text.trim(),
                            editedAtMs: now,
                          ));
                          providers.persistNow();
                          setState(() {});
                        }
                        Navigator.of(sheetCtx).pop();
                        return;
                      }
                      setState(() {
                        if (existing == null) {
                          _entries.insert(
                            0,
                            _LifeEntry(
                              id: 'life_${DateTime.now().millisecondsSinceEpoch}',
                              module: _module,
                              title: title,
                              detail: detailCtrl.text.trim(),
                              metaTag: tagCtrl.text.trim(),
                              timestampLabel: '刚刚',
                            ),
                          );
                        } else {
                          existing.title = title;
                          existing.detail = detailCtrl.text.trim();
                          existing.metaTag = tagCtrl.text.trim();
                        }
                      });
                      Navigator.of(sheetCtx).pop();
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
