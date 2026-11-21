import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 对话消息底栏中的轻量快捷动作。
class OxMessageQuickAction {
  const OxMessageQuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// 助手消息底部微交互工具栏。
///
/// 统一集成弹簧反馈剪贴板复制按钮、可选快捷动作（引用、重生成、详情）与等宽时间戳，
/// 保持对话阅读区克制低噪的同时提供清晰触觉反馈。
class OxMessageActionBar extends StatelessWidget {
  const OxMessageActionBar({
    super.key,
    required this.textToCopy,
    required this.timestampLabel,
    required this.foregroundColor,
    required this.successColor,
    required this.badgeBackgroundColor,
    required this.badgeTextColor,
    required this.labelStyle,
    required this.monoStyle,
    this.copyLabel = '复制回答',
    this.copiedLabel = '已复制',
    this.metaLabel,
    this.actions = const <OxMessageQuickAction>[],
  });

  final String textToCopy;
  final String timestampLabel;
  final Color foregroundColor;
  final Color successColor;
  final Color badgeBackgroundColor;
  final Color badgeTextColor;
  final TextStyle labelStyle;
  final TextStyle monoStyle;
  final String copyLabel;
  final String copiedLabel;
  final String? metaLabel;
  final List<OxMessageQuickAction> actions;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        OxCopyFeedbackButton.clipboard(
          textToCopy: textToCopy,
          semanticLabel: copyLabel,
          copiedLabel: copiedLabel,
          badgeBackgroundColor: badgeBackgroundColor,
          badgeTextColor: badgeTextColor,
          idleIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.content_copy_rounded,
                  size: 13.5,
                  color: foregroundColor,
                ),
                const SizedBox(width: 4),
                Text(
                  copyLabel,
                  style: labelStyle.copyWith(
                    fontSize: 11.5,
                    color: foregroundColor,
                  ),
                ),
              ],
            ),
          ),
          copiedIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.check_rounded, size: 13.5, color: successColor),
                const SizedBox(width: 4),
                Text(
                  copiedLabel,
                  style: labelStyle.copyWith(
                    fontSize: 11.5,
                    color: successColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        for (final action in actions)
          OxSpringPress(
            pressedScale: 0.94,
            onTap: action.onTap,
            child: Semantics(
              button: true,
              label: action.label,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(action.icon, size: 13.5, color: foregroundColor),
                    const SizedBox(width: 3.5),
                    Text(
                      action.label,
                      style: labelStyle.copyWith(
                        fontSize: 11.5,
                        color: foregroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (timestampLabel.isNotEmpty)
          Text(
            metaLabel == null || metaLabel!.isEmpty
                ? timestampLabel
                : '$timestampLabel · $metaLabel',
            style: monoStyle.copyWith(
              fontSize: 10.5,
              color: foregroundColor,
            ),
          ),
      ],
    );
  }
}
