import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'ox_tool_call_card.dart';

class ChatToolChainCard extends StatelessWidget {
  const ChatToolChainCard({
    super.key,
    required this.traces,
    this.onInspect,
  });

  final List<OxToolCallTrace> traces;
  final VoidCallback? onInspect;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(sp.sm),
      decoration: BoxDecoration(
        color: t.colors.surfaceSubtle,
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(color: t.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '工具调用链 (${traces.length})',
                  style: t.typography.label.copyWith(color: t.colors.accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onInspect != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onInspect,
                  child: Text('详情', style: t.typography.topBarSubtitle),
                ),
            ],
          ),
          SizedBox(height: sp.xs),
          ...traces.map(
            (tc) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${OxToolPresentation.forTrace(tc).title} (${tc.durationMs}ms)',
                      style: t.typography.mono,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  OxBadge(
                    label: tc.resolvedOutcome.label,
                    tone: oxToolOutcomeTone(tc.resolvedOutcome),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
