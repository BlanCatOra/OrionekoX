import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 对话思考轨迹折叠手风琴组件。
///
/// 左侧配备精致竖向细轨，流式推理阶段可选展示低饱和脉动点；
/// 展开/收起严格遵循 [OxMotionScope]，在减弱动态（`Duration.zero`）下跳过
/// `AnimatedSize` 防止布局期重标脏异常。
class OxThinkingAccordion extends StatefulWidget {
  const OxThinkingAccordion({
    super.key,
    required this.content,
    required this.expanded,
    required this.onToggle,
    this.collapsedLabel = '展开思考过程',
    this.expandedLabel = '收起思考过程',
    this.durationLabel,
    this.streaming = false,
    required this.surfaceColor,
    required this.borderColor,
    required this.accentColor,
    required this.headerTextStyle,
    required this.bodyTextStyle,
    this.borderRadius = 10.0,
  });

  final String content;
  final bool expanded;
  final VoidCallback onToggle;
  final String collapsedLabel;
  final String expandedLabel;
  final String? durationLabel;
  final bool streaming;
  final Color surfaceColor;
  final Color borderColor;
  final Color accentColor;
  final TextStyle headerTextStyle;
  final TextStyle bodyTextStyle;
  final double borderRadius;

  @override
  State<OxThinkingAccordion> createState() => _OxThinkingAccordionState();
}

class _OxThinkingAccordionState extends State<OxThinkingAccordion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.streaming) {
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant OxThinkingAccordion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.streaming && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if (!widget.streaming && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final label =
        widget.expanded ? widget.expandedLabel : widget.collapsedLabel;
    final bodyChild = widget.expanded
        ? Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: widget.surfaceColor,
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(color: widget.borderColor, width: 0.8),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: widget.accentColor.withValues(alpha: 0.52),
                      width: 2.0,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(widget.content, style: widget.bodyTextStyle),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: widget.expanded,
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              OxHaptics.trigger(
                OxHapticKind.select,
                enabled: motion.hapticsEnabled,
              );
              widget.onToggle();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: <Widget>[
                  if (widget.streaming) ...<Widget>[
                    AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (context, _) {
                        final alpha = motion.physicsEnabled
                            ? (0.38 + 0.62 * _pulseCtrl.value)
                            : 0.85;
                        return Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.accentColor.withValues(alpha: alpha),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 7),
                  ],
                  AnimatedRotation(
                    turns: widget.expanded ? 0.5 : 0.0,
                    duration: motion.microDuration,
                    curve: OxMotionSpec.microCurve,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 16,
                      color: widget.headerTextStyle.color,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      label,
                      style: widget.headerTextStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.durationLabel != null &&
                      widget.durationLabel!.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 8),
                    Text(
                      widget.durationLabel!,
                      style: widget.headerTextStyle.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (motion.expandDuration == Duration.zero)
          bodyChild
        else
          AnimatedSize(
            duration: motion.expandDuration,
            curve: OxMotionSpec.expandCollapseCurve,
            alignment: Alignment.topCenter,
            child: bodyChild,
          ),
      ],
    );
  }
}
