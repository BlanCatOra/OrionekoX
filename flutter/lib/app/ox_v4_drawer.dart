import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_avatar.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart' show sessionHistoryAgentName;
import 'package:orionekox/features/chat/widgets/chat_rename_dialog.dart';
import 'package:orionekox/features/chat/widgets/session_organization.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:ox_glass/ox_glass.dart'
    show OxFrostedSheetSurface, OxGlassScope;

/// v4 主导航分区，对应左侧窄竖栏的五个入口。
enum OxV4NavDestination {
  chat('chat', '对话', OxIconGlyph.navChat),
  terminal('terminal', '终端', OxIconGlyph.navTerminal),
  apps('life', '应用', OxIconGlyph.navWorkspace),
  devices('devices', '设备', OxIconGlyph.navDevices),
  settings('settings', '设置', OxIconGlyph.navSettings);

  const OxV4NavDestination(this.startupKey, this.label, this.icon);

  final String startupKey;
  final String label;
  final OxIconGlyph icon;

  static String labelForStartupKey(String key) {
    for (final destination in values) {
      if (destination.startupKey == key) return destination.label;
    }
    return switch (key) {
      'memory' => '记忆',
      'workspace' => '工作区',
      _ => chat.label,
    };
  }
}

/// 左侧导航栏和会话抽屉，搜索与新建操作位于底部。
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
    this.onOpenGroups,
    this.onOpenLegacyGroups,
  });

  static const wideBreakpoint = 840.0;

  static bool usesTopAnchoredRail(double viewportWidth) =>
      viewportWidth >= wideBreakpoint ||
      const {
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }.contains(defaultTargetPlatform);

  static double widthFor(double viewportWidth) => (viewportWidth - 28.0).clamp(
    0.0,
    usesTopAnchoredRail(viewportWidth) ? 400.0 : 365.0,
  );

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
  final VoidCallback? onOpenGroups;
  final ValueChanged<String>? onOpenLegacyGroups;

  @override
  State<OxV4DrawerPanel> createState() => _OxV4DrawerPanelState();
}

