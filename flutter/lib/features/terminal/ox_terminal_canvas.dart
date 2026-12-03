import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_badge.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

/// 原生终端帧画布：屏幕本身是唯一 IME 输入焦点面，无任何可见命令输入框；
/// 仅在中文/IME 组合确认上屏（commit）时发送 UTF-8 字节，切换会话使旧输入失效。
class OxTerminalCanvas extends StatefulWidget {
  const OxTerminalCanvas({
    super.key,
    required this.controller,
    this.v4FullBleed = false,
    this.wallpaperBehind = false,
    this.navigationOverlayVisible,
    this.keyboardFocusRequests,
  });

  final OxTerminalController controller;
  final bool v4FullBleed;
  final bool wallpaperBehind;
  final ValueListenable<bool>? navigationOverlayVisible;
  final ValueListenable<int>? keyboardFocusRequests;

  static bool get hasActiveInputFocus {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null || !context.mounted) return false;
    final canvas = context.findAncestorStateOfType<_OxTerminalCanvasState>();
    return canvas?._ownsHardwareInput ?? false;
  }

  @override
  State<OxTerminalCanvas> createState() => _OxTerminalCanvasState();
}

class _OxTerminalCanvasState extends State<OxTerminalCanvas> {
  final _hardwareFocus = FocusNode(debugLabel: 'terminal keyboard');
  late final FocusNode _focusNode;
  late final _TerminalImeEditingController _imeController;
  late final String _boundSessionId;
  late final int _boundEpoch;
  String _composingPreview = '';
  double _cellWidth = 8.0;
  double _lineHeight = 18.0;
  double _scrollRemainder = 0;
  bool _awaitingEntryFocus = true;
  bool _entryFocusScheduled = false;
  int _focusEpoch = 0;
  TextStyle? _measuredStyle;
  OxTerminalFrame? _describedFrame;
  String _screenDescription = '';
  ({int rows, int columns})? _targetGrid;
  double? _lastKeyboardInset;
  Timer? _gridSettlement;

  @override
  void initState() {
    super.initState();
    _boundSessionId = widget.controller.activeSession?.id ?? '';
    _boundEpoch = widget.controller.inputEpoch;
    _focusNode = FocusNode(debugLabel: 'OxTerminalCanvasFocus_$_boundEpoch')
      ..addListener(() {
        if (mounted) setState(() {});
      });
    _imeController = _TerminalImeEditingController(
      onCommitText: _handleImeCommit,
      onPasteText: (text) => widget.controller.pasteTextInput(
        text, expectedSessionId: _boundSessionId, expectedEpoch: _boundEpoch,
      ),
      onComposingChanged: _handleComposingChanged,
      onDeleteBackward: _handleBackspace,
      onNewline: _handleEnter,
    );
    widget.navigationOverlayVisible?.addListener(_scheduleEntryFocus);
    widget.keyboardFocusRequests?.addListener(_focusKeyboard);
    SemanticsBinding.instance.addSemanticsEnabledListener(
      _handleSemanticsEnabledChanged,
    );
    _scheduleEntryFocus();
  }

