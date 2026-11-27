import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<Map<String, dynamic>?> showOperitArguments(
  BuildContext context,
  OxOperitTool tool,
) {
  final properties = tool.inputSchema['properties'];
  final requiredNames = tool.inputSchema['required'];
  String? error;
  return OxSheet.show<Map<String, dynamic>>(
    context,
    title: tool.name,
    child: OxModalControllers(
      create: () => [TextEditingController(text: '{}')],
      builder: (sheet, controllers) => StatefulBuilder(
        builder: (ctx, refresh) {
          final t = OxThemeScope.of(ctx);
          final input = controllers.single;
          void run() {
            final raw = input.text;
            final dynamic value;
            try {
              value = jsonDecode(raw);
            } on FormatException catch (e) {
              final offset = (e.offset ?? raw.length).clamp(0, raw.length);
              final lines = raw.substring(0, offset).split('\n');
              refresh(
                () => error =
                    '请检查 JSON 第 ${lines.length} 行、第 ${lines.last.runes.length + 1} 列',
              );
              return;
            }
            if (value is! Map<String, dynamic>) {
              refresh(() => error = '参数需要是 JSON 对象');
              return;
            }
            try {
              OxOperitScriptRunner.validateArguments(tool, value);
            } on FormatException catch (e) {
              refresh(() => error = e.message);
              return;
            }
            Navigator.pop(sheet, value);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '参数 JSON',
                controller: input,
                mono: true,
                minLines: 2,
                maxLines: 7,
                errorText: error,
                onChanged: (_) {
                  if (error != null) refresh(() => error = null);
                },
              ),
              if (tool.parameters.isNotEmpty)
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.only(bottom: t.spacing.sm),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    title: Text(
                      '参数说明（${tool.parameters.length}）',
                      style: t.typography.body,
                    ),
                    children: [
                      for (final name in tool.parameters)
                        _parameter(
                          context: ctx,
                          name: name,
                          property: properties is Map ? properties[name] : null,
                          requiredInput:
                              requiredNames is List &&
                              requiredNames.contains(name),
                        ),
                    ],
                  ),
                ),
              SizedBox(height: t.spacing.sm),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: t.spacing.sm,
                children: [
                  OxButton(
                    label: '取消',
                    tone: OxButtonTone.ghost,
                    onPressed: () => Navigator.pop(sheet),
                  ),
                  OxButton(label: '运行', onPressed: run),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}

Widget _parameter({
  required BuildContext context,
  required String name,
  required Object? property,
  required bool requiredInput,
}) {
  final t = OxThemeScope.of(context);
  final type = property is Map ? property['type'] : null;
  final description = property is Map ? property['description'] : null;
  return Padding(
    padding: EdgeInsets.only(bottom: t.spacing.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [name, if (type is String) type, if (requiredInput) '必填'].join(' · '),
          style: t.typography.mono,
        ),
        if (description is String && description.isNotEmpty)
          Text(description, style: t.typography.bodyMuted),
      ],
    ),
  );
}
