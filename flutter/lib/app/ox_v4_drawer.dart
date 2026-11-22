import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_avatar.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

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
    this.providers,
    this.onSelectAgent,
    this.onManageAgents,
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
  final OxAppProviders? providers;
  final ValueChanged<String>? onSelectAgent;
  final VoidCallback? onManageAgents;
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

    final isDark = t.brightness == Brightness.dark;
    final drawerBg = isDark
        ? Color.alphaBlend(
            c.glassTint.withValues(alpha: 0.92),
            c.surfaceElevated,
          )
        : c.surfaceElevated;
    final drawerBorder = c.glassBorder;

    final panel = Container(
      width: drawerWidth,
      height: double.infinity,
      decoration: BoxDecoration(
        color: drawerBg,
        border: Border(
          right: BorderSide(color: drawerBorder, width: 1.0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildNarrowRail(context, t),
          Expanded(child: _buildSessionColumn(context, t)),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: isDark ? const Color(0x52000000) : const Color(0x2818120C),
            blurRadius: 32,
            offset: const Offset(10, 0),
          ),
        ],
      ),
      child: panel,
    );
  }

  Widget _buildNarrowRail(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final media = MediaQuery.of(context);
    final topPad = media.padding.top + 16.0;
    final bottomPad =
        math.max(media.padding.bottom, media.viewInsets.bottom) + 20.0;

    final railBg = c.railSurface;
    final dividerColor = c.railDivider;
    final activePillDest = _hoveredDestination ?? widget.activeDestination;

    return Container(
      width: 72,
      decoration: BoxDecoration(
        color: railBg,
        border: Border(right: BorderSide(color: c.borderDefault, width: 1.0)),
      ),
      padding: EdgeInsets.fromLTRB(10, topPad, 10, bottomPad),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: _RailItemsStack(
                  availableHeight: constraints.maxHeight,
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
    final media = MediaQuery.of(context);
    final topPad = media.padding.top + 16.0;
    final bottomPad =
        math.max(media.padding.bottom, media.viewInsets.bottom) + 20.0;

    final q = _query.trim().toLowerCase();
    final activeAgentId =
        widget.providers?.currentAgentId ??
        widget.chatRuntime.activeSession.agentId;
    final filteredChats = widget.chatRuntime.sessions.where((s) {
      if (q.isEmpty) {
        return widget.providers == null || s.agentId == activeAgentId;
      }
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

    final agentGroup = widget.providers == null
        ? null
        : _buildAgentGroup(t, widget.providers!, activeAgentId);
    final chatGroup = _buildChatGroup(
      t,
      filteredChats,
      headerTitle: widget.providers == null || q.isNotEmpty
          ? '近期对话'
          : '${widget.providers!.resolveAgent(activeAgentId).name} · 对话',
    );
    final ttyGroup = _buildTerminalGroup(t, filteredTtys);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, topPad, 16, bottomPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '工作台',
                    style: t.typography.cardTitle.copyWith(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w600,
                      color: c.contentPrimary,
                    ),
                  ),
                ),
                OxIconButton(
                  icon: Icons.close_rounded,
                  semanticLabel: '关闭导航',
                  tone: OxIconButtonTone.bordered,
                  visualSize: 34,
                  iconSize: 18,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(color: c.borderDefault),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 18, color: c.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: t.typography.body.copyWith(
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索会话…',
                      hintStyle: t.typography.bodyMuted.copyWith(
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
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: c.contentSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                widget.chatRuntime,
                widget.terminalController,
                if (widget.providers != null) widget.providers!,
              ]),
              builder: (context, _) {
                final quickLinks = _buildQuickLinksGroup(t);
                return ListView(
                  padding: EdgeInsets.zero,
                  children: terminalFirst
                      ? [
                          ttyGroup,
                          const SizedBox(height: 18),
                          if (agentGroup != null) ...[
                            agentGroup,
                            const SizedBox(height: 16),
                          ],
                          chatGroup,
                          const SizedBox(height: 18),
                          quickLinks,
                        ]
                      : [
                          if (agentGroup != null) ...[
                            agentGroup,
                            const SizedBox(height: 16),
                          ],
                          chatGroup,
                          const SizedBox(height: 18),
                          ttyGroup,
                          const SizedBox(height: 18),
                          quickLinks,
                        ],
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              widget.chatRuntime,
              widget.terminalController,
            ]),
            builder: (context, _) => _buildWorkspaceStatusFooter(t),
          ),
          const SizedBox(height: 10),
          OxPressScale(
            onTap: widget.onCreateNewChat,
            child: Semantics(
              button: true,
              label: '新建对话',
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.brandPrimary,
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_rounded, size: 19, color: c.accentOn),
                    const SizedBox(width: 6),
                    Text(
                      '新建对话',
                      style: t.typography.body.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.accentOn,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAgentGroup(
    OxThemeTokens t,
    OxAppProviders providers,
    String activeAgentId,
  ) {
    final c = t.colors;
    final agents = providers.agents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _groupHeader(t, '智能体', '${agents.length}'),
            ),
            if (widget.onManageAgents != null)
              OxIconButton(
                icon: Icons.add_rounded,
                semanticLabel: '管理或新建智能体',
                tone: OxIconButtonTone.bordered,
                visualSize: 32,
                iconSize: 17,
                onPressed: widget.onManageAgents,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final ag in agents)
              OxPressScale(
                pressedScale: 0.95,
                onTap: () => widget.onSelectAgent?.call(ag.id),
                child: AnimatedContainer(
                  duration: OxMotionScope.of(context).microDuration,
                  padding: const EdgeInsets.fromLTRB(7, 5, 11, 5),
                  decoration: BoxDecoration(
                    color: ag.id == activeAgentId
                        ? c.surfaceTinted
                        : c.surface,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: ag.id == activeAgentId
                          ? c.brandPrimary.withValues(alpha: 0.50)
                          : c.borderDefault,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OxAvatar(
                        name: ag.name,
                        avatarSpec: ag.avatar,
                        size: 20,
                        isAssistant: true,
                        circular: true,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          ag.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.label.copyWith(
                            fontWeight: ag.id == activeAgentId
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: ag.id == activeAgentId
                                ? c.accentInk
                                : c.contentPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildChatGroup(
    OxThemeTokens t,
    List<OxChatSessionMeta> sessions, {
    String headerTitle = '近期对话',
  }) {
    final c = t.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupHeader(t, headerTitle, '${sessions.length}'),
        const SizedBox(height: 8),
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
              selectedBg: c.surfaceTinted,
              selectedFg: c.accentInk,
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
            showDivider: true,
            showChevron: true,
            onTap: () {
              Navigator.of(context).pop();
              widget.onSelectChatSession(session.id);
            },
          ),
          OxListTile(
            title: '重命名此对话',
            showDivider: widget.chatRuntime.sessions.length > 1,
            onTap: () async {
              Navigator.of(context).pop();
              final renamed = await OxDialog.prompt(
                context,
                title: '重命名对话',
                label: '会话标题',
                initialValue: session.title,
                confirmLabel: '保存',
              );
              if (renamed != null && renamed.trim().isNotEmpty && mounted) {
                widget.chatRuntime.switchSession(session.id);
                widget.chatRuntime.renameActiveSession(renamed);
                setState(() {});
                if (context.mounted) {
                  OxToast.show(context, '对话标题已更新', tone: OxToastTone.success);
                }
              }
            },
          ),
          if (widget.chatRuntime.sessions.length > 1)
            OxListTile(
              title: '删除此对话',
              destructive: true,
              showDivider: false,
              onTap: () async {
                Navigator.of(context).pop();
                final confirmed = await OxDialog.confirm(
                  context,
                  title: '删除对话',
                  message: '将永久删除「${session.title}」及全部消息记录，此操作不可恢复。',
                  confirmLabel: '确认删除',
                  destructive: true,
                );
                if (!confirmed || !mounted) return;
                widget.chatRuntime.deleteSession(session.id);
                setState(() {});
                if (context.mounted) {
                  OxToast.show(
                    context,
                    '已删除对话「${session.title}」',
                    tone: OxToastTone.success,
                  );
                }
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
              Semantics(
                button: true,
                label: '新建终端会话',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onCreateNewTerminal,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: c.borderDefault, width: 0.9),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: c.contentPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (ttys.isEmpty)
          OxPressScale(
            pressedScale: 0.985,
            onTap: canCreate ? widget.onCreateNewTerminal : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(color: c.borderDefault),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: c.surfaceMuted,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.terminal_rounded,
                      size: 17,
                      color: c.contentSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _query.isEmpty ? '暂无终端会话' : '无匹配终端',
                          style: t.typography.body.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: c.contentPrimary,
                          ),
                        ),
                        if (_query.isEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            canCreate ? '点击打开本地终端' : '当前环境不支持本地终端',
                            style: t.typography.bodyMuted.copyWith(
                              fontSize: 12.0,
                              color: c.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (canCreate)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: c.inkMuted,
                    ),
                ],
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
              icon: Icons.terminal_rounded,
              selected:
                  widget.activeDestination == OxV4NavDestination.terminal &&
                  ttys[i].index == widget.terminalController.activeIndex,
              showDivider: i < ttys.length - 1,
              selectedBg: c.surfaceTinted,
              selectedFg: c.accentInk,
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

  Widget _buildQuickLinksGroup(OxThemeTokens t) {
    final c = t.colors;
    const links =
        <({String label, IconData icon, OxV4NavDestination dest})>[
      (
        label: '应用桌面',
        icon: Icons.grid_view_outlined,
        dest: OxV4NavDestination.apps,
      ),
      (
        label: '设备管理',
        icon: Icons.devices_rounded,
        dest: OxV4NavDestination.devices,
      ),
      (
        label: '系统设置',
        icon: Icons.settings_outlined,
        dest: OxV4NavDestination.settings,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupHeader(t, '快捷入口', ''),
        const SizedBox(height: 8),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: t.radius.controlBorderRadius,
            border: Border.all(color: c.borderDefault),
          ),
          child: Column(
            children: [
              for (var i = 0; i < links.length; i++) ...[
                InkWell(
                  onTap: () => widget.onSelectDestination(links[i].dest),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          links[i].icon,
                          size: 18,
                          color: c.contentSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            links[i].label,
                            style: t.typography.body.copyWith(
                              color: c.contentPrimary,
                            ),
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
                ),
                if (i < links.length - 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 40, right: 12),
                    child: SizedBox(
                      height: 1.0,
                      child: ColoredBox(
                        color: c.borderSubtle,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWorkspaceStatusFooter(OxThemeTokens t) {
    final c = t.colors;
    final footerFg = c.contentPrimary.withValues(
      alpha: t.brightness == Brightness.dark ? 0.72 : 0.68,
    );
    final chatCount = widget.chatRuntime.sessions.length;
    final ttyCount = widget.terminalController.sessions.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.shield_outlined, size: 14, color: footerFg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '本地工作区 · $chatCount 对话 · $ttyCount 终端',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.typography.label.copyWith(
                fontSize: 12.0,
                fontWeight: FontWeight.w500,
                color: footerFg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupHeader(OxThemeTokens t, String label, String count) {
    final c = t.colors;
    final tsBase = t.typography.timestamp ?? t.typography.mono;
    return SizedBox(
      height: 28,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                label,
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  fontWeight: FontWeight.w600,
                  color: c.contentSecondary,
                  letterSpacing: 0.35,
                ),
              ),
            ),
            if (count.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  count,
                  style: tsBase.copyWith(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w600,
                    color: c.contentSecondary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
          ],
        ),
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
    this.icon = Icons.chat_bubble_outline_rounded,
  });

  final String title;
  final String meta;
  final bool selected;
  final bool showDivider;
  final Color selectedBg;
  final Color selectedFg;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final tsBase = t.typography.timestamp ?? t.typography.mono;
    final isDark = t.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: OxPressScale(
        pressedScale: 0.985,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: onLongPress,
          child: AnimatedContainer(
            duration: OxMotionScope.of(context)
                .scale(const Duration(milliseconds: 160)),
            constraints: const BoxConstraints(minHeight: 50),
            decoration: BoxDecoration(
              color: selected
                  ? c.brandPrimary.withValues(alpha: isDark ? 0.18 : 0.09)
                  : c.surface,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(
                color: selected
                    ? c.brandPrimary.withValues(alpha: isDark ? 0.42 : 0.28)
                    : c.borderDefault,
                width: selected ? 1.0 : 0.9,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.surfaceMuted,
                          borderRadius: BorderRadius.circular(9),
                          border: selected
                              ? Border.all(
                                  color: c.brandPrimary.withValues(
                                    alpha: isDark ? 0.42 : 0.28,
                                  ),
                                  width: 0.9,
                                )
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          icon,
                          size: 16,
                          color: selected ? selectedFg : c.contentSecondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.body.copyWith(
                                fontSize: 14.0,
                                height: 1.32,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: selected ? selectedFg : c.contentPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tsBase.copyWith(
                                fontSize: 12.5,
                                color: selected
                                    ? c.contentPrimary.withValues(alpha: 0.78)
                                    : c.contentSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (showDivider && !selected)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      height: 1.0,
                      child: ColoredBox(color: c.borderSubtle),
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

class _RailItemsStack extends StatelessWidget {
  const _RailItemsStack({
    required this.availableHeight,
    required this.activeDestination,
    required this.pillDestination,
    required this.dividerColor,
    required this.onHover,
    required this.onTap,
  });

  final double availableHeight;
  final OxV4NavDestination activeDestination;
  final OxV4NavDestination pillDestination;
  final Color dividerColor;
  final ValueChanged<OxV4NavDestination?> onHover;
  final ValueChanged<OxV4NavDestination> onTap;

  static const double _itemH = 54.0;
  static const double _gap = 8.0;
  static const double _minDividerH = 24.0;

  double get _topGroupH => (_itemH + _gap) * 2 + _itemH;
  double get _bottomGroupH => _itemH + _gap + _itemH;
  double get _minTotalH => _topGroupH + _minDividerH + _bottomGroupH;
  double get _stackH => math.max(_minTotalH, availableHeight);

  double _topFor(OxV4NavDestination dest) {
    final bottomStart = _stackH - _bottomGroupH;
    switch (dest) {
      case OxV4NavDestination.chat:
        return 0.0;
      case OxV4NavDestination.terminal:
        return _itemH + _gap;
      case OxV4NavDestination.apps:
        return (_itemH + _gap) * 2;
      case OxV4NavDestination.devices:
        return bottomStart;
      case OxV4NavDestination.settings:
        return bottomStart + _itemH + _gap;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final totalHeight = _stackH;
    final bottomStart = totalHeight - _bottomGroupH;

    final pillBg = c.brandPrimary.withValues(alpha: isDark ? 0.22 : 0.12);

    const items = <({OxV4NavDestination dest, String label, IconData icon})>[
      (
        dest: OxV4NavDestination.chat,
        label: '对话',
        icon: Icons.chat_bubble_outline_rounded,
      ),
      (
        dest: OxV4NavDestination.terminal,
        label: '终端',
        icon: Icons.terminal_rounded,
      ),
      (
        dest: OxV4NavDestination.apps,
        label: '应用',
        icon: Icons.grid_view_outlined,
      ),
      (
        dest: OxV4NavDestination.devices,
        label: '设备',
        icon: Icons.devices_rounded,
      ),
      (
        dest: OxV4NavDestination.settings,
        label: '设置',
        icon: Icons.settings_outlined,
      ),
    ];

    return SizedBox(
      width: 52,
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          OxLiquidIndicator(
            axis: Axis.vertical,
            targetStart: _topFor(pillDestination),
            baseExtent: _itemH,
            minBound: 0.0,
            maxBound: totalHeight,
            builder: (context, span) {
              return Positioned(
                left: 0,
                right: 0,
                top: span.start,
                height: span.extent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: c.brandPrimary.withValues(alpha: isDark ? 0.34 : 0.22),
                      width: 1.0,
                    ),
                  ),
                ),
              );
            },
          ),
          Positioned(
            left: 6,
            right: 6,
            top: bottomStart - 13,
            height: 1.0,
            child: ColoredBox(color: dividerColor),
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
                selected: activeDestination == item.dest,
                onHover: (hovering) =>
                    onHover(hovering ? item.dest : null),
                onTap: () => onTap(item.dest),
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
  final IconData icon;
  final bool selected;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final fg = selected ? c.accentInk : c.contentSecondary;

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
            borderRadius: t.radius.controlBorderRadius,
            onTap: onTap,
            child: ExcludeSemantics(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label.copyWith(
                      fontSize: 12.0,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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
