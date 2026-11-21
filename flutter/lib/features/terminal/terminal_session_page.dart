import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

class TerminalSessionPage extends StatefulWidget {
  const TerminalSessionPage({
    super.key,
    this.providers,
    this.controller,
    this.bridge,
    this.v4ShellMode = false,
    this.onReturnToOriginCard,
  });

  final OxAppProviders? providers;
  final OxTerminalController? controller;
  final OxTerminalBridge? bridge;

  /// 是否作为 v4 外壳下的全黑沉浸式终端页运行（顶栏由外壳统一提供）。
  final bool v4ShellMode;

  /// 从对话工具卡进入终端时的返回原卡片回调。
  final VoidCallback? onReturnToOriginCard;

  @override
  State<TerminalSessionPage> createState() => _TerminalSessionPageState();
}

class _TerminalSessionPageState extends State<TerminalSessionPage> {
  late final OxTerminalController _controller;
  late final bool _ownsController;
  bool _v4ExtraKeysExpanded = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ?? OxTerminalController(bridge: widget.bridge);
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.v4ShellMode) {
      return _buildV4FullBleedTerminal(context);
    }

    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final sessions = _controller.sessions;
        final current = _controller.activeSession;

        return Scaffold(
          backgroundColor: t.colors.canvas,
          body: DecoratedBox(
            decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopBar(t, current),
                  if (!_controller.isPlatformSupported) _buildPlatformNotice(t),
                  if (sessions.isNotEmpty) _buildSessionTabs(t, sessions),
                  if (current != null) _buildStatusRow(t, current),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.pageHorizontal,
                        vertical: sp.xs,
                      ),
                      child: current == null
                          ? _buildEmptyState(t)
                          : OxTerminalCanvas(
                              key: ValueKey<String>(
                                'tty_canvas_${current.id}_${_controller.inputEpoch}',
                              ),
                              controller: _controller,
                            ),
                    ),
                  ),
                  if (current != null) _buildShortcutDock(t, current),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildV4FullBleedTerminal(BuildContext context) {
    final t = OxThemeScope.of(context);
    final media = MediaQuery.of(context);
    final safeBottom = media.padding.bottom;
    final keyboardBottom = media.viewInsets.bottom;
    final effectiveBottom =
        keyboardBottom > safeBottom ? keyboardBottom : safeBottom;
    final floatingBarClearance =
        (_v4ExtraKeysExpanded ? 106.0 : 62.0) + effectiveBottom;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final sessions = _controller.sessions;
        final current = _controller.activeSession;

        return ColoredBox(
          color: const Color(0xFF0B0C0B),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: floatingBarClearance),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (sessions.length > 1)
                      _buildV4DarkSessionStrip(t, sessions),
                    Expanded(
                      child: current == null
                          ? _buildV4DarkEmptyState(t)
                          : RepaintBoundary(
                              child: OxTerminalCanvas(
                                key: ValueKey<String>(
                                  'tty_v4_${current.id}_${_controller.inputEpoch}',
                                ),
                                controller: _controller,
                                v4FullBleed: true,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              if (widget.onReturnToOriginCard != null)
                Positioned(
                  left: 13,
                  bottom: (_v4ExtraKeysExpanded ? 112.0 : 67.0) + effectiveBottom,
                  child: _buildV4ReturnOriginPill(t),
                ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 9 + effectiveBottom,
                child: _buildV4FloatingGlassKeys(t, current),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildV4DarkSessionStrip(
    OxThemeTokens t,
    List<OxPtySessionEntry> sessions,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: const BoxDecoration(
        color: Color(0xFF111210),
        border: Border(bottom: BorderSide(color: Color(0x17FFFFFF))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < sessions.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _V4SessionTabChip(
                label:
                    '${sessions[i].name}${sessions[i].alive ? '' : ' · 已退出'}',
                selected: i == _controller.activeIndex,
                onTap: () => _controller.switchSession(i),
                onClose: () => _controller.closeSession(i),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildV4DarkEmptyState(OxThemeTokens t) {
    final supported = _controller.isPlatformSupported;
    const quickHints = <String>['Esc', 'Ctrl', 'Tab', '↑', '↓'];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 84),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF121412),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x24FFFFFF)),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x52000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF171A17),
                    border: Border(
                      bottom: BorderSide(color: Color(0x18FFFFFF)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: supported
                              ? const Color(0xFF4ADE80)
                              : const Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          supported
                              ? 'LOCAL PTY · STANDBY'
                              : 'LOCAL PTY · UNAVAILABLE',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.mono.copyWith(
                            fontSize: 10.5,
                            letterSpacing: 0.9,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFA6A39B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'UTF-8',
                        style: t.typography.mono.copyWith(
                          fontSize: 10.5,
                          color: const Color(0xFF7D7B74),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        supported ? '暂无活动终端会话' : '当前环境无原生 PTY 桥接',
                        style: t.typography.mono.copyWith(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFEEECE4),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        supported
                            ? '点击下方创建真实本地 Shell 会话；进入后轻点终端画布即可唤起系统输入法。'
                            : _controller.unsupportedReason,
                        style: t.typography.mono.copyWith(
                          fontSize: 12.5,
                          height: 1.58,
                          color: const Color(0xFFA8A49B),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final keyLabel in quickHints)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C201C),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0x26FFFFFF),
                                ),
                              ),
                              child: Text(
                                keyLabel,
                                style: t.typography.mono.copyWith(
                                  fontSize: 11,
                                  color: const Color(0xFFC8C5BC),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (supported) ...[
                        const SizedBox(height: 18),
                        Semantics(
                          button: true,
                          label: '创建本地终端会话',
                          child: OxPressScale(
                            onTap: () => _controller.createNewSession(),
                            child: Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: t.colors.accent,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '+ 创建本地 Shell 会话',
                                style: t.typography.body.copyWith(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: t.colors.accentOn,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildV4ReturnOriginPill(OxThemeTokens t) {
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xE030281E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFF6D5A47)),
      ),
      alignment: Alignment.center,
      child: Text(
        '‹ 回到工具卡',
        style: t.typography.resolvedBodyReading.copyWith(
          fontSize: 13.5,
          height: 1.2,
          color: const Color(0xFFF2DFCC),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: '回到工具卡',
      child: OxPressScale(
        onTap: widget.onReturnToOriginCard,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 18,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: oxGlassEnabled
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: pill,
                  ),
                )
              : pill,
        ),
      ),
    );
  }

  Widget _buildV4FloatingGlassKeys(
    OxThemeTokens t,
    OxPtySessionEntry? current,
  ) {
    final ctrlActive = _controller.ctrlState != OxModifierState.off;
    final ctrlLocked = _controller.ctrlState == OxModifierState.locked;

    final barContent = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xB81C1D1C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_v4ExtraKeysExpanded) ...[
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _V4DarkKeyButton(
                    label: '←',
                    tooltip: '左移光标',
                    onTap: () => _dispatchShortcut('←'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _V4DarkKeyButton(
                    label: '→',
                    tooltip: '右移光标',
                    onTap: () => _dispatchShortcut('→'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 3,
                  child: _V4DarkKeyButton(
                    label: 'Ctrl+C',
                    tooltip: '发送中断信号',
                    onTap: () => _dispatchShortcut('Ctrl+C'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _V4DarkKeyButton(
                    label: '粘贴',
                    tooltip: '粘贴剪贴板文本',
                    onTap: () => _dispatchShortcut('粘贴'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _V4DarkKeyButton(
                    label: 'A-',
                    tooltip: '缩小字号',
                    onTap: () => _controller.adjustFontSize(-1),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 2,
                  child: _V4DarkKeyButton(
                    label: 'A+',
                    tooltip: '放大字号',
                    onTap: () => _controller.adjustFontSize(1),
                  ),
                ),
                if (current != null && current.alive) ...[
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 2,
                    child: _V4DarkKeyButton(
                      label: '停止',
                      tooltip: '结束当前终端进程',
                      latched: true,
                      onTap: _controller.stopActiveSession,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              Expanded(
                child: _V4DarkKeyButton(
                  label: 'Esc',
                  tooltip: '发送 Escape',
                  onTap: () => _dispatchShortcut('Esc'),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _V4DarkKeyButton(
                  label: ctrlLocked ? 'Ctrl·锁' : 'Ctrl',
                  tooltip: '轻点单次组合，再点锁定 Ctrl',
                  latched: ctrlActive,
                  onTap: () => _controller.tapModifier('Ctrl'),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _V4DarkKeyButton(
                  label: 'Tab',
                  tooltip: '补全或缩进',
                  onTap: () => _dispatchShortcut('Tab'),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _V4DarkKeyButton(
                  label: '↑',
                  semanticLabel: '上一条命令',
                  tooltip: '历史上一条命令',
                  onTap: () => _dispatchShortcut('↑'),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  onLongPress: () => setState(
                    () => _v4ExtraKeysExpanded = !_v4ExtraKeysExpanded,
                  ),
                  child: _V4DarkKeyButton(
                    label: '↓',
                    semanticLabel: '下一条命令',
                    tooltip: '历史下一条命令（长按展开扩展键）',
                    onTap: () => _dispatchShortcut('↓'),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _V4DarkKeyButton(
                  label: _v4ExtraKeysExpanded ? '收起' : '···',
                  semanticLabel: _v4ExtraKeysExpanded ? '收起扩展快捷键' : '展开扩展快捷键',
                  tooltip: '展开或收起扩展快捷键栏',
                  subtleActive: _v4ExtraKeysExpanded,
                  onTap: () => setState(
                    () => _v4ExtraKeysExpanded = !_v4ExtraKeysExpanded,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x78000000),
            blurRadius: 26,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: oxGlassEnabled
          ? ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: barContent,
              ),
            )
          : barContent,
    );
  }

  Widget _buildTopBar(OxThemeTokens t, OxPtySessionEntry? current) {
    final sp = t.spacing;
    final c = t.colors;
    final subtitle = current == null
        ? (_controller.isPlatformSupported
              ? '本地 PTY 就绪 · 点击新建会话'
              : '桌面端无原生 PTY 桥接')
        : '${current.shell} · PID ${current.pid > 0 ? current.pid : '-'}';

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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '终端与工作空间',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          OxButton(
            label: '+ 新会话',
            tone: OxButtonTone.primary,
            onPressed: _controller.isPlatformSupported
                ? () => _controller.createNewSession()
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildPlatformNotice(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm),
      decoration: BoxDecoration(
        color: t.colors.surfaceSubtle,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: t.colors.border),
      ),
      child: Row(
        children: [
          const OxBadge(label: '能力状态', tone: OxBadgeTone.neutral),
          SizedBox(width: sp.sm),
          Expanded(
            child: Text(
              _controller.unsupportedReason,
              style: t.typography.bodyMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionTabs(OxThemeTokens t, List<OxPtySessionEntry> sessions) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List<Widget>.generate(sessions.length, (i) {
            final s = sessions[i];
            final active = i == _controller.activeIndex;
            return Padding(
              padding: EdgeInsets.only(right: sp.xs),
              child: OxButton(
                label: '${s.name}${s.alive ? '' : ' (已退出)'}',
                tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
                onPressed: () => _controller.switchSession(i),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildStatusRow(OxThemeTokens t, OxPtySessionEntry current) {
    final sp = t.spacing;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      child: Wrap(
        spacing: sp.xs,
        runSpacing: sp.xs,
        children: [
          OxBadge(
            label: current.alive
                ? 'PTY 运行中'
                : '已退出 (${current.exitCode ?? '-'})',
            tone: current.alive ? OxBadgeTone.success : OxBadgeTone.warning,
          ),
          if (_controller.displayPaused)
            const OxBadge(label: '显示已暂停', tone: OxBadgeTone.warning),
          if (_controller.ctrlState != OxModifierState.off)
            OxBadge(
              label: _controller.ctrlState == OxModifierState.locked
                  ? 'CTRL 锁定'
                  : 'CTRL 单次',
              tone: OxBadgeTone.accent,
            ),
          if (_controller.altState != OxModifierState.off)
            OxBadge(
              label: _controller.altState == OxModifierState.locked
                  ? 'ALT 锁定'
                  : 'ALT 单次',
              tone: OxBadgeTone.accent,
            ),
          if (current.errorMessage != null)
            OxBadge(label: current.errorMessage!, tone: OxBadgeTone.danger),
        ],
      ),
    );
  }

  Widget _buildEmptyState(OxThemeTokens t) {
    if (!_controller.isPlatformSupported) {
      return Center(
        child: OxCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前环境不支持原生 PTY', style: t.typography.sectionTitle),
              SizedBox(height: t.spacing.xs),
              Text(
                _controller.unsupportedReason,
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: OxEmptyState(
        title: '暂无终端会话',
        actionHint: '点击「+ 新会话」创建真实本地 /system/bin/sh PTY 会话，点击终端屏幕直接唤起输入法。',
        actionLabel: '创建本地 Shell',
        onAction: () => _controller.createNewSession(),
      ),
    );
  }

  Widget _buildShortcutDock(OxThemeTokens t, OxPtySessionEntry current) {
    final sp = t.spacing;
    final c = t.colors;
    final keys = _controller.shortcutKeys;

    return Container(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        sp.sm,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ...keys
                          .take(8)
                          .map(
                            (k) => Padding(
                              padding: EdgeInsets.only(right: sp.xs),
                              child: _buildKeyCap(k),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              OxButton(
                label: _controller.shortcutCollapsed ? '展开' : '收起',
                tone: OxButtonTone.ghost,
                onPressed: _controller.toggleShortcutCollapsed,
              ),
            ],
          ),
          if (!_controller.shortcutCollapsed) ...[
            SizedBox(height: sp.xs),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...keys
                      .skip(8)
                      .map(
                        (k) => Padding(
                          padding: EdgeInsets.only(right: sp.xs),
                          child: _buildKeyCap(k),
                        ),
                      ),
                  if (_controller.isPasswordActionAvailable)
                    Padding(
                      padding: EdgeInsets.only(right: sp.xs),
                      child: OxButton(
                        label: '密码',
                        tone: OxButtonTone.tintedCapsule,
                        onPressed: _controller.fillConfiguredSecret,
                      ),
                    ),
                  OxButton(
                    label: 'A-',
                    tone: OxButtonTone.ghost,
                    onPressed: () => _controller.adjustFontSize(-1),
                  ),
                  OxButton(
                    label: 'A+',
                    tone: OxButtonTone.ghost,
                    onPressed: () => _controller.adjustFontSize(1),
                  ),
                  OxButton(
                    label: _controller.displayPaused ? '恢复' : '暂停',
                    tone: OxButtonTone.ghost,
                    onPressed: _controller.toggleDisplayPaused,
                  ),
                  if (current.alive)
                    OxButton(
                      label: '停止',
                      tone: OxButtonTone.danger,
                      onPressed: _controller.stopActiveSession,
                    ),
                  OxButton(
                    label: '关闭',
                    tone: OxButtonTone.ghost,
                    onPressed: () =>
                        _controller.closeSession(_controller.activeIndex),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKeyCap(String label) {
    if (label == 'Ctrl') {
      final active = _controller.ctrlState != OxModifierState.off;
      return OxButton(
        label: _controller.ctrlState == OxModifierState.locked
            ? 'Ctrl🔒'
            : 'Ctrl',
        tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
        onPressed: () => _controller.tapModifier('Ctrl'),
      );
    }
    if (label == 'Alt') {
      final active = _controller.altState != OxModifierState.off;
      return OxButton(
        label: _controller.altState == OxModifierState.locked ? 'Alt🔒' : 'Alt',
        tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
        onPressed: () => _controller.tapModifier('Alt'),
      );
    }
    return OxButton(
      label: label,
      tone: OxButtonTone.secondary,
      onPressed: () => _dispatchShortcut(label),
    );
  }

  void _dispatchShortcut(String label) {
    switch (label) {
      case 'Esc':
        _controller.sendSpecialKey(OxPtyKeyCode.escape);
      case 'Tab':
        _controller.sendSpecialKey(OxPtyKeyCode.tab);
      case '←':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowLeft);
      case '↓':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowDown);
      case '↑':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowUp);
      case '→':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowRight);
      case 'Ctrl+C':
        _controller.sendSpecialKey(
          0x63,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
      case '粘贴':
        _controller.pasteFromClipboard();
      case 'Home':
        _controller.sendSpecialKey(OxPtyKeyCode.home);
      case 'End':
        _controller.sendSpecialKey(OxPtyKeyCode.end);
      case 'PgUp':
        _controller.sendSpecialKey(OxPtyKeyCode.pageUp);
      case 'PgDn':
        _controller.sendSpecialKey(OxPtyKeyCode.pageDown);
    }
  }
}

class _V4DarkKeyButton extends StatelessWidget {
  const _V4DarkKeyButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.semanticLabel,
    this.latched = false,
    this.subtleActive = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final String? semanticLabel;
  final bool latched;
  final bool subtleActive;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final bg = latched
        ? const Color(0xFF9E4F33)
        : (subtleActive ? const Color(0x28FFFFFF) : const Color(0x12FFFFFF));
    final fg = (latched || subtleActive)
        ? const Color(0xFFFFFFFF)
        : const Color(0xFFECE8DF);

    return OxFluidTooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: semanticLabel ?? label,
        child: OxPressScale(
          pressedScale: 0.94,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.typography.mono.copyWith(
                fontSize: 12.5,
                height: 1.15,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _V4SessionTabChip extends StatelessWidget {
  const _V4SessionTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF28241E) : const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? const Color(0xFF8C543A) : const Color(0x1FFFFFFF),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Text(
              label,
              style: t.typography.mono.copyWith(
                fontSize: 11.5,
                color: selected
                    ? const Color(0xFFF2E5D5)
                    : const Color(0xFFB4AEA3),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.close, size: 13, color: Color(0xFF9A948A)),
            ),
          ),
        ],
      ),
    );
  }
}
