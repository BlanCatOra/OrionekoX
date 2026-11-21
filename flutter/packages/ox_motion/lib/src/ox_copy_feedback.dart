import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 具备即时翻转确认与浮动提示的复制反馈按钮。
///
/// 点击后先执行复制回调（或写入剪贴板），图标原地 3D 翻转并弹入对勾，
/// 上方短暂浮出「已复制」微提示胶囊，停留 [feedbackDuration] 后平滑复位。
class OxCopyFeedbackButton extends StatefulWidget {
  const OxCopyFeedbackButton({
    super.key,
    required this.idleIcon,
    required this.copiedIcon,
    required this.onCopy,
    this.copiedLabel = '已复制',
    this.feedbackDuration = const Duration(milliseconds: 1150),
    this.badgeBackgroundColor = const Color(0xE61E1914),
    this.badgeTextColor = const Color(0xFFFFFFFF),
    this.semanticLabel = '复制内容',
    this.minTapSize = 40.0,
  });

  final Widget idleIcon;
  final Widget copiedIcon;
  final FutureOr<void> Function() onCopy;
  final String copiedLabel;
  final Duration feedbackDuration;
  final Color badgeBackgroundColor;
  final Color badgeTextColor;
  final String semanticLabel;
  final double minTapSize;

  /// 直接写入剪贴板的便捷工厂构造。
  factory OxCopyFeedbackButton.clipboard({
    Key? key,
    required String textToCopy,
    required Widget idleIcon,
    required Widget copiedIcon,
    VoidCallback? onCopied,
    String copiedLabel = '已复制',
    Color badgeBackgroundColor = const Color(0xE61E1914),
    Color badgeTextColor = const Color(0xFFFFFFFF),
    String semanticLabel = '复制内容',
  }) {
    return OxCopyFeedbackButton(
      key: key,
      idleIcon: idleIcon,
      copiedIcon: copiedIcon,
      copiedLabel: copiedLabel,
      badgeBackgroundColor: badgeBackgroundColor,
      badgeTextColor: badgeTextColor,
      semanticLabel: semanticLabel,
      onCopy: () async {
        await Clipboard.setData(ClipboardData(text: textToCopy));
        onCopied?.call();
      },
    );
  }

  @override
  State<OxCopyFeedbackButton> createState() => _OxCopyFeedbackButtonState();
}

class _OxCopyFeedbackButtonState extends State<OxCopyFeedbackButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipCtrl;
  Timer? _resetTimer;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _flipCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _flipCtrl.dispose();
    super.dispose();
  }

  Future<void> _triggerCopy() async {
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    await widget.onCopy();
    if (!mounted) return;

    _resetTimer?.cancel();
    setState(() => _copied = true);

    if (motion.physicsEnabled) {
      _flipCtrl.animateWith(
        SpringSimulation(OxMotionSpec.snappySpring, _flipCtrl.value, 1.0, 2.2),
      );
    } else {
      _flipCtrl.value = 1.0;
    }

    _resetTimer = Timer(widget.feedbackDuration, () {
      if (!mounted) return;
      setState(() => _copied = false);
      final currentMotion = OxMotionScope.of(context);
      if (currentMotion.physicsEnabled) {
        _flipCtrl.animateWith(
          SpringSimulation(OxMotionSpec.gentleSpring, _flipCtrl.value, 0.0, -1.2),
        );
      } else {
        _flipCtrl.value = 0.0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      liveRegion: _copied,
      label: _copied ? widget.copiedLabel : widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _triggerCopy,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: widget.minTapSize,
                minHeight: widget.minTapSize,
              ),
              child: Center(
                widthFactor: 1.0,
                heightFactor: 1.0,
                child: AnimatedBuilder(
                  animation: _flipCtrl,
                  builder: (context, _) {
                    final v = _flipCtrl.value.clamp(0.0, 1.15);
                    final showCopied = v >= 0.5;
                    final angle = showCopied
                        ? (1.0 - v.clamp(0.5, 1.0)) * math.pi
                        : v.clamp(0.0, 0.5) * math.pi;
                    final popScale = 1.0 + math.sin(v.clamp(0.0, 1.0) * math.pi) * 0.14;
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.002)
                        ..rotateY(angle)
                        ..scaleByDouble(popScale, popScale, 1.0, 1.0),
                      child: showCopied ? widget.copiedIcon : widget.idleIcon,
                    );
                  },
                ),
              ),
            ),
            Positioned(
              top: -26,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _flipCtrl,
                  builder: (context, child) {
                    final p = _flipCtrl.value.clamp(0.0, 1.0);
                    if (p <= 0.02) return const SizedBox.shrink();
                    final dy = (1.0 - p) * 8.0;
                    return Opacity(
                      opacity: p,
                      child: Transform.translate(
                        offset: Offset(0, dy),
                        child: child,
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: widget.badgeBackgroundColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.copiedLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: widget.badgeTextColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
