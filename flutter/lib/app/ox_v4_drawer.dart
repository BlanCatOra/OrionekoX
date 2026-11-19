import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

/// v4 主导航分区，对应左侧窄竖栏的五个入口。
enum OxV4NavDestination { chat, terminal, apps, devices, settings }

/// v4 左侧滑出式双栏磨砂抽屉：左侧 65dp 窄竖栏 + 右侧近期对话/终端列表与底部搜索/新建。
class OxV4DrawerPanel extends StatefulWidget {
  const OxV4DrawerPanel({
    super.key,
    required this.activeDestination,
    required this.chatRuntime,
    required this.terminalController,
    required this.onSelectDestination,
    required this.onSelectChatSession,
    required this.onCreateNewChat,
    required this.onSelectTerminalSession,
    required this.onCreateNewTerminal,
    required this.onClose,
    this.isAnimating = false,
  });

  final OxV4NavDestination activeDestination;
  final OxChatRuntimeController chatRuntime;
  final OxTerminalController terminalController;
  final ValueChanged<OxV4NavDestination> onSelectDestination;
  final ValueChanged<String> onSelectChatSession;
  final VoidCallback onCreateNewChat;
  final ValueChanged<int> onSelectTerminalSession;
  final VoidCallback onCreateNewTerminal;
  final VoidCallback onClose;
  final bool isAnimating;

  @override
  State<OxV4DrawerPanel> createState() => _OxV4DrawerPanelState();
}

