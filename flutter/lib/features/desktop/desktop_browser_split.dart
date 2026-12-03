import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

class DesktopBrowserSplit extends StatefulWidget {
  const DesktopBrowserSplit({super.key, required this.chat, this.browser});

  final Widget chat;
  final Widget? browser;

  @override
  State<DesktopBrowserSplit> createState() => _DesktopBrowserSplitState();
}

class _DesktopBrowserSplitState extends State<DesktopBrowserSplit> {
  double _sideRatio = .45;
  double _topRatio = .52;

  @override
  Widget build(BuildContext context) {
    final colors = OxThemeScope.of(context).colors;
    return LayoutBuilder(
      builder: (context, bounds) {
        final browser = widget.browser;
        final side = browser != null && bounds.maxWidth >= 880;
        final stacked = browser != null && !side && bounds.maxHeight >= 600;
        final overlay = browser != null && !side && !stacked;
        const gripSize = 12.0;
        const step = 24.0;
        final extent = (side ? bounds.maxWidth : bounds.maxHeight) - gripSize;
        final minimum = side ? 390.0 : 275.0;
        final maximum = extent - (side ? 420.0 : 260.0);
        final split = side || stacked;
        final panel = split
            ? (extent * (side ? _sideRatio : _topRatio)).clamp(minimum, maximum)
            : 0.0;
        final canIncrease = split && maximum - panel > precisionErrorTolerance;
        final canDecrease = split && panel - minimum > precisionErrorTolerance;
        String percentage(double size) => '${(size / extent * 100).round()}%';

        void resize(double next) {
          final ratio = next.clamp(minimum, maximum) / extent;
          setState(() {
            if (side) {
              _sideRatio = ratio;
            } else {
              _topRatio = ratio;
            }
          });
        }

        void adjust(double delta) {
          final current = (extent * (side ? _sideRatio : _topRatio)).clamp(
            minimum,
            maximum,
          );
          resize(current + delta);
        }

        void drag(DragUpdateDetails details) =>
            adjust(side ? -details.delta.dx : details.delta.dy);

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              right: side ? panel + gripSize : 0,
              top: stacked ? panel + gripSize : 0,
              child: ExcludeFocus(
                excluding: overlay,
                child: Offstage(
                  offstage: overlay,
                  child: TickerMode(enabled: !overlay, child: widget.chat),
                ),
              ),
            ),
            if (browser != null)
              Positioned(
                top: 0,
                right: 0,
                width: side ? panel : bounds.maxWidth,
                height: stacked ? panel : bounds.maxHeight,
                child: browser,
              ),
            if (split)
              Positioned(
                right: side ? panel : 0,
                top: stacked ? panel : 0,
                width: side ? gripSize : bounds.maxWidth,
                height: side ? bounds.maxHeight : gripSize,
                child: Semantics(
                  label: '浏览器大小',
                  value: percentage(panel),
                  increasedValue: canIncrease
                      ? percentage((panel + step).clamp(minimum, maximum))
                      : null,
                  decreasedValue: canDecrease
                      ? percentage((panel - step).clamp(minimum, maximum))
                      : null,
                  onIncrease: canIncrease ? () => adjust(step) : null,
                  onDecrease: canDecrease ? () => adjust(-step) : null,
                  child: Focus(
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                        return KeyEventResult.ignored;
                      }
                      final key = event.logicalKey;
                      if (key ==
                          (side
                              ? LogicalKeyboardKey.arrowLeft
                              : LogicalKeyboardKey.arrowDown)) {
                        adjust(step);
                      } else if (key ==
                          (side
                              ? LogicalKeyboardKey.arrowRight
                              : LogicalKeyboardKey.arrowUp)) {
                        adjust(-step);
                      } else {
                        return KeyEventResult.ignored;
                      }
                      return KeyEventResult.handled;
                    },
                    child: Builder(
                      builder: (context) {
                        final focused = Focus.of(context).hasFocus;
                        return MouseRegion(
                          cursor: side
                              ? SystemMouseCursors.resizeLeftRight
                              : SystemMouseCursors.resizeUpDown,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: side ? drag : null,
                            onVerticalDragUpdate: stacked ? drag : null,
                            onDoubleTap: () =>
                                resize(extent * (side ? .45 : .52)),
                            excludeFromSemantics: true,
                            child: ColoredBox(
                              color: colors.surfaceSubtle,
                              child: Center(
                                child: SizedBox(
                                  width: side ? 2 : 22,
                                  height: side ? 22 : 2,
                                  child: ColoredBox(
                                    color: focused
                                        ? colors.accent
                                        : colors.contentSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
