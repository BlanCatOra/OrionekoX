import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';

class OxFailedContinuationActivity extends StatelessWidget {
  const OxFailedContinuationActivity({super.key, required this.turns});

  final List<OxHarnessContinuation> turns;

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final turn in turns)
          if (turn.status == 'failed' && turn.activity.isNotEmpty) ...[
            SizedBox(height: theme.spacing.xs),
            Text('第 ${turn.seq} 轮失败', style: theme.typography.label),
            for (final activity in turn.activity)
              if (activity.toolName case final name?)
                Text(
                  '$name · ${activity.status == OxHarnessContinuationActivityStatus.completed ? '已完成' : '失败'}',
                  style: theme.typography.bodyMuted,
                ),
          ],
      ],
    );
  }
}
