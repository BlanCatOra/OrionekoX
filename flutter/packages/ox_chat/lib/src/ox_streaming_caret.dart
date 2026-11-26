import 'package:flutter/widgets.dart';
import 'package:ox_motion/ox_motion.dart';

/// 流式生成末尾的呼吸墨迹光标。
///
/// 在 AI 回复流式输出时以柔和正弦呼吸提示当前生成位置；
/// 当减弱动效或关闭动效开启时，保持常亮不闪烁。
class OxStreamingCaret extends StatefulWidget {
  const OxStreamingCaret({
    super.key,
    required this.color,
    this.width = 2.2,
    this.height = 15.0,
    this.period = const Duration(milliseconds: 920),
  });

  final Color color;
  final double width;
  final double height;
  final Duration period;

  @override
  State<OxStreamingCaret> createState() => _OxStreamingCaretState();
}

class _OxStreamingCaretState extends State<OxStreamingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.period);
    _opacity = _ctrl.drive(
      CurveTween(curve: Curves.easeInOutSine)
          .chain(Tween<double>(begin: 0.22, end: 1.0)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = OxMotionScope.of(context);
    if (motion.physicsEnabled) {
      if (!_ctrl.isAnimating) {
        _ctrl.repeat(reverse: true);
      }
    } else {
      if (_ctrl.isAnimating) {
        _ctrl.stop();
      }
      _ctrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final bar = Container(
      width: widget.width,
      height: widget.height,
      margin: const EdgeInsets.only(left: 3, bottom: 1),
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(widget.width),
      ),
    );
    if (!motion.physicsEnabled) {
      return bar;
    }
    return FadeTransition(opacity: _opacity, child: bar);
  }
}
