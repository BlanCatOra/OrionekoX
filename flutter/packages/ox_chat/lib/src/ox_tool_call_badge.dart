import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 工具调用状态。
enum OxToolCallState {
  running,
  success,
  error,
  pending,
}

/// 紧凑型工具调用状态胶囊：展示工具名、执行状态与等宽耗时。
class OxToolCallBadge extends StatefulWidget {
  const OxToolCallBadge({
    super.key,
    required this.name,
    required this.state,
    this.durationMs,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
    required this.accentColor,
    required this.successColor,
    required this.errorColor,
    required this.mutedColor,
    required this.labelStyle,
    required this.monoStyle,
    this.onTap,
  });

  final String name;
  final OxToolCallState state;
  final int? durationMs;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final Color accentColor;
  final Color successColor;
  final Color errorColor;
  final Color mutedColor;
  final TextStyle labelStyle;
  final TextStyle monoStyle;
  final VoidCallback? onTap;

  @override
  State<OxToolCallBadge> createState() => _OxToolCallBadgeState();
}

class _OxToolCallBadgeState extends State<OxToolCallBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant OxToolCallBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final animate = widget.state == OxToolCallState.running &&
        OxMotionScope.of(context).physicsEnabled;
    if (animate) {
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

  Color get _statusColor {
    switch (widget.state) {
      case OxToolCallState.running:
        return widget.accentColor;
      case OxToolCallState.success:
        return widget.successColor;
      case OxToolCallState.error:
        return widget.errorColor;
      case OxToolCallState.pending:
        return widget.mutedColor;
    }
  }

  IconData? get _statusIcon {
    switch (widget.state) {
      case OxToolCallState.running:
        return null;
      case OxToolCallState.success:
        return Icons.check_circle_outline_rounded;
      case OxToolCallState.error:
        return Icons.error_outline_rounded;
      case OxToolCallState.pending:
        return Icons.schedule_rounded;
    }
  }

  String _formatDuration(int ms) {
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor;
    final icon = _statusIcon;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: widget.borderColor, width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null)
            Icon(icon, size: 13.5, color: statusColor)
          else
            FadeTransition(
              opacity: Tween<double>(begin: 0.35, end: 1.0).animate(
                CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
              ),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: widget.labelStyle.copyWith(
                fontSize: 12.0,
                fontWeight: FontWeight.w600,
                color: widget.foregroundColor,
              ),
            ),
          ),
          if (widget.durationMs != null) ...<Widget>[
            const SizedBox(width: 6),
            Text(
              _formatDuration(widget.durationMs!),
              style: widget.monoStyle.copyWith(
                fontSize: 11.0,
                color: widget.mutedColor,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );

    if (widget.onTap == null) return pill;
    return Semantics(
      button: true,
      label: '工具 ${widget.name}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: pill,
      ),
    );
  }
}
