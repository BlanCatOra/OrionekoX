import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';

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
}) => showOxPromptDocument(
  context,
  title: name == null ? '合成后系统提示词' : '系统提示词 · $name',
  text: preview.text,
  empty: '系统提示词为空',
  searchLabel: '查找系统提示词',
  copyLabel: '复制合成提示词',
  copied: '已复制系统提示词',
  notes: preview.notes,
  showLength: true,
);

Future<void> showOxPromptDocument(
  BuildContext context, {
  required String title,
  required String text,
  required String empty,
  required String searchLabel,
  required String copyLabel,
  required String copied,
  List<String> notes = const [],
  bool showLength = false,
  TextStyle? style,
}) {
  final t = OxThemeScope.of(context);
  return OxSheet.show<void>(
    context,
    title: title,
    bodyHandlesScroll: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: OxExcerptReader(
            text: text.isEmpty ? empty : text,
            style: style ?? t.typography.body,
            searchLabel: searchLabel,
            footer: notes.isEmpty && (!showLength || text.isEmpty)
                ? null
                : Padding(
                    padding: EdgeInsets.only(top: t.spacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final note in notes)
                          Text(note, style: t.typography.bodyMuted),
                        if (showLength && text.isNotEmpty)
                          Text('共 ${text.characters.length} 字',
                              style: t.typography.resolvedTimestamp),
                      ],
                    ),
                  ),
          ),
        ),
        if (text.isNotEmpty) ...[
          SizedBox(height: t.spacing.sm),
          OxButton(
            label: copyLabel,
            icon: Icons.copy_rounded,
            tone: OxButtonTone.secondary,
            expanded: true,
            onPressed: () => copyOxPromptText(context, text, copied),
          ),
        ],
      ],
    ),
  );
}
