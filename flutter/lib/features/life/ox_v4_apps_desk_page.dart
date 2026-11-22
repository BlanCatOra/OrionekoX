import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/life/life_hub_page.dart';

/// v4 应用桌面（Desk）：还原大号日期头、双列错落网格、编辑态碰撞换位、
/// 精选预设添加、保存与回滚、可选奶牛猫桌宠及 OXMD 控制协议说明。
///
/// 正式启动时完全读取 [OxHomeAppsStore] 与 [OxLifeStore]，新装初始为空，
/// 不注入任何演示卡片或示例待办。
class OxV4AppsDeskPage extends StatefulWidget {
  const OxV4AppsDeskPage({
    super.key,
    required this.providers,
    this.initialDate,
    this.onOpenTerminal,
    this.onOpenChat,
    this.onOpenMemory,
  });

  final OxAppProviders providers;
  final DateTime? initialDate;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenMemory;

  @override
  State<OxV4AppsDeskPage> createState() => _OxV4AppsDeskPageState();
}

class _OxV4AppsDeskPageState extends State<OxV4AppsDeskPage> {
  static const List<String> _weekdaysShort = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  static const List<String> _weekdaysFull = <String>[
    '星期一',
    '星期二',
    '星期三',
    '星期四',
    '星期五',
    '星期六',
    '星期日',
  ];

  late DateTime _selectedDate;
  int _weekOffset = 0;
  bool _addTrayOpen = false;
  int? _draggingIndex;
  int? _hoverIndex;
  Offset _dragVelocity = Offset.zero;
  Offset? _petDragStart;
  String? _bouncingPetId;

