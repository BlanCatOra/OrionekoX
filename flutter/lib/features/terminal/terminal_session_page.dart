import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

class TerminalSessionPage extends StatefulWidget {
  const TerminalSessionPage({
    super.key,
    this.providers,
    this.controller,
    this.bridge,
  });

  final OxAppProviders? providers;
  final OxTerminalController? controller;
  final OxTerminalBridge? bridge;

  @override
  State<TerminalSessionPage> createState() => _TerminalSessionPageState();
}

class _TerminalSessionPageState extends State<TerminalSessionPage> {
  late final OxTerminalController _controller;
  late final bool _ownsController;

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
        break;
      case 'Tab':
        _controller.sendSpecialKey(OxPtyKeyCode.tab);
        break;
      case '←':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowLeft);
        break;
      case '↓':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowDown);
        break;
      case '↑':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowUp);
        break;
      case '→':
        _controller.sendSpecialKey(OxPtyKeyCode.arrowRight);
        break;
      case 'Ctrl+C':
        _controller.sendSpecialKey(
          0x63,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
        break;
      case '粘贴':
        _controller.pasteFromClipboard();
        break;
      case 'Home':
        _controller.sendSpecialKey(OxPtyKeyCode.home);
        break;
      case 'End':
        _controller.sendSpecialKey(OxPtyKeyCode.end);
        break;
      case 'PgUp':
        _controller.sendSpecialKey(OxPtyKeyCode.pageUp);
        break;
      case 'PgDn':
        _controller.sendSpecialKey(OxPtyKeyCode.pageDown);
        break;
    }
  }
}
