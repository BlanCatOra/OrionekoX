import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxApprovalPanelState {
  waiting('等待审批', Icons.shield_outlined),
  submitting('正在提交…', Icons.sync_rounded),
  awaitingConfirmation('已提交，等待确认。', Icons.hourglass_empty_rounded),
  retry('审批提交失败，请重试。', Icons.error_outline_rounded),
  approved('已允许一次。', Icons.check_circle_outline_rounded),
  rejected('已拒绝。', Icons.block_rounded),
  expired('审批已过期。', Icons.schedule_rounded),
  unavailable('审批暂不可用。', Icons.info_outline_rounded);

  const OxApprovalPanelState(this._label, this._icon);

  final String _label;
  final IconData _icon;
}

/// 展示审批请求和调用方提供的回执。操作通过调用方的回调提交。
class OxApprovalPanel extends StatelessWidget {
  const OxApprovalPanel({
    super.key,
    this.title,
    this.detail = '',
    required this.state,
    this.statusMessage,
    this.onApprove,
    this.onReject,
    this.approveLabel = '允许一次',
    this.rejectTone = OxButtonTone.danger,
    this.embedded = false,
  });

  final String? title;
  final String detail;
  final OxApprovalPanelState state;
  final String? statusMessage;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final String approveLabel;
  final OxButtonTone rejectTone;

  /// 工具卡片已有标题和待审批提示时，直接嵌入操作与状态变更提示。
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final accent = switch (state) {
      OxApprovalPanelState.waiting ||
      OxApprovalPanelState.expired => c.statusWarning,
      OxApprovalPanelState.submitting ||
      OxApprovalPanelState.awaitingConfirmation => c.accentInk,
      OxApprovalPanelState.retry => c.statusError,
      OxApprovalPanelState.approved => c.statusSuccess,
      OxApprovalPanelState.rejected ||
      OxApprovalPanelState.unavailable => c.contentSecondary,
    };
    final canDecide =
        state == OxApprovalPanelState.waiting ||
        state == OxApprovalPanelState.retry;
    final showActions = switch (state) {
      OxApprovalPanelState.waiting ||
      OxApprovalPanelState.submitting ||
      OxApprovalPanelState.awaitingConfirmation ||
      OxApprovalPanelState.retry => true,
      OxApprovalPanelState.unavailable => onApprove != null || onReject != null,
      _ => false,
    };
    final feedback = statusMessage;
    final hasFeedback = feedback != null && feedback.trim().isNotEmpty;
    final showStatus =
        !embedded || state != OxApprovalPanelState.waiting || hasFeedback;
    final heading = title;
    final hasTitle = heading != null && heading.trim().isNotEmpty;
    final hasDetail = detail.trim().isNotEmpty;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showStatus)
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              hasFeedback ? feedback : state._label,
              style: t.typography.label.copyWith(
                fontWeight: FontWeight.w600,
                color: c.contentPrimary,
              ),
            ),
          ),
        if (hasTitle) ...[
          if (showStatus) SizedBox(height: sp.xs),
          Text(
            heading,
            style: t.typography.body.copyWith(color: c.contentPrimary),
          ),
        ],
        if (hasDetail) ...[
          if (showStatus || hasTitle) SizedBox(height: sp.sm),
          _OxApprovalDetail(detail: detail),
        ],
        if (showActions) ...[
          if (showStatus || hasTitle || hasDetail) SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
            children: [
              OxButton(
                label: approveLabel,
                icon: Icons.check_rounded,
                size: OxButtonSize.compact,
                onPressed: canDecide ? onApprove : null,
              ),
              OxButton(
                label: '拒绝',
                icon: Icons.close_rounded,
                tone: rejectTone,
                size: OxButtonSize.compact,
                onPressed: canDecide ? onReject : null,
              ),
            ],
          ),
        ],
      ],
    );
    if (embedded) return body;

    final motion = OxMotionScope.of(context);
    return AnimatedContainer(
      duration: motion.scale(OxMotionSpec.microDuration),
      curve: OxMotionSpec.microCurve,
      padding: EdgeInsets.all(sp.md),
      decoration: BoxDecoration(
        color: Color.alphaBlend(accent.withValues(alpha: 0.08), c.surface),
        borderRadius: t.radius.controlBorderRadius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(
          color: accent.withValues(alpha: 0.34),
          width: t.components.borderThin,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(state._icon, color: accent, size: t.components.iconMd),
          SizedBox(width: sp.sm),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _OxApprovalDetail extends StatefulWidget {
  const _OxApprovalDetail({required this.detail});

  final String detail;

  @override
  State<_OxApprovalDetail> createState() => _OxApprovalDetailState();
}

class _OxApprovalDetailState extends State<_OxApprovalDetail> {
  static const _previewLines = 2;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final style = t.typography.mono.copyWith(color: c.contentSecondary);
    final detail = widget.detail;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: t.radius.controlBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.all(sp.sm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final painter = TextPainter(
              text: TextSpan(text: detail, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.maybeLocaleOf(context),
              maxLines: _previewLines,
              ellipsis: '…',
            )..layout(maxWidth: constraints.maxWidth);
            final canExpand = painter.didExceedMaxLines;
            painter.dispose();
            if (!canExpand) return SelectableText(detail, style: style);

            final label = _expanded ? '收起详情' : '查看详情';
            void toggle() => setState(() => _expanded = !_expanded);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxAnimatedSize(
                  curve: OxMotionSpec.expandCollapseCurve,
                  child: _expanded
                      ? ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: sp.xxl * 4),
                          child: SingleChildScrollView(
                            primary: false,
                            child: SelectableText(detail, style: style),
                          ),
                        )
                      : Text(
                          detail,
                          maxLines: _previewLines,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    button: true,
                    expanded: _expanded,
                    onTap: toggle,
                    label: label,
                    excludeSemantics: true,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: t.radius.controlBorderRadius,
                        onTap: toggle,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: t.components.buttonMinHeight,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  label,
                                  style: t.typography.label.copyWith(
                                    color: c.accentInk,
                                  ),
                                ),
                              ),
                              Icon(
                                _expanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 18,
                                color: c.accentInk,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