  @override
  void didUpdateWidget(OxTerminalCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyboardFocusRequests != widget.keyboardFocusRequests) {
      oldWidget.keyboardFocusRequests?.removeListener(_focusKeyboard);
      widget.keyboardFocusRequests?.addListener(_focusKeyboard);
    }
    if (oldWidget.navigationOverlayVisible != widget.navigationOverlayVisible) {
      oldWidget.navigationOverlayVisible?.removeListener(_scheduleEntryFocus);
      if (_awaitingEntryFocus) {
        widget.navigationOverlayVisible?.addListener(_scheduleEntryFocus);
        _scheduleEntryFocus();
      }
    }
  }

  void _scheduleEntryFocus() {
    if (!_awaitingEntryFocus ||
        _entryFocusScheduled ||
        widget.navigationOverlayVisible?.value == true) {
      return;
    }
    _entryFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entryFocusScheduled = false;
      if (!mounted ||
          !_awaitingEntryFocus ||
          !_isBindingCurrent ||
          widget.navigationOverlayVisible?.value == true) {
        return;
      }
      // 抽屉关闭后，终端才加入可接收硬件按键的焦点树。
      if (!_hardwareFocus.canRequestFocus ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      _completeEntryFocus();
      final touch = defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;
      (touch && !widget.controller.takeImeRequest(_boundEpoch)
          ? _hardwareFocus : _focusNode).requestFocus();
    });
  }

  void _completeEntryFocus() {
    _awaitingEntryFocus = false;
    widget.navigationOverlayVisible?.removeListener(_scheduleEntryFocus);
  }

  void _focusKeyboard() {
    if (!_isBindingCurrent ||
        widget.navigationOverlayVisible?.value == true ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    _focusNode.requestFocus();
  }

  bool get _isBindingCurrent =>
      _boundSessionId.isNotEmpty &&
      widget.controller.activeSession?.id == _boundSessionId &&
      widget.controller.inputEpoch == _boundEpoch;

  bool get _ownsHardwareInput =>
      _hardwareFocus.hasFocus &&
      _isBindingCurrent &&
      widget.controller.activeSession?.alive == true &&
      widget.navigationOverlayVisible?.value != true &&
      ModalRoute.isCurrentOf(context) != false;

  void _handleSemanticsEnabledChanged() {
    setState(() {
      _describedFrame = null;
      _screenDescription = '';
    });
  }

  @override
  void dispose() {
    SemanticsBinding.instance.removeSemanticsEnabledListener(
      _handleSemanticsEnabledChanged,
    );
    _gridSettlement?.cancel();
    widget.navigationOverlayVisible?.removeListener(_scheduleEntryFocus);
    widget.keyboardFocusRequests?.removeListener(_focusKeyboard);
    _imeController.dispose();
    _focusNode.dispose();
    _hardwareFocus.dispose();
    super.dispose();
  }

  void _handleImeCommit(String committed) {
    if (committed.isEmpty || !_isBindingCurrent) return;
    widget.controller.commitTextInput(
      committed,
      expectedSessionId: _boundSessionId,
      expectedEpoch: _boundEpoch,
    );
  }

  void _handleComposingChanged(String composing) {
    if (!_isBindingCurrent) {
      if (_composingPreview.isNotEmpty) {
        setState(() => _composingPreview = '');
      }
      return;
    }
    if (_composingPreview == composing) return;
    if (composing.isNotEmpty) unawaited(widget.controller.scrollToBottom());
    setState(() => _composingPreview = composing);
  }

  void _handleBackspace() {
    if (!_isBindingCurrent) return;
    widget.controller.sendSpecialKey(
      OxPtyKeyCode.backspace,
      expectedSessionId: _boundSessionId,
      expectedEpoch: _boundEpoch,
    );
  }

  void _handleEnter() {
    if (!_isBindingCurrent) return;
    widget.controller.sendSpecialKey(
      OxPtyKeyCode.enter,
      expectedSessionId: _boundSessionId,
      expectedEpoch: _boundEpoch,
    );
  }

  static final _specialKeys = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.enter: OxPtyKeyCode.enter,
    LogicalKeyboardKey.numpadEnter: OxPtyKeyCode.enter,
    LogicalKeyboardKey.backspace: OxPtyKeyCode.backspace,
    LogicalKeyboardKey.delete: OxPtyKeyCode.forwardDelete,
    LogicalKeyboardKey.insert: OxPtyKeyCode.insert,
    LogicalKeyboardKey.home: OxPtyKeyCode.home,
    LogicalKeyboardKey.end: OxPtyKeyCode.end,
    LogicalKeyboardKey.pageUp: OxPtyKeyCode.pageUp,
    LogicalKeyboardKey.pageDown: OxPtyKeyCode.pageDown,
    LogicalKeyboardKey.tab: OxPtyKeyCode.tab,
    LogicalKeyboardKey.escape: OxPtyKeyCode.escape,
    LogicalKeyboardKey.arrowUp: OxPtyKeyCode.arrowUp,
    LogicalKeyboardKey.arrowDown: OxPtyKeyCode.arrowDown,
    LogicalKeyboardKey.arrowLeft: OxPtyKeyCode.arrowLeft,
    LogicalKeyboardKey.arrowRight: OxPtyKeyCode.arrowRight,
    LogicalKeyboardKey.f1: OxPtyKeyCode.functionBase + 1,
    LogicalKeyboardKey.f2: OxPtyKeyCode.functionBase + 2,
    LogicalKeyboardKey.f3: OxPtyKeyCode.functionBase + 3,
    LogicalKeyboardKey.f4: OxPtyKeyCode.functionBase + 4,
    LogicalKeyboardKey.f5: OxPtyKeyCode.functionBase + 5,
    LogicalKeyboardKey.f6: OxPtyKeyCode.functionBase + 6,
    LogicalKeyboardKey.f7: OxPtyKeyCode.functionBase + 7,
    LogicalKeyboardKey.f8: OxPtyKeyCode.functionBase + 8,
    LogicalKeyboardKey.f9: OxPtyKeyCode.functionBase + 9,
    LogicalKeyboardKey.f10: OxPtyKeyCode.functionBase + 10,
    LogicalKeyboardKey.f11: OxPtyKeyCode.functionBase + 11,
    LogicalKeyboardKey.f12: OxPtyKeyCode.functionBase + 12,
  };

  KeyEventResult _handleHardwareKey(FocusNode node, KeyEvent event) {
    if ((event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        !_ownsHardwareInput) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final isCtrl = keyboard.isControlPressed;
    final isAlt = keyboard.isAltPressed;
    final isShift = keyboard.isShiftPressed;
    final isMeta = keyboard.isMetaPressed;
    var extraMod = 0;
    if (isCtrl) extraMod |= OxPtyKeyCode.modCtrl;
    if (isAlt) extraMod |= OxPtyKeyCode.modAlt;
    if (isShift) extraMod |= OxPtyKeyCode.modShift;

    final pasteShortcut = !kIsWeb &&
        const {TargetPlatform.linux, TargetPlatform.windows}.contains(defaultTargetPlatform) &&
        isShift && !isAlt && !isMeta &&
        (isCtrl ? key == LogicalKeyboardKey.keyV : key == LogicalKeyboardKey.insert);
    if (pasteShortcut) {
      final epoch = _focusEpoch;
      bool ownsClipboardRead() =>
          mounted && epoch == _focusEpoch && _ownsHardwareInput;
      if (event is KeyDownEvent) {
        widget.controller.pasteFromClipboard(isCurrent: ownsClipboardRead);
      }
      return KeyEventResult.handled;
    }

    final special = _specialKeys[key];
    if (special != null) {
      if (isMeta && special >= OxPtyKeyCode.functionBase) {
        return KeyEventResult.ignored;
      }
      widget.controller.sendSpecialKey(
        special,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (isCtrl || isAlt) {
      final codePoint = _modifiedCharacter(event, keyboard);
      if (codePoint != null) {
        widget.controller.sendSpecialKey(
          codePoint,
          extraModifiers: extraMod,
          unicode: true,
          expectedSessionId: _boundSessionId,
          expectedEpoch: _boundEpoch,
        );
        return KeyEventResult.handled;
      }
    }
    final character = event.character;
    if (_hardwareFocus.hasPrimaryFocus &&
        !isCtrl && !isAlt && !isMeta &&
        character != null && character.isNotEmpty) {
      _handleImeCommit(character);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  int? _modifiedCharacter(KeyEvent event, HardwareKeyboard keyboard) {
    final label = event.logicalKey.keyLabel;
    if (keyboard.isControlPressed) {
      // Ctrl+C and related chords retain their terminal control-byte meanings.
      return label.length == 1 ? label.toLowerCase().runes.first : null;
    }
    final character = event.character;
    if (character != null && character.isNotEmpty) {
      final runes = character.runes;
      if (runes.length != 1) return null;
      final scalar = runes.single;
      return scalar >= 0x20 && (scalar < 0x7f || scalar >= 0xa0) ? scalar : null;
    }
    if (label.length != 1) return null;
    final lower = label.toLowerCase();
    final upper = label.toUpperCase();
    final shift = keyboard.isShiftPressed;
    // A missing platform character cannot identify a layout's shifted symbol.
    if (shift && lower == upper) return null;
    final caps = keyboard.lockModesEnabled.contains(KeyboardLockMode.capsLock);
    final fallback = shift != caps ? upper : lower;
    return fallback.runes.length == 1 ? fallback.runes.single : null;
  }

  void _scrollPixels(double pixels) {
    if (!_isBindingCurrent) return;
    final session = widget.controller.activeSession!;
    final frame = session.frame;
    if (frame == null || frame.alternate ||
        (session.scrollOffset == 0 && pixels < 0) ||
        (session.scrollOffset >= frame.history && pixels > 0)) {
      _scrollRemainder = 0;
      return;
    }
    _scrollRemainder += pixels;
    final lines = (_scrollRemainder / _lineHeight).truncate();
    if (lines == 0) return;
    _scrollRemainder -= lines * _lineHeight;
    widget.controller.scrollByLines(lines);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final session = widget.controller.activeSession;
    final frame = session?.frame;
    if (session == null || frame == null || frame.alternate || frame.history == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _scrollPixels(-event.scrollDelta.dy);
    });
  }

  void _measureCellMetrics(TextStyle monoStyle) {
    if (_measuredStyle == monoStyle) return;
    _measuredStyle = monoStyle;
    const sample = 'MMMMMMMMMM';
    final painter = TextPainter(
      text: TextSpan(text: sample, style: monoStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final measuredW = painter.width / sample.length;
    _cellWidth = measuredW > 1.0 ? measuredW : 8.0;
    final h = painter.height;
    _lineHeight = h > 4.0 ? h.ceilToDouble() : 18.0;
    painter.dispose();
  }

  void _focusAndShowIme() {
    if (!_isBindingCurrent) return;
    _completeEntryFocus();
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    } else {
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
    }
    unawaited(widget.controller.scrollToBottom());
  }

  void _scheduleGrid(int rows, int columns) {
    final next = (rows: rows, columns: columns);
    final inset = View.of(context).viewInsets.bottom;
    final changedInset =
        _lastKeyboardInset != null && _lastKeyboardInset != inset;
    _lastKeyboardInset = inset;
    if (!changedInset && next == _targetGrid) return;
    _targetGrid = next;
    final settling = changedInset || _gridSettlement?.isActive == true;
    _gridSettlement?.cancel();

    void apply() {
      if (mounted && _isBindingCurrent && _targetGrid == next) {
        unawaited(widget.controller.updateViewportGrid(rows, columns));
      }
    }

    if (settling) {
      _gridSettlement = Timer(const Duration(milliseconds: 72), apply);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    }
  }

  void _retryViewport() {
    final grid = _targetGrid;
    if (grid != null && _isBindingCurrent) {
      unawaited(widget.controller.updateViewportGrid(grid.rows, grid.columns));
    }
  }

  Widget _buildScreen(
    BoxConstraints constraints,
    OxPtySessionEntry? session,
    TextStyle monoStyle,
    Color foreground,
    Color cursorColor,
  ) {
    final cols = (constraints.maxWidth / _cellWidth).floor().clamp(1, 512);
    final rows = (constraints.maxHeight / _lineHeight).floor().clamp(1, 300);
    _scheduleGrid(rows, cols);

    final frame = session?.frame;
    final live = session?.viewingLiveFrame ?? false;
    final cursorRow = math.max(0, frame?.cursorRow ?? 0);
    final cursorColumn = math.max(0, frame?.cursorColumn ?? 0);
    // 等待 PTY 重排时，旧帧的视口跟随当前光标。
    final firstRow = live ? math.max(0, cursorRow - rows + 1) : 0;
    final firstColumn = live ? math.max(0, cursorColumn - cols + 1) : 0;
    final anchor = live
        ? Offset(
            (cursorColumn - firstColumn) * _cellWidth,
            (cursorRow - firstRow) * _lineHeight,
          )
        : Offset.zero;

    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _OxTerminalCellsPainter(
              frame: frame,
              live: live,
              firstRow: firstRow,
              firstColumn: firstColumn,
              anchor: anchor,
              cursorStyle: widget.controller.cursorStyle,
              cellWidth: _cellWidth,
              lineHeight: _lineHeight,
              baseTextStyle: monoStyle,
              defaultForeground: foreground,
              cursorColor: cursorColor,
              composingText: _composingPreview,
              focused: _focusNode.hasFocus,
            ),
          ),
        ),
        Positioned(
          left: anchor.dx,
          top: anchor.dy,
          width: constraints.maxWidth,
          height: _lineHeight,
          child: ExcludeSemantics(
            // 文字保持透明，EditableText 的合成回调继续报告候选窗坐标。
            child: ColorFiltered(
              colorFilter: const ColorFilter.mode(
                Colors.transparent,
                BlendMode.srcIn,
              ),
              child: _TerminalEditable(
                controller: _imeController,
                focusNode: _focusNode,
                style: monoStyle,
                directIme: session?.directIme ?? false,
                onSubmitted: (_) {
                  _imeController.commitComposing();
                  _handleEnter();
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final isV4 = widget.v4FullBleed;
    const fgColor = Color(0xFFE8E5DC);
    const bgColor = OxPalette.ptyCanvas;
    final surfaceColor = widget.wallpaperBehind
        ? (isV4 ? Colors.transparent : bgColor.withValues(alpha: 0.78))
        : bgColor;
    const cursorColor = Color(0xFFE8D9B5);

    final canvas = AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final monoStyle = t.typography.mono.copyWith(
          fontSize: widget.controller.fontSize,
          height: isV4 ? 1.40 : 1.24,
          color: fgColor,
        );
        _measureCellMetrics(monoStyle);
        final session = widget.controller.activeSession;
        final frame = session?.frame;
        if (SemanticsBinding.instance.semanticsEnabled &&
            !identical(frame, _describedFrame)) {
          _describedFrame = frame;
          _screenDescription = frame?.extractPlainText().trimRight() ?? '';
        }
        final horizontalPad = isV4 ? t.spacing.pageHorizontal : 12.0;
        final screen = Focus(
          focusNode: _hardwareFocus,
          onKeyEvent: _handleHardwareKey,
          onFocusChange: (focused) {
            if (!focused) _focusEpoch++;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _focusAndShowIme,
            onVerticalDragStart: (_) => _scrollRemainder = 0,
            onVerticalDragUpdate: (details) => _scrollPixels(details.delta.dy),
            onVerticalDragEnd: (_) => _scrollRemainder = 0,
            onVerticalDragCancel: () => _scrollRemainder = 0,
            child: Container(
              width: double.infinity,
              height: double.infinity,
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                isV4 ? 12 : 10,
                horizontalPad,
                10,
              ),
              decoration: isV4
                  ? BoxDecoration(color: surfaceColor)
                  : BoxDecoration(
                      color: surfaceColor,
                      borderRadius: t.radius.cardBorderRadius,
                      border: Border.all(
                        color: _focusNode.hasFocus
                            ? t.colors.accent
                            : t.colors.borderStrong,
                      ),
                    ),
              child: Semantics(
                container: true,
                label: '终端屏幕',
                value: _screenDescription,
                readOnly: true,
                child: LayoutBuilder(
                  builder: (context, constraints) => _buildScreen(
                    constraints,
                    session,
                    monoStyle,
                    fgColor,
                    cursorColor,
                  ),
                ),
              ),
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            screen,
            if (_isBindingCurrent && widget.controller.viewportResizeFailed)
              PositionedDirectional(
                top: t.spacing.sm,
                start: horizontalPad,
                end: horizontalPad,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: t.spacing.xs,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: const OxBadge(label: '终端尺寸未同步', tone: OxBadgeTone.warning),
                    ),
                    OxButton(
                      label: '重试',
                      semanticLabel: '重试同步终端尺寸',
                      size: OxButtonSize.compact,
                      tone: OxButtonTone.secondary,
                      onPressed: _retryViewport,
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
    return Listener(onPointerSignal: _handlePointerSignal, child: canvas);
  }
}

class _TerminalEditable extends EditableText {
  _TerminalEditable({
    required super.controller,
    required super.focusNode,
    required super.style,
    required super.onSubmitted,
    required bool directIme,
  }) : super(
         cursorColor: const Color(0x00000000),
         backgroundCursorColor: const Color(0x00000000),
         showCursor: false,
         textScaler: TextScaler.noScaling,
         textDirection: TextDirection.ltr,
         rendererIgnoresPointer: true,
         enableInteractiveSelection: false,
         scrollPadding: EdgeInsets.zero,
         autocorrect: false,
         enableSuggestions:
             defaultTargetPlatform == TargetPlatform.android && !directIme,
         enableIMEPersonalizedLearning: false,
         maxLines: null,
         keyboardType: TextInputType.text,
         textInputAction: TextInputAction.none,
       );

  @override
  EditableTextState createState() => _TerminalEditableState();
}

class _TerminalEditableState extends EditableTextState {
  // 输入法可以提交换行字符，也可以调用系统编辑动作。两者都要送入 PTY。
  @override
  void performAction(TextInputAction action) {
    widget.onSubmitted?.call('');
  }
}

class _TerminalImeEditingController extends TextEditingController {
  _TerminalImeEditingController({
    required this.onCommitText,
    required this.onPasteText,
    required this.onComposingChanged,
    required this.onDeleteBackward,
    required this.onNewline,
  }) : super.fromValue(_sentinelValue);

  static const TextEditingValue _sentinelValue = TextEditingValue(
    text: ' ',
    selection: TextSelection.collapsed(offset: 1),
  );

  final void Function(String text) onCommitText;
  final ValueChanged<String> onPasteText;
  final void Function(String composing) onComposingChanged;
  final VoidCallback onDeleteBackward;
  final VoidCallback onNewline;
  // 两个空白占位符区分输入法已经收到的清空请求与仍在途的整值更新。
  // 同一批仅发一次清空，后到的快照沿用输入法自己的文本和选区。
  static const _alternatePlaceholder = '\u00a0';
  String _placeholder = _sentinelValue.text;
  String? _pendingPlaceholder;
  TextEditingValue _previous = _sentinelValue;
  bool _disposed = false;

  static TextEditingValue _emptyBuffer(String placeholder) => TextEditingValue(
    text: placeholder,
    selection: const TextSelection.collapsed(offset: 1),
  );

  void commitComposing() => super.clearComposing();

  @override
  void clearComposing() {
    // EditableText 清理失去焦点的输入连接时会调用此方法。
    if (_disposed || !value.isComposingRangeValid || value.composing.isCollapsed) {
      return;
    }
    final empty = _emptyBuffer(_placeholder);
    _previous = empty;
    _pendingPlaceholder = null;
    super.value = empty;
    onComposingChanged('');
  }

  static String _committed(TextEditingValue edit) {
    if (!edit.isComposingRangeValid || edit.composing.isCollapsed) {
      return edit.text;
    }
    return edit.text.replaceRange(edit.composing.start, edit.composing.end, '');
  }

  void _dispatch(TextEditingValue before, TextEditingValue after) {
    final composing = after.composing;
    onComposingChanged(
      after.isComposingRangeValid ? composing.textInside(after.text) : '',
    );
    String withoutPlaceholder(String text) => text.startsWith(_placeholder)
        ? text.substring(_placeholder.length)
        : text;
    final previous = withoutPlaceholder(_committed(before));
    final next = withoutPlaceholder(_committed(after));
    if (before.text.startsWith(_placeholder) && after.text.isEmpty) {
      onDeleteBackward();
    }
    if (previous == next) return;
    var common = previous.length;
    if (!next.startsWith(previous)) {
      final oldChars = previous.characters.iterator;
      final newChars = next.characters.iterator;
      common = 0;
      while (oldChars.moveNext() &&
          newChars.moveNext() &&
          oldChars.current == newChars.current) {
        common += oldChars.current.length;
      }
      for (final _ in previous.substring(common).characters) {
        onDeleteBackward();
      }
    }
    final inserted = next.substring(common);
    if (inserted.isEmpty) return;
    final newline = inserted.indexOf('\n');
    if (newline < 0) {
      onCommitText(inserted);
    } else if (inserted == '\n') {
      onNewline();
    } else if (newline == inserted.length - 1 &&
        before.isComposingRangeValid &&
        !before.composing.isCollapsed) {
      onCommitText(inserted.substring(0, newline));
      onNewline();
    } else {
      onPasteText(inserted);
    }
  }

  @override
  set value(TextEditingValue newValue) {
    if (_disposed) return;
    if (newValue.text == value.text && newValue.composing == value.composing) {
      super.value = newValue;
      return;
    }
    final pending = _pendingPlaceholder;
    if (pending != null &&
        (newValue.text.isEmpty || newValue.text.startsWith(pending))) {
      _placeholder = pending;
      _pendingPlaceholder = null;
      _previous = _emptyBuffer(pending);
    }
    _dispatch(_previous, newValue);
    _previous = newValue;
    if (_pendingPlaceholder != null ||
        (newValue.isComposingRangeValid && !newValue.composing.isCollapsed) ||
        newValue == _emptyBuffer(_placeholder)) {
      super.value = newValue;
      return;
    }
    final fresh = _placeholder == _alternatePlaceholder
        ? ' '
        : _alternatePlaceholder;
    _pendingPlaceholder = fresh;
    super.value = _emptyBuffer(fresh);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _OxTerminalCellsPainter extends CustomPainter {
  _OxTerminalCellsPainter({
    required this.frame,
    required this.live,
    required this.firstRow,
    required this.firstColumn,
    required this.anchor,
    required this.cursorStyle,
    required this.cellWidth,
    required this.lineHeight,
    required this.baseTextStyle,
    required this.defaultForeground,
    required this.cursorColor,
    required this.composingText,
    this.focused = true,
  });

  final OxTerminalFrame? frame;
  final bool live;
  final int firstRow;
  final int firstColumn;
  final Offset anchor;
  final OxTerminalCursorStyle cursorStyle;
  final double cellWidth;
  final double lineHeight;
  final TextStyle baseTextStyle;
  final Color defaultForeground;
  final Color cursorColor;
  final String composingText;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final visible = frame;
    if (visible == null || visible.rows <= 0 || visible.columns <= 0) return;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final bgPaint = Paint();
    final linePaint = Paint();

    final lastRow = math.min(
      visible.rows,
      firstRow + (size.height / lineHeight).ceil(),
    );
    final lastColumn = math.min(
      visible.columns,
      firstColumn + (size.width / cellWidth).ceil(),
    );
    for (var row = firstRow; row < lastRow; row++) {
      for (var col = math.max(0, firstColumn - 1); col < lastColumn; col++) {
        final at = 8 + (row * visible.columns + col) * 10;
        if (at + 9 >= visible.cells.length) break;
        final firstCp = visible.cells[at];
        final flags = visible.cells[at + 8];
        final width = visible.cells[at + 9];
        if (firstCp == -1 || width == 0) continue;

        final x = (col - firstColumn) * cellWidth;
        final y = (row - firstRow) * lineHeight;
        final cellW = (width > 0 ? width : 1) * cellWidth;

        var fg = Color(visible.cells[at + 6]);
        var bg = Color(visible.cells[at + 7]);
        if (fg.a == 0) fg = defaultForeground;
        final reverse = (flags & 16) != 0;
        if (reverse) {
          final tmp = fg;
          fg = bg;
          bg = tmp;
        }

        if ((flags & 64) == 0 || reverse) {
          bgPaint.color = bg;
          canvas.drawRect(Rect.fromLTWH(x, y, cellW, lineHeight), bgPaint);
        }

        if ((flags & OxTerminalFrame.concealFlag) != 0 || firstCp <= 0) {
          continue;
        }

        final sb = StringBuffer();
        for (var i = 0; i < 6 && visible.cells[at + i] > 0; i++) {
          sb.writeCharCode(OxTerminalFrame.scalar(visible.cells[at + i]));
        }
        final glyph = sb.toString();
        if (glyph.isEmpty) continue;

        final bold = (flags & 1) != 0;
        final italic = (flags & 2) != 0;
        final underline = (flags & 4) != 0;
        final strike = (flags & 8) != 0;

        final tp = TextPainter(
          text: TextSpan(
            text: glyph,
            style: baseTextStyle.copyWith(
              color: fg,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              fontStyle: italic ? FontStyle.italic : FontStyle.normal,
              decoration: TextDecoration.combine(<TextDecoration>[
                if (underline) TextDecoration.underline,
                if (strike) TextDecoration.lineThrough,
              ]),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x, y));
        tp.dispose();

        if (underline) {
          linePaint.color = fg;
          canvas.drawRect(
            Rect.fromLTWH(x, y + lineHeight - 2, cellW, 1),
            linePaint,
          );
        }
      }
    }

    if (live && visible.cursorVisible) {
      final cx = anchor.dx;
      final cy = anchor.dy;
      if (cursorStyle == OxTerminalCursorStyle.block) {
        if (focused) {
          bgPaint
            ..style = PaintingStyle.fill
            ..color = cursorColor.withValues(alpha: 0.90);
          canvas.drawRect(
            Rect.fromLTWH(cx, cy, cellWidth, lineHeight),
            bgPaint,
          );
          final cursorCellIdx =
              8 + (visible.cursorRow * visible.columns + visible.cursorColumn) * 10;
          if (cursorCellIdx + 9 < visible.cells.length &&
              visible.cells[cursorCellIdx] > 0 &&
              (visible.cells[cursorCellIdx + 8] & OxTerminalFrame.concealFlag) ==
                  0) {
            final underSb = StringBuffer();
            for (var i = 0; i < 6 && visible.cells[cursorCellIdx + i] > 0; i++) {
              underSb.writeCharCode(
                OxTerminalFrame.scalar(visible.cells[cursorCellIdx + i]),
              );
            }
            final underGlyph = underSb.toString();
            if (underGlyph.isNotEmpty) {
              final invPainter = TextPainter(
                text: TextSpan(
                  text: underGlyph,
                  style: baseTextStyle.copyWith(
                    color: const Color(0xFF0B0C0B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                textDirection: TextDirection.ltr,
              )..layout();
              invPainter.paint(canvas, Offset(cx, cy));
              invPainter.dispose();
            }
          }
        } else {
          final hollowPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = cursorColor.withValues(alpha: 0.85);
          canvas.drawRect(
            Rect.fromLTWH(cx + 0.6, cy + 0.6, cellWidth - 1.2, lineHeight - 1.2),
            hollowPaint,
          );
        }
      } else {
        bgPaint
          ..style = PaintingStyle.fill
          ..color = cursorColor.withValues(alpha: focused ? 0.9 : 0.55);
        canvas.drawRect(Rect.fromLTWH(cx, cy, 2.0, lineHeight), bgPaint);
      }
    }

    if (live && focused && composingText.isNotEmpty) {
      final compPainter = TextPainter(
        text: TextSpan(
          text: composingText,
          style: baseTextStyle.copyWith(
            color: cursorColor,
            decoration: TextDecoration.underline,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width);
      final position = Offset(
        math.min(anchor.dx, math.max(0, size.width - compPainter.width)),
        anchor.dy,
      );
      bgPaint
        ..style = PaintingStyle.fill
        ..color = OxPalette.ptyCanvas;
      canvas.drawRect(position & Size(compPainter.width, lineHeight), bgPaint);
      compPainter.paint(canvas, position);
      compPainter.dispose();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OxTerminalCellsPainter oldDelegate) {
    return !identical(oldDelegate.frame, frame) ||
        oldDelegate.live != live ||
        oldDelegate.firstRow != firstRow ||
        oldDelegate.firstColumn != firstColumn ||
        oldDelegate.anchor != anchor ||
        oldDelegate.cursorStyle != cursorStyle ||
        oldDelegate.cellWidth != cellWidth ||
        oldDelegate.lineHeight != lineHeight ||
        oldDelegate.baseTextStyle != baseTextStyle ||
        oldDelegate.composingText != composingText ||
        oldDelegate.focused != focused;
  }
}
