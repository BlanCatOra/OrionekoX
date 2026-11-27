import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> copyOxPromptText(
  BuildContext context,
  String text,
  String successMessage,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } on Exception {
    if (context.mounted) {
      OxToast.show(context, '无法写入剪贴板', tone: OxToastTone.error);
    }
    return;
  }
  if (context.mounted) {
    OxToast.show(context, successMessage, tone: OxToastTone.success);
  }
}

Future<void> showOxPromptPreview(
  BuildContext context,
  OxPromptPreview preview, {
  String? name,
}) {
  final t = OxThemeScope.of(context);
  final c = t.colors;
  final composed = preview.text;
  return OxSheet.show<void>(
    context,
    title: name == null ? '合成后系统提示词' : '系统提示词 · $name',
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(t.radius.sm),
                border: Border.all(color: c.borderSubtle),
              ),
              child: SelectableText(
                composed.isEmpty ? '系统提示词为空' : composed,
                style: t.typography.body,
              ),
            ),
            for (final note in preview.notes)
              Text(note, style: t.typography.bodyMuted),
            if (composed.isNotEmpty) ...[
              SizedBox(height: t.spacing.xs),
              Text(
                '共 ${composed.characters.length} 字',
                style: t.typography.resolvedTimestamp,
              ),
            ],
            const SizedBox(height: 12),
            OxButton(
              label: '复制合成提示词',
              icon: Icons.copy_rounded,
              tone: OxButtonTone.secondary,
              expanded: true,
              onPressed: composed.isEmpty
                  ? null
                  : () => copyOxPromptText(context, composed, '已复制系统提示词'),
            ),
          ],
        ),
      ),
    ),
  );
}
