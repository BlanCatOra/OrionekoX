import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:ox_motion/ox_motion.dart';

/// 克制静谧的流式生成状态胶囊（如「思考中 · 1.4s」「输出中 · 42 tok/s」）。
///
/// 正常动效下前端状态圆点以低幅度正弦呼吸脉动，在 [OxMotionScope] 减弱动效或暂停时自动静默，
/// 支持等宽数字遥测文案与可选停止按钮。
class OxStreamingStatusPill extends StatefulWidget {
  const OxStreamingStatusPill({
    super.key,
    required this.statusLabel,
    required this.backgroundColor,
    required this.borderColor,
    required this.accentColor,
    required this.textColor,
    this.metricLabel,
    this.mutedColor,
    this.labelStyle,
    this.monoStyle,
    this.active = true,
    this.onStop,
    this.stopLabel = '停止',
  });

  final String statusLabel;
  final String? metricLabel;
  final Color backgroundColor;
  final Color borderColor;
  final Color accentColor;
  final Color textColor;
  final Color? mutedColor;
  final TextStyle? labelStyle;
  final TextStyle? monoStyle;
  final bool active;
  final VoidCallback? onStop;
  final String stopLabel;

  @override
  State<OxStreamingStatusPill> createState() => _OxStreamingStatusPillState();
}

class _OxStreamingStatusPillState extends State<OxStreamingStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(OxStreamingStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final motion = OxMotionScope.of(context);
    if (widget.active && motion.physicsEnabled) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else {
      if (_pulseCtrl.isAnimating) {
        _pulseCtrl.stop();
      }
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
    final muted = widget.mutedColor ?? widget.textColor.withValues(alpha: 0.65);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: widget.borderColor, width: 0.85),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (context, _) {
              final alpha = 0.38 + 0.62 * _pulseCtrl.value;
              return Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.accentColor.withValues(alpha: alpha),
                ),
              );
            },
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              widget.statusLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (widget.labelStyle ??
                      const TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ))
                  .copyWith(color: widget.textColor),
            ),
          ),
          if (widget.metricLabel != null &&
              widget.metricLabel!.isNotEmpty) ...<Widget>[
            const SizedBox(width: 6),
            Text(
              widget.metricLabel!,
              maxLines: 1,
              style: (widget.monoStyle ??
                      const TextStyle(
                        fontSize: 11.0,
                        fontFamily: 'monospace',
                        height: 1.2,
                      ))
                  .copyWith(
                color: muted,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
          if (widget.onStop != null) ...<Widget>[
            Container(
              width: 0.8,
              height: 12,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: widget.borderColor,
            ),
            Semantics(
              button: true,
              label: widget.stopLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onStop,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.stop_rounded,
                      size: 14,
                      color: widget.accentColor,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      widget.stopLabel,
                      style: (widget.labelStyle ??
                              const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ))
                          .copyWith(color: widget.accentColor),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