class _OxV4DrawerPanelState extends State<OxV4DrawerPanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  OxV4NavDestination? _hoveredDestination;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final media = MediaQuery.of(context);
    final drawerWidth = math.min(media.size.width * 0.80, 336.0);
    final isPaper = t.id == 'paper_ink';

    final useLiveBlur =
        oxGlassEnabled && t.glass.blurSigma > 0 && !widget.isAnimating;
    final drawerBg = isPaper
        ? (useLiveBlur ? const Color(0xF0FCF8EF) : const Color(0xFAFCF8EF))
        : (useLiveBlur ? c.glassTint : c.surfaceElevated);
    final drawerBorder = isPaper ? const Color(0xFFF8F0E1) : c.glassBorder;

    final panel = Container(
      width: drawerWidth,
      height: double.infinity,
      decoration: BoxDecoration(
        color: drawerBg,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(23)),
        border: Border(
          top: BorderSide(color: drawerBorder),
          right: BorderSide(color: drawerBorder),
          bottom: BorderSide(color: drawerBorder),
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(23)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildNarrowRail(context, t),
            Expanded(child: _buildSessionColumn(context, t)),
          ],
        ),
      ),
    );

    final Widget blurredOrPlain = !useLiveBlur
        ? panel
        : ClipRRect(
            borderRadius:
                const BorderRadius.horizontal(right: Radius.circular(23)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: panel,
            ),
          );

    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(23)),
        boxShadow: [
          BoxShadow(
            color: Color(0x2618130E),
            blurRadius: 44,
            offset: Offset(16, 0),
          ),
        ],
      ),
      child: blurredOrPlain,
    );
  }

  Widget _buildNarrowRail(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final media = MediaQuery.of(context);
    final topPad = media.padding.top + 14.0;
    final bottomPad = media.padding.bottom + 14.0;

    final railBg = isPaper ? const Color(0xFFF0E8DA) : c.surfaceSubtle;
    final dividerColor =
        isPaper ? const Color(0xFFD5C9B8) : c.borderStrong.withValues(alpha: 0.45);
    final activePillDest = _hoveredDestination ?? widget.activeDestination;

    return Container(
      width: 65,
      decoration: BoxDecoration(
        color: railBg,
        border: Border(right: BorderSide(color: c.border)),
      ),
      padding: EdgeInsets.fromLTRB(6, topPad, 6, bottomPad),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            reverse: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _RailItemsStack(
                  activeDestination: widget.activeDestination,
                  pillDestination: activePillDest,
                  dividerColor: dividerColor,
                  onHover: (d) => setState(() => _hoveredDestination = d),
                  onTap: widget.onSelectDestination,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSessionColumn(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final media = MediaQuery.of(context);
    final topPad = media.padding.top + 18.0;
    final bottomPad =
        math.max(media.padding.bottom, media.viewInsets.bottom) + 12.0;

    final q = _query.trim().toLowerCase();
    final filteredChats = widget.chatRuntime.sessions.where((s) {
      if (q.isEmpty) return true;
      if (s.title.toLowerCase().contains(q)) return true;
      return widget.chatRuntime
          .messagesOf(s.id)
          .any((m) => m.text.toLowerCase().contains(q));
    }).toList();

    final allTtys = widget.terminalController.sessions;
    final filteredTtys = <({int index, OxPtySessionEntry entry})>[];
    for (var i = 0; i < allTtys.length; i++) {
      final entry = allTtys[i];
      if (q.isEmpty ||
          entry.name.toLowerCase().contains(q) ||
          entry.shell.toLowerCase().contains(q) ||
          entry.cwd.toLowerCase().contains(q)) {
        filteredTtys.add((index: i, entry: entry));
      }
    }

    final terminalFirst =
        widget.activeDestination == OxV4NavDestination.terminal;

    final chatGroup = _buildChatGroup(t, filteredChats);
    final ttyGroup = _buildTerminalGroup(t, filteredTtys);

    return Padding(
      padding: EdgeInsets.fromLTRB(13, topPad, 13, bottomPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                widget.chatRuntime,
                widget.terminalController,
              ]),
              builder: (context, _) {
                return ListView(
                  padding: EdgeInsets.zero,
                  children: terminalFirst
                      ? [ttyGroup, const SizedBox(height: 16), chatGroup]
                      : [chatGroup, const SizedBox(height: 16), ttyGroup],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isPaper ? const Color(0xFFF2ECE1) : c.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                OxIcon(OxIconGlyph.search, size: 15, color: c.inkMuted),
                const SizedBox(width: 7),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: t.typography.resolvedBodyReading.copyWith(
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索会话…',
                      hintStyle: t.typography.resolvedBodyReading.copyWith(
                        fontSize: 13.5,
                        color: c.inkMuted,
                      ),
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: OxIcon(
                        OxIconGlyph.close,
                        size: 13,
                        color: c.inkMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OxPressScale(
                  onTap: widget.onCreateNewChat,
                  child: Semantics(
                    button: true,
                    label: '新建对话',
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: c.accent,
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                            color: c.accent.withValues(alpha: 0.20),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '+ 新建对话',
                        style: t.typography.resolvedBodyReading.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: c.accentOn,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OxPressScale(
                onTap: widget.onClose,
                child: Semantics(
                  button: true,
                  label: '关闭导航',
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: c.border),
                    ),
                    alignment: Alignment.center,
                    child: OxIcon(
                      OxIconGlyph.close,
                      size: 16,
                      color: c.inkPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChatGroup(OxThemeTokens t, List<OxChatSessionMeta> sessions) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupHeader(t, '近期对话', '${sessions.length}'),
        const SizedBox(height: 4),
        if (sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Text(
              _query.isEmpty ? '暂无对话' : '无匹配对话',
              style: t.typography.bodyMuted.copyWith(
                fontSize: 12.5,
                color: c.inkMuted,
              ),
            ),
          )
        else
          for (var i = 0; i < sessions.length; i++)
            _DrawerSessionItem(
              title: sessions[i].title,
              meta: sessions[i].updatedAt,
              selected: widget.activeDestination == OxV4NavDestination.chat &&
                  sessions[i].id == widget.chatRuntime.activeSessionId,
              showDivider: i < sessions.length - 1,
              selectedBg: isPaper ? const Color(0xFFF0E6D7) : c.accentSoft,
              selectedFg: isPaper ? const Color(0xFF5D2B1B) : c.accent,
              onTap: () => widget.onSelectChatSession(sessions[i].id),
              onLongPress: () => _openChatSessionActions(context, sessions[i]),
            ),
      ],
    );
  }

  Future<void> _openChatSessionActions(
    BuildContext context,
    OxChatSessionMeta session,
  ) async {
    await OxSheet.show<void>(
      context,
      title: session.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxListTile(
            title: '切换到此对话',
            showDivider: widget.chatRuntime.sessions.length > 1,
            showChevron: true,
            onTap: () {
              Navigator.of(context).pop();
              widget.onSelectChatSession(session.id);
            },
          ),
          if (widget.chatRuntime.sessions.length > 1)
            OxListTile(
              title: '删除此对话',
              showDivider: false,
              onTap: () {
                Navigator.of(context).pop();
                widget.chatRuntime.deleteSession(session.id);
                if (mounted) setState(() {});
              },
            ),
        ],
      ),
    );
  }

  Widget _buildTerminalGroup(
    OxThemeTokens t,
    List<({int index, OxPtySessionEntry entry})> ttys,
  ) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final canCreate = widget.terminalController.isPlatformSupported;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _groupHeader(
                t,
                '终端会话',
                ttys.isEmpty ? '' : '${ttys.length}',
              ),
            ),
            if (canCreate)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onCreateNewTerminal,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: OxIcon(OxIconGlyph.add, size: 14, color: c.inkMuted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (ttys.isEmpty)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canCreate ? widget.onCreateNewTerminal : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                _query.isEmpty
                    ? (canCreate ? '暂无终端会话 · 点击新建' : '暂无活动终端会话')
                    : '无匹配终端',
                style: t.typography.bodyMuted.copyWith(
                  fontSize: 12.5,
                  color: c.inkMuted,
                ),
              ),
            ),
          )
        else
          for (var i = 0; i < ttys.length; i++)
            _DrawerSessionItem(
              title: ttys[i].entry.alive
                  ? ttys[i].entry.name
                  : '${ttys[i].entry.name} (已退出)',
              meta: _prettyTtyMeta(ttys[i].entry),
              selected:
                  widget.activeDestination == OxV4NavDestination.terminal &&
                  ttys[i].index == widget.terminalController.activeIndex,
              showDivider: i < ttys.length - 1,
              selectedBg: isPaper ? const Color(0xFFF0E6D7) : c.accentSoft,
              selectedFg: isPaper ? const Color(0xFF5D2B1B) : c.accent,
              onTap: () => widget.onSelectTerminalSession(ttys[i].index),
            ),
      ],
    );
  }

  String _prettyTtyMeta(OxPtySessionEntry entry) {
    final raw = entry.cwd.trim();
    if (raw.isEmpty) return entry.shell;
    final shellShort = entry.shell.split('/').last;
    final filesMarker = RegExp(r'^/data/(?:data|user/\d+)/[^/]+/files(?=/|$)');
    final shortened = raw.replaceFirst(filesMarker, '~');
    return shellShort.isEmpty ? shortened : '$shortened · $shellShort';
  }

  Widget _groupHeader(OxThemeTokens t, String label, String count) {
    final c = t.colors;
    final tsBase = t.typography.timestamp ?? t.typography.mono;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: t.typography.resolvedBodyReading.copyWith(
                fontSize: 12,
                color: c.inkMuted,
                letterSpacing: 0.2,
              ),
            ),
          ),
          Text(
            count,
            style: tsBase.copyWith(
              fontSize: 11,
              color: c.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerSessionItem extends StatelessWidget {
  const _DrawerSessionItem({
    required this.title,
    required this.meta,
    required this.selected,
    required this.showDivider,
    required this.selectedBg,
    required this.selectedFg,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final String meta;
  final bool selected;
  final bool showDivider;
  final Color selectedBg;
  final Color selectedFg;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final tsBase = t.typography.timestamp ?? t.typography.mono;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: OxPressScale(
        pressedScale: 0.985,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: onLongPress,
          child: AnimatedContainer(
            duration: OxMotionScope.of(context)
                .scale(const Duration(milliseconds: 160)),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: selected ? selectedBg : const Color(0x00000000),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.resolvedBodyReading.copyWith(
                          fontSize: 13.5,
                          height: 1.35,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? selectedFg : c.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tsBase.copyWith(
                          fontSize: 11,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showDivider && !selected)
                  Padding(
                    padding: const EdgeInsets.only(left: 10, right: 6),
                    child: SizedBox(
                      height: 0.6,
                      child: ColoredBox(
                        color: c.border.withValues(alpha: 0.52),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItemsStack extends StatefulWidget {
  const _RailItemsStack({
    required this.activeDestination,
    required this.pillDestination,
    required this.dividerColor,
    required this.onHover,
    required this.onTap,
  });

  final OxV4NavDestination activeDestination;
  final OxV4NavDestination pillDestination;
  final Color dividerColor;
  final ValueChanged<OxV4NavDestination?> onHover;
  final ValueChanged<OxV4NavDestination> onTap;

  @override
  State<_RailItemsStack> createState() => _RailItemsStackState();
}

class _RailItemsStackState extends State<_RailItemsStack>
    with SingleTickerProviderStateMixin {
  static const double _itemH = 54.0;
  static const double _gap = 4.0;
  static const double _dividerH = 15.0;

  late final AnimationController _pillCtrl;
  double _fromTop = 0.0;
  double _toTop = 0.0;

  static double _topFor(OxV4NavDestination dest) {
    switch (dest) {
      case OxV4NavDestination.chat:
        return 0.0;
      case OxV4NavDestination.terminal:
        return _itemH + _gap;
      case OxV4NavDestination.apps:
        return (_itemH + _gap) * 2;
      case OxV4NavDestination.devices:
        return (_itemH + _gap) * 2 + _itemH + _dividerH;
      case OxV4NavDestination.settings:
        return (_itemH + _gap) * 2 + _itemH + _dividerH + _itemH + _gap;
    }
  }

  @override
  void initState() {
    super.initState();
    _fromTop = _topFor(widget.pillDestination);
    _toTop = _fromTop;
    _pillCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(_RailItemsStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pillDestination != widget.pillDestination) {
      final motion = OxMotionScope.of(context);
      _fromTop = _currentTop;
      _toTop = _topFor(widget.pillDestination);
      if (!motion.enabled || motion.reduceMotion) {
        _pillCtrl.value = 1.0;
      } else {
        _pillCtrl.duration = motion.scale(const Duration(milliseconds: 280));
        _pillCtrl.forward(from: 0.0);
      }
    }
  }

  double get _currentTop {
    final t = Curves.easeOutBack.transform(_pillCtrl.value.clamp(0.0, 1.0));
    return ui.lerpDouble(_fromTop, _toTop, t) ?? _toTop;
  }

  @override
  void dispose() {
    _pillCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final totalHeight =
        (_itemH + _gap) * 2 + _itemH + _dividerH + _itemH + _gap + _itemH;

    final pillBg = isPaper ? const Color(0xFFFFF8EF) : c.accentSoft;
    final pillBorder = isPaper
        ? const Color(0xFFFFFFFF)
        : c.accent.withValues(alpha: 0.35);

    const items = <({OxV4NavDestination dest, String label, OxIconGlyph icon})>[
      (
        dest: OxV4NavDestination.chat,
        label: '对话',
        icon: OxIconGlyph.navChat,
      ),
      (
        dest: OxV4NavDestination.terminal,
        label: '终端',
        icon: OxIconGlyph.navTerminal,
      ),
      (
        dest: OxV4NavDestination.apps,
        label: '应用',
        icon: OxIconGlyph.navWorkspace,
      ),
      (
        dest: OxV4NavDestination.devices,
        label: '设备',
        icon: OxIconGlyph.navDevices,
      ),
      (
        dest: OxV4NavDestination.settings,
        label: '设置',
        icon: OxIconGlyph.navSettings,
      ),
    ];

    return SizedBox(
      width: 53,
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: _pillCtrl,
            builder: (context, _) {
              final progress = _pillCtrl.value.clamp(0.0, 1.0);
              final travel = (_toTop - _fromTop).abs();
              final stretch =
                  math.sin(progress * math.pi) * math.min(12.0, travel * 0.14);
              final top = _currentTop - stretch * 0.35;
              return Positioned(
                left: 0,
                right: 0,
                top: top,
                height: _itemH + stretch,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: pillBorder),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1653311A),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Positioned(
            left: 10,
            right: 10,
            top: (_itemH + _gap) * 2 + _itemH + (_dividerH / 2),
            height: 1,
            child: ColoredBox(color: widget.dividerColor),
          ),
          for (final item in items)
            Positioned(
              left: 0,
              right: 0,
              top: _topFor(item.dest),
              height: _itemH,
              child: _RailItemButton(
                label: item.label,
                icon: item.icon,
                selected: widget.activeDestination == item.dest,
                onHover: (hovering) =>
                    widget.onHover(hovering ? item.dest : null),
                onTap: () => widget.onTap(item.dest),
              ),
            ),
        ],
      ),
    );
  }
}

class _RailItemButton extends StatelessWidget {
  const _RailItemButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  final String label;
  final OxIconGlyph icon;
  final bool selected;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final activeFg = isPaper ? const Color(0xFF79391F) : c.accent;
    final fg = selected ? activeFg : c.inkSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: ExcludeSemantics(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OxIcon(icon, size: 18, color: fg, filled: false),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.resolvedBodyReading.copyWith(
                      fontSize: 11.5,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: fg,
                      letterSpacing: 0.1,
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
}
