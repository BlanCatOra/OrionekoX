import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/desktop/ox_chromium_session.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart'
    show OxToolContext;
import 'package:orionekox/core/widgets/ox_horizontal_scroll_fade.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DesktopBrowserPage extends StatefulWidget {
  const DesktopBrowserPage({
    super.key,
    required this.browser,
    required this.owner,
    required this.agentName,
    required this.canHandOff,
    this.onClose,
  });

  final OxDesktopBrowser browser;
  final OxToolContext owner;
  final String agentName;
  final bool canHandOff;
  final VoidCallback? onClose;

  @override
  State<DesktopBrowserPage> createState() => _DesktopBrowserPageState();
}

class _DesktopBrowserPageState extends State<DesktopBrowserPage> {
  final _address = TextEditingController();
  final _typing = TextEditingController();
  final _addressFocus = FocusNode();
  final _webFocus = FocusNode();
  final _tabs = ScrollController();
  final _tabKeys = <String, GlobalKey>{};
  String? _seenTab;
  String _seenUrl = '';
  bool _editingAddress = false;
  String? _error;
  bool _starting = true;
  Size? _lastSize;
  Timer? _resizeTimer;
  Offset _textAnchor = Offset.zero;

  OxDesktopBrowser get _browser => widget.browser;

  @override
  void initState() {
    super.initState();
    _browser.addListener(_update);
    _addressFocus.addListener(_updateAddress);
    _typing.addListener(_commitText);
    unawaited(_open());
  }

  Future<void> _open() async {
    if (!_starting) setState(() => _starting = true);
    try {
      await _browser.open(widget.owner);
      if (!mounted) return;
      await _browser.setVisible(true);
      if (!mounted) return;
      _updateAddress();
      setState(() => _error = null);
      if (_browser.activeTab?.url == 'about:blank' &&
          !_browser.loading &&
          !_browser.agentControls) {
        _addressFocus.requestFocus();
      }
    } on OxBrowserException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = '无法启动浏览器，请重试。');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _update() {
    if (!mounted) return;
    final openIds = _browser.tabs.map((tab) => tab.id).toSet();
    _tabKeys.removeWhere((id, _) => !openIds.contains(id));
    _updateAddress();
    if (_browser.agentControls) {
      _webFocus.unfocus();
      _addressFocus.unfocus();
    }
    setState(() {});
  }

