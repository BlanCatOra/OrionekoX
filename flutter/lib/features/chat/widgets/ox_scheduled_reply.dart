import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:orionekox/core/services/chat_features/ox_protected_reply.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

/// 只为当前可见回复的下一段设一次唤醒。重新挂载和回到前台时按原绝对时间补齐。
class OxScheduledReply extends StatefulWidget {
  const OxScheduledReply({
    super.key,
    required this.segments,
    required this.buildSegment,
    required this.onReveal,
    this.waiting,
    this.receiving = false,
  });
  final List<OxReplySegment> segments;
  final Widget Function(String, int) buildSegment;
  final VoidCallback onReveal;
  final bool receiving;
  final Widget Function(int remaining)? waiting;

  @override
  State<OxScheduledReply> createState() => _OxScheduledReplyState();
}

class _OxScheduledReplyState extends State<OxScheduledReply>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _visible = 0;
  List<String> _displayParts() =>
      formatScheduledReplyParts(widget.segments.map((s) => s.text).toList());
  late List<String> _parts = _displayParts();
  bool _active = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _schedule();
  }

  @override
  void didUpdateWidget(covariant OxScheduledReply oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.segments != widget.segments) {
      _visible = 0;
      _parts = _displayParts();
      _schedule();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      _wake();
    } else {
      _timer?.cancel();
    }
  }

  void _schedule() {
    _timer?.cancel();
    final now = DateTime.now().millisecondsSinceEpoch;
    final segments = widget.segments;
    while (_visible < segments.length &&
        segments[_visible].availableAt <= now) {
      _visible++;
    }
    if (_active && _visible < segments.length) {
      _timer = Timer(
        Duration(milliseconds: segments[_visible].availableAt - now),
        _wake,
      );
    }
  }

  void _wake() {
    if (!mounted) return;
    final before = _visible;
    _schedule();
    if (before != _visible) {
      setState(() {});
      widget.onReveal();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < _visible; i++)
        if (_parts[i].trim().isNotEmpty)
          Padding(
            key: ValueKey(i),
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: widget.buildSegment(_parts[i], i),
          ),
      if (widget.waiting != null && (widget.receiving || _visible < _parts.length))
        widget.waiting!(_parts.length - _visible),
    ],
  );
}
