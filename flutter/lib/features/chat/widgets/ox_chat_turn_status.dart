import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart'
    show formatBytes;
import 'package:orionekox/core/widgets/ox_motion.dart' show OxInlineTextMorph;
import 'package:orionekox/core/widgets/ox_skeleton.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart'
    show OxButton, OxButtonSize, OxButtonTone;

class OxChatTurnStatus extends StatelessWidget {
  const OxChatTurnStatus({
    super.key,
    required this.label,
    required this.icon,
    this.detail,
    this.progress,
    this.showTrack = false,
    this.acknowledged = false,
    this.action,
    this.motionVisible = true,
  });

  factory OxChatTurnStatus.harness(
    OxHarnessAttachmentProgress progress, {
    Key? key,
    bool motionVisible = true,
  }) {
    final fraction =
        progress.stage == OxHarnessAttachmentStage.sending &&
            progress.totalBytes > 0
        ? progress.sentBytes / progress.totalBytes
        : null;
    final label = switch (progress.stage) {
      OxHarnessAttachmentStage.checking => '核对附件',
      OxHarnessAttachmentStage.sending => '正在传输附件',
      OxHarnessAttachmentStage.awaitingReceipt => '等待主机确认附件',
      OxHarnessAttachmentStage.ready => '附件已确认，等待回复',
    };
    final title = progress.count > 1
        ? '${progress.index}/${progress.count} · ${progress.name}'
        : progress.name;
    final acknowledged = progress.stage == OxHarnessAttachmentStage.ready;
    return OxChatTurnStatus(
      key: key,
      label: label,
      icon: acknowledged
          ? Icons.check_circle_outline_rounded
          : Icons.attach_file_rounded,
      detail: fraction == null
          ? title
          : '${formatBytes(progress.sentBytes)} / ${formatBytes(progress.totalBytes)} · $title',
      progress: fraction,
      showTrack: !acknowledged,
      acknowledged: acknowledged,
      motionVisible: motionVisible,
    );
  }

  factory OxChatTurnStatus.provider({
    Key? key,
    required int sentBytes,
    required int totalBytes,
    bool motionVisible = true,
  }) {
    final sending = totalBytes > 0 && sentBytes < totalBytes;
    final acknowledged = totalBytes > 0 && !sending;
    return OxChatTurnStatus(
      key: key,
      label: switch ((totalBytes > 0, sending)) {
        (false, _) => '正在准备请求',
        (true, true) => '正在发送请求',
        (true, false) => '请求已发送，等待回复',
      },
      icon: acknowledged
          ? Icons.check_circle_outline_rounded
          : Icons.attach_file_rounded,
      detail: sending
          ? '${formatBytes(sentBytes)} / ${formatBytes(totalBytes)}'
          : null,
      progress: sending ? sentBytes / totalBytes : null,
      showTrack: !acknowledged,
      acknowledged: acknowledged,
      motionVisible: motionVisible,
    );
  }

  final String label;
  final IconData icon;
  final String? detail;
  final double? progress;
  final bool showTrack;
  final bool acknowledged;
  final ({String label, VoidCallback onPressed})? action;
  final bool motionVisible;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(
          color: c.borderSubtle,
          width: t.components.borderThin,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: t.spacing.md,
          vertical: t.spacing.xs + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    icon,
                    color: acknowledged ? c.statusSuccess : c.accentInk,
                    size: t.components.iconMd,
                  ),
                ),
                SizedBox(width: t.spacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: OxInlineTextMorph(
                          text: label,
                          style: t.typography.label,
                          maxLines: 2,
                          animated: motionVisible,
                        ),
                      ),
                      if (detail case final text?)
                        Text(
                          text,
                          style: t.typography.resolvedTimestamp.copyWith(
                            color: c.contentSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (action case final action?) ...[
                  SizedBox(width: t.spacing.sm),
                  OxButton(
                    label: action.label,
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: action.onPressed,
                  ),
                ],
              ],
            ),
            if (showTrack) ...[
              SizedBox(height: t.spacing.xs + 2),
              OxLoadingTrack(
                progress: progress,
                height: 4,
                enabled: motionVisible,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
