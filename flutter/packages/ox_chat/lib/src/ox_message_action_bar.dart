import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 对话消息底栏中的轻量快捷动作。
class OxMessageQuickAction {
  const OxMessageQuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconOnly = false,
    this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool iconOnly;
  final String? semanticLabel;
}

/// 助手消息底部微交互工具栏。
///
/// 统一集成弹簧反馈剪贴板复制按钮、可选快捷动作（重生成、引用、详情等）与等宽时间戳，
/// 所有控件遵循全局字号缩放并保留 44dp 的触控热区。
class OxMessageActionBar extends StatelessWidget {
  const OxMessageActionBar({
    super.key,
    required this.textToCopy,
    this.readTextToCopy,
    required this.timestampLabel,
    required this.foregroundColor,
    required this.successColor,
    required this.badgeBackgroundColor,
    required this.badgeTextColor,
    required this.labelStyle,
    required this.monoStyle,
    this.copyLabel = '复制回答',
    this.copiedLabel = '已复制',
    this.showCopyAction = true,
    this.metaLabel,
    this.statusLabel,
    this.actions = const <OxMessageQuickAction>[],
    this.flushStart = false,
    this.opticalStartInset = 0.0,
  });

  final String textToCopy;

  /// 已分段显示的回答在用户点击时读取。
  final ValueGetter<String>? readTextToCopy;
  final String timestampLabel;
  final Color foregroundColor;
  final Color successColor;
  final Color badgeBackgroundColor;
  final Color badgeTextColor;
  final TextStyle labelStyle;
  final TextStyle monoStyle;
  final String copyLabel;
  final String copiedLabel;
  final bool showCopyAction;
  final String? metaLabel;
  final String? statusLabel;
  final List<OxMessageQuickAction> actions;

  /// Whether to flush-align the first action icon/label to the start edge.
  final bool flushStart;

  /// Optional optical inset from the start edge when [flushStart] is true
  /// (e.g. below a rounded card/bubble whose corner curves inward).
  final double opticalStartInset;

  /// Material 24dp icons carry ~3dp transparent canvas padding on each side.
  static const double iconGlyphMarginRatio = 0.125;

  /// Top padding inside each action button hit box.
  static const double buttonTopPadding = 4.0;

  static double iconSizeFor(TextStyle labelStyle) {
    final baseLabel = (labelStyle.fontSize ?? 12.0).clamp(11.0, 17.0);
    final actionFontSize = (baseLabel * 0.96).clamp(11.0, 16.5);
    return (actionFontSize * 1.28).clamp(17.0, 19.5);
  }

  static double iconGlyphInsetFor(TextStyle labelStyle) =>
      iconSizeFor(labelStyle) * iconGlyphMarginRatio;

  static double opticalTopInsetFor(TextStyle labelStyle) =>
      buttonTopPadding + iconGlyphInsetFor(labelStyle);

  @override
  Widget build(BuildContext context) {
    const target = 44.0;
    final baseLabel = (labelStyle.fontSize ?? 12.0).clamp(11.0, 17.0);
    final actionFontSize = (baseLabel * 0.96).clamp(11.0, 16.5);
    final metaFontSize = ((monoStyle.fontSize ?? 12.0) * 0.88).clamp(
      10.5,
      15.0,
    );
    final iconSize = iconSizeFor(labelStyle);
    final iconGlyphInset = iconSize * iconGlyphMarginRatio;
    final actionWidgets = <Widget>[
      if (showCopyAction)
        OxCopyFeedbackButton(
          onCopy: () => Clipboard.setData(
            ClipboardData(text: readTextToCopy?.call() ?? textToCopy),
          ),
          semanticLabel: copyLabel,
          copiedLabel: copiedLabel,
          badgeBackgroundColor: badgeBackgroundColor,
          badgeTextColor: badgeTextColor,
          idleIcon: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: target),
            child: Align(
              alignment: Alignment.topCenter,
              widthFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.content_copy_rounded,
                      size: iconSize,
                      color: foregroundColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      copyLabel,
                      style: labelStyle.copyWith(
                        fontSize: actionFontSize,
                        color: foregroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          copiedIcon: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: target),
            child: Align(
              alignment: Alignment.topCenter,
              widthFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.check_rounded,
                      size: iconSize,
                      color: successColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      copiedLabel,
                      style: labelStyle.copyWith(
                        fontSize: actionFontSize,
                        color: successColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      for (final action in actions)
        OxSpringPress(
          pressedScale: 0.94,
          onTap: action.onTap,
          child: Semantics(
            button: true,
            enabled: action.onTap != null,
            excludeSemantics: action.semanticLabel != null,
            label: action.semanticLabel ?? action.label,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: target, minWidth: target),
              child: Align(
                alignment: Alignment.topCenter,
                widthFactor: 1.0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: action.iconOnly
                      ? Tooltip(
                          message: action.semanticLabel ?? action.label,
                          excludeFromSemantics: true,
                          child: Icon(
                            action.icon,
                            size: iconSize,
                            color: action.onTap == null
                                ? foregroundColor.withValues(alpha: 0.52)
                                : foregroundColor,
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              action.icon,
                              size: iconSize,
                              color: action.onTap == null
                                  ? foregroundColor.withValues(alpha: 0.52)
                                  : foregroundColor,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              action.label,
                              style: labelStyle.copyWith(
                                fontSize: actionFontSize,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                                color: action.onTap == null
                                    ? foregroundColor.withValues(alpha: 0.52)
                                    : foregroundColor,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
    ];
    final double firstVisualInset = showCopyAction
        ? 6.0 + iconGlyphInset
        : (actions.isNotEmpty && actions.first.iconOnly
            ? (target - iconSize) / 2 + iconGlyphInset
            : 6.0 + iconGlyphInset);
    final double shiftStart = flushStart && actionWidgets.isNotEmpty
        ? firstVisualInset - opticalStartInset
        : 0.0;
    final dirSign = Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;

    return Wrap(
      spacing: flushStart ? 0 : 2,
      runSpacing: flushStart ? 0 : 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (actionWidgets.isNotEmpty)
          if (shiftStart != 0.0)
            Transform.translate(
              offset: Offset(dirSign * shiftStart, 0),
              child: Wrap(
                spacing: 0,
                runSpacing: 0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actionWidgets,
              ),
            )
          else
            ...actionWidgets,
        if (statusLabel case final status? when status.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: target),
            child: Align(
              alignment: Alignment.topCenter,
              widthFactor: 1.0,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  flushStart ? opticalStartInset : 4,
                  4,
                  4,
                  8,
                ),
                child: Text(
                  status,
                  style: labelStyle.copyWith(color: foregroundColor),
                ),
              ),
            ),
          ),
        if (timestampLabel.isNotEmpty ||
            (metaLabel != null && metaLabel!.isNotEmpty))
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: target),
            child: Align(
              alignment: Alignment.topCenter,
              widthFactor: 1.0,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  flushStart ? opticalStartInset : 4,
                  5,
                  4,
                  8,
                ),
                child: Text(
                  <String>[
                    if (timestampLabel.isNotEmpty) timestampLabel,
                    if (metaLabel != null && metaLabel!.isNotEmpty) metaLabel!,
                  ].join(' · '),
                  style: monoStyle.copyWith(
                    fontSize: metaFontSize,
                    color: foregroundColor,
                    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
