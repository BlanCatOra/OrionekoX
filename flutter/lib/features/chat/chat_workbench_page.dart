import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_acoustic_call_sheet.dart';
import 'package:orionekox/features/chat/widgets/ox_lunar_horizon_watermark.dart';
import 'package:ox_glass/ox_glass.dart' show OxPaperNoiseOverlay, oxGlassEnabled;

class ChatWorkbenchPage extends StatefulWidget {
  const ChatWorkbenchPage({
    super.key,
    required this.providers,
    this.runtime,
    this.onOpenProviders,
    this.onOpenContextGov,
    this.onOpenToolChain,
    this.onOpenSessionSettings,
    this.onOpenTerminalFromToolCard,
    this.onOpenDevices,
    this.showTopBar = true,
    this.focusInputEpoch = 0,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController? runtime;
  final VoidCallback? onOpenProviders;
  final VoidCallback? onOpenContextGov;
  final VoidCallback? onOpenToolChain;
  final VoidCallback? onOpenSessionSettings;
  final void Function(String messageId, String sessionId)?
      onOpenTerminalFromToolCard;
  final VoidCallback? onOpenDevices;
  final bool showTopBar;
  final int focusInputEpoch;

  @override
  State<ChatWorkbenchPage> createState() => _ChatWorkbenchPageState();
}

class _ChatWorkbenchPageState extends State<ChatWorkbenchPage>
    with SingleTickerProviderStateMixin {
  static const List<String> _composerModes = <String>['对话', '命令', '审阅'];

  late final OxChatRuntimeController _runtime;
  late final bool _ownsRuntime;
  late final AnimationController _trayCtrl;
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();
  late final TextEditingController _inputCtrl;
  final Set<String> _expandedThinking = <String>{};
  final Set<String> _expandedToolCards = <String>{};
  final Set<String> _initialMessageIds = <String>{};
  bool _showSearch = false;
  bool _contextTrayOpen = false;
  String _searchQuery = '';
  bool _audioPlaying = false;
  bool _composerFocused = false;
  bool _scrolledAwayFromBottom = false;
  bool _jumpFabExpanded = true;
  double _lastScrollPixels = 0.0;
  bool _scrollFollowScheduled = false;
  int _modeIndex = 0;
  String _boundSessionId = '';

  @override
  void initState() {
    super.initState();
    _ownsRuntime = widget.runtime == null;
    _runtime = widget.runtime ??
        OxChatRuntimeController(
          appProviders: widget.providers,
          persistence: widget.providers.persistence,
          seedInitialDemo: false,
        );
    _trayCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 210),
      reverseDuration: const Duration(milliseconds: 150),
      value: 0.0,
    );
    _boundSessionId = _runtime.activeSessionId;
    _initialMessageIds.addAll(_runtime.messages.map((m) => m.id));
    _inputCtrl = TextEditingController(text: _runtime.currentDraft);
    _runtime.addListener(_onRuntimeTick);
    _scrollCtrl.addListener(_handleScroll);
    _inputFocusNode.addListener(_handleFocusChange);
  }

