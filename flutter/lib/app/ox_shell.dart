import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_lifecycle.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:orionekox/features/agent/agent_template_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/external_connections_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/attachments_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/quote_forward_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/data_security/danger_zone_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_glass/ox_glass.dart';

class OxShell extends StatefulWidget {
  const OxShell({
    super.key,
    required this.router,
    required this.providers,
    this.onSaveSnapshot,
    this.onRestoreSnapshot,
  });

  final OxRouter router;
  final OxAppProviders providers;
  final void Function(Map<String, String> snapshot)? onSaveSnapshot;
  final Map<String, String>? Function()? onRestoreSnapshot;

  @override
  State<OxShell> createState() => _OxShellState();
}

class _OxShellState extends State<OxShell> {
  late final OxLifecycleCoordinator _lifecycle;
  late final OxChatRuntimeController _chatRuntime;
  late final OxTerminalController _terminalController;
  final TextEditingController _deepLinkCtrl = TextEditingController(
    text: 'ox://memory/recall',
  );
  bool _permissionBannerDismissed = false;

  @override
  void initState() {
    super.initState();
    _chatRuntime = OxChatRuntimeController(
      appProviders: widget.providers,
      persistence: widget.providers.persistence,
      seedInitialDemo: false,
    );
    _terminalController = OxTerminalController();
    _lifecycle = OxLifecycleCoordinator(
      router: widget.router,
      providers: widget.providers,
      onSaveSnapshot: widget.onSaveSnapshot,
      onRestoreSnapshot: widget.onRestoreSnapshot,
    )..attach();
  }

