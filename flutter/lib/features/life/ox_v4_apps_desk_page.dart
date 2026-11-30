import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_inline_svg_view.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 应用桌面（Desk）：日期头、双列错落网格、编辑态拖拽换位、
/// 精选组件、空白可自定义桌宠及真实 OX.md 能力清单。
///
/// 正式启动时完全读取 [OxHomeAppsStore] 与 [OxLifeStore]，新装初始为空，
/// 不注入任何演示卡片或示例待办。
class OxV4AppsDeskPage extends StatefulWidget {
  const OxV4AppsDeskPage({
    super.key,
    required this.providers,
    this.initialDate,
    this.chat,
    this.onOpenTerminal,
    this.onOpenChat,
    this.onOpenMemory,
  });

  final OxAppProviders providers;
  final DateTime? initialDate;
  final OxChatRuntimeController? chat;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenMemory;

  @override
  State<OxV4AppsDeskPage> createState() => _OxV4AppsDeskPageState();
}

class _DeskCardDrag {
  _DeskCardDrag(this.id, this.sourceSize, {required this.startedInEditMode});

  final String id;
  final Size sourceSize;
  final bool startedInEditMode;
  Offset? pointer;
  Offset? lastCollision;
  String? candidateId;
  int? previewIndex;
}

class _OxV4AppsDeskPageState extends State<OxV4AppsDeskPage>
    with SingleTickerProviderStateMixin {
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
  late DateTime _focusedMonth;
  int _weekOffset = 0;
  bool _calendarExpanded = false;
  bool _addTrayOpen = false;
  final _deskScroll = ScrollController();
  final _deskViewport = GlobalKey();
  final _tileKeys = <String, GlobalKey>{};
  final _drag = ValueNotifier<_DeskCardDrag?>(null);
  late final Ticker _edgeScroll;
  Duration _lastScrollTick = Duration.zero;
  Timer? _collisionTimer;
  final _petDragStarts = <String, Offset>{};
  String? _bouncingPetId;

  OxHomeAppsStore get _store => widget.providers.homeAppsStore;
  OxLifeStore get _lifeStore => widget.providers.lifeStore;

  DateTime get _todayNoon {
    final now = widget.initialDate ?? DateTime.now();
    return DateTime(now.year, now.month, now.day, 12);
  }

  @override
  void initState() {
    super.initState();
    final today = _todayNoon;
    _selectedDate = today;
    _focusedMonth = DateTime(today.year, today.month, 1);
    _edgeScroll = createTicker(_scrollDuringDrag);
    widget.providers.addListener(_onChanged);
  }

  void _jumpToToday() {
    final today = _todayNoon;
    setState(() {
      _selectedDate = today;
      _focusedMonth = DateTime(today.year, today.month, 1);
      _weekOffset = 0;
    });
  }

  @override
  void dispose() {
    widget.providers.removeListener(_onChanged);
    _collisionTimer?.cancel();
    _edgeScroll.dispose();
    _deskScroll.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (!_store.isEditing && _drag.value != null) _clearDrag();
    setState(() {});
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
    _clearDrag();
    _store.saveEdit();
    _addTrayOpen = false;
    _persistAndRefresh();
    OxToast.show(context, '已保存桌面应用布局', tone: OxToastTone.success);
  }

  void _cancelEditMode() {
    if (!_store.isEditing) return;
    _clearDrag();
    _store.cancelEdit();
    _addTrayOpen = false;
    if (mounted) setState(() {});
    OxToast.show(context, '已取消编辑并恢复原布局', tone: OxToastTone.info);
  }

  List<OxHomeApp> get _displayedApps {
    final apps = _store.apps;
    final drag = _drag.value;
    final to = drag?.previewIndex;
    if (drag == null || to == null) return apps;
    final from = apps.indexWhere((app) => app.id == drag.id);
    if (from == -1 || from == to) return apps;
    final preview = List<OxHomeApp>.of(apps);
    final source = preview.removeAt(from);
    preview.insert(to.clamp(0, preview.length), source);
    return preview;
  }

  RenderBox? _layoutBox(GlobalKey? key) {
    final render = key?.currentContext?.findRenderObject();
    return render is RenderBox && render.attached && render.hasSize
        ? render
        : null;
  }

  Rect? _globalBounds(GlobalKey? key) {
    final box = _layoutBox(key);
    if (box == null) return null;
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
  }

  void _startDrag(String id) {
    if (_drag.value != null) return;
    final box = _layoutBox(_tileKeys[id]);
    if (box == null) return;
    final editing = _store.isEditing;
    if (!editing) _store.beginEdit();
    setState(() {
      _drag.value = _DeskCardDrag(id, box.size, startedInEditMode: editing);
    });
    OxHaptics.trigger(
      OxHapticKind.success,
      enabled: OxMotionScope.of(context).hapticsEnabled,
    );
  }

  void _updateDrag(String id, Offset pointer) {
    final drag = _drag.value;
    if (drag == null || drag.id != id) return;
    drag.pointer = pointer;
    _considerCollision(drag);
    if (_edgeSpeed(pointer) == 0) {
      _edgeScroll.stop();
    } else if (!_edgeScroll.isActive) {
      _lastScrollTick = Duration.zero;
      _edgeScroll.start();
    }
  }

  Offset _inDeskCoordinates(Offset pointer) =>
      pointer.translate(0, _deskScroll.hasClients ? _deskScroll.offset : 0);

  String? _targetAt(_DeskCardDrag drag) {
    final pointer = drag.pointer;
    if (pointer == null ||
        !(_globalBounds(_deskViewport)?.contains(pointer) ?? false)) {
      return null;
    }
    for (final app in _displayedApps) {
      if (app.id == drag.id) continue;
      final bounds = _globalBounds(_tileKeys[app.id]);
      if (bounds?.deflate(10).contains(pointer) ?? false) return app.id;
    }
    return null;
  }

  void _considerCollision(_DeskCardDrag drag) {
    final pointer = drag.pointer!;
    final last = drag.lastCollision;
    // 以手指在桌面内容中的相对位移触发下一次换位，包含边缘滚动的距离。
    final target =
        last == null || (_inDeskCoordinates(pointer) - last).distance >= 12
        ? _targetAt(drag)
        : null;
    if (target == drag.candidateId) return;
    _collisionTimer?.cancel();
    drag.candidateId = target;
    if (target == null) return;
    _collisionTimer = Timer(const Duration(milliseconds: 80), () {
      if (!mounted || _drag.value != drag) return;
      drag.candidateId = null;
      if (_targetAt(drag) != target) return;
      final index = _displayedApps.indexWhere((app) => app.id == target);
      if (index < 0) return;
      setState(() {
        drag.previewIndex = index;
        drag.lastCollision = _inDeskCoordinates(drag.pointer!);
      });
      OxHaptics.trigger(
        OxHapticKind.select,
        enabled: OxMotionScope.of(context).hapticsEnabled,
      );
    });
  }

  double _edgeSpeed(Offset pointer) {
    final viewport = _globalBounds(_deskViewport);
    if (viewport == null || !viewport.contains(pointer)) return 0;
    final band = math.min(52.0, viewport.height / 4);
    final top = (1 - (pointer.dy - viewport.top) / band).clamp(0.0, 1.0);
    final bottom = (1 - (viewport.bottom - pointer.dy) / band).clamp(0.0, 1.0);
    return (bottom - top) * 460;
  }

  void _scrollDuringDrag(Duration elapsed) {
    final drag = _drag.value;
    if (drag == null || drag.pointer == null || !_deskScroll.hasClients) {
      _edgeScroll.stop();
      return;
    }
    final seconds = ((elapsed - _lastScrollTick).inMicroseconds / 1000000)
        .clamp(0.0, 0.033);
    _lastScrollTick = elapsed;
    if (seconds == 0) return;
    final position = _deskScroll.position;
    final next = (position.pixels + _edgeSpeed(drag.pointer!) * seconds).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next == position.pixels) {
      _edgeScroll.stop();
      return;
    }
    _deskScroll.jumpTo(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _drag.value == drag) _considerCollision(drag);
    });
  }

  void _finishDrag(String id, {bool dropped = false}) {
    if (!mounted) return;
    final drag = _drag.value;
    if (drag == null || id != drag.id) return;
    setState(() {
      final pointer = drag.pointer;
      final validDrop =
          dropped &&
          pointer != null &&
          (_globalBounds(_deskViewport)?.contains(pointer) ?? false) &&
          _displayedApps.any(
            (app) =>
                _globalBounds(_tileKeys[app.id])
                    ?.inflate(4)
                    .contains(pointer) ??
                false,
          );
      if (validDrop) {
        final apps = _store.apps;
        final from = apps.indexWhere((app) => app.id == id);
        final target = _targetAt(drag);
        final to =
            drag.previewIndex ?? apps.indexWhere((app) => app.id == target);
        if (from >= 0 && to >= 0) _store.moveTo(from: from, to: to);
      }
      _clearDrag();
    });
  }

  void _clearDrag() {
    _collisionTimer?.cancel();
    _edgeScroll.stop();
    _drag.value = null;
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
    final motion = OxMotionScope.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 28.0;
    final apps = _displayedApps;
    final ids = apps.map((app) => app.id).toSet();
    _tileKeys.removeWhere((id, _) => !ids.contains(id));

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: DragTarget<String>(
          key: _deskViewport,
          onWillAcceptWithDetails: (details) =>
              ids.contains(details.data) &&
              (_drag.value == null || _drag.value!.id == details.data),
          onAcceptWithDetails: (details) =>
              _finishDrag(details.data, dropped: true),
          builder: (context, _, _) => ListView(
            controller: _deskScroll,
            padding: EdgeInsets.fromLTRB(
              t.spacing.pageHorizontal,
              14,
              t.spacing.pageHorizontal,
              bottomPad,
            ),
            children: [
              _buildDeskHeader(t),
              OxAnimatedSize(
                duration: motion.scale(OxMotionSpec.enterDuration),
                curve: OxMotionSpec.enterCurve,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: motion.scale(OxMotionSpec.enterDuration),
                  switchInCurve: OxMotionSpec.enterCurve,
                  switchOutCurve: OxMotionSpec.exitCurve,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.96, end: 1.0).animate(anim),
                      alignment: Alignment.topRight,
                      child: child,
                    ),
                  ),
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
              AnimatedSwitcher(
                duration: motion.scale(OxMotionSpec.inPageMoveDuration),
                switchInCurve: OxMotionSpec.enterCurve,
                switchOutCurve: OxMotionSpec.exitCurve,
                child: apps.isEmpty
                    ? KeyedSubtree(
                        key: const ValueKey<String>('desk_empty'),
                        child: _buildEmptyDesk(t),
                      )
                    : KeyedSubtree(
                        key: const ValueKey<String>('desk_grid'),
                        child: _buildBentoGrid(t, apps),
                      ),
              ),
            ],
          ),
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
                  fontSize: t.typography.sp(50, max: 58.0),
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
                    fontSize: t.typography.sp(13.5, max: 18.6),
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: c.contentPrimary,
                  ),
                ),
                Text(
                  dowText,
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: t.typography.sp(13.0, max: 17.9),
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
                    _DeskActionPill(
                      key: const ValueKey<String>('desk_save'),
                      label: '保存',
                      semanticLabel: '保存应用布局',
                      active: true,
                      onTap: _saveEditMode,
                    ),
                    _DeskActionPill(
                      key: const ValueKey<String>('desk_cancel'),
                      label: '取消',
                      semanticLabel: '取消编辑并恢复布局',
                      active: false,
                      onTap: _cancelEditMode,
                    ),
                  ]
                : [
                    if (_store.apps.isNotEmpty)
                      _DeskActionPill(
                        key: const ValueKey<String>('desk_edit'),
                        label: '编辑',
                        semanticLabel: '编辑桌面应用',
                        active: false,
                        ghost: false,
                        onTap: _enterEditMode,
                      ),
                    _DeskActionPill(
                      key: const ValueKey<String>('desk_add'),
                      label: '+',
                      semanticLabel: _addTrayOpen ? '收起添加组件面板' : '添加桌面应用',
                      circular: true,
                      active: true,
                      rotated: _addTrayOpen,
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

    const extraCatalog = <({OxHomeAppType type, String label, IconData icon})>[
      (type: OxHomeAppType.desktopPet, label: '自定义桌宠', icon: Icons.pets_outlined),
      (type: OxHomeAppType.weather, label: '天气', icon: Icons.wb_sunny_outlined),
      (type: OxHomeAppType.terminalPortal, label: '终端入口', icon: Icons.terminal_rounded),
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
          Text(
            '添加桌面组件',
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(13, max: 17.9),
              fontWeight: FontWeight.w600,
              color: c.inkSecondary,
            ),
          ),
          const SizedBox(height: 10),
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
                        fontSize: t.typography.sp(11.0, max: 15.2),
                        fontWeight: FontWeight.w500,
                        color: c.contentPrimary,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in extraCatalog)
                _PresetChipButton(
                  icon: item.icon,
                  label: '+ ${item.label}',
                  onTap: () => _addPresetApp(item.type),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDesk(OxThemeTokens t) {
    final c = t.colors;
    return OxCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '尚未添加桌面应用',
            style: t.typography.cardTitle.copyWith(
              fontSize: t.typography.sp(17.0, max: 23.0),
              color: c.contentPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '点按右上角「+」自由挑选组件，或直接添加常用四件套。',
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(13.5, max: 18.6),
              height: 1.55,
              color: c.contentPrimary.withValues(
                alpha: t.brightness == Brightness.dark ? 0.78 : 0.72,
              ),
            ),
          ),
          const SizedBox(height: 18),
          OxButton(
            label: '添加精选四件套',
            icon: Icons.layers_outlined,
            expanded: true,
            onPressed: _addCuratedDeskSet,
          ),
        ],
      ),
    );
  }

  Widget _buildBentoGrid(OxThemeTokens t, List<OxHomeApp> apps) {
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
                child: _buildInteractiveWidgetTile(context, t, current, i),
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
                  child: _buildInteractiveWidgetTile(context, t, current, i),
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
          duration: OxMotionScope.of(context)
              .scale(const Duration(milliseconds: 220)),
          alignment: Alignment.topCenter,
          curve: OxMotionSpec.enterCurve,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        );
      },
    );
  }

  Widget _buildInteractiveWidgetTile(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
    int index,
  ) {
    final editing = _store.isEditing;
    final dragging = _drag.value;
    final card = _buildStyledWidgetSurface(context, t, app, editing: editing);
    final child = editing
        ? IgnorePointer(ignoring: dragging != null, child: card)
        : OxFadeSlideIn(
            key: ValueKey<String>('desk_fade_${app.id}'),
            delay: Duration(milliseconds: math.min(index * 25, 100)),
            child: card,
          );

    final startedInEdit = dragging?.id == app.id
        ? dragging!.startedInEditMode
        : editing;
    return Semantics(
      key: _tileKeys.putIfAbsent(app.id, GlobalKey.new),
      container: true,
      child: LongPressDraggable<String>(
        key: ValueKey<bool>(startedInEdit),
        data: app.id,
        delay: Duration(milliseconds: startedInEdit ? 120 : 500),
        hapticFeedbackOnStart: false,
        maxSimultaneousDrags: dragging == null ? 1 : 0,
        onDragStarted: () => _startDrag(app.id),
        onDragUpdate: (details) => _updateDrag(app.id, details.globalPosition),
        onDraggableCanceled: (_, _) => _finishDrag(app.id),
        feedback: _buildDragFeedback(context, t, app),
        child: dragging?.id == app.id
            ? Stack(
                children: [
                  Opacity(opacity: 0, child: child),
                  Positioned.fill(
                    child: Semantics(
                      label: '${app.title}的放置位置',
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.colors.brandPrimary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: t.colors.accent.withValues(alpha: 0.66),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : child,
      ),
    );
  }

  Widget _buildDragFeedback(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final motion = OxMotionScope.of(context);
    final media = MediaQuery.of(context);
    final mode = OxGlassScope.of(context);
    return ValueListenableBuilder<_DeskCardDrag?>(
      valueListenable: _drag,
      child: MediaQuery(
        data: media,
        child: Builder(
          builder: (context) {
            final card = _buildStyledWidgetSurface(
              context, t, app, editing: false, liftMode: mode,
            );
            if (mode == OxBackdropMode.opaque) return card;
            return OxGlassScope(
              mode: mode,
              child: OxRefractiveBackdrop(
                radius: 18,
                blurSigma: (t.glass.blurSigma * 0.5).clamp(2.0, 12.0),
                child: card,
              ),
            );
          },
        ),
      ),
      builder: (context, drag, card) {
        if (drag == null || drag.id != app.id) return const SizedBox.shrink();
        return Material(
          type: MaterialType.transparency,
          child: SizedBox.fromSize(
            key: ValueKey<String>('desk_drag_avatar_${app.id}'),
            size: drag.sourceSize,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: motion.scale(OxMotionSpec.microDuration),
              curve: OxMotionSpec.microCurve,
              child: card,
              builder: (_, lift, child) => CustomPaint(
                painter: _LiftShadow(
                  BoxShadow(
                    color: t.colors.shadowColor.withValues(alpha: 0.05 + lift * 0.18),
                    blurRadius: 8 + lift * 16,
                    offset: Offset(0, 3 + lift * 6),
                  ),
                ),
                child: child,
              ),
            ),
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
    OxBackdropMode? liftMode,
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

    final Color surface;
    if (liftMode == null) {
      surface = bg;
    } else if (liftMode == OxBackdropMode.opaque) {
      surface = bg.withAlpha(255);
    } else {
      surface = bg.withValues(alpha: bg.computeLuminance() < 0.18 ? 0.76 : 0.66);
    }
    final effectiveBorder = editing
        ? c.accent.withValues(alpha: 0.58)
        : borderColor;

    final termCount = widget.providers.terminalHistory.entries.length;
    final memCount = widget.providers.memoryStore.allRecords.length;
    final agentCount = widget.providers.agents.length;

    final innerContent = switch (app.type) {
      OxHomeAppType.calendar => _buildCalendarBody(t, app),
      OxHomeAppType.countdown => _buildCountdownBody(context, t, app),
      OxHomeAppType.todo => _buildTodoBody(context, t, app, dark: isDarkCard),
      OxHomeAppType.note => _buildNoteBody(context, t, app),
      OxHomeAppType.desktopPet => _buildCustomPetBody(context, t, app),
      OxHomeAppType.weather => _buildWeatherBody(context, t, app),
      OxHomeAppType.terminalPortal => _buildPortalBody(
        t,
        icon: Icons.terminal_rounded,
        badgeText: termCount > 0 ? '$termCount 条命令' : '终端',
        title: app.title,
        subtitle: '打开本地终端会话',
        onTap: widget.onOpenTerminal,
      ),
      OxHomeAppType.sessionPortal => _buildPortalBody(
        t,
        icon: Icons.chat_bubble_outline_rounded,
        badgeText: agentCount > 0 ? '$agentCount Agent' : '对话',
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

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        CustomPaint(
          foregroundPainter: editing
              ? _DashedRRectPainter(
                  color: c.accent.withValues(alpha: 0.48),
                  radius: 18,
                  strokeWidth: 1.2,
                )
              : null,
          child: app.type == OxHomeAppType.todo
              ? Builder(
                  builder: (_) {
                    final todos = _lifeStore.ofModule(OxLifeModule.todos);
                    final doneCount = todos.where((e) => e.done).length;
                    final progress = todos.isEmpty
                        ? 0.0
                        : doneCount / todos.length;
                    return OxFillProgressCard(
                      progress: progress,
                      backgroundColor: surface,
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
                  foregroundDecoration: editing
                      ? null
                      : BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: effectiveBorder),
                        ),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: liftMode != null ? null : [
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
            top: -14,
            right: -14,
            child: Semantics(
              button: true,
              label: '移除${app.title}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _store.remove(app.id);
                  setState(() {});
                },
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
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
                      child: Icon(Icons.close, size: 14, color: c.accentOn),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -9,
            left: 10,
            child: Builder(
              builder: (_) {
                final curIdx = _store.apps.indexWhere((a) => a.id == app.id);
                final canPrev = curIdx > 0;
                final canNext = curIdx >= 0 && curIdx < _store.apps.length - 1;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canPrev)
                      OxPressScale(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _store.moveTo(from: curIdx, to: curIdx - 1);
                          setState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: c.borderStrong),
                          ),
                          child: Icon(
                            Icons.arrow_upward_rounded,
                            size: 13,
                            color: c.inkSecondary,
                          ),
                        ),
                      ),
                    if (canPrev && canNext) const SizedBox(width: 4),
                    if (canNext)
                      OxPressScale(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _store.moveTo(from: curIdx, to: curIdx + 1);
                          setState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: c.borderStrong),
                          ),
                          child: Icon(
                            Icons.arrow_downward_rounded,
                            size: 13,
                            color: c.inkSecondary,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Positioned(
            bottom: -9,
            right: 10,
            child: OxPressScale(
              onTap: () {
                _store.updateApp(app.copyWith(span: app.span >= 2 ? 1 : 2));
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
                    fontSize: t.typography.sp(10.5, max: 14.5),
                    color: c.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCalendarBody(OxThemeTokens t, OxHomeApp app) {
    final c = t.colors;
    final today = _todayNoon;
    final motion = OxMotionScope.of(context);
    const calendarModules = {
      OxLifeModule.todos,
      OxLifeModule.thisWeek,
      OxLifeModule.anniversary,
    };
    final plans = <DateTime, List<OxLifeEntry>>{};
    DateTime dayKey(DateTime date) => DateTime(date.year, date.month, date.day);
    for (final entry in _lifeStore.entries) {
      final date = entry.eventDate;
      if (date != null && calendarModules.contains(entry.module)) {
        (plans[dayKey(date)] ??= []).add(entry);
      }
    }
    final selectedPlans = plans[dayKey(_selectedDate)] ?? const <OxLifeEntry>[];
    final midWeek = _visibleDay(3);
    final displayYear = _calendarExpanded ? _focusedMonth.year : midWeek.year;
    final displayMonth = _calendarExpanded ? _focusedMonth.month : midWeek.month;
    final headerMonth = '$displayYear年$displayMonth月';
    final isViewingToday = _sameDay(_selectedDate, today) &&
        (_calendarExpanded
            ? (_focusedMonth.year == today.year &&
                _focusedMonth.month == today.month)
            : _weekOffset == 0);

    List<DateTime> buildMonthCells(int year, int month) {
      final firstOfMonth = DateTime(year, month, 1, 12);
      final leading = firstOfMonth.weekday - 1;
      final daysInMonth = DateTime(year, month + 1, 0).day;
      final totalCells = ((leading + daysInMonth + 6) ~/ 7) * 7;
      return List<DateTime>.generate(
        totalCells,
        (i) => DateTime(year, month, 1 - leading + i, 12),
      );
    }

    Widget dayCell(DateTime day, {bool dim = false}) {
      final selected = _sameDay(day, _selectedDate);
      final isToday = _sameDay(day, today);
      final count = plans[dayKey(day)]?.length ?? 0;
      final number = Text(
        '${day.day}',
        style: t.typography.resolvedBodyReading.copyWith(
          fontSize: t.typography.sp(13, max: 17.9),
          height: 1.1,
          fontWeight: (selected || isToday)
              ? FontWeight.w600
              : FontWeight.w400,
          color: selected
              ? c.accentOn
              : (isToday
                  ? c.brandPrimary
                  : (dim
                      ? c.contentSecondary.withValues(alpha: 0.42)
                      : c.inkPrimary)),
        ),
      );
      return Expanded(
        child: Center(
          child: Semantics(
            button: true,
            selected: selected,
            label: '${day.month}月${day.day}日',
            value: count > 0 ? '$count 项安排' : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _store.isEditing
                  ? null
                  : () => setState(() {
                        _selectedDate = day;
                        _focusedMonth = DateTime(day.year, day.month, 1);
                        final baseMonday = today.subtract(
                          Duration(days: today.weekday - 1),
                        );
                        final dayMonday = day.subtract(
                          Duration(days: day.weekday - 1),
                        );
                        _weekOffset =
                            dayMonday.difference(baseMonday).inDays ~/ 7;
                      }),
              child: AnimatedContainer(
                duration: motion.scale(OxMotionSpec.enterDuration),
                curve: OxMotionSpec.enterCurve,
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? c.accent : null,
                  border: !selected && isToday
                      ? Border.all(color: c.brandPrimary, width: 1.4)
                      : null,
                ),
                alignment: Alignment.center,
                child: count == 0
                    ? number
                    : Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          Center(child: number),
                          Positioned(
                            bottom: 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: selected ? c.accentOn : c.brandPrimary,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(dimension: 3),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Semantics(
              button: true,
              label: _calendarExpanded ? '上一月' : '上一周',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() {
                  if (_calendarExpanded) {
                    _focusedMonth = DateTime(
                      _focusedMonth.year,
                      _focusedMonth.month - 1,
                      1,
                    );
                  } else {
                    _weekOffset -= 1;
                    final m = _visibleDay(3);
                    _focusedMonth = DateTime(m.year, m.month, 1);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: 20,
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _store.isEditing
                    ? null
                    : () => setState(() {
                          _calendarExpanded = !_calendarExpanded;
                          _focusedMonth = DateTime(
                            _selectedDate.year,
                            _selectedDate.month,
                            1,
                          );
                        }),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      headerMonth,
                      style: t.typography.resolvedBodyReading.copyWith(
                        fontSize: t.typography.sp(13.5, max: 18.6),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 3),
                    AnimatedRotation(
                      turns: _calendarExpanded ? 0.5 : 0.0,
                      duration: motion.scale(OxMotionSpec.inPageMoveDuration),
                      curve: OxMotionSpec.inPageMoveCurve,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 17,
                        color: c.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!isViewingToday)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Semantics(
                  button: true,
                  label: '回到今天',
                  child: OxPressScale(
                    onTap: _jumpToToday,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.brandPrimary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: c.brandPrimary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        '今天',
                        style: t.typography.label.copyWith(
                          fontSize: t.typography.sp(11.0, max: 14.5),
                          fontWeight: FontWeight.w600,
                          color: c.accentInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Semantics(
              button: true,
              label: _calendarExpanded ? '收起周历' : '展开月历',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() {
                  _calendarExpanded = !_calendarExpanded;
                  _focusedMonth = DateTime(
                    _selectedDate.year,
                    _selectedDate.month,
                    1,
                  );
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    _calendarExpanded ? '周历' : '月历',
                    style: t.typography.label.copyWith(
                      fontSize: t.typography.sp(11.0, max: 14.5),
                      color: c.contentSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              button: true,
              label: _calendarExpanded ? '下一月' : '下一周',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() {
                  if (_calendarExpanded) {
                    _focusedMonth = DateTime(
                      _focusedMonth.year,
                      _focusedMonth.month + 1,
                      1,
                    );
                  } else {
                    _weekOffset += 1;
                    final m = _visibleDay(3);
                    _focusedMonth = DateTime(m.year, m.month, 1);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.all(5),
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
                    fontSize: t.typography.sp(12.0, max: 16.6),
                    fontWeight: FontWeight.w500,
                    color: c.contentSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        OxAnimatedSize(
          duration: motion.scale(OxMotionSpec.inPageMoveDuration),
          curve: OxMotionSpec.inPageMoveCurve,
          alignment: Alignment.topCenter,
          child: _calendarExpanded
              ? Builder(
                  builder: (_) {
                    final cells = buildMonthCells(
                      _focusedMonth.year,
                      _focusedMonth.month,
                    );
                    final rowCount = cells.length ~/ 7;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var r = 0; r < rowCount; r++) ...[
                          if (r > 0) const SizedBox(height: 4),
                          Row(
                            children: List<Widget>.generate(7, (col) {
                              final day = cells[r * 7 + col];
                              return dayCell(
                                day,
                                dim: day.month != _focusedMonth.month,
                              );
                            }),
                          ),
                        ],
                      ],
                    );
                  },
                )
              : Row(
                  children: List<Widget>.generate(7, (idx) {
                    return dayCell(_visibleDay(idx));
                  }),
                ),
        ),
        if (selectedPlans.isNotEmpty)
          OxButton(
            label: '${selectedPlans.length} 项安排',
            size: OxButtonSize.compact,
            tone: OxButtonTone.ghost,
            onPressed: _store.isEditing ? null : () => OxSheet.show<void>(
              context,
              title: '${_selectedDate.month}月${_selectedDate.day}日的安排',
              bodyHandlesScroll: true,
              child: ListView.builder(
                itemCount: selectedPlans.length,
                itemBuilder: (context, index) {
                  final entry = selectedPlans[index];
                  return OxListTile(
                    title: entry.title,
                    subtitle: [entry.timestampLabel, if (entry.done) '已完成'].join(' · '),
                  );
                },
              ),
            ),
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  DateTime? _parseTargetDate(OxHomeApp app) {
    final raw = app.mood.trim();
    if (raw.isEmpty) return null;
    final parts = raw.split('|');
    final iso = parts.first.trim();
    return DateTime.tryParse(iso);
  }

  bool _isAnniversaryMode(OxHomeApp app) =>
      app.mood.trim().endsWith('|anniversary');

  Widget _buildCountdownBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final today = _todayNoon;
    final targetDate = _parseTargetDate(app);
    final isAnniversary = _isAnniversaryMode(app);

    int? computedDays;
    String statusLine;
    if (targetDate != null) {
      final targetNoon = DateTime(
        targetDate.year,
        targetDate.month,
        targetDate.day,
        12,
      );
      final diff = targetNoon.difference(today).inDays;
      final dateStr =
          '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';
      if (isAnniversary) {
        final elapsed = -diff;
        computedDays = elapsed.abs();
        statusLine = elapsed >= 0 ? '已过 · 始于 $dateStr' : '距离 $dateStr';
      } else {
        computedDays = diff.abs();
        if (diff == 0) {
          statusLine = '就是今天 · $dateStr';
        } else if (diff > 0) {
          statusLine = '目标 $dateStr';
        } else {
          statusLine = '已过 $dateStr';
        }
      }
    } else if (app.targetDays > 0) {
      computedDays = app.targetDays;
      statusLine = '点按设置具体目标日期';
    } else {
      computedDays = null;
      statusLine = '点按添加倒数日或纪念日';
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _store.isEditing ? null : () => _editCountdownSheet(context, app),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 26,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    app.title.isEmpty
                        ? (isAnniversary ? '纪念日' : '倒数日')
                        : app.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label.copyWith(
                      fontSize: t.typography.sp(12.5, max: 17.2),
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
                      computedDays != null ? '$computedDays' : '—',
                      style: t.typography.display.copyWith(
                        fontSize: t.typography.sp(24, max: 30.0),
                        height: 1.0,
                        fontWeight: FontWeight.w600,
                        color: c.brandPrimary,
                      ),
                    ),
                    if (computedDays != null) ...[
                      const SizedBox(width: 2),
                      Text(
                        '天',
                        style: t.typography.label.copyWith(
                          fontSize: t.typography.sp(11.5, max: 15.9),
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
            statusLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(12.5, max: 17.2),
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
                      fontSize: t.typography.sp(12.5, max: 17.2),
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
                Text(
                  todos.isEmpty ? '0' : '$doneCount/${todos.length}',
                  style: t.typography.resolvedTimestamp.copyWith(
                    fontSize: t.typography.sp(12.0, max: 16.6),
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
                if (!_store.isEditing) ...[
                  const SizedBox(width: 2),
                  Semantics(
                    button: true,
                    label: '新增待办',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _addTodoPrompt(context),
                      child: SizedBox(
                        width: 36,
                        height: 26,
                        child: Center(
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: dark
                                  ? const Color(0x30FFFFFF)
                                  : c.contentPrimary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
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
                fontSize: t.typography.sp(13.0, max: 17.9),
                color: hintFg,
              ),
            ),
          )
        else
                  for (final item in todos.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _store.isEditing
                                  ? null
                                  : () {
                                      _lifeStore.toggleDone(item.id);
                                      _persistAndRefresh();
                                    },
                              onLongPress: _store.isEditing
                                  ? null
                                  : () => _manageTodoSheet(context),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AnimatedContainer(
                                    duration: OxMotionScope.of(context)
                                        .scale(OxMotionSpec.enterDuration),
                                    curve: OxMotionSpec.enterCurve,
                                    width: 16,
                                    height: 16,
                                    margin: const EdgeInsets.only(top: 2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: item.done ? c.brandPrimary : dotBg,
                                    ),
                                    alignment: Alignment.center,
                                    child: AnimatedScale(
                                      scale: item.done ? 1.0 : 0.0,
                                      duration: OxMotionScope.of(context)
                                          .scale(OxMotionSpec.enterDuration),
                                      curve: Curves.easeOutBack,
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 11,
                                        color: c.accentOn,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.resolvedBodyReading
                                          .copyWith(
                                        fontSize: t.typography.sp(13.2, max: 18.2),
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
                          if (!_store.isEditing)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                _lifeStore.remove(item.id);
                                _persistAndRefresh();
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(left: 4, top: 2),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: muted.withValues(alpha: 0.65),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (todos.length > 5 && !_store.isEditing)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _manageTodoSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '管理全部 ${todos.length} 条待办 →',
                          style: t.typography.label.copyWith(
                            fontSize: t.typography.sp(11.5, max: 15.0),
                            color: muted,
                          ),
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
                        fontSize: t.typography.sp(12, max: 16.6),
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
                          fontSize: t.typography.sp(11.5, max: 15.9),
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
                fontSize: t.typography.sp(14, max: 19.3),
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

  void _petInteraction(BuildContext context, OxPetEvent event) {
    _triggerPetBounce(context, event.appId);
    final send = widget.chat?.sendDesktopPetEvent(event);
    _persistAndRefresh();
    if (send != null) {
      unawaited(send.then((_) {
        if (mounted) setState(() {});
      }));
    }
  }

  Widget _buildCustomPetBody(
    BuildContext context,
    OxThemeTokens t,
    OxHomeApp app,
  ) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final bouncing = _bouncingPetId == app.id;
    final latest = _store.eventsFor(app.id).firstOrNull;
    final count = app.petInteractionCount ?? 0;
    final session = widget.chat?.desktopPetSession(app.id, app.linkedAgentId);
    final rawContent = app.content.trim();
    final isSvg = rawContent.contains('<svg');
    final isImage = rawContent.startsWith('image:') &&
        rawContent.length > 6 &&
        File(rawContent.substring(6)).existsSync();
    final hasArtwork = isSvg || isImage;

    Widget stageChild;
    if (isImage) {
      stageChild = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(rawContent.substring(6)),
          height: 84,
          fit: BoxFit.contain,
        ),
      );
    } else if (isSvg) {
      stageChild = SizedBox(
        width: 112,
        height: 80,
        child: OxInlineSvgView(
          svg: rawContent,
          fallbackColor: c.contentPrimary,
        ),
      );
    } else {
      stageChild = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.brush_outlined,
            size: 20,
            color: c.contentSecondary,
          ),
          const SizedBox(height: 5),
          Text(
            '空白桌宠画布 · 点此选图、粘贴 SVG 或让 AI 绘制',
            textAlign: TextAlign.center,
            style: t.typography.bodyMuted.copyWith(
              fontSize: t.typography.sp(11.8, max: 16.3),
              color: c.contentSecondary,
            ),
          ),
        ],
      );
    }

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
                  app.title.isEmpty || app.title == '奶牛猫桌宠'
                      ? '自定义桌宠'
                      : app.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.cardTitle.copyWith(fontSize: t.typography.sp(14, max: 19.3)),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _store.isEditing
                    ? null
                    : () => _configurePetSheet(context, app),
                child: const OxBadge(
                  label: '自定义',
                  tone: OxBadgeTone.neutral,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Builder(
          builder: (stageContext) {
            const stageH = 92.0;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: _store.isEditing
                  ? null
                  : (d) {
                      if (!hasArtwork) {
                        _configurePetSheet(context, app);
                        return;
                      }
                      final box = stageContext.findRenderObject() as RenderBox?;
                      if (box == null || !box.hasSize) return;
                      final part = _hitTestPetPart(d.localPosition, box.size.width, stageH);
                      final event = _store.recordPetEvent(
                        appId: app.id, type: OxPetEventType.tap, part: part,
                      );
                      _petInteraction(context, event);
                    },
              onPanStart: _store.isEditing || !hasArtwork
                  ? null
                  : (d) => _petDragStarts[app.id] = d.globalPosition,
              onPanCancel: () => _petDragStarts.remove(app.id),
              onPanEnd: _store.isEditing || !hasArtwork
                  ? null
                  : (d) {
                      final start = _petDragStarts.remove(app.id);
                      if (start == null) return;
                      final end = d.globalPosition;
                      if ((end - start).distance <= 8) return;
                      final event = _store.recordPetEvent(
                        appId: app.id,
                        type: OxPetEventType.dragEnd,
                        part: OxPetPart.body,
                        fromX: start.dx.round(),
                        fromY: start.dy.round(),
                        toX: end.dx.round(),
                        toY: end.dy.round(),
                      );
                      _petInteraction(context, event);
                    },
              child: Container(
                width: double.infinity,
                height: stageH,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle.withValues(alpha: isDark ? 0.72 : 0.85),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.borderSubtle,
                    width: 0.9,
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
                  child: RepaintBoundary(child: stageChild),
                ),
              ),
            );
          },
        ),
        if (hasArtwork && (latest != null || app.mood.isNotEmpty || session != null)) ...[
          const SizedBox(height: 6),
          if (app.mood.isNotEmpty && app.mood != latest?.action)
            Text(app.mood, style: t.typography.label.copyWith(color: c.inkSecondary)),
          if (latest != null)
            Text(
              [
                latest.action, latest.deliveryStatus.label,
                if (latest.deliveryNote.isNotEmpty) latest.deliveryNote,
              ].join(' · '),
              style: t.typography.label.copyWith(color: c.inkSecondary),
            ),
          if (!_store.isEditing && (count > 0 || session != null))
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (count > 0)
                  Text('${app.petCountPartial ? '至少 ' : ''}$count 次互动', style: t.typography.mono.copyWith(color: c.inkMuted)),
                if (session != null && widget.onOpenChat != null)
                  OxButton(
                    label: '查看回复',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.ghost,
                    onPressed: () {
                      widget.chat?.switchSession(session.id);
                      widget.onOpenChat?.call();
                    },
                  ),
              ],
            ),
        ],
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
                  style: t.typography.cardTitle.copyWith(fontSize: t.typography.sp(13.5, max: 18.6)),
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
              fontSize: t.typography.sp(25, max: 31.2),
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
              fontSize: t.typography.sp(11.8, max: 16.3),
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
              fontSize: t.typography.sp(14.0, max: 19.3),
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: c.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '本机城市与天气备注',
            style: t.typography.label.copyWith(
              fontSize: t.typography.sp(11.0, max: 15.2),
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
                        fontSize: t.typography.sp(10.0, max: 13.8),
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
          style: t.typography.cardTitle.copyWith(fontSize: t.typography.sp(14.2, max: 19.6)),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.typography.bodyMuted.copyWith(
            fontSize: t.typography.sp(12.0, max: 16.6),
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
    final today = _todayNoon;
    final parsed = _parseTargetDate(app);
    var isAnniversary = _isAnniversaryMode(app);
    var pickedDate = parsed ??
        today.add(
          Duration(
            days: isAnniversary
                ? -(app.targetDays > 0 ? app.targetDays : 30)
                : (app.targetDays > 0 ? app.targetDays : 7),
          ),
        );

    String fmtDate(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    await OxSheet.show<void>(
      context,
      title: '编辑倒数日 / 纪念日',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(
            text: app.title.isEmpty
                ? (isAnniversary ? '纪念日' : '倒数日')
                : app.title,
          ),
        ],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final c = t.colors;
              final sp = t.spacing;
              final diffDays = DateTime(
                pickedDate.year,
                pickedDate.month,
                pickedDate.day,
                12,
              ).difference(today).inDays;
              final previewText = isAnniversary
                  ? '已过 ${(-diffDays).abs()} 天（${fmtDate(pickedDate)}）'
                  : (diffDays == 0
                      ? '就是今天（${fmtDate(pickedDate)}）'
                      : (diffDays > 0
                          ? '还有 $diffDays 天（${fmtDate(pickedDate)}）'
                          : '已过 ${diffDays.abs()} 天（${fmtDate(pickedDate)}）'));

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OxSegmentedControl<bool>(
                    items: const [
                      OxSegmentItem(value: false, label: '倒数日'),
                      OxSegmentItem(value: true, label: '纪念日'),
                    ],
                    selectedValue: isAnniversary,
                    onChanged: (v) => setSheetState(() => isAnniversary = v),
                  ),
                  SizedBox(height: sp.sm),
                  OxTextField(
                    controller: titleCtrl,
                    label: '事项名称',
                    hint: isAnniversary ? '例如：相识纪念日' : '例如：项目发布日',
                  ),
                  SizedBox(height: sp.sm),
                  OxCard(
                    onTap: () async {
                      final chosen = await showDatePicker(
                        context: ctx,
                        initialDate: pickedDate,
                        firstDate: DateTime(1970, 1, 1),
                        lastDate: DateTime(2100, 12, 31),
                      );
                      if (chosen != null) {
                        setSheetState(() {
                          pickedDate = DateTime(
                            chosen.year,
                            chosen.month,
                            chosen.day,
                            12,
                          );
                        });
                      }
                    },
                    padding: EdgeInsets.symmetric(
                      horizontal: sp.md,
                      vertical: sp.sm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: c.brandPrimary,
                        ),
                        SizedBox(width: sp.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('目标日期', style: t.typography.label),
                              const SizedBox(height: 2),
                              Text(previewText, style: t.typography.body),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: c.contentSecondary,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: isAnniversary
                        ? [
                            for (final d in const [7, 30, 100, 365])
                              OxButton(
                                label: '$d 天前',
                                tone: OxButtonTone.secondary,
                                size: OxButtonSize.compact,
                                onPressed: () => setSheetState(
                                  () => pickedDate =
                                      today.subtract(Duration(days: d)),
                                ),
                              ),
                          ]
                        : [
                            for (final d in const [3, 7, 30, 100])
                              OxButton(
                                label: '+$d 天',
                                tone: OxButtonTone.secondary,
                                size: OxButtonSize.compact,
                                onPressed: () => setSheetState(
                                  () =>
                                      pickedDate = today.add(Duration(days: d)),
                                ),
                              ),
                          ],
                  ),
                  SizedBox(height: sp.md),
                  OxButton(
                    label: '保存',
                    expanded: true,
                    onPressed: () {
                      final days = DateTime(
                        pickedDate.year,
                        pickedDate.month,
                        pickedDate.day,
                        12,
                      ).difference(today).inDays.abs();
                      final mode = isAnniversary ? 'anniversary' : 'countdown';
                      _store.updateApp(
                        app.copyWith(
                          title: titleCtrl.text.trim().isEmpty
                              ? (isAnniversary ? '纪念日' : '倒数日')
                              : titleCtrl.text.trim(),
                          targetDays: days,
                          mood: '${fmtDate(pickedDate)}|$mode',
                        ),
                      );
                      _persistAndRefresh();
                      Navigator.of(sheetCtx).pop();
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _manageTodoSheet(BuildContext context) async {
    await OxSheet.show<void>(
      context,
      title: '管理待办清单',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final c = t.colors;
          final sp = t.spacing;
          final todos = _lifeStore.ofModule(OxLifeModule.todos);
          final doneCount = todos.where((e) => e.done).length;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '共 ${todos.length} 项 · 已完成 $doneCount 项',
                      style: t.typography.bodyMuted,
                    ),
                  ),
                  if (doneCount > 0)
                    OxButton(
                      label: '清理已完成',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        _lifeStore.removeAll(
                          todos.where((e) => e.done).map((e) => e.id),
                        );
                        _persistAndRefresh();
                        setSheetState(() {});
                      },
                    ),
                  OxButton(
                    label: '+ 新增',
                    tone: OxButtonTone.primary,
                    size: OxButtonSize.compact,
                    onPressed: () async {
                      await _addTodoPrompt(ctx);
                      if (ctx.mounted) setSheetState(() {});
                    },
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              if (todos.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: sp.md),
                  child: Text(
                    '暂无待办事项',
                    textAlign: TextAlign.center,
                    style: t.typography.bodyMuted,
                  ),
                )
              else
                for (final item in todos)
                  OxListTile(
                    title: item.title,
                    leading: Icon(
                      item.done
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: item.done ? c.brandPrimary : c.contentSecondary,
                    ),
                    trailing: OxIconButton(
                      icon: Icons.delete_outline_rounded,
                      semanticLabel: '删除 ${item.title}',
                      onPressed: () {
                        _lifeStore.remove(item.id);
                        _persistAndRefresh();
                        setSheetState(() {});
                      },
                    ),
                    onTap: () {
                      _lifeStore.toggleDone(item.id);
                      _persistAndRefresh();
                      setSheetState(() {});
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
          TextEditingController(
            text: app.title.isEmpty ? '便笺' : app.title,
          ),
          TextEditingController(text: app.content),
        ],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final ctrl = ctrls[1];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                controller: titleCtrl,
                label: '标题',
                hint: '便笺标题',
              ),
              const SizedBox(height: 10),
              OxTextField(
                controller: ctrl,
                label: '便笺正文',
                hint: '输入灵感、记录或备忘内容…',
                maxLines: 6,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  OxButton(
                    label: '复制',
                    tone: OxButtonTone.secondary,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: ctrl.text));
                      OxToast.show(sheetCtx, '已复制便笺正文');
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OxButton(
                      label: '保存便笺',
                      expanded: true,
                      onPressed: () {
                        _store.updateApp(
                          app.copyWith(
                            title: titleCtrl.text.trim().isEmpty
                                ? '便笺'
                                : titleCtrl.text.trim(),
                            content: ctrl.text.trim(),
                          ),
                        );
                        _persistAndRefresh();
                        Navigator.of(sheetCtx).pop();
                      },
                    ),
                  ),
                ],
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
    var selectedAgent = app.linkedAgentId;
    OxHomeApp? current() => _store.apps.where((a) => a.id == app.id).firstOrNull;
    var deliver = app.deliverToAgent;

    await OxSheet.show<void>(
      context,
      title: '自定义桌宠',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(
            text: app.content.startsWith('image:') ? '' : app.content,
          ),
        ],
        builder: (_, ctrls) {
          final svgCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final agents = widget.providers.agents;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OxButton(
                          label: '从相册选图',
                          icon: Icons.image_outlined,
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          expanded: true,
                          onPressed: () async {
                            final pick = await OxFilePickerService(
                              useDesktopPicker: false,
                            ).pickImages(allowMultiple: false);
                            if (!mounted || !ctx.mounted) return;
                            final live = current();
                            if (live != null && pick.outcome == OxPickOutcome.selected &&
                                pick.files.isNotEmpty) {
                              _store.updateApp(
                                live.copyWith(
                                  content: 'image:${pick.files.first.path}',
                                ),
                              );
                              _persistAndRefresh();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OxButton(
                        label: '清空画布',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          svgCtrl.clear();
                          final live = current();
                          if (live != null) _store.updateApp(live.copyWith(content: ''));
                          _persistAndRefresh();
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('精选矢量模板（一键填入）', style: t.typography.label),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OxButton(
                        label: '小橘猫',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => setSheetState(() {
                          svgCtrl.text =
                              '<svg viewBox="0 0 120 120" xmlns="http://www.w3.org/2000/svg">'
                              '<circle cx="60" cy="66" r="36" fill="#E89A5B"/>'
                              '<polygon points="30,44 26,18 50,34" fill="#E89A5B"/>'
                              '<polygon points="90,44 94,18 70,34" fill="#E89A5B"/>'
                              '<circle cx="47" cy="62" r="4.5" fill="#2A1F1A"/>'
                              '<circle cx="73" cy="62" r="4.5" fill="#2A1F1A"/>'
                              '<polygon points="60,68 55,74 65,74" fill="#B84B35"/>'
                              '<path d="M51 78 Q60 85 69 78" stroke="#2A1F1A" stroke-width="2.6" fill="none" stroke-linecap="round"/>'
                              '</svg>';
                        }),
                      ),
                      OxButton(
                        label: '星月灵',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => setSheetState(() {
                          svgCtrl.text =
                              '<svg viewBox="0 0 120 120" xmlns="http://www.w3.org/2000/svg">'
                              '<circle cx="60" cy="60" r="40" fill="#2F4A78"/>'
                              '<path d="M72 32 A28 28 0 1 0 72 88 A21 21 0 1 1 72 32 Z" fill="#F6D365"/>'
                              '<circle cx="82" cy="44" r="3.5" fill="#FFF8DC"/>'
                              '<circle cx="76" cy="66" r="2.2" fill="#FFF8DC"/>'
                              '</svg>';
                        }),
                      ),
                      OxButton(
                        label: '青松徽章',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => setSheetState(() {
                          svgCtrl.text =
                              '<svg viewBox="0 0 120 120" xmlns="http://www.w3.org/2000/svg">'
                              '<rect x="18" y="18" width="84" height="84" rx="24" fill="#2F6F6D"/>'
                              '<polygon points="60,30 36,78 84,78" fill="#E6F4F1"/>'
                              '<rect x="56" y="78" width="8" height="14" rx="3" fill="#C79F6D"/>'
                              '</svg>';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OxTextField(
                    label: 'SVG 矢量源码（也可在对话中让 AI 为你绘制）',
                    hint: '<svg viewBox="0 0 100 100">...</svg>',
                    controller: svgCtrl,
                    maxLines: 4,
                    mono: true,
                  ),
                  const SizedBox(height: 12),
                  Text('互动绑定 Agent', style: t.typography.label),
                  const SizedBox(height: 6),
                  OxChoiceChipGroup<String>(
                    scrollable: false,
                    compact: true,
                    items: [
                      const OxSegmentItem(value: '', label: '不绑定'),
                      for (final ag in agents)
                        OxSegmentItem(value: ag.id, label: ag.name),
                    ],
                    selectedValue: selectedAgent,
                    onChanged: (next) =>
                        setSheetState(() => selectedAgent = next),
                  ),
                  const SizedBox(height: 8),
                  OxListTile(
                    title: '将互动事件同步给 Agent',
                    subtitle: '新手势会发给所选 API 服务商，回复保存在桌宠的互动会话中。',
                    showDivider: false,
                    trailing: OxSwitch(
                      value: deliver,
                      semanticLabel: '传递桌宠交互事件',
                      onChanged: (v) => setSheetState(() => deliver = v),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OxButton(
                    label: '保存',
                    expanded: true,
                    onPressed: () {
                      final svgText = svgCtrl.text.trim();
                      final live = current();
                      if (live != null && svgText.isNotEmpty && svgText != app.content) {
                        _store.updateApp(live.copyWith(content: svgText));
                      }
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
          );
        },
      ),
    );
  }
}

class _DeskActionPill extends StatelessWidget {
  const _DeskActionPill({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.active,
    required this.onTap,
    this.circular = false,
    this.ghost = false,
    this.rotated = false,
  });

  final String label;
  final String semanticLabel;
  final bool active;
  final bool circular;
  final bool ghost;
  final bool rotated;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);

    final bg = ghost
        ? const Color(0x00000000)
        : (active ? c.brandPrimary : c.surfaceElevated);
    final fg = ghost
        ? c.contentPrimary
        : (active ? c.accentOn : c.contentPrimary);
    final isPlus = circular && label.trim() == '+';

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: semanticLabel,
      child: OxPressScale(
        onTap: onTap,
        child: AnimatedContainer(
          duration: motion.scale(OxMotionSpec.enterDuration),
          curve: OxMotionSpec.enterCurve,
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
                AnimatedRotation(
                  turns: rotated ? 0.125 : 0.0,
                  duration: motion.scale(OxMotionSpec.enterDuration),
                  curve: OxMotionSpec.enterCurve,
                  child: Icon(Icons.add_rounded, size: 20, color: fg),
                )
              else
                Text(
                  label,
                  style: t.typography.body.copyWith(
                    fontSize: t.typography.sp(13.5, max: 18.6),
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

/// 阴影在卡片轮廓外绘制，半透明的内部保留底层真实颜色。
class _LiftShadow extends CustomPainter {
  const _LiftShadow(this.shadow);
  final BoxShadow shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18));
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(card.outerRect.inflate(shadow.blurSigma * 4 + shadow.offset.distance))
      ..addRRect(card));
    canvas.drawRRect(card.shift(shadow.offset), shadow.toPaint());
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiftShadow old) => shadow != old.shadow;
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
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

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
          child: Row(
            mainAxisSize: MainAxisSize.min,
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
                    fontSize: t.typography.sp(12.5, max: 17.2),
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
