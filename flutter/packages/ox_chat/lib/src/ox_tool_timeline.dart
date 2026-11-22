import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:ox_motion/ox_motion.dart';

/// [OxToolTimelineStep] 的执行状态。
enum OxToolTimelineStatus { running, success, failed, pending }

/// [OxToolTimeline] 中的单步工具调用记录。
@immutable
class OxToolTimelineStep {
  const OxToolTimelineStep({
    required this.id,
    required this.toolName,
    required this.status,
    this.summary = '',
    this.detail = '',
    this.durationMs,
  });

  final String id;
  final String toolName;
  final OxToolTimelineStatus status;
  final String summary;
  final String detail;
  final int? durationMs;
}

/// 纵向多步工具执行链时间轴。
///
/// 通过连续细轨与状态节点展示 Agent 多轮工具调用顺序、耗时（等宽数字）与可展开的参数/输出明细，
/// 展开收起使用 [OxAnimatedSize] 保证在减弱动效下零异常。
class OxToolTimeline extends StatefulWidget {
  const OxToolTimeline({
    super.key,
    required this.steps,
    required this.surfaceColor,
    required this.borderColor,
    required this.textColor,
    required this.mutedColor,
    required this.accentColor,
    required this.successColor,
    required this.errorColor,
    required this.warningColor,
    this.titleStyle,
    this.monoStyle,
    this.initiallyExpandedIds = const <String>{},
    this.onTapStep,
  });

  final List<OxToolTimelineStep> steps;
  final Color surfaceColor;
  final Color borderColor;
  final Color textColor;
  final Color mutedColor;
  final Color accentColor;
  final Color successColor;
  final Color errorColor;
  final Color warningColor;
  final TextStyle? titleStyle;
  final TextStyle? monoStyle;
  final Set<String> initiallyExpandedIds;
  final ValueChanged<OxToolTimelineStep>? onTapStep;

  @override
  State<OxToolTimeline> createState() => _OxToolTimelineState();
}

class _OxToolTimelineState extends State<OxToolTimeline> {
  late final Set<String> _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = Set<String>.of(widget.initiallyExpandedIds);
  }

  Color _dotColor(OxToolTimelineStatus status) {
    return switch (status) {
      OxToolTimelineStatus.running => widget.accentColor,
      OxToolTimelineStatus.success => widget.successColor,
      OxToolTimelineStatus.failed => widget.errorColor,
      OxToolTimelineStatus.pending => widget.warningColor,
    };
  }

  String _statusLabel(OxToolTimelineStatus status) {
    return switch (status) {
      OxToolTimelineStatus.running => '执行中',
      OxToolTimelineStatus.success => '完成',
      OxToolTimelineStatus.failed => '失败',
      OxToolTimelineStatus.pending => '待确认',
    };
  }

  String _formatDuration(int ms) {
    if (ms >= 1000) {
      return '${(ms / 1000.0).toStringAsFixed(1)}s';
    }
    return '${ms}ms';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    final baseTitle = widget.titleStyle ??
        TextStyle(
          fontSize: 13.0,
          fontWeight: FontWeight.w600,
          color: widget.textColor,
          height: 1.3,
        );
    final baseMono = widget.monoStyle ??
        TextStyle(
          fontSize: 11.5,
          fontFamily: 'monospace',
          color: widget.mutedColor,
          height: 1.45,
        );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: widget.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.borderColor, width: 0.85),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < widget.steps.length; i++)
            _buildStepRow(
              widget.steps[i],
              isLast: i == widget.steps.length - 1,
              baseTitle: baseTitle,
              baseMono: baseMono,
            ),
        ],
      ),
    );
  }

  Widget _buildStepRow(
    OxToolTimelineStep step, {
    required bool isLast,
    required TextStyle baseTitle,
    required TextStyle baseMono,
  }) {
    final tone = _dotColor(step.status);
    final hasDetail = step.detail.trim().isNotEmpty;
    final expanded = _expanded.contains(step.id);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 18,
            child: Column(
              children: <Widget>[
                const SizedBox(height: 5),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tone,
                    border: Border.all(
                      color: tone.withValues(alpha: 0.28),
                      width: 2.0,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: widget.borderColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (hasDetail) {
                    setState(() {
                      if (expanded) {
                        _expanded.remove(step.id);
                      } else {
                        _expanded.add(step.id);
                      }
                    });
                  }
                  widget.onTapStep?.call(step);
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            step.toolName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: baseMono.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: widget.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (step.durationMs != null) ...<Widget>[
                          Text(
                            _formatDuration(step.durationMs!),
                            style: baseMono.copyWith(
                              fontSize: 11.0,
                              color: widget.mutedColor,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: tone.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            _statusLabel(step.status),
                            style: baseTitle.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: tone,
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (hasDetail) ...<Widget>[
                          const SizedBox(width: 4),
                          Icon(
                            expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 16,
                            color: widget.mutedColor,
                          ),
                        ],
                      ],
                    ),
                    if (step.summary.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        step.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: baseTitle.copyWith(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w400,
                          color: widget.mutedColor,
                        ),
                      ),
                    ],
                    if (hasDetail)
                      OxAnimatedSize(
                        duration: OxMotionSpec.expandCollapseDuration,
                        alignment: Alignment.topLeft,
                        child: expanded
                            ? Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: widget.borderColor.withValues(
                                    alpha: 0.25,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  step.detail,
                                  style: baseMono.copyWith(
                                    fontSize: 11.0,
                                    color: widget.textColor,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