  void _onRuntimeTick() {
    if (!mounted ||
        _runtime.phase != OxStreamPhase.streaming ||
        _scrolledAwayFromBottom ||
        _scrollFollowScheduled) {
      return;
    }
    _scrollFollowScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollFollowScheduled = false;
      if (!mounted || _scrolledAwayFromBottom || !_scrollCtrl.hasClients) {
        return;
      }
      final pos = _scrollCtrl.position;
      if (pos.maxScrollExtent - pos.pixels > 2.0) {
        _scrollCtrl.jumpTo(pos.maxScrollExtent);
      }
    });
  }

  void _setContextTrayOpen(bool open) {
    if (_contextTrayOpen == open) return;
    setState(() => _contextTrayOpen = open);
    final motion = OxMotionScope.of(context);
    if (!motion.enabled || motion.reduceMotion) {
      _trayCtrl.value = open ? 1.0 : 0.0;
    } else if (open) {
      _trayCtrl.duration = motion.scale(const Duration(milliseconds: 210));
      _trayCtrl.animateTo(1.0, curve: Curves.easeOutBack);
    } else {
      _trayCtrl.reverseDuration = motion.scale(
        const Duration(milliseconds: 150),
      );
      _trayCtrl.animateTo(0.0, curve: Curves.easeInCubic);
    }
  }

  @override
  void didUpdateWidget(covariant ChatWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusInputEpoch != oldWidget.focusInputEpoch &&
        widget.focusInputEpoch > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _inputFocusNode.requestFocus();
        }
      });
    }
  }

  void _handleFocusChange() {
    final hasFocus = _inputFocusNode.hasFocus;
    if (mounted && _composerFocused != hasFocus) {
      setState(() => _composerFocused = hasFocus);
    }
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final away = (pos.maxScrollExtent - pos.pixels) > 140;
    final delta = pos.pixels - _lastScrollPixels;
    _lastScrollPixels = pos.pixels;
    var nextExpanded = _jumpFabExpanded;
    if (!away) {
      nextExpanded = true;
    } else if (delta < -6) {
      nextExpanded = false;
    } else if (delta > 6) {
      nextExpanded = true;
    }
    if ((away != _scrolledAwayFromBottom || nextExpanded != _jumpFabExpanded) &&
        mounted) {
      setState(() {
        _scrolledAwayFromBottom = away;
        _jumpFabExpanded = nextExpanded;
      });
    }
  }

  void _scrollToLatest() {
    if (!_scrollCtrl.hasClients) return;
    final motion = OxMotionScope.of(context);
    final target = _scrollCtrl.position.maxScrollExtent;
    if (!motion.physicsEnabled) {
      _scrollCtrl.jumpTo(target);
      return;
    }
    _scrollCtrl.animateTo(
      target,
      duration: motion.scale(const Duration(milliseconds: 260)),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _runtime.removeListener(_onRuntimeTick);
    _trayCtrl.dispose();
    _scrollCtrl.removeListener(_handleScroll);
    _inputFocusNode.removeListener(_handleFocusChange);
    _runtime.flushDraftNow();
    if (_ownsRuntime) {
      _runtime.dispose();
    }
    _scrollCtrl.dispose();
    _inputFocusNode.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  void _syncDraftInputOnSessionChange() {
    if (_boundSessionId == _runtime.activeSessionId) return;
    _boundSessionId = _runtime.activeSessionId;
    _initialMessageIds
      ..clear()
      ..addAll(_runtime.messages.map((m) => m.id));
    final nextDraft = _runtime.currentDraft;
    _inputCtrl.value = TextEditingValue(
      text: nextDraft,
      selection: TextSelection.collapsed(offset: nextDraft.length),
    );
  }

  List<OxChatMessage> get _searchHits {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return const <OxChatMessage>[];
    return _runtime.messages
        .where((m) => m.text.toLowerCase().contains(q))
        .toList();
  }

  void _jumpToMessage(String msgId) {
    final index = _runtime.messages.indexWhere((m) => m.id == msgId);
    if (index == -1) return;
    _runtime.highlightMessage(msgId);
    setState(() => _showSearch = false);
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        (index * 160.0).clamp(0.0, _scrollCtrl.position.maxScrollExtent),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _handleSend() async {
    final raw = _inputCtrl.text;
    if (raw.trim().isEmpty) return;
    final mode = _composerModes[_modeIndex];
    final prompt = mode == '对话' ? raw : '[$mode] $raw';
    final originSessionId = _runtime.activeSessionId;
    var clearedOnAccept = false;

    void clearOnceOnAccept() {
      if (clearedOnAccept) return;
      if (_runtime.streamingSessionId == originSessionId) {
        clearedOnAccept = true;
        if (_boundSessionId == originSessionId && _inputCtrl.text == raw) {
          _inputCtrl.clear();
        }
      }
    }

    _runtime.addListener(clearOnceOnAccept);
    try {
      await _runtime.sendMessageWithActiveConfig(prompt);
    } finally {
      _runtime.removeListener(clearOnceOnAccept);
    }
  }

  Future<void> _pickAttachment() async {
    final res = await OxFilePickerService().pickFiles();
    if (!mounted) return;
    if (res.outcome == OxPickOutcome.selected && res.files.isNotEmpty) {
      var added = 0;
      for (final file in res.files) {
        _runtime.addPendingAttachment(
          OxChatAttachment(
            id: 'att_${DateTime.now().microsecondsSinceEpoch}_$added',
            name: file.name,
            kind: _attachmentKindOf(file.name),
            sizeLabel: _formatBytes(file.sizeBytes),
            path: file.path,
            bytes: file.sizeBytes,
          ),
        );
        added += 1;
      }
      OxToast.show(context, '已添加 $added 个附件');
    } else if (res.message != null) {
      OxToast.show(context, res.message!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final effectiveBottom =
        keyboardBottom > bottomInset ? keyboardBottom : bottomInset;
    final composerReserve = 90.0 + effectiveBottom;

    final sp = t.spacing;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_runtime, widget.providers]),
      builder: (context, _) {
        _syncDraftInputOnSessionChange();
        final msgs = _runtime.messages;
        final body = Column(
          children: [
            if (widget.showTopBar) _buildTopBar(t),
            if (_showSearch) _buildSearchPanel(t),
            if (_runtime.multiSelect) _buildBatchBar(t),
            Expanded(
              child: Stack(
                children: [
                  if (t.id == 'orrery_astral') ...<Widget>[
                    Positioned.fill(
                      child: OxPaperNoiseOverlay(
                        opacity: 0.032,
                        grainColor: c.contentPrimary,
                        density: 180,
                      ),
                    ),
                    if (msgs.isEmpty)
                      Positioned.fill(
                        child: OxLunarHorizonWatermark(
                          inkColor: c.contentPrimary,
                          opacity: 0.065,
                        ),
                      ),
                  ],
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: msgs.isEmpty
                          ? LayoutBuilder(
                              builder: (ctx, constraints) {
                                final bottomPad = composerReserve +
                                    (_runtime.pendingAttachments.isNotEmpty
                                        ? 48
                                        : 0) +
                                    (_resolveFollowUpAction() != null ? 52 : 0);
                                return SingleChildScrollView(
                                  controller: _scrollCtrl,
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  padding: EdgeInsets.fromLTRB(
                                    sp.pageHorizontal,
                                    0,
                                    sp.pageHorizontal,
                                    bottomPad,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: math.max(
                                        0.0,
                                        constraints.maxHeight - bottomPad,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            _buildThreadHeader(
                                              t,
                                              hasMessages: false,
                                            ),
                                            if (widget.onOpenProviders != null)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 10,
                                                ),
                                                child:
                                                    _buildProviderSetupCard(t),
                                              ),
                                          ],
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 16,
                                          ),
                                          child: _buildEmptyHeroBlock(t),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 12,
                                          ),
                                          child: _buildEmptyQuickActions(t),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            )
                          : ListView.builder(
                              controller: _scrollCtrl,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: EdgeInsets.fromLTRB(
                                sp.pageHorizontal,
                                0,
                                sp.pageHorizontal,
                                composerReserve +
                                    (_runtime.pendingAttachments.isNotEmpty
                                        ? 48
                                        : 0) +
                                    (_resolveFollowUpAction() != null ? 52 : 0),
                              ),
                              itemCount: msgs.length + 1,
                              itemBuilder: (ctx, index) {
                                if (index == 0) {
                                  return _buildThreadHeader(
                                    t,
                                    hasMessages: true,
                                  );
                                }
                                final msg = msgs[index - 1];
                                final item = _buildMessageItem(t, msg);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: _initialMessageIds.contains(msg.id)
                                      ? item
                                      : _ChatMessageEntrance(
                                          key: ValueKey<String>(
                                              'enter_${msg.id}'),
                                          child: item,
                                        ),
                                );
                              },
                            ),
                    ),
                  ),
                  if (msgs.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: composerReserve + 8,
                      child: Center(
                        child: IgnorePointer(
                          ignoring: !_scrolledAwayFromBottom,
                          child: AnimatedOpacity(
                            duration: OxMotionScope.of(context).microDuration,
                            opacity: _scrolledAwayFromBottom ? 1.0 : 0.0,
                            child: AnimatedScale(
                              duration: OxMotionScope.of(context).microDuration,
                              curve: OxMotionSpec.microCurve,
                              scale: _scrolledAwayFromBottom ? 1.0 : 0.88,
                              child: OxScrollCollapseFab(
                                key: const ValueKey<String>(
                                  'chat_scroll_to_latest_fab',
                                ),
                                expanded: _jumpFabExpanded,
                                height: 38,
                                icon: Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 16,
                                  color: c.contentPrimary,
                                ),
                                label: '回到最新',
                                backgroundColor: c.surfaceElevated,
                                foregroundColor: c.contentPrimary,
                                borderColor: c.borderDefault,
                                shadowColor:
                                    c.shadowColor.withValues(alpha: 0.22),
                                onTap: _scrollToLatest,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: RepaintBoundary(
                      child: _buildFloatingComposerWrap(t),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        if (!widget.showTopBar) {
          return body;
        }

        return Scaffold(
          backgroundColor: c.canvas,
          resizeToAvoidBottomInset: false,
          body: OxPaperBackdrop(
            intensity: widget.providers.effectiveBackgroundIntensity('chat'),
            preset: widget.providers.wallpaperPreset,
            customImagePath: widget.providers.customWallpaperPath,
            blurRadius: widget.providers.wallpaperBlurRadius,
            child: SafeArea(bottom: false, child: body),
          ),
        );
      },
    );
  }

  Widget _buildThreadHeader(OxThemeTokens t, {required bool hasMessages}) {
    final c = t.colors;
    final modelLabel = _runtime.activeEffectiveModel.isEmpty
        ? '未选模型'
        : _runtime.activeEffectiveModel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openSessionSheet,
          child: Container(
            padding: EdgeInsets.fromLTRB(
              0,
              hasMessages ? 14 : 10,
              0,
              hasMessages ? 12 : 6,
            ),
            margin: EdgeInsets.only(bottom: hasMessages ? 12 : 4),
            decoration: hasMessages
                ? BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: c.border.withValues(alpha: 0.48),
                        width: 0.6,
                      ),
                    ),
                  )
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    _runtime.activeSession.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.resolvedPageTitle.copyWith(
                      fontSize: hasMessages ? 22 : 28,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.45,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: '当前模型与智能体：${_runtime.activeAgentLabel}，$modelLabel，点击切换',
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: t.id == 'terminal_mono' ? 218 : 196,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: t.id == 'terminal_mono' ? 10 : 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: c.borderDefault,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${_runtime.activeAgentLabel} · $modelLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.label.copyWith(
                              fontSize: t.id == 'terminal_mono' ? 11.5 : 12.5,
                              fontWeight: FontWeight.w500,
                              color: c.contentPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 15,
                          color: c.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: OxMotionScope.of(context)
              .scale(const Duration(milliseconds: 180)),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_runtime.lastErrorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildErrorBanner(t, _runtime.lastErrorMessage!),
                ),
              if (_runtime.phase == OxStreamPhase.reconnecting)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildReconnectBanner(t),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProviderSetupCard(OxThemeTokens t) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final activeAgent =
        widget.providers.resolveAgent(_runtime.activeSession.agentId);
    final boundProvider = widget.providers.resolveProviderForAgent(activeAgent);
    final providerReady = boundProvider?.isConfigured ?? false;
    final providerSummary = boundProvider == null
        ? '尚未配置模型端点与密钥'
        : (providerReady
            ? '${boundProvider.name} · ${_runtime.activeEffectiveModel}'
            : '${boundProvider.name} · 未配置密钥');
    final rawStatus = providerReady ? c.statusSuccess : c.statusWarning;
    final statusColor = isDark
        ? Color.lerp(rawStatus, const Color(0xFFFFFFFF), 0.16)!
        : Color.lerp(rawStatus, const Color(0xFF000000), 0.24)!;

    // 降权为轻量化状态条，避免在空态首屏抢夺主标题与引导区的第一眼权重
    return OxPressScale(
      pressedScale: 0.99,
      onTap: widget.onOpenProviders,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: c.surfaceSubtle.withValues(alpha: isDark ? 0.72 : 0.82),
          borderRadius: t.radius.controlBorderRadius,
          border: Border.all(
            color: c.borderDefault,
            width: 0.9,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              providerReady
                  ? Icons.check_circle_outline_rounded
                  : Icons.vpn_key_outlined,
              size: 18,
              color: c.contentSecondary,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '模型服务商与 API 密钥',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.body.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      color: c.contentPrimary,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    providerSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.bodyMuted.copyWith(
                      fontSize: 12.0,
                      height: 1.35,
                      color: c.contentSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: rawStatus.withValues(alpha: isDark ? 0.18 : 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 5.5,
                    height: 5.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    providerReady ? '已就绪' : '待配置',
                    style: t.typography.label.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: c.contentSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyHeroBlock(OxThemeTokens t) {
    final c = t.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: c.borderDefault,
                width: 1.0,
              ),
              boxShadow: t.resolvedCardShadows,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.chat_bubble_outline_rounded,
              size: 22,
              color: c.contentPrimary,
            ),
          ),
        ),
        const SizedBox(height: 16),
        OxStaggeredTitleReveal(
          transitionKey: _runtime.activeSession.id,
          lines: const <String>['当前会话暂无消息'],
          textAlign: TextAlign.center,
          style: t.typography.cardTitle.copyWith(
            fontSize: 16.5,
            fontWeight: FontWeight.w500,
            color: c.contentPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 276),
            child: Text(
              '输入问题、指令或通过下方快捷入口开始对话',
              textAlign: TextAlign.center,
              style: t.typography.bodyMuted.copyWith(
                fontSize: 13.5,
                height: 1.55,
                color: c.contentSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyQuickActions(OxThemeTokens t) {
    final c = t.colors;
    final quickActions =
        <({String label, IconData icon, VoidCallback onTap})>[
      (
        label: '命令协助',
        icon: Icons.code_rounded,
        onTap: () {
          setState(() => _modeIndex = 1);
          _inputFocusNode.requestFocus();
        },
      ),
      (
        label: '添加附件',
        icon: Icons.attach_file_rounded,
        onTap: _pickAttachment,
      ),
      if (widget.onOpenDevices != null)
        (
          label: '设备配对',
          icon: Icons.devices_outlined,
          onTap: widget.onOpenDevices!,
        ),
    ];

    return Row(
      children: [
        for (var i = 0; i < quickActions.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: OxPressScale(
              onTap: quickActions[i].onTap,
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(
                    color: c.borderDefault,
                    width: 1.0,
                  ),
                  boxShadow: t.resolvedCardShadows,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      quickActions[i].icon,
                      size: 16.5,
                      color: c.contentPrimary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        quickActions[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.body.copyWith(
                          fontSize: 13.0,
                          fontWeight: FontWeight.w500,
                          color: c.contentPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final modelLabel = _runtime.activeEffectiveModel.isEmpty
        ? '未配置模型'
        : _runtime.activeEffectiveModel;
    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openSessionSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _runtime.activeSession.title,
                    style: t.typography.topBarTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${_runtime.activeAgentLabel} · $modelLabel',
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          if (widget.onOpenSessionSettings != null)
            OxButton(
              label: '设置',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: widget.onOpenSessionSettings,
            ),
          OxButton(
            label: '上下文',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: widget.onOpenContextGov,
          ),
          OxButton(
            label: _showSearch ? '关闭' : '搜索',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: () => setState(() => _showSearch = !_showSearch),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(OxThemeTokens t, String errorText) {
    final sp = t.spacing;
    final hasRetryableUserMsg = _runtime.messages.any((m) => m.isUser);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: sp.md,
        vertical: sp.sm,
      ),
      decoration: BoxDecoration(
        color: t.colors.statusError.withValues(alpha: 0.09),
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(
          color: t.colors.statusError.withValues(alpha: 0.34),
          width: t.components.borderThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            errorText,
            style: t.typography.bodyMuted.copyWith(
              fontSize: 12.5,
              color: t.colors.statusError,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              if (hasRetryableUserMsg)
                OxButton(
                  label: '重试',
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    final lastUser = _runtime.messages.lastWhere(
                      (m) => m.isUser,
                    );
                    _runtime.lastErrorMessage = null;
                    _runtime.sendMessageWithActiveConfig(lastUser.text);
                  },
                ),
              if (widget.onOpenProviders != null)
                OxButton(
                  label: '配置模型',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: widget.onOpenProviders,
                ),
              OxButton(
                label: '关闭',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () {
                  _runtime.lastErrorMessage = null;
                  setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReconnectBanner(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm),
      decoration: BoxDecoration(
        color: t.colors.accentSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '流式连接已中断，已保留已生成文本',
              style: t.typography.bodyMuted.copyWith(
                fontSize: 12.5,
                color: t.colors.danger,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: sp.sm),
          OxButton(
            label: '断线重连',
            size: OxButtonSize.compact,
            onPressed: _runtime.reconnectStream,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchPanel(OxThemeTokens t) {
    final sp = t.spacing;
    final hits = _searchHits;
    return Container(
      padding: EdgeInsets.all(sp.sm),
      decoration: BoxDecoration(
        color: t.colors.surfaceSubtle,
        border: Border(bottom: BorderSide(color: t.colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxTextField(
            hint: '输入关键词搜索会话消息…',
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
          if (_searchQuery.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            if (hits.isEmpty)
              Text('未命中相关消息', style: t.typography.topBarSubtitle)
            else
              ...hits.take(3).map(
                    (h) => OxListTile(
                      title: h.text,
                      subtitle: '${h.timestampLabel} · 点击跳转定位',
                      onTap: () => _jumpToMessage(h.id),
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  Widget _buildBatchBar(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.xs,
      ),
      color: t.colors.accentSoft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '多选模式 · 已选 ${_runtime.selectedIds.length} 条',
              style: t.typography.label.copyWith(color: t.colors.accent),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OxButton(
            label: '全选',
            tone: OxButtonTone.ghost,
            onPressed: _runtime.selectAll,
          ),
          OxButton(
            label: '导出',
            tone: OxButtonTone.secondary,
            onPressed: _runtime.selectedIds.isEmpty
                ? null
                : () => _openExportSheet(selectedOnly: true),
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '删除',
            tone: OxButtonTone.danger,
            onPressed: _runtime.selectedIds.isEmpty
                ? null
                : () async {
                    final count = _runtime.selectedIds.length;
                    final confirmed = await OxDialog.confirm(
                      context,
                      title: '删除已选消息',
                      message: '将永久删除已选中的 $count 条消息，此操作不可恢复。',
                      confirmLabel: '确认删除',
                      destructive: true,
                    );
                    if (!confirmed || !mounted) return;
                    _runtime.deleteSelected();
                    OxToast.show(
                      context,
                      '已删除 $count 条消息',
                      tone: OxToastTone.success,
                    );
                  },
          ),
          OxButton(
            label: '退出',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _runtime.clearMultiSelect,
          ),
        ],
      ),
    );
  }

  Widget _buildMessageItem(OxThemeTokens t, OxChatMessage m) {
    final c = t.colors;
    final selected = _runtime.selectedIds.contains(m.id);
    final isHighlighted = _runtime.highlightedMessageId == m.id;

    if (m.isUser) {
      final bubbleColor = selected || isHighlighted
          ? c.selectionBg
          : c.readingSurface;
      return GestureDetector(
        onLongPress: () => _openMessageActionsSheet(m),
        onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(
                MediaQuery.sizeOf(context).width * 0.84,
                350,
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(5),
                ),
                border: selected || isHighlighted
                    ? Border.all(color: c.brandPrimary, width: 1.2)
                    : Border.all(color: c.borderSubtle, width: 0.7),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.text.isEmpty ? '…' : m.text,
                    style: t.typography.resolvedBodyReading.copyWith(
                      fontSize: 15,
                      height: 1.65,
                    ),
                  ),
                  if (m.attachments.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildAttachmentsWrap(t, m.attachments),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final thinkingOpen = _expandedThinking.contains(m.id);
    final toolOpen = _expandedToolCards.contains(m.id);

    final showLeftBar = selected || (isHighlighted && m.toolChain.isEmpty);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _openMessageActionsSheet(m),
      onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
      child: Container(
        width: double.infinity,
        padding: showLeftBar
            ? const EdgeInsets.only(left: 12)
            : EdgeInsets.zero,
        decoration: showLeftBar
            ? BoxDecoration(
                border: Border(left: BorderSide(color: c.accent, width: 2)),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (m.thinkingText.isNotEmpty) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  thinkingOpen
                      ? _expandedThinking.remove(m.id)
                      : _expandedThinking.add(m.id);
                }),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.borderSubtle, width: 0.9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedRotation(
                          turns: thinkingOpen ? 0.25 : 0.0,
                          duration: OxMotionScope.of(context).microDuration,
                          curve: OxMotionSpec.microCurve,
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: c.contentSecondary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          thinkingOpen ? '思考过程 · 收起' : '思考过程 · 展开',
                          style: t.typography.label.copyWith(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w500,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              OxCollapsible(
                expanded: thinkingOpen,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(10),
                      bottomRight: Radius.circular(10),
                    ),
                    border: Border(
                      left: BorderSide(color: c.borderStrong, width: 1.6),
                    ),
                  ),
                  child: Text(
                    m.thinkingText,
                    style: t.typography.bodyMuted.copyWith(
                      fontSize: 13.0,
                      height: 1.55,
                      color: c.contentSecondary,
                    ),
                  ),
                ),
              ),
            ],
            if (m.toolChain.isNotEmpty) ...[
              _buildToolCallCard(
                t,
                m,
                expanded: toolOpen,
                highlighted: isHighlighted,
                onToggle: () => setState(() {
                  toolOpen
                      ? _expandedToolCards.remove(m.id)
                      : _expandedToolCards.add(m.id);
                }),
              ),
              if (m.text.isNotEmpty) const SizedBox(height: 12),
            ],
            if (m.text.isNotEmpty || m.toolChain.isEmpty)
              _EditorialMarkdownText(
                text: m.text.isEmpty ? '…' : m.text,
                baseStyle: t.typography.resolvedBodyReading.copyWith(
                  fontSize: 15.5,
                  height: 1.72,
                ),
                codeBg: c.surfaceMuted,
                codeFg: c.contentPrimary,
                borderColor: c.border,
                mutedColor: c.inkMuted,
                monoStyle: t.typography.mono,
              ),
            if (m.attachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              _buildAttachmentsWrap(t, m.attachments),
            ],
            if (m.approvalStatus == OxApprovalStatus.pending) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  OxButton(
                    label: '批准执行',
                    onPressed: () => _runtime.resolveApproval(
                      m.id,
                      OxApprovalStatus.approved,
                    ),
                  ),
                  OxButton(
                    label: '拒绝',
                    tone: OxButtonTone.danger,
                    onPressed: () => _runtime.resolveApproval(
                      m.id,
                      OxApprovalStatus.rejected,
                    ),
                  ),
                ],
              ),
            ] else if (m.approvalStatus != null) ...[
              const SizedBox(height: 6),
              OxBadge(
                label: '审批: ${m.approvalStatus!.name}',
                tone: m.approvalStatus == OxApprovalStatus.approved
                    ? OxBadgeTone.success
                    : OxBadgeTone.warning,
              ),
            ],
            if (m.branches.length > 1) ...[
              const SizedBox(height: 8),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openBranchesSheet(m),
                child: OxBadge(
                  label: '分支 ${m.branchIndex + 1}/${m.branches.length}',
                  tone: OxBadgeTone.accent,
                ),
              ),
            ],
            if (!m.isUser &&
                m.text.trim().isNotEmpty &&
                _runtime.phase != OxStreamPhase.streaming) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OxCopyFeedbackButton.clipboard(
                    textToCopy: m.text,
                    semanticLabel: '复制回答',
                    copiedLabel: '已复制',
                    badgeBackgroundColor: c.contentPrimary,
                    badgeTextColor: c.surface,
                    idleIcon: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.content_copy_rounded,
                            size: 13.5,
                            color: c.contentSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '复制回答',
                            style: t.typography.label.copyWith(
                              fontSize: 11.5,
                              color: c.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    copiedIcon: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_rounded,
                            size: 13.5,
                            color: c.statusSuccess,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '已复制',
                            style: t.typography.label.copyWith(
                              fontSize: 11.5,
                              color: c.statusSuccess,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    m.timestampLabel,
                    style: t.typography.mono.copyWith(
                      fontSize: 10.5,
                      color: c.contentSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildToolCallCard(
    OxThemeTokens t,
    OxChatMessage m, {
    required bool expanded,
    required bool highlighted,
    required VoidCallback onToggle,
  }) {
    final c = t.colors;
    final steps = m.toolChain;
    final first = steps.first;
    final hasFailure = steps.any((s) => s.resolvedOutcome.isFailure);
    final allDone = steps.every((s) => s.resolvedOutcome.isTerminal);

    final firstFailure =
        hasFailure ? steps.firstWhere((s) => s.resolvedOutcome.isFailure) : null;
    final conciseErr = firstFailure?.outputSummary.trim() ?? '';
    final statusLabel = firstFailure != null
        ? (conciseErr.isNotEmpty &&
                conciseErr.length <= 14 &&
                !conciseErr.contains('\n')
            ? conciseErr
            : firstFailure.resolvedOutcome.label)
        : (allDone ? '已完成' : '执行中');
    final statusColor = hasFailure ? c.statusError : c.statusSuccess;

    final titleLabel = steps.length == 1
        ? first.toolName
        : '${first.toolName} 等 ${steps.length} 步';

    final cardBg = expanded ? c.surfaceElevated : c.surface;
    final cardBorder = highlighted ? c.brandPrimary : c.borderDefault;

    return _OriginPulseWrapper(
      highlighted: highlighted,
      accent: c.accent,
      child: AnimatedContainer(
        duration:
            OxMotionScope.of(context).scale(const Duration(milliseconds: 220)),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: cardBorder,
            width: highlighted ? 1.4 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggle,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: expanded
                                    ? c.brandPrimary
                                    : c.surfaceMuted,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '>_',
                                style: t.typography.mono.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: expanded ? c.accentOn : c.inkSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    titleLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        t.typography.resolvedBodyReading.copyWith(
                                      fontSize: 13.5,
                                      height: 1.3,
                                      color: c.inkSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    statusLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        t.typography.resolvedBodyReading.copyWith(
                                      fontSize: 11.5,
                                      height: 1.25,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: AnimatedRotation(
                                turns: expanded ? 0.25 : 0.0,
                                duration: OxMotionScope.of(context)
                                    .scale(const Duration(milliseconds: 200)),
                                curve: Curves.easeOutCubic,
                                child: OxIcon(
                                  OxIconGlyph.chevronRight,
                                  size: 13,
                                  color: c.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (widget.onOpenTerminalFromToolCard != null)
                  OxPressScale(
                    child: Semantics(
                      button: true,
                      label: '打开终端',
                      child: Material(
                        color: c.surfaceTinted,
                        borderRadius: BorderRadius.circular(9),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => widget.onOpenTerminalFromToolCard!(
                            m.id,
                            _runtime.activeSessionId,
                          ),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: 44,
                              minWidth: 64,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: c.borderDefault,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '终端 ↗',
                              style: t.typography.resolvedBodyReading.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: c.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          OxCollapsible(
            expanded: expanded,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tc in steps) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 15,
                            height: 15,
                            margin: const EdgeInsets.only(top: 2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: tc.resolvedOutcome.isFailure
                                  ? c.accentSoft
                                  : c.success.withValues(alpha: 0.14),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              tc.resolvedOutcome.isFailure ? '!' : '✓',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: tc.resolvedOutcome.isFailure
                                    ? c.accent
                                    : c.success,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tc.toolName,
                                  style: t.typography.body.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (tc.argsSummary.isNotEmpty)
                                  Text(
                                    tc.argsSummary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.mono.copyWith(
                                      fontSize: 11,
                                      color: c.inkSecondary,
                                    ),
                                  ),
                                if (tc.outputSummary.isNotEmpty)
                                  Text(
                                    tc.outputSummary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.mono.copyWith(
                                      fontSize: 11,
                                      color: c.inkMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${tc.durationMs}ms',
                            style: t.typography.resolvedTimestamp.copyWith(
                              fontSize: 10.5,
                              fontFeatures: const [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (widget.onOpenToolChain != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onOpenToolChain,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '查看执行链详情 ›',
                            style: t.typography.bodyMuted.copyWith(
                              fontSize: 12,
                              color: c.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildAttachmentsWrap(
    OxThemeTokens t,
    List<OxChatAttachment> attachments,
  ) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: attachments.map((att) {
        if (att.kind == OxAttachmentKind.image) {
          return OxExpandableImage(
            title: att.name,
            subtitle: att.sizeLabel,
            imagePath: att.path,
            width: 120,
            height: 82,
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openAttachmentPreview(att),
          child: OxBadge(
            label: '${att.kind.name.toUpperCase()}: ${att.name}',
            tone: OxBadgeTone.neutral,
          ),
        );
      }).toList(),
    );
  }

  Widget _buildFloatingComposerWrap(OxThemeTokens t) {
    final c = t.colors;
    final isLight = t.brightness == Brightness.light;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final effectiveBottomPad = keyboardBottom > 0 ? keyboardBottom : bottomPad;
    final streaming = _runtime.phase == OxStreamPhase.streaming;
    final mode = _composerModes[_modeIndex];

    final hint = mode == '命令'
        ? '输入本机命令并交由 Agent 执行…'
        : (mode == '审阅' ? '输入待核对的配置或日志问题…' : '输入消息或本机指令…');

    final capsuleBg = t.glass.blurSigma > 0 ? c.glassTint : c.surface;
    final capsuleBorder = _composerFocused
        ? c.brandPrimary.withValues(alpha: isLight ? 0.42 : 0.52)
        : (_scrolledAwayFromBottom ? c.borderStrong : c.glassBorder);

    final capsuleContent = AnimatedContainer(
      duration: OxMotionScope.of(context)
          .scale(const Duration(milliseconds: 180)),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
      decoration: BoxDecoration(
        color: capsuleBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: capsuleBorder,
          width: _composerFocused ? 1.15 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: '展开输入工具',
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => _setContextTrayOpen(!_contextTrayOpen),
              onLongPress: _pickAttachment,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: AnimatedContainer(
                    duration: OxMotionScope.of(context)
                        .scale(const Duration(milliseconds: 180)),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _contextTrayOpen ? c.accentSoft : c.surfaceSubtle,
                      border: Border.all(
                        color: _contextTrayOpen
                            ? c.brandPrimary.withValues(alpha: 0.34)
                            : c.borderDefault,
                        width: 0.9,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: AnimatedRotation(
                      turns: _contextTrayOpen ? 0.125 : 0.0,
                      duration: OxMotionScope.of(context)
                          .scale(const Duration(milliseconds: 180)),
                      child: Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: _contextTrayOpen ? c.brandPrimary : c.contentPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: '切换输入模式',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => setState(() {
                _modeIndex = (_modeIndex + 1) % _composerModes.length;
              }),
              child: Container(
                constraints: const BoxConstraints(minHeight: 34, minWidth: 56),
                padding: const EdgeInsets.fromLTRB(10, 5, 7, 5),
                decoration: BoxDecoration(
                  color: c.surfaceMuted.withValues(alpha: isLight ? 0.85 : 0.72),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OxInlineTextMorph(
                      text: mode,
                      style: t.typography.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 14,
                      color: c.contentSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 1.0,
            height: 20,
            color: c.contentPrimary.withValues(alpha: 0.12),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              focusNode: _inputFocusNode,
              controller: _inputCtrl,
              onTap: () {
                if (_contextTrayOpen) {
                  _setContextTrayOpen(false);
                }
              },
              onChanged: (v) {
                _runtime.saveDraft(v);
                setState(() {});
              },
              onSubmitted: (_) {
                if (!streaming) _handleSend();
              },
              style: t.typography.body.copyWith(
                fontSize: 15,
                height: 1.35,
                color: c.contentPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: t.typography.bodyMuted.copyWith(
                  fontSize: 14.5,
                  color: isLight
                      ? c.contentSecondary
                      : c.contentPrimary.withValues(alpha: 0.58),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Builder(
            builder: (_) {
              final canSend = _inputCtrl.text.trim().isNotEmpty ||
                  _runtime.pendingAttachments.isNotEmpty;
              final btnBg = streaming
                  ? c.statusError
                  : (canSend
                      ? c.brandPrimary
                      : Color.lerp(
                          c.surfaceMuted,
                          c.contentPrimary,
                          isLight ? 0.05 : 0.08,
                        )!);
              final iconFg = (streaming || canSend)
                  ? c.accentOn
                  : c.contentPrimary.withValues(alpha: isLight ? 0.48 : 0.56);
              final Border? btnBorder = (streaming || canSend)
                  ? null
                  : Border.all(
                      color: c.borderStrong.withValues(
                        alpha: isLight ? 0.44 : 0.48,
                      ),
                      width: 1.0,
                    );
              return OxPressScale(
                child: Semantics(
                  button: true,
                  enabled: streaming || canSend,
                  label: streaming ? '停止生成' : '发送',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: streaming ? _runtime.stopStream : _handleSend,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: OxMotionScope.of(context).microDuration,
                          curve: OxMotionSpec.microCurve,
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: btnBg,
                            border: btnBorder,
                          ),
                          alignment: Alignment.center,
                          child: streaming
                              ? Icon(Icons.stop_rounded, size: 18, color: iconFg)
                              : Icon(Icons.arrow_upward_rounded,
                                  size: 18, color: iconFg),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    final blurredCapsule = (oxGlassEnabled && t.glass.blurSigma > 0)
        ? ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: isLight ? 5.5 : 7.5,
                sigmaY: isLight ? 5.5 : 7.5,
              ),
              child: Stack(
                children: [
                  capsuleContent,
                  Positioned(
                    top: 0,
                    left: 22,
                    right: 22,
                    child: IgnorePointer(
                      child: Container(
                        height: 1,
                        color: c.glassHighlight.withValues(alpha: 0.82),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : capsuleContent;

    final glassCapsule = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: c.shadowColor.withValues(
              alpha: _scrolledAwayFromBottom ? 0.20 : 0.14,
            ),
            blurRadius: 24,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: blurredCapsule,
    );

    final followUpAction = _resolveFollowUpAction();

    return Container(
      padding: EdgeInsets.fromLTRB(
        t.spacing.pageHorizontal,
        14,
        t.spacing.pageHorizontal,
        effectiveBottomPad + 10,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            c.canvas.withValues(alpha: 0.0),
            c.canvas.withValues(alpha: 0.88),
          ],
          stops: const [0.0, 0.72],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedBuilder(
            animation: _trayCtrl,
            builder: (context, trayChild) {
              final v = _trayCtrl.value;
              if (v <= 0.001) return const SizedBox.shrink();
              final fade = v.clamp(0.0, 1.0);
              final scale = 0.90 + 0.10 * v;
              return ClipRect(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  heightFactor: fade,
                  child: Opacity(
                    opacity: fade,
                    child: Transform.scale(
                      alignment: Alignment.bottomLeft,
                      scale: scale,
                      child: trayChild,
                    ),
                  ),
                ),
              );
            },
            child: _buildGlassContextTray(t),
          ),
          if (followUpAction != null && !_contextTrayOpen)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: _buildFollowUpActionPill(t, followUpAction),
              ),
            ),
          if (_runtime.pendingAttachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final att in _runtime.pendingAttachments)
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            att.name,
                            style: t.typography.bodyMuted.copyWith(fontSize: 12),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                _runtime.removePendingAttachment(att.id),
                            child: Icon(
                              Icons.close,
                              size: 14,
                              color: c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (streaming)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 10, right: 10),
              child: Row(
                children: [
                  OxDotMatrixPulse(color: c.accent, dotSize: 4.5),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _runtime.activeEffectiveModel.isEmpty
                          ? '正在流式生成…'
                          : '正在使用 ${_runtime.activeEffectiveModel} 生成…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.topBarSubtitle,
                    ),
                  ),
                ],
              ),
            ),
          glassCapsule,
        ],
      ),
    );
  }

  ({String label, VoidCallback onTap})? _resolveFollowUpAction() {
    final msgs = _runtime.messages;
    if (msgs.isEmpty) return null;
    for (var i = msgs.length - 1; i >= 0; i--) {
      final m = msgs[i];
      if (m.isUser || m.toolChain.isEmpty) continue;
      final failed = m.toolChain.where((s) => s.resolvedOutcome.isFailure);
      if (failed.isEmpty) return null;
      final combined = <String>[
        m.text,
        for (final s in failed) s.toolName,
        for (final s in failed) s.argsSummary,
        for (final s in failed) s.outputSummary,
      ].join(' ');
      final needsPair = RegExp(
        r'(配对|令牌|密钥|握手|token|auth|ssh)',
        caseSensitive: false,
      ).hasMatch(combined);
      if (needsPair && widget.onOpenDevices != null) {
        final hasNas = combined.toUpperCase().contains('NAS');
        return (
          label: hasNas ? '重新配对 NAS' : '重新配对设备',
          onTap: widget.onOpenDevices!,
        );
      }
      if (widget.onOpenTerminalFromToolCard != null) {
        return (
          label: '在终端排查',
          onTap: () => widget.onOpenTerminalFromToolCard!(
            m.id,
            _runtime.activeSessionId,
          ),
        );
      }
      return null;
    }
    return null;
  }

  Widget _buildFollowUpActionPill(
    OxThemeTokens t,
    ({String label, VoidCallback onTap}) action,
  ) {
    final c = t.colors;
    final isLight = t.brightness == Brightness.light;
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isLight ? c.surfaceTinted : c.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: c.borderStrong,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            action.label,
            style: t.typography.resolvedBodyReading.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: c.accentInk,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '›',
            style: t.typography.resolvedBodyReading.copyWith(
              fontSize: 14,
              color: c.accentInk,
            ),
          ),
        ],
      ),
    );

    return OxPressScale(
      onTap: action.onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: c.shadowColor,
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: (!isLight && oxGlassEnabled && t.glass.blurSigma > 0)
            ? ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: pill,
                ),
              )
            : pill,
      ),
    );
  }

  Widget _buildGlassContextTray(OxThemeTokens t) {
    final c = t.colors;
    final trayActions = <({String label, OxIconGlyph icon, VoidCallback onTap})>[
      (
        label: '添加附件',
        icon: OxIconGlyph.add,
        onTap: () {
          _setContextTrayOpen(false);
          _pickAttachment();
        },
      ),
      (
        label: '模型与智能体',
        icon: OxIconGlyph.navChat,
        onTap: () {
          _setContextTrayOpen(false);
          _openSessionSheet();
        },
      ),
      (
        label: '会话设置',
        icon: OxIconGlyph.navSettings,
        onTap: () {
          _setContextTrayOpen(false);
          (widget.onOpenSessionSettings ?? _openSessionSheet)();
        },
      ),
      (
        label: '实时语音线',
        icon: OxIconGlyph.sparkle,
        onTap: () {
          _setContextTrayOpen(false);
          OxAcousticCallSheet.show(
            context,
            agentName: _runtime.activeAgentLabel,
            callSequence: _runtime.sessions.length,
          );
        },
      ),
      (
        label: '清空草稿',
        icon: OxIconGlyph.close,
        onTap: () {
          _setContextTrayOpen(false);
          _inputCtrl.clear();
          _runtime.saveDraft('');
        },
      ),
    ];

    final trayCard = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.glassTint,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: c.glassBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: c.shadowColor,
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in trayActions)
            OxPressScale(
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: item.onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.borderDefault),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OxIcon(item.icon, size: 14, color: c.brandPrimary),
                      const SizedBox(width: 6),
                      Text(
                        item.label,
                        style: t.typography.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: c.contentPrimary,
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

    if (oxGlassEnabled && t.glass.blurSigma > 0) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.glassTint,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: c.glassBorder,
                ),
              ),
              child: trayCard.child,
            ),
          ),
        ),
      );
    }
    return trayCard;
  }

  Future<void> _openMessageActionsSheet(OxChatMessage m) async {
    await OxSheet.show<void>(
      context,
      title: m.isUser ? '消息操作' : '回复操作',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxListTile(
            title: '查看消息详情',
            onTap: () {
              Navigator.of(context).pop();
              _openMessageDetailSheet(m);
            },
          ),
          OxListTile(
            title: '编辑内容',
            onTap: () {
              Navigator.of(context).pop();
              _openEditMessageSheet(m);
            },
          ),
          OxListTile(
            title: '引用到输入框',
            onTap: () {
              Navigator.of(context).pop();
              _inputCtrl.text = '> ${m.text}\n';
              _runtime.saveDraft(_inputCtrl.text);
            },
          ),
          if (!m.isUser)
            OxListTile(
              title: '重新生成',
              onTap: () {
                Navigator.of(context).pop();
                _runtime.regenerateMessage(m.id);
              },
            ),
          OxListTile(
            title: '进入多选模式',
            onTap: () {
              Navigator.of(context).pop();
              _runtime.enterMultiSelect(m.id);
            },
          ),
          OxListTile(
            title: '删除消息',
            destructive: true,
            showDivider: false,
            onTap: () async {
              Navigator.of(context).pop();
              final confirmed = await OxDialog.confirm(
                context,
                title: '删除消息',
                message: '将永久删除该条消息，此操作不可恢复。',
                confirmLabel: '确认删除',
                destructive: true,
              );
              if (!confirmed || !mounted) return;
              _runtime.deleteMessage(m.id);
              OxToast.show(context, '已删除消息', tone: OxToastTone.success);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openSessionSheet() async {
    await OxSheet.show<void>(
      context,
      title: '会话、智能体与模型',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: _runtime.activeSession.title),
        ],
        builder: (_, ctrls) {
          final renameCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final c = t.colors;
              final agents = widget.providers.agents;
              final activeAgent =
                  widget.providers.resolveAgent(_runtime.activeSession.agentId);
              final boundProvider =
                  widget.providers.resolveProviderForAgent(activeAgent);
              final availableModels = boundProvider?.models ?? const <String>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: OxTextField(
                          controller: renameCtrl,
                          label: '会话标题',
                        ),
                      ),
                      const SizedBox(width: 8),
                      OxButton(
                        label: '保存',
                        size: OxButtonSize.compact,
                        onPressed: () {
                          _runtime.renameActiveSession(renameCtrl.text);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('智能体', style: t.typography.label),
                  const SizedBox(height: 6),
                  OxChoiceChipGroup<String>(
                    items: agents
                        .map((ag) => OxSegmentItem(value: ag.id, label: ag.name))
                        .toList(),
                    selectedValue: _runtime.activeSession.agentId,
                    onChanged: (agId) {
                      _runtime.updateActiveSessionBinding(agentId: agId);
                      setSheetState(() {});
                    },
                  ),
                  if (availableModels.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text('会话模型', style: t.typography.label),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '切换后对下一条消息生效',
                            style: t.typography.topBarSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    OxChoiceChipGroup<String>(
                      items: <String>['', ...availableModels]
                          .map(
                            (m) => OxSegmentItem(
                              value: m,
                              label: m.isEmpty ? '跟随默认' : m,
                            ),
                          )
                          .toList(),
                      selectedValue: _runtime.activeSession.modelOverride,
                      onChanged: (m) {
                        _runtime.updateActiveSessionBinding(modelOverride: m);
                        setSheetState(() {});
                        OxToast.show(
                          context,
                          m.isEmpty
                              ? '已恢复跟随默认模型，下一条消息起生效'
                              : '已切换为 $m，下一条消息起生效',
                          tone: OxToastTone.info,
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OxButton(
                        label: '新建会话',
                        size: OxButtonSize.compact,
                        onPressed: () {
                          _runtime.createSession(
                            '新对话 ${_runtime.sessions.length + 1}',
                          );
                          _syncDraftInputOnSessionChange();
                          Navigator.of(ctx).pop();
                        },
                      ),
                      if (widget.onOpenProviders != null)
                        OxButton(
                          label: '模型与 API 密钥',
                          tone: OxButtonTone.tintedCapsule,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            widget.onOpenProviders!();
                          },
                        ),
                      OxButton(
                        label: '导出会话',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openExportSheet();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('全部会话', style: t.typography.label),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < _runtime.sessions.length; i++) ...[
                          OxListTile(
                            title: _runtime.sessions[i].title,
                            subtitle:
                                '${widget.providers.resolveAgent(_runtime.sessions[i].agentId).name} · ${_runtime.sessions[i].updatedAt}',
                            selected: _runtime.sessions[i].id ==
                                _runtime.activeSessionId,
                            showDivider: i < _runtime.sessions.length - 1,
                            trailing: _runtime.sessions[i].id ==
                                    _runtime.activeSessionId
                                ? const OxBadge(
                                    label: '当前',
                                    tone: OxBadgeTone.accent,
                                  )
                                : OxButton(
                                    label: '删除',
                                    tone: OxButtonTone.ghost,
                                    size: OxButtonSize.compact,
                                    onPressed: () async {
                                      final targetSession = _runtime.sessions[i];
                                      final confirmed = await OxDialog.confirm(
                                        ctx,
                                        title: '删除对话',
                                        message:
                                            '将永久删除「${targetSession.title}」及全部消息记录，此操作不可恢复。',
                                        confirmLabel: '确认删除',
                                        destructive: true,
                                      );
                                      if (!confirmed || !mounted) return;
                                      _runtime.deleteSession(targetSession.id);
                                      _syncDraftInputOnSessionChange();
                                      if (ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      }
                                      OxToast.show(
                                        context,
                                        '已删除对话「${targetSession.title}」',
                                        tone: OxToastTone.success,
                                      );
                                    },
                                  ),
                            onTap: () {
                              _runtime.switchSession(_runtime.sessions[i].id);
                              _syncDraftInputOnSessionChange();
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openBranchesSheet(OxChatMessage m) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '消息分支并排对比 (${m.branches.length})',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(m.branches.length, (i) {
          final active = i == m.branchIndex;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OxCard(
              highlighted: active,
              onTap: () {
                _runtime.selectBranch(m.id, i);
                Navigator.of(context).pop();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('版本 ${i + 1}', style: t.typography.cardTitle),
                      ),
                      OxBadge(
                        label: active ? '当前使用' : '切换',
                        tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(m.branches[i], style: t.typography.bodyMuted),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Future<void> _openAttachmentPreview(OxChatAttachment att) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '附件预览 · ${att.name}',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxBadge(label: '${att.kind.name} · ${att.sizeLabel}'),
              const SizedBox(height: 12),
              if (att.kind == OxAttachmentKind.image)
                Container(
                  height: 140,
                  width: double.infinity,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.cardBorderRadius,
                    border: Border.all(color: t.colors.border),
                  ),
                  child: Text('图片预览画布 (${att.name})', style: t.typography.bodyMuted),
                )
              else if (att.kind == OxAttachmentKind.audio)
                Row(
                  children: [
                    OxButton(
                      label: _audioPlaying ? '暂停播放' : '播放录音',
                      onPressed: () =>
                          setSheetState(() => _audioPlaying = !_audioPlaying),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '时长 ${att.durationLabel ?? '00:00'}',
                        style: t.typography.mono,
                      ),
                    ),
                  ],
                )
              else
                Text('文件已校验，支持导出到本地工作区。', style: t.typography.body),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openMessageDetailSheet(OxChatMessage m) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '消息详情 · ${m.id}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxBadge(label: '输入 ${m.inputTokens} tok'),
              OxBadge(label: '输出 ${m.outputTokens} tok', tone: OxBadgeTone.accent),
              OxBadge(label: '耗时 ${m.latencyMs}ms', tone: OxBadgeTone.success),
            ],
          ),
          const SizedBox(height: 12),
          Text('原始 Markdown', style: t.typography.label),
          const SizedBox(height: 4),
          Text(
            m.rawMarkdown.isEmpty ? m.text : m.rawMarkdown,
            style: t.typography.mono,
          ),
          if (m.toolChain.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('工具调用链 (${m.toolChain.length})', style: t.typography.label),
            ...m.toolChain.map(
              (tc) => Text(
                '• ${tc.toolName}: ${tc.argsSummary} -> ${tc.outputSummary}',
                style: t.typography.bodyMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openEditMessageSheet(OxChatMessage m) async {
    await OxSheet.show<void>(
      context,
      title: '编辑消息',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: m.text),
        ],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls.first;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(controller: ctrl, maxLines: 4),
              const SizedBox(height: 12),
              OxButton(
                label: '保存修改',
                expanded: true,
                onPressed: () {
                  _runtime.editMessage(m.id, ctrl.text);
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openExportSheet({bool selectedOnly = false}) async {
    final t = OxThemeScope.of(context);
    OxExportFormat format = OxExportFormat.markdown;
    await OxSheet.show<void>(
      context,
      title: selectedOnly ? '批量导出已选消息' : '导出当前会话',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final preview = _runtime.exportMessages(
            format,
            selectedOnly: selectedOnly,
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxSegmentedControl<OxExportFormat>(
                items: const [
                  OxSegmentItem(
                    value: OxExportFormat.markdown,
                    label: 'Markdown',
                  ),
                  OxSegmentItem(
                    value: OxExportFormat.json,
                    label: 'JSON',
                  ),
                ],
                selectedValue: format,
                onChanged: (next) => setSheetState(() => format = next),
              ),
              const SizedBox(height: 12),
              Text(
                preview,
                style: t.typography.mono,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );
        },
      ),
    );
  }

  OxAttachmentKind _attachmentKindOf(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif')) {
      return OxAttachmentKind.image;
    }
    if (lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.ogg')) {
      return OxAttachmentKind.audio;
    }
    return OxAttachmentKind.file;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// 轻量纸墨阅读 Markdown 渲染：支持段落、加粗、行内代码、围栏代码块（一键复制）与双栏细线摘要表。
class _EditorialMarkdownText extends StatelessWidget {
  const _EditorialMarkdownText({
    required this.text,
    required this.baseStyle,
    required this.codeBg,
    required this.codeFg,
    required this.borderColor,
    required this.mutedColor,
    required this.monoStyle,
  });

  final String text;
  final TextStyle baseStyle;
  final Color codeBg;
  final Color codeFg;
  final Color borderColor;
  final Color mutedColor;
  final TextStyle monoStyle;

  @override
  Widget build(BuildContext context) {
    final segments = _splitSegments(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          segments[i],
        ],
      ],
    );
  }

  List<Widget> _splitSegments(String source) {
    final out = <Widget>[];
    final fencePattern = RegExp(r'```([^\n`]*)\n([\s\S]*?)```', multiLine: true);
    var cursor = 0;
    for (final match in fencePattern.allMatches(source)) {
      if (match.start > cursor) {
        final prose = source.substring(cursor, match.start).trim();
        if (prose.isNotEmpty) {
          out.addAll(_buildProseBlocks(prose));
        }
      }
      final lang = (match.group(1) ?? '').trim();
      final body = (match.group(2) ?? '').trimRight();
      out.add(_buildCodeFence(lang, body));
      cursor = match.end;
    }
    if (cursor < source.length) {
      final tail = source.substring(cursor).trim();
      if (tail.isNotEmpty) {
        out.addAll(_buildProseBlocks(tail));
      }
    }
    if (out.isEmpty) {
      out.add(_buildLine(source));
    }
    return out;
  }

  List<Widget> _buildProseBlocks(String prose) {
    final blocks = prose.split(RegExp(r'\n{2,}'));
    return <Widget>[
      for (final block in blocks)
        if (block.trim().isNotEmpty) _buildBlock(block),
    ];
  }

  Widget _buildCodeFence(String lang, String code) {
    return Builder(
      builder: (context) {
        final c = OxThemeScope.of(context).colors;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: Row(
                  children: [
                    Text(
                      lang.isEmpty ? 'code' : lang,
                      style: monoStyle.copyWith(
                        fontSize: 11,
                        color: mutedColor,
                      ),
                    ),
                    const Spacer(),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: code,
                      semanticLabel: '复制代码片段',
                      copiedLabel: '已复制',
                      badgeBackgroundColor: c.contentPrimary,
                      badgeTextColor: c.surface,
                      idleIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.content_copy_rounded,
                            size: 13,
                            color: mutedColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '复制',
                            style: baseStyle.copyWith(
                              fontSize: 11.5,
                              height: 1.2,
                              color: mutedColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      copiedIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: c.statusSuccess,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '已复制',
                            style: baseStyle.copyWith(
                              fontSize: 11.5,
                              height: 1.2,
                              color: c.statusSuccess,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                child: Text(
                  code,
                  style: monoStyle.copyWith(
                    fontSize: 12.2,
                    height: 1.5,
                    color: codeFg,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBlock(String block) {
    final lines = block
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList(growable: false);
    final kvPairs = _tryParseFindingTable(lines);
    if (kvPairs != null && kvPairs.isNotEmpty) {
      return Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          border: Border.symmetric(
            horizontal: BorderSide(color: borderColor),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final pair in kvPairs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 74,
                        maxWidth: 112,
                      ),
                      child: Text(
                        pair.$1,
                        style: baseStyle.copyWith(
                          fontSize: 13.5,
                          height: 1.45,
                          color: mutedColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: baseStyle.copyWith(
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                          children: _parseInline(
                            pair.$2,
                            baseStyle.copyWith(fontSize: 13.5, height: 1.45),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          _buildLine(lines[i]),
        ],
      ],
    );
  }

  List<(String, String)>? _tryParseFindingTable(List<String> lines) {
    if (lines.isEmpty) return null;
    if (lines.every((l) => l.trim().startsWith('|') && l.trim().endsWith('|'))) {
      final rows = <(String, String)>[];
      for (final raw in lines) {
        final cells = raw
            .trim()
            .substring(1, raw.trim().length - 1)
            .split('|')
            .map((e) => e.trim())
            .toList();
        if (cells.length < 2) return null;
        if (cells.every((c) => RegExp(r'^[-:]+$').hasMatch(c))) {
          continue;
        }
        rows.add((cells[0], cells.sublist(1).join(' · ')));
      }
      return rows.isEmpty ? null : rows;
    }
    if (lines.length >= 2 &&
        lines.every((l) => RegExp(r'^[^｜|\n]{2,8}\s*｜\s*.+$').hasMatch(l.trim()))) {
      return lines.map((l) {
        final idx = l.indexOf('｜');
        return (l.substring(0, idx).trim(), l.substring(idx + 1).trim());
      }).toList();
    }
    return null;
  }

  Widget _buildLine(String raw) {
    final trimmed = raw.trimLeft();
    var style = baseStyle;
    var content = raw;
    if (trimmed.startsWith('### ')) {
      content = trimmed.substring(4);
      style = baseStyle.copyWith(
        fontSize: (baseStyle.fontSize ?? 16) + 1,
        fontWeight: FontWeight.w700,
      );
    } else if (trimmed.startsWith('## ')) {
      content = trimmed.substring(3);
      style = baseStyle.copyWith(
        fontSize: (baseStyle.fontSize ?? 16) + 2,
        fontWeight: FontWeight.w700,
      );
    } else if (trimmed.startsWith('# ')) {
      content = trimmed.substring(2);
      style = baseStyle.copyWith(
        fontSize: (baseStyle.fontSize ?? 16) + 3,
        fontWeight: FontWeight.w700,
      );
    }
    return Text.rich(
      TextSpan(style: style, children: _parseInline(content, style)),
    );
  }

  List<InlineSpan> _parseInline(String line, TextStyle style) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*)');
    var cursor = 0;
    for (final match in pattern.allMatches(line)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`') && token.length >= 2) {
        final code = token.substring(1, token.length - 1);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: codeBg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                code,
                style: monoStyle.copyWith(
                  fontSize: (style.fontSize ?? 16) * 0.8,
                  color: codeFg,
                ),
              ),
            ),
          ),
        );
      } else if (token.startsWith('**') &&
          token.endsWith('**') &&
          token.length >= 4) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: style.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else {
        spans.add(TextSpan(text: token));
      }
      cursor = match.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor)));
    }
    if (spans.isEmpty) {
      spans.add(const TextSpan(text: ''));
    }
    return spans;
  }
}

class _ChatMessageEntrance extends StatelessWidget {
  const _ChatMessageEntrance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = OxMotionScope.of(context)
        .scale(const Duration(milliseconds: 200));
    if (duration == Duration.zero) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, body) {
        if (v >= 0.999) return body!;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 8.0 * (1.0 - v)),
            child: body,
          ),
        );
      },
      child: child,
    );
  }
}

/// 从终端返回对话原工具卡时播放双次柔光脉冲高亮（对应 v4 cardPulse）。
class _OriginPulseWrapper extends StatefulWidget {
  const _OriginPulseWrapper({
    required this.highlighted,
    required this.accent,
    required this.child,
  });

  final bool highlighted;
  final Color accent;
  final Widget child;

  @override
  State<_OriginPulseWrapper> createState() => _OriginPulseWrapperState();
}

class _OriginPulseWrapperState extends State<_OriginPulseWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.highlighted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _trigger());
    }
  }

  @override
  void didUpdateWidget(_OriginPulseWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlighted && !oldWidget.highlighted) {
      _trigger();
    }
  }

  void _trigger() {
    if (!mounted) return;
    final motion = OxMotionScope.of(context);
    if (!motion.enabled || motion.reduceMotion) return;
    _ctrl.duration = motion.scale(const Duration(milliseconds: 1100));
    _ctrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, childWidget) {
        final v = _ctrl.value;
        final wave = _ctrl.isAnimating ? math.sin(v * math.pi * 2).abs() : 0.0;
        final halo = widget.highlighted ? math.max(wave, 0.28) : 0.0;
        if (halo <= 0.01) return childWidget!;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            boxShadow: [
              BoxShadow(
                color: widget.accent.withValues(alpha: 0.24 * halo),
                blurRadius: 0,
                spreadRadius: 2.2 * halo,
              ),
              BoxShadow(
                color: widget.accent.withValues(alpha: 0.16 * halo),
                blurRadius: 14 * halo,
                spreadRadius: 1.0 * halo,
              ),
            ],
          ),
          child: childWidget,
        );
      },
      child: widget.child,
    );
  }
}