  OxHomeAppsStore get _store => widget.providers.homeAppsStore;
  OxLifeStore get _lifeStore => widget.providers.lifeStore;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day, 12);
    widget.providers.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _persistAndRefresh() {
    widget.providers.persistNow();
    if (mounted) setState(() {});
  }

  DateTime get _weekMonday {
    final base = widget.initialDate ?? DateTime.now();
    final noon = DateTime(base.year, base.month, base.day, 12);
    final monday = noon.subtract(Duration(days: noon.weekday - 1));
    return monday.add(Duration(days: _weekOffset * 7));
  }

  DateTime _visibleDay(int dayIndex) =>
      _weekMonday.add(Duration(days: dayIndex));

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _enterEditMode() {
    if (_store.isEditing) return;
    _store.beginEdit();
    setState(() {});
  }

  void _saveEditMode() {
    if (!_store.isEditing) return;
    _store.saveEdit();
    _addTrayOpen = false;
    _persistAndRefresh();
    OxToast.show(context, '已保存桌面应用布局', tone: OxToastTone.success);
  }

  void _cancelEditMode() {
    if (!_store.isEditing) return;
    _store.cancelEdit();
    _addTrayOpen = false;
    if (mounted) setState(() {});
    OxToast.show(context, '已取消编辑并恢复原布局', tone: OxToastTone.info);
  }

  void _addPresetApp(OxHomeAppType type) {
    final int defaultSpan = switch (type) {
      OxHomeAppType.calendar ||
      OxHomeAppType.note ||
      OxHomeAppType.desktopPet => 2,
      _ => 1,
    };
    _store.add(
      OxHomeApp.create(
        type: type,
        title: type == OxHomeAppType.note ? '便笺' : type.label,
        span: defaultSpan,
      ),
    );
    _addTrayOpen = false;
    if (!_store.isEditing) {
      _persistAndRefresh();
    } else if (mounted) {
      setState(() {});
    }
  }

  void _addCuratedDeskSet() {
    _store.add(
      OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历', span: 2),
    );
    _store.add(
      OxHomeApp.create(
        type: OxHomeAppType.countdown,
        title: '倒数日',
        span: 1,
        targetDays: 7,
      ),
    );
    _store.add(
      OxHomeApp.create(type: OxHomeAppType.todo, title: '待办', span: 1),
    );
    _store.add(
      OxHomeApp.create(type: OxHomeAppType.note, title: '便笺', span: 2),
    );
    _addTrayOpen = false;
    _persistAndRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final media = MediaQuery.of(context);
    final bottomPad = media.padding.bottom + 28.0;
    final apps = _store.apps;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            t.spacing.pageHorizontal,
            14,
            t.spacing.pageHorizontal,
            bottomPad,
          ),
          children: [
            _buildDeskHeader(t),
            OxAnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: OxMotionScope.of(context)
                    .scale(const Duration(milliseconds: 180)),
                child: _addTrayOpen
                    ? Padding(
                        key: const ValueKey<bool>(true),
                        padding: const EdgeInsets.only(top: 12),
                        child: _buildAddWidgetSheet(t),
                      )
                    : const SizedBox.shrink(key: ValueKey<bool>(false)),
              ),
            ),
            const SizedBox(height: 14),
            if (apps.isEmpty)
              _buildEmptyDesk(t)
            else ...[
              _buildBentoGrid(context, t, apps),
              const SizedBox(height: 16),
              _buildPopulatedDeskFooter(context, t),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeskHeader(OxThemeTokens t) {
    final c = t.colors;
    final editing = _store.isEditing;
    final dayNumber = '${_selectedDate.day}';
    final monthText = '${_selectedDate.month}月';
    final dowText = _weekdaysFull[_selectedDate.weekday - 1];

    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Transform.translate(
              offset: const Offset(-2.0, 0),
              child: Text(
                dayNumber,
                style: t.typography.display.copyWith(
                  fontFamily: displayFontFamily,
                  fontFamilyFallback: serifCjkFallback,
                  fontSize: 50,
                  height: 0.94,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -1.4,
                  fontFeatures: const <ui.FontFeature>[
                    ui.FontFeature.tabularFigures(),
                  ],
                  color: c.brandPrimary,
                ),
              ),
            ),
            Container(
              width: 1.0,
              height: 32,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: c.borderDefault,
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  monthText,
                  style: t.typography.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: c.contentPrimary,
                  ),
                ),
                Text(
                  dowText,
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: 13.0,
                    height: 1.3,
                    color: c.contentSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: OxMotionScope.of(context)
              .scale(const Duration(milliseconds: 180)),
          child: Wrap(
            key: ValueKey<bool>(editing),
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: editing
                ? [
                    // 编辑态：保存左侧保留添加新应用的控件
                    _DeskActionPill(
                      label: '+ 添加',
                      semanticLabel: '添加应用',
                      active: _addTrayOpen,
                      onTap: () => setState(() => _addTrayOpen = !_addTrayOpen),
                    ),
                    _DeskActionPill(
                      label: '保存',
                      semanticLabel: '保存应用布局',
                      active: true,
                      onTap: _saveEditMode,
                    ),
                    _DeskActionPill(
                      label: '取消',
                      semanticLabel: '取消编辑并恢复布局',
                      active: false,
                      onTap: _cancelEditMode,
                    ),
                  ]
                : [
                    _DeskActionPill(
                      label: '编辑',
                      semanticLabel: '编辑桌面应用',
                      active: false,
                      ghost: false,
                      onTap: _enterEditMode,
                    ),
                    _DeskActionPill(
                      label: '+',
                      semanticLabel: '添加桌面应用',
                      circular: true,
                      active: _store.apps.isNotEmpty,
                      onTap: () => setState(() => _addTrayOpen = !_addTrayOpen),
                    ),
                  ],
          ),
        ),
      ],
    );
  }

  Widget _buildAddWidgetSheet(OxThemeTokens t) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';

    const primaryCatalog = <({OxHomeAppType type, String label})>[
      (type: OxHomeAppType.calendar, label: '日历'),
      (type: OxHomeAppType.countdown, label: '倒数日'),
      (type: OxHomeAppType.todo, label: '待办'),
      (type: OxHomeAppType.note, label: '便笺'),
      (type: OxHomeAppType.desktopPet, label: '奶牛猫桌宠'),
      (type: OxHomeAppType.weather, label: '天气'),
      (type: OxHomeAppType.terminalPortal, label: '终端入口'),
      (type: OxHomeAppType.memoryPortal, label: '记忆入口'),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isPaper ? const Color(0xEBFCF9F2) : c.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: t.brightness == Brightness.dark
                ? const Color(0x2E000000)
                : const Color(0x121C1712),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '添加桌面应用',
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.inkSecondary,
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openOxmdProtocolSheet(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'OXMD 说明',
                        style: t.typography.label.copyWith(
                          fontSize: 12,
                          color: c.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 15,
                        color: c.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '常用核心组件',
            style: t.typography.label.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.borderDefault, width: 0.85),
            ),
            child: OxMagnifyDock(
              itemCount: 4,
              itemExtent: 74,
              maxScale: 1.24,
              maxLift: 6.0,
              onSelect: (idx) {
                const dockTypes = <OxHomeAppType>[
                  OxHomeAppType.calendar,
                  OxHomeAppType.countdown,
                  OxHomeAppType.todo,
                  OxHomeAppType.note,
                ];
                _addPresetApp(dockTypes[idx]);
              },
              itemBuilder: (ctx, idx, prominence) {
                const items = <({IconData icon, String label})>[
                  (icon: Icons.calendar_today_outlined, label: '+ 日历'),
                  (icon: Icons.timer_outlined, label: '+ 倒数日'),
                  (icon: Icons.check_circle_outline_rounded, label: '+ 待办'),
                  (icon: Icons.sticky_note_2_outlined, label: '+ 便笺'),
                ];
                final item = items[idx];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          c.surface,
                          c.brandPrimary.withValues(alpha: 0.14),
                          prominence,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Color.lerp(
                                c.borderDefault,
                                c.brandPrimary,
                                prominence,
                              ) ??
                              c.borderDefault,
                          width: 0.9,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        item.icon,
                        size: 17,
                        color: Color.lerp(
                          c.contentSecondary,
                          c.accentInk,
                          prominence,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.label.copyWith(
                        fontSize: 11.0,
                        fontWeight: FontWeight.w500,
                        color: c.contentPrimary,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '扩展与快捷入口',
            style: t.typography.label.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < 2; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var col = 0; col < 2; col++) ...[
                  if (col > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _PresetChipButton(
                      icon: switch (primaryCatalog[4 + r * 2 + col].type) {
                        OxHomeAppType.desktopPet => Icons.pets_outlined,
                        OxHomeAppType.weather => Icons.wb_sunny_outlined,
                        OxHomeAppType.terminalPortal => Icons.terminal_rounded,
                        _ => Icons.auto_stories_outlined,
                      },
                      label: '+ ${primaryCatalog[4 + r * 2 + col].label}',
                      expanded: true,
                      onTap: () =>
                          _addPresetApp(primaryCatalog[4 + r * 2 + col].type),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 10),
          Container(height: 0.7, color: c.borderSubtle),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _addTrayOpen = false);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LifeHubPage(providers: widget.providers),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '全部生活模块（日记 / 信件 / 纪念日）',
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: 12,
                        color: c.inkSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: c.inkMuted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDesk(OxThemeTokens t) {
    final c = t.colors;
    const previewModules = <({
      OxHomeAppType type,
      IconData icon,
      String title,
      String hint,
    })>[
      (
        type: OxHomeAppType.calendar,
        icon: Icons.calendar_today_outlined,
        title: '月历视图',
        hint: '按月查看日程与标记',
      ),
      (
        type: OxHomeAppType.countdown,
        icon: Icons.timer_outlined,
        title: '倒数日',
        hint: '追踪重要节点与天数',
      ),
      (
        type: OxHomeAppType.todo,
        icon: Icons.check_circle_outline_rounded,
        title: '待办清单',
        hint: '随时勾选当日任务进度',
      ),
      (
        type: OxHomeAppType.note,
        icon: Icons.sticky_note_2_outlined,
        title: '随手便笺',
        hint: '随手记录轻量灵感',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '尚未添加桌面应用',
                style: t.typography.cardTitle.copyWith(
                  fontSize: 17.0,
                  color: c.contentPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '添加日历、倒数日、待办与便笺，自由排布桌面。',
                style: t.typography.bodyMuted.copyWith(
                  fontSize: 13.5,
                  height: 1.55,
                  color: c.contentPrimary.withValues(
                    alpha: t.brightness == Brightness.dark ? 0.78 : 0.72,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OxButton(
                      label: '添加精选四件套',
                      icon: Icons.layers_outlined,
                      expanded: true,
                      onPressed: _addCuratedDeskSet,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OxButton(
                      label: '自定义添加',
                      icon: Icons.add_rounded,
                      tone: OxButtonTone.secondary,
                      expanded: true,
                      onPressed: () => setState(() => _addTrayOpen = true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            '可添加组件预览',
            style: t.typography.label.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
              letterSpacing: 0.35,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Column(
          children: [
            for (var row = 0; row < previewModules.length; row += 2) ...[
              if (row > 0) const SizedBox(height: 14),
              Row(
                children: [
                  for (var col = 0; col < 2; col++) ...[
                    if (col > 0) const SizedBox(width: 14),
                    Expanded(
                      child: OxCard(
                        onTap: () => _addPresetApp(previewModules[row + col].type),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c.brandPrimary.withValues(alpha: 0.09),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    previewModules[row + col].icon,
                                    size: 18,
                                    color: c.accentInk,
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: c.contentSecondary,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              previewModules[row + col].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.body.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              previewModules[row + col].hint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.bodyMuted.copyWith(
                                fontSize: 13.0,
                                height: 1.4,
                                color: c.contentPrimary.withValues(
                                  alpha: t.brightness == Brightness.dark
                                      ? 0.76
                                      : 0.70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.only(top: 14),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: c.borderDefault, width: 0.8),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                label: '查看 OXMD 协议说明',
                child: InkWell(
                  borderRadius: t.radius.controlBorderRadius,
                  onTap: () => _openOxmdProtocolSheet(context),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 38),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.description_outlined,
                            size: 15,
                            color: c.accentInk,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '查看 OXMD 协议说明',
                            style: t.typography.body.copyWith(
                              fontSize: 13.0,
                              fontWeight: FontWeight.w500,
                              color: c.accentInk,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: c.accentInk,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 15,
                    color: c.contentSecondary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '全部组件布局与笔记均仅存储于本机',
                      style: t.typography.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: c.contentSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBentoGrid(
    BuildContext context,
    OxThemeTokens t,
    List<OxHomeApp> apps,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final totalW = constraints.maxWidth;
        final halfW = math.max(120.0, (totalW - gap) / 2.0);

        final rows = <Widget>[];
        var i = 0;
        while (i < apps.length) {
          final current = apps[i];
          if (current.span >= 2 || totalW < 310) {
            rows.add(
              SizedBox(
                width: totalW,
                child: _buildInteractiveWidgetTile(
                  context,
                  t,
                  current,
                  i,
                  tileWidth: totalW,
                ),
              ),
            );
            i += 1;
          } else if (i + 1 < apps.length && apps[i + 1].span == 1) {
            final rightApp = apps[i + 1];
            final leftIdx = i;
            final rightIdx = i + 1;
            rows.add(
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: halfW,
                      child: _buildInteractiveWidgetTile(
                        context,
                        t,
                        current,
                        leftIdx,
                        tileWidth: halfW,
                      ),
                    ),
                    const SizedBox(width: gap),
                    SizedBox(
                      width: halfW,
                      child: _buildInteractiveWidgetTile(
                        context,
                        t,
                        rightApp,
                        rightIdx,
                        tileWidth: halfW,
                      ),
                    ),
                  ],
                ),
              ),
            );
            i += 2;
          } else {
            rows.add(
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: halfW,
                  child: _buildInteractiveWidgetTile(
                    context,
                    t,
                    current,
                    i,
                    tileWidth: halfW,
                  ),
                ),
              ),
            );
            i += 1;
          }
          if (i < apps.length) {
            rows.add(const SizedBox(height: gap));
          }
        }

        return OxAnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        );
      },
    );
  }

  Widget _buildPopulatedDeskFooter(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.auto_stories_outlined,
                  size: 19,
                  color: c.contentSecondary,
                ),
                title: '全部生活模块',
                subtitle: '日记、信件、拍立得与纪念日合集',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LifeHubPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.dashboard_customize_outlined,
                  size: 19,
                  color: c.contentSecondary,
                ),
                title: '添加更多桌面组件',
                subtitle: '奶牛猫桌宠、天气、终端与记忆入口',
                showChevron: true,
                showDivider: false,
                onTap: () => setState(() => _addTrayOpen = true),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 14.5,
              color: c.contentSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '长按卡片可拖拽排序 · 全部布局与笔记仅存于本机',
                style: t.typography.bodyMuted.copyWith(
                  fontSize: 12.0,
                  color: c.contentSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInteractiveWidgetTile(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
    int index, {
    required double tileWidth,
  }) {
    final editing = _store.isEditing;
    final isHovered = _hoverIndex == index && _draggingIndex != null;
    final isDragging = _draggingIndex == index;

    final cardVisual = _buildStyledWidgetSurface(
      context,
      t,
      app,
      editing: editing,
      hovered: isHovered,
    );

    if (!editing) {
      return OxFadeSlideIn(
        key: ValueKey<String>('desk_fade_${app.id}'),
        delay: Duration(milliseconds: math.min(index * 25, 100)),
        child: GestureDetector(
          onLongPress: _enterEditMode,
          child: cardVisual,
        ),
      );
    }

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        if (details.data == index) return false;
        if (_hoverIndex != index) {
          setState(() => _hoverIndex = index);
        }
        return true;
      },
      onLeave: (_) {
        if (_hoverIndex == index) {
          setState(() => _hoverIndex = null);
        }
      },
      onAcceptWithDetails: (details) {
        _store.moveTo(from: details.data, to: index);
        setState(() {
          _draggingIndex = null;
          _hoverIndex = null;
        });
      },
      builder: (context, _, _) {
        return Draggable<int>(
          data: index,
          onDragStarted: () => setState(() {
            _draggingIndex = index;
            _dragVelocity = Offset.zero;
          }),
          onDragUpdate: (details) {
            final v = details.delta * 60.0;
            if ((v - _dragVelocity).distance > 20.0) {
              setState(() => _dragVelocity = v);
            }
          },
          onDraggableCanceled: (_, _) => setState(() {
            _draggingIndex = null;
            _hoverIndex = null;
            _dragVelocity = Offset.zero;
          }),
          onDragEnd: (_) => setState(() {
            _draggingIndex = null;
            _hoverIndex = null;
            _dragVelocity = Offset.zero;
          }),
          feedback: Material(
            color: const Color(0x00000000),
            child: SizedBox(
              width: tileWidth,
              child: OxVelocityDeform(
                handlePan: false,
                velocity: _dragVelocity,
                child: Transform.scale(
                  scale: 1.03,
                  child: Opacity(opacity: 0.94, child: cardVisual),
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(
            opacity: 0.32,
            child: cardVisual,
          ),
          child: Opacity(
            opacity: isDragging ? 0.45 : 1.0,
            child: cardVisual,
          ),
        );
      },
    );
  }

  Widget _buildStyledWidgetSurface(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app, {
    required bool editing,
    required bool hovered,
  }) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';

    final Color bg;
    final Color borderColor;
    var isDarkCard = false;
    var isLinedNote = false;

    switch (app.type) {
      case OxHomeAppType.countdown:
        bg = isPaper ? const Color(0xFFF0DFD0) : c.surfaceElevated;
        borderColor = isPaper ? const Color(0xFFE0CCB9) : c.border;
      case OxHomeAppType.todo:
        isDarkCard = isPaper;
        bg = isPaper ? const Color(0xFF29271F) : c.surfaceElevated;
        borderColor = isPaper ? const Color(0xFF3D392E) : c.border;
      case OxHomeAppType.note:
        isLinedNote = isPaper;
        bg = isPaper ? const Color(0xFFFBF6E9) : c.surface;
        borderColor = isPaper ? const Color(0xFFDDD2C4) : c.border;
      case OxHomeAppType.calendar:
        bg = isPaper ? const Color(0xC2F7EEDF) : c.surface;
        borderColor = isPaper ? const Color(0xFFDDD2C4) : c.border;
      default:
        bg = isPaper ? const Color(0xD9FCF7EC) : c.surface;
        borderColor = isPaper ? const Color(0xFFDDD2C4) : c.border;
    }

    final effectiveBorder = hovered
        ? c.accent
        : (editing ? c.accent.withValues(alpha: 0.58) : borderColor);

    final termCount = widget.providers.terminalHistory.entries.length;
    final memCount = widget.providers.memoryStore.allRecords.length;
    final agentCount = widget.providers.agents.length;

    final innerContent = switch (app.type) {
      OxHomeAppType.calendar => _buildCalendarBody(t, app),
      OxHomeAppType.countdown => _buildCountdownBody(context, t, app),
      OxHomeAppType.todo => _buildTodoBody(context, t, app, dark: isDarkCard),
      OxHomeAppType.note => _buildNoteBody(context, t, app),
      OxHomeAppType.desktopPet => _buildCowCatPetBody(context, t, app),
      OxHomeAppType.weather => _buildWeatherBody(context, t, app),
      OxHomeAppType.terminalPortal => _buildPortalBody(
          t,
          icon: Icons.terminal_rounded,
          badgeText: termCount > 0 ? '$termCount 条命令' : 'PTY',
          title: app.title,
          subtitle: '打开本地 PTY 终端会话',
          onTap: widget.onOpenTerminal,
        ),
      OxHomeAppType.sessionPortal => _buildPortalBody(
          t,
          icon: Icons.chat_bubble_outline_rounded,
          badgeText: agentCount > 0 ? '$agentCount 智能体' : 'CHAT',
          title: app.title,
          subtitle: '返回当前 Agent 对话工作台',
          onTap: widget.onOpenChat,
        ),
      OxHomeAppType.memoryPortal => _buildPortalBody(
          t,
          icon: Icons.auto_stories_outlined,
          badgeText: memCount > 0 ? '$memCount 条记忆' : 'MD',
          title: app.title,
          subtitle: '查看 Markdown 记忆源与检索索引',
          onTap: widget.onOpenMemory,
        ),
    };

    return AnimatedScale(
      scale: editing && _draggingIndex == null ? 0.985 : 1.0,
      duration:
          OxMotionScope.of(context).scale(const Duration(milliseconds: 200)),
      curve: Curves.easeOutCubic,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
        CustomPaint(
          foregroundPainter: editing
              ? _DashedRRectPainter(
                  color: c.accent.withValues(alpha: hovered ? 0.85 : 0.48),
                  radius: 18,
                  strokeWidth: hovered ? 1.8 : 1.2,
                )
              : null,
          child: app.type == OxHomeAppType.todo
              ? Builder(
                  builder: (_) {
                    final todos = _lifeStore.ofModule(OxLifeModule.todos);
                    final doneCount = todos.where((e) => e.done).length;
                    final progress =
                        todos.isEmpty ? 0.0 : doneCount / todos.length;
                    return OxFillProgressCard(
                      progress: progress,
                      backgroundColor: bg,
                      fillColor: isDarkCard
                          ? const Color(0xFF474233).withValues(alpha: 0.72)
                          : c.brandPrimary.withValues(alpha: 0.14),
                      borderColor: effectiveBorder,
                      borderRadius: BorderRadius.circular(18),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                      child: innerContent,
                    );
                  },
                )
              : Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(18),
                    border: editing
                        ? null
                        : Border.all(
                            color: effectiveBorder,
                            width: hovered ? 1.8 : 1.0,
                          ),
                    boxShadow: [
                      BoxShadow(
                        color: t.brightness == Brightness.dark
                            ? const Color(0x28000000)
                            : const Color(0x0A2A2118),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: Stack(
                      children: [
                        if (isLinedNote && app.content.trim().isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _LinedNotePainter(
                                  lineColor: t.brightness == Brightness.dark
                                      ? c.borderSubtle
                                      : const Color(0xB8E6DBC6),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
                          child: innerContent,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        if (editing) ...[
          Positioned(
            top: -7,
            right: -7,
            child: Semantics(
              button: true,
              label: '移除${app.title}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _store.remove(app.id);
                  setState(() {});
                },
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.accent,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x28000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: c.accentOn,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -9,
            right: 10,
            child: OxPressScale(
              onTap: () {
                _store.updateApp(
                  app.copyWith(span: app.span >= 2 ? 1 : 2),
                );
                setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.borderStrong),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1418130E),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  app.span >= 2 ? '双列宽' : '单列宽',
                  style: t.typography.label.copyWith(
                    fontSize: 10.5,
                    color: c.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
      ),
    );
  }

  Widget _buildCalendarBody(OxThemeTokens t, OxHomeApp app) {
    final c = t.colors;
    final midWeek = _visibleDay(3);
    final headerMonth = '${midWeek.year}年${midWeek.month}月';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Semantics(
              button: true,
              label: '上一周',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _weekOffset -= 1),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: 20,
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                headerMonth,
                textAlign: TextAlign.center,
                style: t.typography.resolvedBodyReading.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Semantics(
              button: true,
              label: '下一周',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _weekOffset += 1),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final d in _weekdaysShort)
              Expanded(
                child: Text(
                  d,
                  textAlign: TextAlign.center,
                  style: t.typography.resolvedBodyReading.copyWith(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w500,
                    color: c.contentSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: List<Widget>.generate(7, (idx) {
            final day = _visibleDay(idx);
            final selected = _sameDay(day, _selectedDate);
            return Expanded(
              child: Center(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: '${day.month}月${day.day}日',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _store.isEditing
                        ? null
                        : () => setState(() => _selectedDate = day),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: selected
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.accent,
                            )
                          : null,
                      alignment: Alignment.center,
                      child: Text(
                        '${day.day}',
                        style: t.typography.resolvedBodyReading.copyWith(
                          fontSize: 13,
                          height: 1.1,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? c.accentOn : c.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildCountdownBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final hasTarget = app.targetDays > 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _store.isEditing ? null : () => _editCountdownSheet(context, app),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 与右侧「待办」卡共享 26dp 固定标题行高，确保双卡副文案基线像素级对齐
          SizedBox(
            height: 26,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    app.title.isEmpty ? '倒数日' : app.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.contentSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hasTarget ? '${app.targetDays}' : '—',
                      style: t.typography.display.copyWith(
                        fontFamily: displayFontFamily,
                        fontFamilyFallback: serifCjkFallback,
                        fontSize: 24,
                        height: 1.0,
                        fontWeight: FontWeight.w600,
                        color: c.brandPrimary,
                      ),
                    ),
                    if (hasTarget) ...[
                      const SizedBox(width: 2),
                      Text(
                        '天',
                        style: t.typography.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c.contentSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hasTarget ? '轻点调整目标天数' : '轻点设置目标天数',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.typography.bodyMuted.copyWith(
              fontSize: 13.0,
              color: t.brightness == Brightness.dark
                  ? c.contentSecondary
                  : c.contentPrimary.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodoBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app, {
    required bool dark,
  }) {
    final c = t.colors;
    final fg = dark ? const Color(0xFFFAF6EE) : c.contentPrimary;
    final muted = dark ? const Color(0xFFE0D7CA) : c.contentSecondary;
    final hintFg = dark
        ? const Color(0xFFDAD3C8)
        : c.contentSecondary;
    final dotBg = dark ? const Color(0xFF514C3E) : c.surfaceSubtle;
    final todos = _lifeStore.ofModule(OxLifeModule.todos);
    final doneCount = todos.where((e) => e.done).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(right: _store.isEditing ? 18 : 0),
          child: SizedBox(
            height: 26,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    '待办',
                    style: t.typography.label.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
                Text(
                  todos.isEmpty ? '0' : '$doneCount/${todos.length}',
                  style: t.typography.resolvedTimestamp.copyWith(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
                if (!_store.isEditing) ...[
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: '新增待办',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _addTodoPrompt(context),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: dark
                              ? const Color(0x30FFFFFF)
                              : c.contentPrimary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: dark
                                ? const Color(0x52FFFFFF)
                                : c.borderStrong.withValues(alpha: 0.25),
                            width: 0.9,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: dark ? const Color(0xFFFFFFFF) : fg,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (todos.isEmpty)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _store.isEditing ? null : () => _addTodoPrompt(context),
            child: Text(
              '轻点添加待办事项…',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.typography.bodyMuted.copyWith(
                fontSize: 13.0,
                color: hintFg,
              ),
            ),
          )
        else
          for (final item in todos.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _store.isEditing
                    ? null
                    : () {
                        _lifeStore.toggleDone(item.id);
                        _persistAndRefresh();
                      },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: OxMotionScope.of(context)
                          .scale(const Duration(milliseconds: 180)),
                      curve: Curves.easeOutCubic,
                      width: 16,
                      height: 16,
                      margin: const EdgeInsets.only(top: 2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotBg,
                      ),
                      alignment: Alignment.center,
                      child: AnimatedScale(
                        scale: item.done ? 1.0 : 0.0,
                        duration: OxMotionScope.of(context)
                            .scale(const Duration(milliseconds: 180)),
                        curve: Curves.easeOutBack,
                        child: Text(
                          '✓',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.resolvedBodyReading.copyWith(
                          fontSize: 13.2,
                          height: 1.38,
                          color: item.done ? muted : fg,
                          decoration: item.done
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                          decorationColor: muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildNoteBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final hasText = app.content.trim().isNotEmpty;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _store.isEditing ? null : () => _editNoteSheet(context, app),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: hasText ? 74 : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(right: _store.isEditing ? 20 : 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      app.title.isEmpty ? '便笺' : app.title,
                      style: t.typography.label.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.contentSecondary,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_outlined,
                        size: 13,
                        color: c.contentPrimary.withValues(
                          alpha: t.brightness == Brightness.dark ? 0.72 : 0.66,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '点按可写',
                        style: t.typography.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: c.contentPrimary.withValues(
                            alpha: t.brightness == Brightness.dark ? 0.72 : 0.66,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasText ? app.content : '记录本机灵感、待办备忘或工作流摘要…',
              style: t.typography.resolvedBodyReading.copyWith(
                fontSize: 14,
                height: hasText ? 1.85 : 1.5,
                color: hasText ? c.inkPrimary : c.contentSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _triggerPetBounce(BuildContext context, String appId) {
    if (!mounted || OxMotionScope.of(context).reduceMotion) return;
    setState(() => _bouncingPetId = appId);
  }

  Widget _buildCowCatPetBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final boundAgent = app.linkedAgentId.isEmpty
        ? null
        : widget.providers.resolveAgent(app.linkedAgentId);
    final bouncing = _bouncingPetId == app.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(right: _store.isEditing ? 20 : 0),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.pets_outlined,
                  size: 13.5,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  app.title.isEmpty ? '奶牛猫桌宠' : app.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.cardTitle.copyWith(fontSize: 14),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _store.isEditing
                    ? null
                    : () => _configurePetSheet(context, app),
                child: OxBadge(
                  label: boundAgent != null && app.deliverToAgent
                      ? '已绑 ${boundAgent.name}'
                      : '配置绑定',
                  tone: boundAgent != null && app.deliverToAgent
                      ? OxBadgeTone.accent
                      : OxBadgeTone.neutral,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final stageW = constraints.maxWidth;
            const stageH = 84.0;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _store.isEditing
                  ? null
                  : (d) {
                      final part = _hitTestPetPart(d.localPosition, stageW, stageH);
                      _store.recordPetEvent(
                        appId: app.id,
                        type: OxPetEventType.tap,
                        part: part,
                      );
                      _triggerPetBounce(context, app.id);
                      _persistAndRefresh();
                    },
              onPanStart: _store.isEditing
                  ? null
                  : (d) => _petDragStart = d.globalPosition,
              onPanEnd: _store.isEditing
                  ? null
                  : (d) {
                      final start = _petDragStart;
                      _petDragStart = null;
                      if (start == null) return;
                      final end = d.globalPosition;
                      if ((end - start).distance <= 8) return;
                      _store.recordPetEvent(
                        appId: app.id,
                        type: OxPetEventType.dragEnd,
                        part: OxPetPart.body,
                        fromX: start.dx.round(),
                        fromY: start.dy.round(),
                        toX: end.dx.round(),
                        toY: end.dy.round(),
                      );
                      _triggerPetBounce(context, app.id);
                      _persistAndRefresh();
                    },
              child: Container(
                width: double.infinity,
                height: stageH,
                decoration: BoxDecoration(
                  color: c.surfaceSubtle.withValues(alpha: isDark ? 0.72 : 0.85),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.borderSubtle,
                    width: 0.8,
                  ),
                ),
                alignment: Alignment.center,
                child: AnimatedScale(
                  scale: bouncing ? 1.07 : 1.0,
                  duration: OxMotionScope.of(context)
                      .scale(const Duration(milliseconds: 140)),
                  curve: Curves.easeOutBack,
                  onEnd: () {
                    if (mounted && _bouncingPetId == app.id) {
                      setState(() => _bouncingPetId = null);
                    }
                  },
                  child: RepaintBoundary(
                    child: SizedBox(
                      width: 104,
                      height: 74,
                      child: CustomPaint(
                        painter: _CowCatPainter(
                          furLight: isDark
                              ? const Color(0xFFF2EFE7)
                              : const Color(0xFFFCF9F2),
                          furDark: isDark
                              ? const Color(0xFF1A1E26)
                              : const Color(0xFF23201C),
                          outlineColor: isDark
                              ? const Color(0xFFB4BDCB)
                              : const Color(0xFF3A332C),
                          blushColor: isDark
                              ? const Color(0x88E89A7E)
                              : const Color(0x66D98A6C),
                          shadowColor: isDark
                              ? const Color(0x40000000)
                              : const Color(0x18231C14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: Text(
                app.mood.isEmpty ? '轻点头部、左右爪或拖动互动' : app.mood,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.typography.label.copyWith(
                  fontSize: 11.5,
                  color: c.inkSecondary,
                ),
              ),
            ),
            if (!_store.isEditing && _store.petEvents.isNotEmpty)
              Text(
                '${_store.petEvents.length} 次互动',
                style: t.typography.mono.copyWith(
                  fontSize: 10.5,
                  color: c.inkMuted,
                ),
              ),
          ],
        ),
      ],
    );
  }

  OxPetPart _hitTestPetPart(Offset local, double width, double height) {
    if (local.dy < height * 0.38) return OxPetPart.head;
    if (local.dy > height * 0.65) {
      if (local.dx < width * 0.4) return OxPetPart.leftHand;
      if (local.dx > width * 0.6) return OxPetPart.rightHand;
    }
    return OxPetPart.body;
  }

  Widget _buildWeatherBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final hasContent = app.content.trim().isNotEmpty;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(right: _store.isEditing ? 20 : 0),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.wb_sunny_outlined,
                  size: 14,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  app.title.isEmpty ? '天气' : app.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              if (!_store.isEditing)
                Icon(
                  Icons.edit_outlined,
                  size: 12.5,
                  color: c.inkMuted,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (!hasContent) ...[
          Text(
            '--°',
            style: t.typography.mono.copyWith(
              fontSize: 25,
              height: 1.05,
              fontWeight: FontWeight.w500,
              letterSpacing: 1.5,
              color: c.inkMuted.withValues(alpha: 0.78),
              fontFeatures: const <ui.FontFeature>[
                ui.FontFeature.tabularFigures(),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '尚未配置天气源（点按记录地点）',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.typography.bodyMuted.copyWith(
              fontSize: 11.8,
              height: 1.4,
              color: c.inkMuted,
            ),
          ),
        ] else ...[
          Text(
            app.content.trim(),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: t.typography.resolvedBodyReading.copyWith(
              fontSize: 14.0,
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: c.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '本机城市与天气备注',
            style: t.typography.label.copyWith(
              fontSize: 11.0,
              color: c.inkMuted,
            ),
          ),
        ],
      ],
    );

    if (_store.isEditing) return body;
    return OxPressScale(
      onTap: () async {
        final val = await OxDialog.prompt(
          context,
          title: '设置城市与天气备注',
          label: '天气或地点说明（留空保持未获取状态）',
          initialValue: app.content,
        );
        if (val == null || !mounted) return;
        _store.updateApp(app.copyWith(content: val));
        _persistAndRefresh();
      },
      child: body,
    );
  }

  Widget _buildPortalBody(
    OxThemeTokens t, {
    required IconData icon,
    required String badgeText,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(right: _store.isEditing ? 20 : 0),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: c.accent.withValues(alpha: isDark ? 0.28 : 0.18),
                    width: 0.7,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 15.5, color: c.accent),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      badgeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(
                        fontSize: 10.0,
                        fontWeight: FontWeight.w600,
                        color: c.inkSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.north_east_rounded,
                size: 15.5,
                color: c.accent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.typography.cardTitle.copyWith(fontSize: 14.2),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.typography.bodyMuted.copyWith(
            fontSize: 12.0,
            height: 1.4,
            color: c.inkSecondary,
          ),
        ),
      ],
    );

    if (_store.isEditing || onTap == null) return body;
    return OxPressScale(onTap: onTap, child: body);
  }

  Future<void> _editCountdownSheet(BuildContext context, OxHomeApp app) async {
    await OxSheet.show<void>(
      context,
      title: '编辑倒数日',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: app.title),
          TextEditingController(
            text: app.targetDays > 0 ? '${app.targetDays}' : '7',
          ),
        ],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final daysCtrl = ctrls[1];
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(controller: titleCtrl, label: '事项标题'),
              const SizedBox(height: 10),
              OxTextField(
                controller: daysCtrl,
                label: '剩余天数（正整数）',
                mono: true,
              ),
              const SizedBox(height: 14),
              OxButton(
                label: '保存',
                expanded: true,
                onPressed: () {
                  final days =
                      int.tryParse(daysCtrl.text.trim()) ?? app.targetDays;
                  _store.updateApp(
                    app.copyWith(
                      title: titleCtrl.text.trim().isEmpty
                          ? '倒数日'
                          : titleCtrl.text.trim(),
                      targetDays: math.max(0, days),
                    ),
                  );
                  _persistAndRefresh();
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editNoteSheet(BuildContext context, OxHomeApp app) async {
    await OxSheet.show<void>(
      context,
      title: '编辑便笺',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: app.content),
        ],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls.first;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(
                controller: ctrl,
                label: '便笺正文',
                maxLines: 5,
              ),
              const SizedBox(height: 14),
              OxButton(
                label: '保存便笺',
                expanded: true,
                onPressed: () {
                  _store.updateApp(app.copyWith(content: ctrl.text.trim()));
                  _persistAndRefresh();
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _addTodoPrompt(BuildContext context) async {
    final text = await OxDialog.prompt(
      context,
      title: '新增待办',
      label: '待办事项标题',
      confirmLabel: '添加',
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    _lifeStore.upsert(
      OxLifeEntry(
        id: 'todo_${DateTime.now().microsecondsSinceEpoch}',
        module: OxLifeModule.todos,
        title: text.trim(),
        timestampLabel: '今天',
      ),
    );
    _persistAndRefresh();
  }

  Future<void> _configurePetSheet(BuildContext context, OxHomeApp app) async {
    var selectedAgent = app.linkedAgentId.isEmpty
        ? widget.providers.currentAgentId
        : app.linkedAgentId;
    var deliver = app.deliverToAgent;

    await OxSheet.show<void>(
      context,
      title: '奶牛猫桌宠事件绑定',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final agents = widget.providers.agents;
          final events = _store.petEvents.take(5).toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('目标 Agent', style: t.typography.label),
              const SizedBox(height: 6),
              OxChoiceChipGroup<String>(
                items: [
                  const OxSegmentItem(value: '', label: '不绑定'),
                  for (final ag in agents)
                    OxSegmentItem(value: ag.id, label: ag.name),
                ],
                selectedValue: selectedAgent,
                onChanged: (next) => setSheetState(() => selectedAgent = next),
              ),
              const SizedBox(height: 12),
              OxListTile(
                title: '将点击部位与拖动坐标传给绑定 Agent',
                subtitle: '部位包含 head / left_hand / right_hand / body',
                showDivider: false,
                trailing: OxSwitch(
                  value: deliver,
                  semanticLabel: '传递桌宠交互坐标',
                  onChanged: (v) => setSheetState(() => deliver = v),
                ),
              ),
              if (events.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('最近事件记录', style: t.typography.label),
                const SizedBox(height: 4),
                for (final ev in events)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${ev.timeLabel} · ${ev.type.wireName}(${ev.part.wireName}) · ${ev.deliveryStatus.label}',
                      style: t.typography.mono.copyWith(fontSize: 11.5),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              OxButton(
                label: '保存绑定',
                expanded: true,
                onPressed: () {
                  _store.linkPetAgent(
                    appId: app.id,
                    agentId: selectedAgent,
                    deliver: deliver,
                  );
                  _persistAndRefresh();
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openOxmdProtocolSheet(BuildContext context) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: 'OXMD 应用组件与事件协议',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('可编辑数据入口', style: t.typography.cardTitle),
          const SizedBox(height: 4),
          Text(
            '• homeAppsStore：管理桌面应用的卡片顺序、列宽（1 列 / 2 列）、倒数日目标天数、便笺正文与桌宠绑定。\n'
            '• lifeStore：管理待办（todos）、笔记（notes）、日记（journal）、信件与纪念日条目。\n'
            '• memory.md + SQLite FTS：Agent 可读写工作区 Markdown 原文并重建检索索引。',
            style: t.typography.bodyMuted,
          ),
          const SizedBox(height: 12),
          Text('桌宠与交互事件格式', style: t.typography.cardTitle),
          const SizedBox(height: 4),
          Text(
            'type: tap | drag_end\n'
            'part: head | left_hand | right_hand | body\n'
            'deliveryStatus: delivered | pendingNoAgent | localOnly',
            style: t.typography.mono,
          ),
        ],
      ),
    );
  }
}

class _DeskActionPill extends StatelessWidget {
  const _DeskActionPill({
    required this.label,
    required this.semanticLabel,
    required this.active,
    required this.onTap,
    this.circular = false,
    this.ghost = false,
  });

  final String label;
  final String semanticLabel;
  final bool active;
  final bool circular;
  final bool ghost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;

    final bg = ghost
        ? const Color(0x00000000)
        : (active ? c.brandPrimary : c.surfaceElevated);
    final fg = ghost
        ? c.contentPrimary
        : (active ? c.accentOn : c.contentPrimary);
    final isPlus = circular && label.trim() == '+';

    return Semantics(
      button: true,
      label: semanticLabel,
      child: OxPressScale(
        onTap: onTap,
        child: Container(
          width: circular ? 38 : null,
          height: 38,
          constraints: BoxConstraints(
            minWidth: circular ? 38 : 48,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: circular ? 0 : (ghost ? 10 : 14),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: circular
                ? BorderRadius.circular(999)
                : t.radius.controlBorderRadius,
            border: (active || ghost)
                ? null
                : Border.all(
                    color: c.borderStrong.withValues(alpha: 0.56),
                    width: 1.0,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isPlus)
                Icon(Icons.add_rounded, size: 20, color: fg)
              else
                Text(
                  label,
                  style: t.typography.body.copyWith(
                    fontSize: 13.5,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.2,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + 5.5, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += 9.5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _PresetChipButton extends StatelessWidget {
  const _PresetChipButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.expanded = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;

    return Material(
      color: c.surface,
      borderRadius: t.radius.controlBorderRadius,
      child: InkWell(
        borderRadius: t.radius.controlBorderRadius,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: t.radius.controlBorderRadius,
            border: Border.all(
              color: c.borderStrong.withValues(alpha: 0.45),
              width: 0.9,
            ),
          ),
          alignment: expanded ? Alignment.center : null,
          child: Row(
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: c.contentSecondary,
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.body.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: c.contentPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LinedNotePainter extends CustomPainter {
  const _LinedNotePainter({
    this.lineColor = const Color(0xB8E6DBC6),
  });

  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.75;
    final xEnd = (size.width - 14.0).clamp(14.0, size.width);
    for (double y = 40.0; y < size.height - 6.0; y += 26.0) {
      canvas.drawLine(Offset(14.0, y), Offset(xEnd, y), linePaint);
    }
  }

  @override
  bool shouldRepaint(_LinedNotePainter oldDelegate) =>
      oldDelegate.lineColor != lineColor;
}

/// 极简奶牛猫矢量绘制：仅用于用户主动添加的可选桌宠小组件。
class _CowCatPainter extends CustomPainter {
  const _CowCatPainter({
    this.furLight = const Color(0xFFFCF9F2),
    this.furDark = const Color(0xFF23201C),
    this.outlineColor = const Color(0xFF3A332C),
    this.blushColor = const Color(0x66D98A6C),
    this.shadowColor = const Color(0x18231C14),
  });

  final Color furLight;
  final Color furDark;
  final Color outlineColor;
  final Color blushColor;
  final Color shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2 + 4;

    final whiteFill = Paint()..color = furLight;
    final inkSpot = Paint()..color = furDark;
    final outline = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final blush = Paint()..color = blushColor;
    final groundShadow = Paint()..color = shadowColor;

    // 底部轻投影
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy + 27), width: 62, height: 8),
      groundShadow,
    );

    // 右侧微翘尾巴
    final tail = Path()
      ..moveTo(cx + 22, cy + 16)
      ..cubicTo(cx + 36, cy + 15, cx + 38, cy + 3, cx + 31, cy - 1);
    canvas.drawPath(
      tail,
      Paint()
        ..color = furDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      tail,
      Paint()
        ..color = outlineColor.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round,
    );

    // 身体圆角底座
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy + 12), width: 52, height: 28),
      const Radius.circular(14),
    );
    canvas.drawRRect(bodyRect, whiteFill);

    // 背部黑斑
    canvas.save();
    canvas.clipRRect(bodyRect);
    canvas.drawCircle(Offset(cx + 12, cy + 8), 13, inkSpot);
    canvas.restore();
    canvas.drawRRect(bodyRect, outline);

    // 头部与猫耳
    final headPath = Path()
      ..moveTo(cx - 18, cy - 4)
      ..lineTo(cx - 21, cy - 22)
      ..lineTo(cx - 8, cy - 14)
      ..quadraticBezierTo(cx, cy - 16, cx + 8, cy - 14)
      ..lineTo(cx + 21, cy - 22)
      ..lineTo(cx + 18, cy - 4)
      ..quadraticBezierTo(cx + 20, cy + 10, cx, cy + 10)
      ..quadraticBezierTo(cx - 20, cy + 10, cx - 18, cy - 4)
      ..close();

    canvas.drawPath(headPath, whiteFill);
    canvas.save();
    canvas.clipPath(headPath);
    // 奶牛猫左耳与右额黑斑
    canvas.drawCircle(Offset(cx - 16, cy - 15), 11, inkSpot);
    canvas.drawCircle(Offset(cx + 15, cy - 13), 10, inkSpot);
    canvas.restore();
    canvas.drawPath(headPath, outline);

    // 双眼高光与腮红
    canvas.drawCircle(Offset(cx - 7, cy - 2), 2.15, inkSpot);
    canvas.drawCircle(Offset(cx + 7, cy - 2), 2.15, inkSpot);
    canvas.drawCircle(Offset(cx - 6.3, cy - 2.7), 0.7, whiteFill);
    canvas.drawCircle(Offset(cx + 7.7, cy - 2.7), 0.7, whiteFill);
    canvas.drawCircle(Offset(cx - 11.5, cy + 2), 2.8, blush);
    canvas.drawCircle(Offset(cx + 11.5, cy + 2), 2.8, blush);

    final mouth = Path()
      ..moveTo(cx - 2.5, cy + 2.5)
      ..quadraticBezierTo(cx, cy + 4.8, cx + 2.5, cy + 2.5);
    canvas.drawPath(mouth, outline);

    // 左右前爪
    final leftPaw = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx - 13, cy + 24), width: 11, height: 8),
      const Radius.circular(4),
    );
    final rightPaw = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx + 13, cy + 24), width: 11, height: 8),
      const Radius.circular(4),
    );
    canvas.drawRRect(leftPaw, whiteFill);
    canvas.drawRRect(leftPaw, outline);
    canvas.drawRRect(rightPaw, whiteFill);
    canvas.drawRRect(rightPaw, outline);
  }

  @override
  bool shouldRepaint(_CowCatPainter oldDelegate) =>
      oldDelegate.furLight != furLight ||
      oldDelegate.furDark != furDark ||
      oldDelegate.outlineColor != outlineColor ||
      oldDelegate.blushColor != blushColor ||
      oldDelegate.shadowColor != shadowColor;
}
