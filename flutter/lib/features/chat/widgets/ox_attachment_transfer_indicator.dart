import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart'
    show formatBytes;
import 'package:orionekox/core/widgets/ox_skeleton.dart';
import 'package:ox_motion/ox_motion.dart';

class OxAttachmentTransferIndicator extends StatelessWidget {
  const OxAttachmentTransferIndicator({
    super.key,
    required this.title,
    required this.status,
    this.sentBytes,
    this.totalBytes,
    this.complete = false,
    this.motionVisible = true,
  });

  factory OxAttachmentTransferIndicator.harness(
    OxHarnessAttachmentProgress progress, {
    Key? key,
    bool motionVisible = true,
  }) {
    final transferring = progress.stage == OxHarnessAttachmentStage.sending;
    final status = switch (progress.stage) {
      OxHarnessAttachmentStage.checking => '核对附件',
      OxHarnessAttachmentStage.sending => '正在传输附件',
      OxHarnessAttachmentStage.awaitingReceipt => '等待主机确认附件',
      OxHarnessAttachmentStage.ready => '附件已确认，等待回复',
    };
    final title = progress.count > 1
        ? '${progress.index}/${progress.count} · ${progress.name}'
        : progress.name;
    return OxAttachmentTransferIndicator(
      key: key,
      title: title,
      status: status,
      sentBytes: transferring ? progress.sentBytes : null,
      totalBytes: transferring ? progress.totalBytes : null,
      complete: progress.stage == OxHarnessAttachmentStage.ready,
      motionVisible: motionVisible,
    );
  }

  factory OxAttachmentTransferIndicator.provider({
    Key? key,
    required int sentBytes,
    required int totalBytes,
    bool motionVisible = true,
  }) {
    final sending = totalBytes > 0 && sentBytes < totalBytes;
    return OxAttachmentTransferIndicator(
      key: key,
      title: '含附件的消息',
      status: switch ((totalBytes > 0, sending)) {
        (false, _) => '正在准备请求',
        (true, true) => '正在发送请求',
        (true, false) => '请求已发送，等待回复',
      },
      sentBytes: sending ? sentBytes : null,
      totalBytes: sending ? totalBytes : null,
      complete: totalBytes > 0 && !sending,
      motionVisible: motionVisible,
    );
  }

  final String title;
  final String status;
  final int? sentBytes;
  final int? totalBytes;
  final bool complete;
  final bool motionVisible;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sent = sentBytes;
    final total = totalBytes;
    final fraction = sent != null && total != null && total > 0
        ? (sent / total).clamp(0.0, 1.0)
        : null;
    final amounts = fraction == null
        ? null
        : '${formatBytes(sent!)} / ${formatBytes(total!)}';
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
        padding: EdgeInsets.all(t.spacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  complete
                      ? Icons.check_circle_outline_rounded
                      : Icons.attach_file_rounded,
                  color: complete ? c.statusSuccess : c.accent,
                  size: 18,
                ),
                SizedBox(width: t.spacing.xs),
                Expanded(
                  child: Text(
                    title,
                    style: t.typography.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            SizedBox(height: t.spacing.xs),
            Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(status, style: t.typography.bodyMuted),
                ),
                if (amounts != null)
                  Text(
                    amounts,
                    style: t.typography.mono.copyWith(
                      color: c.contentSecondary,
                    ),
                  ),
              ],
            ),
            if (!complete) ...[
              SizedBox(height: t.spacing.xs + 2),
              if (fraction == null)
                OxLoadingTrack(enabled: motionVisible)
              else
                OxSpringProgressBar(
                  value: fraction,
                  height: 5,
                  trackColor: c.surfaceMuted,
                  fillColor: c.accent,
                  borderRadius: t.radius.chipBorderRadius.topLeft.x,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