  void _updateAddress() {
    final tab = _browser.activeTab;
    final tabChanged = tab?.id != _seenTab;
    if (tabChanged) {
      _seenTab = tab?.id;
      if (tab != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _browser.activeTab?.id != tab.id) return;
          if (_tabKeys[tab.id]?.currentContext case final tabContext?) {
            unawaited(
              Scrollable.ensureVisible(
                tabContext,
                duration: OxMotionScope.of(context)
                    .scale(const Duration(milliseconds: 160)),
                curve: OxMotionSpec.standardCurve,
                alignment: 0.5,
              ),
            );
          }
        });
      }
    }
    final url = tab?.url ?? '';
    if (!tabChanged &&
        ((_addressFocus.hasFocus && _editingAddress) || url == _seenUrl)) {
      return;
    }
    _seenUrl = url;
    _editingAddress = false;
    _address.text = url == 'about:blank' ? '' : url;
  }

  Future<void> _perform(Future<void> Function() action) async {
    try {
      await action();
    } on OxBrowserException catch (error) {
      if (mounted) {
        OxToast.show(context, error.message, tone: OxToastTone.error);
      }
    } on Exception {
      if (mounted) OxToast.show(context, '浏览器操作未完成。', tone: OxToastTone.error);
    }
  }

  void _commitText() {
    final value = _typing.value;
    if (value.text.isEmpty || !value.composing.isCollapsed) return;
    _typing.clear();
    if (_webFocus.hasFocus && _inputReady && !_browser.agentControls) {
      unawaited(_perform(() => _browser.userText(value.text)));
    }
  }

  @override
  void dispose() {
    _resizeTimer?.cancel();
    _browser.removeListener(_update);
    unawaited(_browser.setVisible(false).catchError((Object _) {}));
    _address.dispose();
    _typing.dispose();
    _addressFocus.dispose();
    _webFocus.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _submitAddress(String value) {
    _editingAddress = false;
    _addressFocus.unfocus();
    if (value.trim().isNotEmpty) {
      unawaited(_perform(() => _browser.openUrl(value)));
    }
  }

  Future<void> _addTab() => _perform(() async {
    await _browser.newTab();
    if (mounted && !_browser.agentControls) _addressFocus.requestFocus();
  });

  bool get _inputReady =>
      _browser.inputFrameReady &&
      _lastSize != null &&
      _browser.viewport == OxDesktopBrowser.fittedViewport(_lastSize!);

  KeyEventResult _handleKeys(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!_typing.value.composing.isCollapsed) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keyboard.isControlPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed &&
        !_browser.agentControls &&
        _browser.ready) {
      switch (key) {
        case LogicalKeyboardKey.keyL:
          _addressFocus.requestFocus();
          _address.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _address.text.length,
          );
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyT:
          if (event is KeyDownEvent) unawaited(_addTab());
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyW:
          final tab = _browser.activeTab;
          if (event is KeyDownEvent && tab != null) {
            unawaited(_perform(() => _browser.closeTab(tab.id)));
          }
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyR:
          if (event is KeyDownEvent) unawaited(_perform(_browser.reload));
          return KeyEventResult.handled;
      }
    }
    if (!_webFocus.hasFocus || !_inputReady || _browser.agentControls) {
      return KeyEventResult.ignored;
    }
    if (keyboard.isAltPressed &&
        !keyboard.isControlPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isMetaPressed &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight)) {
      if (event is KeyDownEvent) {
        unawaited(
          _perform(
            () => _browser.userHistory(
              key == LogicalKeyboardKey.arrowLeft ? -1 : 1,
            ),
          ),
        );
      }
      return KeyEventResult.handled;
    }
    final special = <LogicalKeyboardKey, (String, int)>{
      LogicalKeyboardKey.enter: ('Enter', 13),
      LogicalKeyboardKey.tab: ('Tab', 9),
      LogicalKeyboardKey.backspace: ('Backspace', 8),
      LogicalKeyboardKey.delete: ('Delete', 46),
      LogicalKeyboardKey.escape: ('Escape', 27),
      LogicalKeyboardKey.arrowLeft: ('ArrowLeft', 37),
      LogicalKeyboardKey.arrowUp: ('ArrowUp', 38),
      LogicalKeyboardKey.arrowRight: ('ArrowRight', 39),
      LogicalKeyboardKey.arrowDown: ('ArrowDown', 40),
      LogicalKeyboardKey.home: ('Home', 36),
      LogicalKeyboardKey.end: ('End', 35),
    };
    final command =
        special[key] ??
        (keyboard.isControlPressed && key == LogicalKeyboardKey.keyA
            ? ('a', 65)
            : null);
    if (command == null) return KeyEventResult.ignored;
    final modifiers =
        (keyboard.isControlPressed ? 2 : 0) | (keyboard.isShiftPressed ? 8 : 0);
    unawaited(
      _perform(
        () => _browser.userKey(command.$1, command.$2, modifiers: modifiers),
      ),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final manual = _browser.ready && !_browser.agentControls;
    final agentControls = _browser.agentControls;
    final handoffLabel = agentControls ? '我来接管' : '交给 Agent';
    final handoffIcon = agentControls
        ? Icons.pan_tool_alt_outlined
        : Icons.arrow_forward_rounded;
    void toggleOwnership() => _browser.setAgentControl(!agentControls);

    return ColoredBox(
      color: theme.colors.canvas,
      child: Focus(
        onKeyEvent: _handleKeys,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  theme.spacing.sm,
                  theme.spacing.sm,
                  theme.spacing.md,
                  theme.spacing.xxs,
                ),
                child: LayoutBuilder(
                  builder: (context, bounds) => Row(
                    children: [
                      TextFieldTapRegion(
                        enabled: widget.onClose != null,
                        child: OxIconButton(
                          icon: widget.onClose == null
                              ? Icons.arrow_back_rounded
                              : Icons.close_rounded,
                          semanticLabel: '收起浏览器',
                          onPressed:
                              widget.onClose ??
                              () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      SizedBox(width: theme.spacing.xs),
                      Expanded(
                        child: _browser.ready
                            ? _tabStrip(theme, manual)
                            : Text('浏览器', style: theme.typography.sectionTitle),
                      ),
                      if (_browser.ready)
                        OxIconButton(
                          icon: Icons.add_rounded,
                          semanticLabel: '新建标签',
                          onPressed: manual ? _addTab : null,
                        ),
                      if (_browser.ready && widget.canHandOff) ...[
                        SizedBox(width: theme.spacing.xs),
                        if (bounds.maxWidth < 408)
                          OxIconButton(
                            icon: handoffIcon,
                            semanticLabel: handoffLabel,
                            tone: OxIconButtonTone.bordered,
                            selected: agentControls,
                            onPressed: toggleOwnership,
                          )
                        else
                          OxButton(
                            label: handoffLabel,
                            icon: handoffIcon,
                            size: OxButtonSize.compact,
                            tone: agentControls
                                ? OxButtonTone.primary
                                : OxButtonTone.secondary,
                            onPressed: toggleOwnership,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_browser.ready) ...[
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    theme.spacing.sm,
                    0,
                    theme.spacing.md,
                    theme.spacing.xs,
                  ),
                  child: Row(
                    children: [
                      OxIconButton(
                        icon: Icons.chevron_left_rounded,
                        semanticLabel: '后退',
                        onPressed: manual
                            ? () => _perform(() => _browser.userHistory(-1))
                            : null,
                      ),
                      OxIconButton(
                        icon: Icons.chevron_right_rounded,
                        semanticLabel: '前进',
                        onPressed: manual
                            ? () => _perform(() => _browser.userHistory(1))
                            : null,
                      ),
                      OxIconButton(
                        icon: _browser.loading
                            ? Icons.close_rounded
                            : Icons.refresh_rounded,
                        semanticLabel: _browser.loading ? '停止加载' : '刷新页面',
                        onPressed: manual
                            ? () => _perform(_browser.reload)
                            : null,
                      ),
                      SizedBox(width: theme.spacing.xs),
                      Expanded(
                        child: OxTextField(
                          hint: '输入网址',
                          prefixIcon: Icons.language_outlined,
                          controller: _address,
                          focusNode: _addressFocus,
                          enabled: manual,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          onChanged: (value) {
                            _editingAddress =
                                value !=
                                (_seenUrl == 'about:blank' ? '' : _seenUrl);
                          },
                          onSubmitted: _submitAddress,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_browser.agentControls)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      theme.spacing.pageHorizontal,
                      0,
                      theme.spacing.pageHorizontal,
                      theme.spacing.sm,
                    ),
                    child: Text(
                      _browser.activity.isEmpty
                          ? '${widget.agentName} 已接管'
                          : '${widget.agentName} · ${_browser.activity}',
                      style: theme.typography.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              if (_browser.loading)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: theme.colors.accent,
                )
              else
                Divider(
                  height: 1,
                  thickness: 1,
                  color: theme.colors.borderSubtle,
                ),
              Expanded(
                child: _browser.ready && _error == null
                    ? _webSurface(theme, manual)
                    : _startSurface(theme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabStrip(OxThemeTokens tokens, bool manual) {
    final active = _browser.activeTab?.id;
    return LayoutBuilder(
      builder: (context, bounds) {
        final labelWidth = (bounds.maxWidth - 44 - tokens.spacing.xs).clamp(
          48.0,
          172.0,
        );
        final behavior = ScrollConfiguration.of(context);
        return OxHorizontalScrollFade(
          controller: _tabs,
          child: ScrollConfiguration(
            behavior: behavior.copyWith(
              dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
            ),
            child: SingleChildScrollView(
              controller: _tabs,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in _browser.tabs)
                    Padding(
                      key: _tabKeys.putIfAbsent(tab.id, GlobalKey.new),
                      padding: EdgeInsets.only(right: tokens.spacing.xs),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tab.id == active
                              ? tokens.colors.accentSoft
                              : tokens.colors.surfaceSubtle,
                          borderRadius: tokens.radius.controlBorderRadius,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: labelWidth),
                              child: Semantics(
                                selected: tab.id == active,
                                child: OxButton(
                                  label: tab.url == 'about:blank'
                                      ? '新标签'
                                      : tab.title.isEmpty
                                      ? Uri.tryParse(tab.url)?.host ?? tab.url
                                      : tab.title,
                                  size: OxButtonSize.compact,
                                  tone: OxButtonTone.ghost,
                                  onPressed: manual
                                      ? () => _perform(
                                          () => _browser.selectTab(tab.id),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            OxIconButton(
                              icon: Icons.close_rounded,
                              iconSize: 15,
                              semanticLabel: '关闭标签',
                              onPressed: manual
                                  ? () => _perform(
                                      () => _browser.closeTab(tab.id),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _startSurface(OxThemeTokens t) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Padding(
        padding: EdgeInsets.all(t.spacing.pageHorizontal),
        child: _starting || _browser.opening
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error ?? '浏览器已关闭',
                    style: t.typography.body,
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: t.spacing.md),
                  OxButton(label: '打开浏览器', expanded: true, onPressed: _open),
                ],
              ),
      ),
    ),
  );

  Widget _webSurface(OxThemeTokens t, bool manual) => LayoutBuilder(
    builder: (context, bounds) {
      final size = bounds.biggest;
      if (size != _lastSize && !size.isEmpty) {
        final delay = _lastSize == null
            ? Duration.zero
            : const Duration(milliseconds: 100);
        _lastSize = size;
        _resizeTimer?.cancel();
        _resizeTimer = Timer(delay, () {
          if (mounted) {
            unawaited(_browser.resize(size).catchError((Object _) {}));
          }
        });
      }
      if (_browser.activeTab?.url == 'about:blank') {
        return ColoredBox(color: t.colors.surface);
      }
      Rect frameRect() => Alignment.center.inscribe(
        applyBoxFit(BoxFit.contain, _browser.viewport, size).destination,
        Offset.zero & size,
      );

      Offset? mapPoint(Offset position) {
        final rect = frameRect();
        if (!rect.contains(position)) return null;
        return Offset(
          (position.dx - rect.left) * _browser.viewport.width / rect.width,
          (position.dy - rect.top) * _browser.viewport.height / rect.height,
        );
      }

      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: _textAnchor.dx
                  .clamp(0, size.width > 2 ? size.width - 2 : 0)
                  .toDouble(),
              top: _textAnchor.dy
                  .clamp(0, size.height > 24 ? size.height - 24 : 0)
                  .toDouble(),
              width: 2,
              height: 24,
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: 0,
                  child: EditableText(
                    controller: _typing,
                    focusNode: _webFocus,
                    style: t.typography.body,
                    cursorColor: Colors.transparent,
                    backgroundCursorColor: Colors.transparent,
                    autocorrect: false,
                    enableSuggestions: false,
                  ),
                ),
              ),
            ),
            Listener(
              onPointerSignal: manual
                  ? (event) {
                      if (event is PointerScrollEvent &&
                          !size.isEmpty &&
                          _inputReady) {
                        final point = mapPoint(event.localPosition);
                        if (point == null) return;
                        unawaited(
                          _perform(
                            () => _browser.userScroll(
                              point,
                              event.scrollDelta.dy,
                            ),
                          ),
                        );
                      }
                    }
                  : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: manual
                    ? (event) {
                        if (size.isEmpty || !_inputReady) return;
                        final point = mapPoint(event.localPosition);
                        if (point == null) return;
                        setState(() => _textAnchor = event.localPosition);
                        _webFocus.requestFocus();
                        unawaited(_perform(() => _browser.userClick(point)));
                      }
                    : null,
                child: ColoredBox(
                  color: t.colors.surface,
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<Uint8List?>(
                      valueListenable: _browser.frames,
                      builder: (context, frame, _) {
                        if (frame != null) {
                          return Image.memory(
                            frame,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.low,
                            excludeFromSemantics: true,
                          );
                        }
                        return const Center(
                          child: Icon(Icons.language_outlined, size: 44),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: ValueListenableBuilder<Offset?>(
                valueListenable: _browser.pointer,
                builder: (context, point, _) {
                  if (point == null) return const SizedBox.shrink();
                  final rect = frameRect();
                  return Stack(
                    children: [
                      Positioned(
                        left:
                            rect.left +
                            point.dx * rect.width / _browser.viewport.width,
                        top:
                            rect.top +
                            point.dy * rect.height / _browser.viewport.height,
                        child: Icon(
                          Icons.near_me_rounded,
                          size: 23,
                          color: t.colors.accentInk,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
