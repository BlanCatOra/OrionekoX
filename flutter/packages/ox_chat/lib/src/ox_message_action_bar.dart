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
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool iconOnly;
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

  @override
  Widget build(BuildContext context) {
    const target = 44.0;
    final baseLabel = (labelStyle.fontSize ?? 12.0).clamp(11.0, 17.0);
    final actionFontSize = (baseLabel * 0.96).clamp(11.0, 16.5);
    final metaFontSize = ((monoStyle.fontSize ?? 12.0) * 0.88).clamp(
      10.5,
      15.0,
    );
    final iconSize = (actionFontSize * 1.18).clamp(15.5, 18.0);

    return Wrap(
      spacing: 2,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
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
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
            copiedIcon: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: target),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
        for (final action in actions)
          OxSpringPress(
            pressedScale: 0.94,
            onTap: action.onTap,
            child: Semantics(
              button: true,
              enabled: action.onTap != null,
              label: action.label,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: target, minWidth: target),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: action.iconOnly
                      ? Tooltip(
                          message: action.label,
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
                            const SizedBox(width: 4),
                            Text(
                              action.label,
                              style: labelStyle.copyWith(
                                fontSize: actionFontSize,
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
        if (statusLabel case final status? when status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(
              status,
              style: labelStyle.copyWith(color: foregroundColor),
            ),
          ),
        if (timestampLabel.isNotEmpty ||
            (metaLabel != null && metaLabel!.isNotEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
      ],
    );
  }
}
