import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

/// 原生终端帧画布：屏幕本身是唯一 IME 输入焦点面，无任何可见命令输入框；
/// 仅在中文/IME 组合确认上屏（commit）时发送 UTF-8 字节，切换会话使旧输入失效。
class OxTerminalCanvas extends StatefulWidget {
  const OxTerminalCanvas({
    super.key,
    required this.controller,
    this.v4FullBleed = false,
  });

  final OxTerminalController controller;
  final bool v4FullBleed;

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
      onComposingChanged: _handleComposingChanged,
      onDeleteBackward: _handleBackspace,
      onNewline: _handleEnter,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isBindingCurrent) return;
      final touch = defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;
      (touch ? _hardwareFocus : _focusNode).requestFocus();
    });
  }

  bool get _isBindingCurrent =>
      _boundSessionId.isNotEmpty &&
      widget.controller.activeSession?.id == _boundSessionId &&
      widget.controller.inputEpoch == _boundEpoch;

  @override
  void dispose() {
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

  KeyEventResult _handleHardwareKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    var extraMod = 0;
    if (isCtrl) extraMod |= OxPtyKeyCode.modCtrl;
    if (isAlt) extraMod |= OxPtyKeyCode.modAlt;
    if (isShift) extraMod |= OxPtyKeyCode.modShift;

    if (!_isBindingCurrent) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.enter,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.backspace,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.tab,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.escape,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.arrowUp,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.arrowDown,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.arrowLeft,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      widget.controller.sendSpecialKey(
        OxPtyKeyCode.arrowRight,
        extraModifiers: extraMod,
        expectedSessionId: _boundSessionId,
        expectedEpoch: _boundEpoch,
      );
      return KeyEventResult.handled;
    }
    if (isCtrl || isAlt) {
      final label = key.keyLabel;
      if (label.length == 1) {
        final codePoint = label.toLowerCase().runes.first;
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
        !isCtrl && !isAlt && !HardwareKeyboard.instance.isMetaPressed &&
        character != null && character.isNotEmpty) {
      _handleImeCommit(character);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
    const sample = 'MMMMMMMMMM';
    final painter = TextPainter(
      text: TextSpan(text: sample, style: monoStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final measuredW = painter.width / sample.length;
    _cellWidth = measuredW > 1.0 ? measuredW : 8.0;
    final h = painter.height;
    _lineHeight = h > 4.0 ? h.ceilToDouble() : 18.0;
  }

  void _focusAndShowIme() {
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
      return;
    }
    SystemChannels.textInput.invokeMethod<void>('TextInput.show');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final isV4 = widget.v4FullBleed;
    final fgColor = isV4 ? const Color(0xFFE8E5DC) : t.colors.inkPrimary;
    final bgColor = isV4 ? const Color(0xFF0B0C0B) : t.colors.readingSurface;
    final cursorColor = isV4 ? const Color(0xFFE8D9B5) : t.colors.accent;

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
        return LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = isV4 ? 15.0 : 12.0;
            final topPad = isV4 ? 12.0 : 10.0;
            const bottomPad = 10.0;
            final innerW = (constraints.maxWidth - horizontalPad * 2).clamp(
              16.0,
              double.infinity,
            );
            final innerH = (constraints.maxHeight - topPad - bottomPad).clamp(
              16.0,
              double.infinity,
            );
            final cols = (innerW / _cellWidth).floor().clamp(2, 512);
            final rows = (innerH / _lineHeight).floor().clamp(2, 300);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              widget.controller.updateViewportGrid(rows, cols);
            });

            return Focus(
              focusNode: _hardwareFocus,
              onKeyEvent: _handleHardwareKey,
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
                    topPad,
                    horizontalPad,
                    bottomPad,
                  ),
                  decoration: isV4
                      ? BoxDecoration(color: bgColor)
                      : BoxDecoration(
                          color: bgColor,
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
                    value: session?.frame?.extractPlainText().trimRight() ?? '',
                    readOnly: true,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _OxTerminalCellsPainter(
                              frame: session?.frame,
                              scrollOffset: session?.scrollOffset ?? 0,
                              cursorStyle: widget.controller.cursorStyle,
                              cellWidth: _cellWidth,
                              lineHeight: _lineHeight,
                              baseTextStyle: monoStyle,
                              defaultForeground: fgColor,
                              cursorColor: cursorColor,
                              composingText: _composingPreview,
                              focused: _focusNode.hasFocus,
                            ),
                          ),
                        ),
                        // 透明辅助输入节点：负责在光标位置向系统 IME 报告编辑连接，界面不可见
                        Positioned(
                          left:
                              ((session?.frame?.cursorColumn ?? 0) * _cellWidth)
                                  .clamp(0.0, innerW - 2),
                          top: ((session?.frame?.cursorRow ?? 0) * _lineHeight)
                              .clamp(0.0, innerH - 2),
                          width: 2,
                          height: _lineHeight,
                          child: Opacity(
                            opacity: 0.0,
                            child: EditableText(
                              controller: _imeController,
                              focusNode: _focusNode,
                              style: monoStyle,
                              cursorColor: const Color(0x00000000),
                              backgroundCursorColor: const Color(0x00000000),
                              autocorrect: false,
                              enableSuggestions: false,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.none,
                              onSubmitted: (_) => _handleEnter(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    return Listener(onPointerSignal: _handlePointerSignal, child: canvas);
  }
}

class _TerminalImeEditingController extends TextEditingController {
  _TerminalImeEditingController({
    required this.onCommitText,
    required this.onComposingChanged,
    required this.onDeleteBackward,
    required this.onNewline,
  }) : super.fromValue(_sentinelValue);

  static const TextEditingValue _sentinelValue = TextEditingValue(
    text: ' ',
    selection: TextSelection.collapsed(offset: 1),
  );

  final void Function(String text) onCommitText;
  final void Function(String composing) onComposingChanged;
  final VoidCallback onDeleteBackward;
  final VoidCallback onNewline;
  bool _suppressSync = false;

  void resetState() {
    _suppressSync = true;
    super.value = _sentinelValue;
    _suppressSync = false;
    onComposingChanged('');
  }

  @override
  set value(TextEditingValue newValue) {
    if (_suppressSync) {
      super.value = newValue;
      return;
    }

    final composing = newValue.composing;
    if (composing.isValid && !composing.isCollapsed) {
      super.value = newValue;
      final preview = composing.textInside(newValue.text);
      onComposingChanged(preview);
      return;
    }

    onComposingChanged('');
    final raw = newValue.text;
    if (raw.isEmpty) {
      onDeleteBackward();
    } else if (raw.startsWith(' ')) {
      final inserted = raw.substring(1);
      if (inserted == '\n') {
        onNewline();
      } else if (inserted.isNotEmpty) {
        onCommitText(inserted);
      }
    } else {
      onCommitText(raw);
    }

    _suppressSync = true;
    super.value = _sentinelValue;
    _suppressSync = false;
  }
}

class _OxTerminalCellsPainter extends CustomPainter {
  _OxTerminalCellsPainter({
    required this.frame,
    required this.scrollOffset,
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
  final int scrollOffset;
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

    for (var row = 0; row < visible.rows; row++) {
      for (var col = 0; col < visible.columns; col++) {
        final at = 8 + (row * visible.columns + col) * 10;
        if (at + 9 >= visible.cells.length) break;
        final firstCp = visible.cells[at];
        final flags = visible.cells[at + 8];
        final width = visible.cells[at + 9];
        if (firstCp == -1 || width == 0) continue;

        final x = col * cellWidth;
        final y = row * lineHeight;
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

        if ((flags & 128) != 0 || firstCp <= 0) continue;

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

        if (underline) {
          linePaint.color = fg;
          canvas.drawRect(
            Rect.fromLTWH(x, y + lineHeight - 2, cellW, 1),
            linePaint,
          );
        }
      }
    }

    if (scrollOffset == 0 && visible.cursorVisible) {
      final cx = visible.cursorColumn * cellWidth;
      final cy = visible.cursorRow * lineHeight;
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
              visible.cells[cursorCellIdx] > 0) {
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

      if (composingText.isNotEmpty) {
        final compPainter = TextPainter(
          text: TextSpan(
            text: composingText,
            style: baseTextStyle.copyWith(
              color: cursorColor,
              decoration: TextDecoration.underline,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        compPainter.paint(canvas, Offset(cx, cy));
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OxTerminalCellsPainter oldDelegate) {
    return !identical(oldDelegate.frame, frame) ||
        oldDelegate.scrollOffset != scrollOffset ||
        oldDelegate.cursorStyle != cursorStyle ||
        oldDelegate.cellWidth != cellWidth ||
        oldDelegate.lineHeight != lineHeight ||
        oldDelegate.baseTextStyle != baseTextStyle ||
        oldDelegate.composingText != composingText ||
        oldDelegate.focused != focused;
  }
}