class _OxV4DrawerPanelState extends State<OxV4DrawerPanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _sessionsScroll = ScrollController();
  String _query = '';
  String? _archiveOwner;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _sessionsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final media = MediaQuery.of(context);
    final drawerWidth = OxV4DrawerPanel.widthFor(media.size.width);

    final isDark = t.brightness == Brightness.dark;
    final glass = OxGlassScope.allowsBlur(context) && t.glass.blurSigma > 0;
    final drawerBg = isDark
        ? Color.alphaBlend(
            c.glassTint.withValues(alpha: 0.92),
            c.surfaceElevated,
          )
        : Color.alphaBlend(
            c.railSurface.withValues(alpha: 0.26),
            c.surfaceElevated,
          );
    final radius = BorderRadius.horizontal(
      right: Radius.circular(t.radius.panel),
    );

    return OxFrostedSheetSurface(
      borderRadius: radius,
      tintColor: drawerBg.withValues(alpha: isDark ? 0.86 : 0.87),
      fallbackColor: drawerBg,
      borderColor: glass ? c.glassBorder : c.borderDefault,
      highlightColor: c.glassHighlight,
      shadowColor: c.shadowColor,
      blurSigma: math.min(t.glass.blurSigma, 9),
      borderWidth: t.components.borderThin,
      topOnlyBorder: false,
      child: Material(
        type: MaterialType.transparency,
        child: RepaintBoundary(
          child: SizedBox(
            width: drawerWidth,
            height: double.infinity,
            child: Padding(
              padding: EdgeInsets.only(left: media.viewPadding.left),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNarrowRail(context, t, glass: glass),
                  Expanded(child: _buildSessionColumn(context, t)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNarrowRail(
    BuildContext context,
    OxThemeTokens t, {
    required bool glass,
  }) {
    final c = t.colors;
    final media = MediaQuery.of(context);
    final topAnchored = OxV4DrawerPanel.usesTopAnchoredRail(media.size.width);
    final safeTop = media.padding.top;
    final safeBottom = math.max(media.padding.bottom, media.viewInsets.bottom);

    final railBg = glass
        ? c.railSurface.withValues(alpha: c.railSurface.a * 0.52)
        : c.railSurface;
    final dividerColor = c.railDivider;

    return Container(
      width: 65,
      decoration: BoxDecoration(
        color: railBg,
        border: Border(right: BorderSide(color: dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final safeHeight = math.max(
            0.0,
            constraints.maxHeight - safeTop - safeBottom,
          );
          // 键盘或矮窗先为三个主入口留空间，剩余高度用于边距。
          const nominalTop = 16.0;
          const nominalBottom = 12.0;
          const nominalSpacing = nominalTop + nominalBottom;
          final spacing = (safeHeight - _RailItemsStack.topGroupHeight)
              .clamp(0.0, nominalSpacing);
          final availableHeight = safeHeight - spacing;
          return Padding(
            padding: EdgeInsets.only(
              top: safeTop + spacing * nominalTop / nominalSpacing,
              bottom: safeBottom + spacing * nominalBottom / nominalSpacing,
            ),
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: availableHeight),
                child: Align(
                  alignment: topAnchored
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  child: _RailItemsStack(
                    availableHeight: topAnchored ? availableHeight : 0,
                    activeDestination: widget.activeDestination,
                    dividerColor: dividerColor,
                    onTap: widget.onSelectDestination,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _setQuery(String value) {
    if (_sessionsScroll.hasClients) _sessionsScroll.jumpTo(0);
    setState(() => _query = value);
  }

  Widget _buildSessionColumn(BuildContext context, OxThemeTokens t) {
    final media = MediaQuery.of(context);
    final top = media.padding.top + 16;
    final bottom = math.max(media.padding.bottom, media.viewInsets.bottom) + 12;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, top, 12, bottom),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 230;
          final search = _buildSearch(t, showIcon: constraints.maxWidth >= 162);
          final close = OxKeyboardAction(
            onActivate: widget.onClose,
            child: OxIconButton(
              icon: Icons.close_rounded,
              semanticLabel: '关闭导航',
              tooltip: '关闭导航',
              visualSize: 44,
              tone: OxIconButtonTone.bordered,
              onPressed: widget.onClose,
            ),
          );
          final newChat = OxButton(
            size: OxButtonSize.regular,
            expanded: true,
            label: '新建对话',
            icon: constraints.maxWidth >= 172 ? Icons.add_rounded : null,
            onPressed: widget.onCreateNewChat,
          );

          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: 0,
              maxHeight: math.max(60, constraints.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (constraints.maxHeight >= 60) ...[
                    Expanded(
                      child: ListenableBuilder(
                        listenable: Listenable.merge([
                          widget.chatRuntime,
                          widget.terminalController,
                          if (widget.providers != null) widget.providers!,
                        ]),
                        builder: (context, _) =>
                            _buildHistory(t, newChat: compact ? newChat : null),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 键盘重排时保留搜索框及其输入焦点。
                  Row(
                    key: const ValueKey('drawer-search-row'),
                    children: [
                      Expanded(child: search),
                      if (compact) ...[const SizedBox(width: 8), close],
                    ],
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: newChat),
                        const SizedBox(width: 8),
                        close,
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearch(OxThemeTokens t, {required bool showIcon}) {
    final c = t.colors;
    final border = OutlineInputBorder(
      borderRadius: t.radius.controlBorderRadius,
      borderSide: BorderSide(color: c.borderDefault),
    );

    return TextField(
      controller: _searchCtrl,
      onChanged: _setQuery,
      textInputAction: TextInputAction.search,
      style: t.typography.body,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: c.surfaceMuted,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: c.brandPrimary),
        ),
        constraints: const BoxConstraints(minHeight: 44),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        prefixIcon: showIcon
            ? Center(
                widthFactor: 1,
                child: OxIcon(OxIconGlyph.search, size: 19, color: c.inkMuted),
              )
            : null,
        hintText: widget.chatRuntime.librarySessions.any((s) => s.isArchived)
            ? '搜索会话，含归档' : '搜索会话',
        hintStyle: t.typography.bodyMuted,
        suffixIcon: _query.isEmpty
            ? null
            : OxKeyboardAction(
                onActivate: _clearSearch,
                child: OxIconButton(
                  icon: Icons.close_rounded,
                  iconSize: 16,
                  visualSize: 26,
                  semanticLabel: '清除搜索',
                  onPressed: _clearSearch,
                ),
              ),
      ),
    );
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _setQuery('');
  }

  Widget _buildHistory(OxThemeTokens t, {OxButton? newChat}) {
    final q = _query.trim().toLowerCase();
    final providers = widget.providers;
    final pattern = q.isEmpty ? null : OxSearchText.literal(_query.trim());
    final now = DateTime.now().millisecondsSinceEpoch;
    final activeAgentId =
        providers?.currentAgentId ?? widget.chatRuntime.activeSession.agentId;
    final library = widget.chatRuntime.librarySessions;
    final archived = library.where((s) =>
        s.isArchived && (providers == null || s.agentId == activeAgentId)).length;
    final inArchive = pattern == null && archived > 0 && _archiveOwner == activeAgentId;
    final matchedBranchTarget = <String, String>{};
    final chats = library.where((session) {
      if (pattern == null) {
        return session.isArchived == inArchive &&
            (providers == null || session.agentId == activeAgentId);
      }
      final displayTitle = widget.chatRuntime.sessionLibraryTitle(session);
      if (pattern.hasMatch(displayTitle) ||
          pattern.hasMatch(session.title) ||
          pattern.hasMatch(
            sessionHistoryAgentName(widget.chatRuntime, providers, session.agentId),
          )) {
        return true;
      }
      for (final member in widget.chatRuntime.branchFamilyOf(session.id)) {
        if (widget.chatRuntime
            .messagesOf(member.id)
            .any((message) => pattern.hasMatch(message.visibleTextAt(now)))) {
          matchedBranchTarget[session.id] = member.id;
          return true;
        }
      }
      return false;
    }).toList();
    final allTerminals = widget.terminalController.sessions;
    final terminals = <({int index, OxPtySessionEntry entry})>[
      for (var i = 0; i < allTerminals.length; i++)
        if (q.isEmpty ||
            allTerminals[i].name.toLowerCase().contains(q) ||
            allTerminals[i].shell.toLowerCase().contains(q) ||
            allTerminals[i].cwd.toLowerCase().contains(q))
          (index: i, entry: allTerminals[i]),
    ];

    final terminalFirst =
        widget.activeDestination == OxV4NavDestination.terminal;
    final gap = SliverToBoxAdapter(child: SizedBox(height: t.spacing.md));
    final chatSection = _buildChatGroup(
      t,
      chats,
      inArchive,
      pattern == null ? archived : 0,
      activeAgentId,
      matchedBranchTarget: matchedBranchTarget,
    );
    final terminalSection = _buildTerminalGroup(
      t,
      terminals,
      searching: q.isNotEmpty,
    );

    return CustomScrollView(
      controller: _sessionsScroll,
      slivers: [
        if (providers != null && q.isEmpty) ...[
          SliverToBoxAdapter(
            child: _buildAgentGroup(t, providers, activeAgentId),
          ),
          gap,
        ],
        terminalFirst ? terminalSection : chatSection,
        if (q.isEmpty && widget.onOpenGroups != null) ...[
          gap,
          SliverToBoxAdapter(
            child: OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  OxListTile(
                    title: '群聊',
                    leading: const Icon(Icons.groups_2_outlined),
                    showChevron: true,
                    showDivider: providers?.legacyGroupHistory.isNotEmpty == true &&
                        widget.onOpenLegacyGroups != null,
                    onTap: widget.onOpenGroups,
                  ),
                  if (providers?.legacyGroupHistory.isNotEmpty == true &&
                      widget.onOpenLegacyGroups != null)
                    OxListTile(
                      title: '旧版群聊',
                      showChevron: true,
                      showDivider: false,
                      onTap: () => widget.onOpenLegacyGroups?.call(''),
                    ),
                ],
              ),
            ),
          ),
        ],
        gap,
        terminalFirst ? chatSection : terminalSection,
        if (newChat != null) ...[gap, SliverToBoxAdapter(child: newChat)],
      ],
    );
  }

  Widget _buildAgentGroup(
    OxThemeTokens t,
    OxAppProviders providers,
    String activeAgentId,
  ) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Agent',
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final agent in providers.agents)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(0.0, constraints.maxWidth - 6),
                          ),
                          child: _buildAgentChip(
                            t,
                            agent: agent,
                            selected: agent.id == activeAgentId,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.onManageAgents != null)
            OxKeyboardAction(
              onActivate: widget.onManageAgents,
              child: OxIconButton(
                icon: Icons.add_rounded,
                semanticLabel: '管理或新建 Agent',
                color: t.colors.accentInk,
                visualSize: 34,
                iconSize: 17,
                onPressed: widget.onManageAgents,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAgentChip(
    OxThemeTokens t, {
    required OxAgentSummary agent,
    required bool selected,
  }) {
    final c = t.colors;
    final select = widget.onSelectAgent;
    final onActivate = select == null ? null : () => select(agent.id);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onActivate != null,
      child: OxKeyboardAction(
        onActivate: onActivate,
        child: OxPressScale(
          pressedScale: 0.95,
          onTap: onActivate,
          child: AnimatedContainer(
            duration: OxMotionScope.of(context).microDuration,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.fromLTRB(7, 5, 11, 5),
            decoration: BoxDecoration(
              color: selected ? c.surfaceTinted : c.surface,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(
                color: selected
                    ? c.brandPrimary.withValues(alpha: 0.50)
                    : c.borderDefault,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OxAvatar(
                  name: agent.name,
                  avatarSpec: agent.avatar,
                  size: 20,
                  isAssistant: true,
                  circular: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    agent.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? c.accentInk : c.contentPrimary,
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

  Widget _buildChatGroup(
    OxThemeTokens t,
    List<OxChatSessionMeta> sessions,
    bool inArchive,
    int archived,
    String owner, {
    Map<String, String> matchedBranchTarget = const <String, String>{},
  }) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _groupHeader(t,
            inArchive ? '已归档' : _query.trim().isEmpty ? '近期对话' : '搜索结果',
            '${sessions.length}'),
        ),
        if (archived > 0)
          SliverToBoxAdapter(
            child: OxListTile(
              title: inArchive ? '返回近期对话' : '已归档 · $archived',
              leading: Icon(inArchive ? Icons.arrow_back_rounded : Icons.archive_outlined, size: 18),
              horizontalPadding: 8,
              showDivider: false,
              onTap: () => setState(() => _archiveOwner = inArchive ? null : owner),
            ),
          ),
        if (sessions.isEmpty)
          SliverToBoxAdapter(
            child: _emptyRow(t, _query.trim().isEmpty ? '暂无对话' : '无匹配对话'),
          ),
        SliverList.builder(
          itemCount: sessions.length,
          itemBuilder: (context, i) {
            final session = sessions[i];
            final targetId = matchedBranchTarget[session.id] ?? session.id;
            return _DrawerSessionItem(
              key: ValueKey(session.id),
              title: widget.chatRuntime.sessionLibraryTitle(session),
              meta: [
                sessionOrganizationLabel(session),
                widget.chatRuntime.sessionLibraryTimeLabel(session),
              ].where((v) => v.isNotEmpty).join(' · '),
              selected:
                  widget.activeDestination == OxV4NavDestination.chat &&
                  session.id == widget.chatRuntime.activeSessionId,
              showDivider: i < sessions.length - 1,
              onTap: () => widget.onSelectChatSession(targetId),
              onLongPress: () => _openChatSessionActions(context, session),
            );
          },
        ),
      ],
    );
  }

  Widget _emptyRow(OxThemeTokens t, String label) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: t.spacing.xs, vertical: 8),
      child: Text(label, style: t.typography.bodyMuted),
    );
  }

  Future<void> _openChatSessionActions(
    BuildContext context,
    OxChatSessionMeta session,
  ) async {
    final displayTitle = widget.chatRuntime.sessionLibraryTitle(session);
    final canManageMultiple = widget.chatRuntime.librarySessions.length > 1;
    await OxSheet.show<void>(
      context,
      title: displayTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxListTile(
            title: '切换到此对话',
            leading: const Icon(Icons.chat_bubble_outline_rounded),
            showDivider: true,
            showChevron: true,
            onTap: () {
              Navigator.of(context).pop();
              widget.onSelectChatSession(session.id);
            },
          ),
          for (final action in organizationActions([session]))
            OxListTile(
              title: action.label,
              leading: Icon(switch (action) {
                OxSessionAction.pin => Icons.push_pin_outlined,
                OxSessionAction.unpin => Icons.push_pin_rounded,
                OxSessionAction.archive => Icons.archive_outlined,
                OxSessionAction.restore => Icons.unarchive_outlined,
              }),
              subtitle: action == OxSessionAction.archive ? '有新消息时回到近期对话' : null,
              onTap: () {
                Navigator.of(context).pop();
                if (organizeChatSessions(context, widget.chatRuntime, [session], action) &&
                    action == OxSessionAction.restore &&
                    !widget.chatRuntime.librarySessions.any((s) => s.agentId == session.agentId && s.isArchived)) {
                  setState(() => _archiveOwner = null);
                }
              },
            ),
          OxListTile(
            title: '重命名此对话',
            leading: const Icon(Icons.drive_file_rename_outline_rounded),
            showDivider: canManageMultiple,
            onTap: () async {
              Navigator.of(context).pop();
              final renamed = await showChatRenameDialog(context, displayTitle);
              if (renamed == null || !mounted || !context.mounted) return;
              final runtime = widget.chatRuntime;
              if (!runtime.sessions.contains(session)) {
                OxToast.show(context, '对话已不存在，未修改标题。', tone: OxToastTone.error);
                return;
              }
              runtime.renameSession(session.id, renamed);
              OxToast.show(context, '对话标题已更新', tone: OxToastTone.success);
            },
          ),
          if (canManageMultiple)
            OxListTile(
              title: '删除此对话',
              leading: const Icon(Icons.delete_outline_rounded),
              destructive: true,
              showDivider: false,
              onTap: () async {
                Navigator.of(context).pop();
                final confirmed = await OxDialog.confirm(
                  context,
                  title: '删除对话',
                  message: '将永久删除「$displayTitle」及全部消息记录，此操作不可恢复。',
                  confirmLabel: '确认删除',
                  destructive: true,
                );
                if (!confirmed || !mounted) return;
                widget.chatRuntime.deleteSessionFamily(session.id);
                setState(() {});
                if (context.mounted) {
                  OxToast.show(
                    context,
                    '已删除对话「$displayTitle」',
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
    List<({int index, OxPtySessionEntry entry})> terminals, {
    required bool searching,
  }) {
    final canCreate =
        !searching && widget.terminalController.isPlatformSupported;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(
                child: _groupHeader(
                  t,
                  '终端会话',
                  terminals.isEmpty ? '' : '${terminals.length}',
                ),
              ),
              if (canCreate)
                OxKeyboardAction(
                  onActivate: widget.onCreateNewTerminal,
                  child: OxIconButton(
                    icon: Icons.add_rounded,
                    iconSize: 17,
                    visualSize: 30,
                    color: t.colors.accentInk,
                    circular: true,
                    semanticLabel: '新建终端会话',
                    tooltip: '新建终端会话',
                    onPressed: widget.onCreateNewTerminal,
                  ),
                ),
            ],
          ),
        ),
        if (terminals.isEmpty)
          SliverToBoxAdapter(
            child: _emptyRow(t, searching ? '无匹配终端' : '暂无终端会话'),
          ),
        SliverList.builder(
          itemCount: terminals.length,
          itemBuilder: (context, i) {
            final terminal = terminals[i];
            final entry = terminal.entry;
            return _DrawerSessionItem(
              key: ValueKey(entry.id),
              title: entry.alive ? entry.name : '${entry.name}（已退出）',
              meta: _prettyTtyMeta(entry),
              selected:
                  widget.activeDestination == OxV4NavDestination.terminal &&
                  terminal.index == widget.terminalController.activeIndex,
              showDivider: i < terminals.length - 1,
              onTap: () => widget.onSelectTerminalSession(terminal.index),
            );
          },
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
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 28),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                label,
                style: t.typography.label.copyWith(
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
    super.key,
    required this.title,
    required this.meta,
    required this.selected,
    required this.showDivider,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final String meta;
  final bool selected;
  final bool showDivider;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final radius = t.radius.controlBorderRadius;
    final ink = selected ? c.accentInk : c.contentPrimary;

    return Column(
      children: [
        AnimatedContainer(
          duration: OxMotionScope.of(context).microDuration,
          curve: OxMotionSpec.microCurve,
          decoration: BoxDecoration(
            color: selected ? c.surfaceTinted : Colors.transparent,
            borderRadius: radius,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              selected: selected,
              button: true,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                onLongPress: onLongPress,
                onSecondaryTap: onLongPress,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: t.components.rowMinHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.body.copyWith(
                            color: ink,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                        if (meta.isNotEmpty)
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                (t.typography.timestamp ?? t.typography.label)
                                    .copyWith(color: c.contentSecondary),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (showDivider) Divider(height: 5, color: c.borderSubtle),
      ],
    );
  }
}

class _RailItemsStack extends StatelessWidget {
  const _RailItemsStack({
    required this.availableHeight,
    required this.activeDestination,
    required this.dividerColor,
    required this.onTap,
  });

  final double availableHeight;
  final OxV4NavDestination activeDestination;
  final Color dividerColor;
  final ValueChanged<OxV4NavDestination> onTap;

  static const double _itemH = 54.0;
  static const double _gap = 4.0;
  static const double _minDividerH = 24.0;

  static const double topGroupHeight = (_itemH + _gap) * 2 + _itemH;
  double get _bottomGroupH => _itemH + _gap + _itemH;
  double get _minTotalH => topGroupHeight + _minDividerH + _bottomGroupH;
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

    return SizedBox(
      width: 52,
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          OxLiquidIndicator(
            axis: Axis.vertical,
            targetStart: _topFor(activeDestination),
            baseExtent: _itemH,
            minBound: 0.0,
            maxBound: totalHeight,
            maxStretchFraction: 0.24,
            overshootFraction: 0.06,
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
                      color: c.brandPrimary.withValues(
                        alpha: isDark ? 0.34 : 0.22,
                      ),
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
          for (final item in OxV4NavDestination.values)
            Positioned(
              left: 0,
              right: 0,
              top: _topFor(item),
              height: _itemH,
              child: _RailItemButton(
                label: item.label,
                icon: item.icon,
                selected: activeDestination == item,
                onTap: () => onTap(item),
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
    required this.onTap,
  });

  final String label;
  final OxIconGlyph icon;
  final bool selected;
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
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: t.radius.controlBorderRadius,
          focusColor: c.contentPrimary.withValues(alpha: 0.15),
          hoverColor: c.contentPrimary.withValues(alpha: 0.06),
          onTap: onTap,
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OxIcon(icon, size: 24, color: fg),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label.copyWith(
                    fontSize: t.typography.sp(12.0, max: 13.5),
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
    );
  }
}
