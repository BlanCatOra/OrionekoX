import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOxDeskNoteEditor(
  BuildContext context,
  OxAppProviders providers,
  String id,
) async {
  OxHomeApp? current() => providers.homeAppsStore.apps
      .where((app) => app.id == id && app.type == OxHomeAppType.note)
      .firstOrNull;
  final original = current();
  if (original == null) {
    OxToast.show(context, '便笺已移除');
    return;
  }
  final initialTitle = original.title.isEmpty ? '便笺' : original.title;
  var removed = false;
  await OxSheet.show<void>(
    context,
    title: '编辑便笺',
    child: OxModalControllers(
      create: () => [
        TextEditingController(text: initialTitle),
        TextEditingController(text: original.content),
      ],
      builder: (ctx, fields) => StatefulBuilder(
        builder: (ctx, update) {
          final theme = OxThemeScope.of(ctx);
          final sp = theme.spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(controller: fields[0], label: '标题', hint: '便笺标题'),
              SizedBox(height: sp.sm),
              OxTextField(
                controller: fields[1],
                label: '便笺正文',
                hint: '输入内容',
                maxLines: 6,
              ),
              if (removed) ...[
                SizedBox(height: sp.sm),
                Semantics(
                  liveRegion: true,
                  child: Text('便笺已移除', style: theme.typography.bodyMuted),
                ),
              ],
              SizedBox(height: sp.md),
              Row(
                children: [
                  OxButton(
                    label: '复制',
                    tone: OxButtonTone.secondary,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: fields[1].text));
                      OxToast.show(ctx, '已复制便笺正文');
                    },
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: OxButton(
                      label: '保存便笺',
                      expanded: true,
                      onPressed: removed
                          ? null
                          : () {
                              final app = current();
                              if (app == null) {
                                update(() => removed = true);
                                return;
                              }
                              final title = fields[0].text.trim();
                              providers.homeAppsStore.updateApp(
                                app.copyWith(
                                  title: fields[0].text == initialTitle
                                      ? app.title
                                      : title.isEmpty
                                      ? '便笺'
                                      : title,
                                  content: fields[1].text == original.content
                                      ? app.content
                                      : fields[1].text.trim(),
                                ),
                              );
                              providers.persistNow();
                              Navigator.of(ctx).pop();
                            },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}