  @override
  void dispose() {
    _terminalController.dispose();
    _chatRuntime.flushDraftNow();
    _chatRuntime.dispose();
    _lifecycle.detach();
    _deepLinkCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[widget.router, widget.providers]),
      builder: (context, _) {
        return OxMotionScope(
          config: widget.providers.motion,
          child: OxThemeHost(
            controller: widget.providers.themeController,
            child: Builder(
              builder: (themedContext) {
                final t = OxThemeScope.of(themedContext);
                final isWide = MediaQuery.of(themedContext).size.width >= 840;
                final activeSub = widget.router.activeSubEntry;
                final imeOpen = MediaQuery.viewInsetsOf(themedContext).bottom > 0;
                final keepBottomBarOnSub =
                    activeSub?.subRoute == OxSubRouteId.terminal && !imeOpen;

                return PopScope(
                  canPop: !widget.router.canPop,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) {
                      widget.router.pop();
                    }
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
                    child: Scaffold(
                      backgroundColor: const Color(0x00000000),
                      extendBodyBehindAppBar: true,
                      body: Row(
                      children: [
                        if (isWide) _buildSideRail(themedContext, t),
                        Expanded(
                          child: Column(
                            children: [
                              _buildGlobalContextStrip(themedContext, t),
                              if (!_permissionBannerDismissed &&
                                  widget.router.tab == OxMainTab.workspace)
                                _buildPermissionPromptBanner(themedContext, t),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: widget.providers.motion.scale(
                                    const Duration(milliseconds: 180),
                                  ),
                                  child: activeSub != null
                                      ? KeyedSubtree(
                                          key: ValueKey<String>(activeSub.toUri()),
                                          child: _buildSubRoutePage(
                                            themedContext,
                                            activeSub,
                                          ),
                                        )
                                      : IndexedStack(
                                          index: widget.router.tab.index,
                                          children: [
                                            ChatWorkbenchPage(
                                              providers: widget.providers,
                                              runtime: _chatRuntime,
                                              onOpenContextGov: () =>
                                                  widget.router.pushSubRoute(
                                                OxSubRouteId.contextGovernance,
                                              ),
                                              onOpenToolChain: () =>
                                                  widget.router.pushSubRoute(
                                                OxSubRouteId.toolChain,
                                              ),
                                              onOpenSessionSettings: () =>
                                                  widget.router.pushSubRoute(
                                                OxSubRouteId.chatSessionSettings,
                                              ),
                                            ),
                                            const MemoryWorkbenchPage(),
                                            const LifeHubPage(),
                                            const WorkspacePage(),
                                            _buildSettingsHub(themedContext, t),
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                      bottomNavigationBar:
                          isWide || (activeSub != null && !keepBottomBarOnSub)
                              ? null
                              : _buildMobileBottomBar(themedContext, t),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildGlobalContextStrip(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final conn = widget.providers.connections;
    final hasSub = widget.router.hasSubRoute;

    final topInset = MediaQuery.paddingOf(context).top;
    final strip = Container(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        topInset + sp.xs + 2,
        sp.pageHorizontal,
        sp.xs + 2,
      ),
      decoration: BoxDecoration(
        color: t.glass.blurSigma > 0 ? c.glassTint : c.surfaceSubtle,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
          children: [
            if (hasSub) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.router.pop,
                child: Padding(
                  padding: EdgeInsets.only(right: sp.sm),
                  child: OxIcon(OxIconGlyph.back, size: 18, color: c.accent),
                ),
              ),
            ],
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openConnectionInspector(context),
                child: Text(
                  '${widget.providers.currentAgentId} · ${widget.providers.currentSessionId} · ${_lifecycle.phase.name}',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            OxBadge(
              label: conn.modelService == OxLinkHealth.connected ? '模型在线' : '离线',
              tone: conn.modelService == OxLinkHealth.connected
                  ? OxBadgeTone.success
                  : OxBadgeTone.warning,
            ),
          ],
        ),
      );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.staticBlur,
        padding: EdgeInsets.zero,
        child: strip,
      );
    }

    return strip;
  }

  Widget _buildPermissionPromptBanner(BuildContext context, OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.sm),
      color: t.colors.accentSoft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '工作区需要本地文件读写授权以保存产物',
              style: t.typography.label.copyWith(color: t.colors.accent),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: sp.sm),
          OxButton(
            label: '授权',
            tone: OxButtonTone.primary,
            onPressed: () => setState(() => _permissionBannerDismissed = true),
          ),
        ],
      ),
    );
  }

  Widget _buildSideRail(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    return Container(
      width: 212,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.all(t.spacing.lg),
              child: Text('OrionekoX', style: t.typography.sectionTitle),
            ),
            ...OxMainTab.values.map((tab) {
              final active = widget.router.tab == tab;
              return OxListTile(
                title: _tabLabel(tab),
                leading: OxIcon(
                  _tabGlyph(tab),
                  size: 18,
                  color: active ? c.accent : c.inkSecondary,
                  filled: active,
                ),
                trailing: active
                    ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
                    : null,
                onTap: () => widget.router.switchTab(tab),
              );
            }),
            const Spacer(),
            Padding(
              padding: EdgeInsets.all(t.spacing.md),
              child: OxButton(
                label: '切换主题',
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: _cycleTheme,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileBottomBar(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final bar = Container(
      decoration: BoxDecoration(
        color: t.glass.blurSigma > 0 ? c.glassTint : c.surface,
        border: Border(top: BorderSide(color: c.border, width: 1.0)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: OxMainTab.values.map((tab) {
              final active = widget.router.tab == tab;
              final fg = active ? c.accent : c.inkSecondary;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.router.switchTab(tab),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 2,
                        width: active ? 28 : 0,
                        decoration: BoxDecoration(
                          color: active ? c.accent : const Color(0x00000000),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: active ? c.accentSoft : const Color(0x00000000),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: OxIcon(
                          _tabGlyph(tab),
                          size: 22,
                          color: fg,
                          filled: active,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _tabLabel(tab),
                        style: t.typography.topBarSubtitle.copyWith(
                          fontSize: 11,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                          color: fg,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );

    if (t.glass.blurSigma <= 0 || !oxGlassEnabled) {
      return bar;
    }

    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: 16,
          sigmaY: 16,
          tileMode: ui.TileMode.clamp,
        ),
        child: bar,
      ),
    );
  }

  Widget _buildSettingsHub(BuildContext context, OxThemeTokens t) {
    final sp = t.spacing;
    return SafeArea(
      top: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          sp.pageHorizontal,
          sp.md,
          sp.pageHorizontal,
          sp.xl,
        ),
        children: [
          Row(
            children: [
              Expanded(child: Text('控制中心', style: t.typography.display)),
              OxButton(
                label: '切换主题',
                tone: OxButtonTone.secondary,
                onPressed: _cycleTheme,
              ),
            ],
          ),
          const SizedBox(height: 24),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('深链跳转测试', style: t.typography.sectionTitle),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    Expanded(
                      child: OxTextField(
                        controller: _deepLinkCtrl,
                        hint: 'ox://chat/s9 或 ox://settings/appearance',
                        mono: true,
                      ),
                    ),
                    SizedBox(width: sp.sm),
                    OxButton(
                      label: '打开',
                      onPressed: () =>
                          widget.router.openDeepLink(_deepLinkCtrl.text),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          OxCard(
            chamfered: false,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '外观与自定义',
                  subtitle: '主题编辑、壁纸、字体、动效与玻璃',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.appearanceHub),
                ),
                OxListTile(
                  title: 'Agent 与人设工作区',
                  subtitle: 'agents.md / memory.md / soul.md / 统计',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.agentWorkspace),
                ),
                OxListTile(
                  title: '上下文治理',
                  subtitle: '请求快照、Token 预算与对比',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.contextGovernance),
                ),
                OxListTile(
                  title: '工具与执行链',
                  subtitle: '权限矩阵、证据留存与重试策略',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.toolChain),
                ),
                OxListTile(
                  title: '数据、安全与诊断',
                  subtitle: '备份预检、隐私、权限与检查器',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.dataSecurityHub),
                ),
                OxListTile(
                  title: '跨端与局域网连接',
                  subtitle: '桌面适配、设备配对与远程会话',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.crossPlatform),
                ),
                OxListTile(
                  title: '终端与容器',
                  subtitle: '会话、历史、文件传输与终端参数',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.terminal),
                ),
                OxListTile(
                  title: '自动化与外部连接',
                  subtitle: '触发规则、Webhook 与第三方服务',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.automationRules),
                ),
                OxListTile(
                  title: '关于 OrionekoX',
                  subtitle: 'AGPL-3.0-or-later 与组件清单',
                  onTap: () => widget.router.pushSubRoute(OxSubRouteId.about),
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '外观中心（完整）',
                  subtitle: '主题、预设、壁纸、字体、动效与玻璃材质',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.appearanceCenter),
                ),
                OxListTile(
                  title: '主题编辑器',
                  subtitle: '逐项调整颜色、圆角与间距',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.appearanceThemeEditor),
                ),
                OxListTile(
                  title: '壁纸',
                  subtitle: '预设、自选、裁切、模糊与暗化',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.appearanceWallpaper),
                ),
                OxListTile(
                  title: '字体',
                  subtitle: '界面字体、代码字体、字号、行高与字重',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.appearanceFont),
                ),
                OxListTile(
                  title: '动效',
                  subtitle: '开关、时长倍率与减少动态',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.appearanceMotion),
                ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: 'Agent 模板',
                  subtitle: '从预置模板创建新 Agent',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.agentTemplate),
                ),
                OxListTile(
                  title: '外部连接',
                  subtitle: '第三方服务与凭据绑定',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.externalConnections),
                ),
                OxListTile(
                  title: '终端设置',
                  subtitle: '字号、光标与回滚缓冲',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.terminalSettings),
                ),
                OxListTile(
                  title: '终端历史',
                  subtitle: '历史命令与输出检索',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.terminalHistory),
                ),
                OxListTile(
                  title: '文件传输',
                  subtitle: '与主机之间收发文件',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.fileTransfer),
                ),
                OxListTile(
                  title: '无障碍',
                  subtitle: '字号缩放、对比度与朗读',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.accessibility),
                ),
                OxListTile(
                  title: '快捷键',
                  subtitle: '键盘与手势操作一览',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.shortcuts),
                ),
                OxListTile(
                  title: '检查更新',
                  subtitle: '当前版本与更新通道',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.updateCheck),
                ),
                OxListTile(
                  title: '反馈与日志',
                  subtitle: '导出脱敏日志与提交反馈',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.feedbackLogs),
                ),
                OxListTile(
                  title: '组件画廊',
                  subtitle: '开发用：按钮、卡片、输入与状态',
                  onTap: () => widget.router
                      .pushSubRoute(OxSubRouteId.componentGallery),
                ),
                OxListTile(
                  title: '状态画廊',
                  subtitle: '开发用：空态、加载、错误与骨架',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.stateGallery),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubRoutePage(BuildContext context, OxRouteEntry entry) {
    switch (entry.subRoute!) {
      case OxSubRouteId.chatDetail:
        return const MessageDetailPage();
      case OxSubRouteId.chatBranches:
        return const MessageBranchesPage();
      case OxSubRouteId.chatQuote:
        return const QuoteForwardPage();
      case OxSubRouteId.chatSessionSettings:
        return SessionSettingsPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.chatSessions:
        return const SessionListPage();
      case OxSubRouteId.chatAttachments:
        return const AttachmentsPage();
      case OxSubRouteId.memoryTimeline:
        return const MemoryTimelinePage();
      case OxSubRouteId.memoryDiff:
        return const MemoryDiffPage();
      case OxSubRouteId.memoryRecall:
        return const RecallTestPage();
      case OxSubRouteId.memorySource:
        return const MemorySourcePage();
      case OxSubRouteId.contextGovernance:
        return const ContextGovernancePage();
      case OxSubRouteId.toolChain:
        return const ToolExecutionChainPage();
      case OxSubRouteId.agentWorkspace:
        return AgentWorkspacePage(providers: widget.providers);
      case OxSubRouteId.agentDetail:
        return const AgentDetailPage();
      case OxSubRouteId.agentPersona:
        return const PersonaEditorPage();
      case OxSubRouteId.agentQuiz:
        return const PersonalityQuizPage();
      case OxSubRouteId.agentStats:
        return const AgentStatsPage();
      case OxSubRouteId.lifeCollection:
        return const CollectionPage();
      case OxSubRouteId.appearanceHub:
        return AppearanceCenterPage(
          themeController: widget.providers.themeController,
          initialFontScale: widget.providers.fontScale,
          onMotionChanged: widget.providers.updateMotion,
          onFontScaleChanged: widget.providers.updateFontScale,
        );
      case OxSubRouteId.dataSecurityHub:
        return const DataSecurityHubPage();
      case OxSubRouteId.backup:
        return const BackupPage();
      case OxSubRouteId.privacy:
        return const PrivacySettingsPage();
      case OxSubRouteId.permissions:
        return const PermissionsPage();
      case OxSubRouteId.credentials:
        return const CredentialsPage();
      case OxSubRouteId.dangerZone:
        return const DangerZonePage();
      case OxSubRouteId.crossPlatform:
        return const CrossPlatformPage();
      case OxSubRouteId.diagnostics:
        return const DiagnosticsPage();
      case OxSubRouteId.mcpServers:
        return const McpServersPage();
      case OxSubRouteId.skillsManage:
        return const SkillsManagePage();
      case OxSubRouteId.about:
        return const AboutPage();
      case OxSubRouteId.agentTemplate:
        return const AgentTemplatePage();
      case OxSubRouteId.appearanceCenter:
        return AppearanceCenterPage(
          themeController: widget.providers.themeController,
          onMotionChanged: widget.providers.updateMotion,
        );
      case OxSubRouteId.appearanceThemeEditor:
        return const ThemeEditorPage();
      case OxSubRouteId.appearanceWallpaper:
        return const WallpaperPage();
      case OxSubRouteId.appearanceFont:
        return const FontSettingsPage();
      case OxSubRouteId.appearanceMotion:
        return const MotionSettingsPage();
      case OxSubRouteId.automationRules:
        return const AutomationRulesPage();
      case OxSubRouteId.externalConnections:
        return const ExternalConnectionsPage();
      case OxSubRouteId.terminal:
        return TerminalSessionPage(
          providers: widget.providers,
          controller: _terminalController,
        );
      case OxSubRouteId.terminalSettings:
        return const TerminalSettingsPage();
      case OxSubRouteId.terminalHistory:
        return const TerminalHistoryPage();
      case OxSubRouteId.fileTransfer:
        return const FileTransferPage();
      case OxSubRouteId.accessibility:
        return const AccessibilityPage();
      case OxSubRouteId.shortcuts:
        return const ShortcutsPage();
      case OxSubRouteId.updateCheck:
        return const UpdateCheckPage();
      case OxSubRouteId.feedbackLogs:
        return const FeedbackLogsPage();
      case OxSubRouteId.componentGallery:
        return const OxComponentGalleryPage();
      case OxSubRouteId.stateGallery:
        return const OxStateGalleryPage();
    }
  }

  Future<void> _openConnectionInspector(BuildContext context) async {
    final conn = widget.providers.connections;
    await OxSheet.show<void>(
      context,
      title: '全局连接与状态',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxListTile(
            title: '模型服务',
            subtitle: conn.modelService.name,
            trailing: const OxBadge(label: 'Gemini', tone: OxBadgeTone.success),
          ),
          OxListTile(
            title: '本地容器运行时',
            subtitle: conn.containerRuntime.name,
            trailing: const OxBadge(label: 'Docker', tone: OxBadgeTone.success),
          ),
          OxListTile(
            title: '局域网主机',
            subtitle: conn.lanHost.name,
            trailing: const OxBadge(label: '待重连', tone: OxBadgeTone.warning),
          ),
        ],
      ),
    );
  }

  void _cycleTheme() {
    final values = OxThemeVariant.values;
    final next =
        (widget.providers.themeController.value.index + 1) % values.length;
    widget.providers.themeController.select(values[next]);
  }

  String _tabLabel(OxMainTab tab) {
    switch (tab) {
      case OxMainTab.chat:
        return '对话';
      case OxMainTab.memory:
        return '记忆';
      case OxMainTab.life:
        return '生活';
      case OxMainTab.workspace:
        return '工作区';
      case OxMainTab.settings:
        return '设置';
    }
  }

  OxIconGlyph _tabGlyph(OxMainTab tab) {
    switch (tab) {
      case OxMainTab.chat:
        return OxIconGlyph.navChat;
      case OxMainTab.memory:
        return OxIconGlyph.navMemory;
      case OxMainTab.life:
        return OxIconGlyph.navLife;
      case OxMainTab.workspace:
        return OxIconGlyph.navWorkspace;
      case OxMainTab.settings:
        return OxIconGlyph.navSettings;
    }
  }
}
