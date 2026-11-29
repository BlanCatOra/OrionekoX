import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<bool?> showOperitEnvironment(
  BuildContext context,
  OxOperitPackageStore store,
  OxInstalledOperitPackage package,
) {
  final saved = store.currentInstallation(package);
  final fields = saved.package.environment;
  final linux = Theme.of(context).platform == TargetPlatform.linux;
  final chatReadable = Set<String>.of(saved.chatReadableEnvironment);
  final nameCounts = <String, int>{};
  for (final field in fields) {
    nameCounts.update(field.name, (n) => n + 1, ifAbsent: () => 1);
  }
  final fieldNames = [
    for (final field in fields)
      if (nameCounts[field.name] == 1)
        field.name
      else
        '${field.name}（${field.scope.isEmpty ? '工具包' : field.scope}）',
  ];
  final cleared = <String>{};
  var saving = false;
  String? error;
  return OxSheet.show<bool>(
    context,
    title: '工具包配置',
    child: OxModalControllers(
      create: () => [for (final _ in fields) TextEditingController()],
      builder: (_, controllers) => StatefulBuilder(
        builder: (ctx, update) {
          final t = OxThemeScope.of(ctx);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                linux
                    ? '配置加密保存在本机，试运行可读取已保存值。开启「允许聊天工具读取」后，获准的聊天工具可读取和修改该字段。聊天工具和对话预处理都可能将值发给模型。'
                    : '值加密保存在本机，供声明它的工具读取和修改。',
                style: t.typography.bodyMuted,
              ),
              for (var i = 0; i < fields.length; i++) ...[
                SizedBox(height: t.spacing.md),
                OxTextField(
                  label: fields[i].name,
                  semanticLabel: fieldNames[i],
                  helperText: [
                    if (fields[i].scope.isNotEmpty) fields[i].scope,
                    fields[i].required ? '必填' : '选填',
                    if (fields[i].description.isNotEmpty) fields[i].description,
                  ].join(' · '),
                  hint: cleared.contains(fields[i].slot)
                      ? '保存后清除'
                      : saved.sealedEnvironment.containsKey(fields[i].slot)
                      ? '已配置，留空保留原值'
                      : (linux || fields[i].defaultValue == null
                            ? '尚未配置'
                            : '留空使用工具包默认值'),
                  obscureText: true,
                  controller: controllers[i],
                  enabled: !saving,
                ),
                if (linux)
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controllers[i],
                    builder: (_, input, _) {
                      final slot = fields[i].slot;
                      final hasValue =
                          input.text.trim().isNotEmpty ||
                          (!cleared.contains(slot) &&
                              saved.sealedEnvironment.containsKey(slot));
                      return Row(
                        children: [
                          Expanded(
                            child: Text('允许聊天工具读取', style: t.typography.body),
                          ),
                          OxSwitch(
                            semanticLabel: '允许聊天工具读取 ${fieldNames[i]}',
                            value: hasValue && chatReadable.contains(slot),
                            onChanged: !hasValue || saving
                                ? null
                                : (value) => update(() {
                                    if (value) {
                                      chatReadable.add(slot);
                                    } else {
                                      chatReadable.remove(slot);
                                    }
                                  }),
                          ),
                        ],
                      );
                    },
                  ),
                if (saved.sealedEnvironment.containsKey(fields[i].slot))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OxButton(
                      label: cleared.contains(fields[i].slot)
                          ? '撤销清除'
                          : '清除已保存值',
                      semanticLabel: cleared.contains(fields[i].slot)
                          ? '撤销清除“${fieldNames[i]}”的已保存值'
                          : '清除“${fieldNames[i]}”的已保存值',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: saving
                          ? null
                          : () => update(() {
                              if (!cleared.remove(fields[i].slot)) {
                                controllers[i].clear();
                                cleared.add(fields[i].slot);
                              }
                            }),
                    ),
                  ),
              ],
              if (error != null)
                Semantics(liveRegion: true, child: Text(error!)),
              SizedBox(height: t.spacing.md),
              OxButton(
                label: saving ? '正在保存…' : '保存配置',
                expanded: true,
                onPressed: saving
                    ? null
                    : () async {
                        update(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          await store.saveEnvironment(
                            saved,
                            {
                              for (final slot in cleared) slot: '',
                              for (var i = 0; i < fields.length; i++)
                                if (controllers[i].text.trim().isNotEmpty)
                                  fields[i].slot: controllers[i].text,
                            },
                            chatReadable:
                                linux &&
                                    !setEquals(
                                      chatReadable,
                                      saved.chatReadableEnvironment,
                                    )
                                ? chatReadable
                                : null,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop(true);
                        } on FormatException catch (e) {
                          if (ctx.mounted) update(() => error = e.message);
                        } on Exception {
                          if (ctx.mounted) update(() => error = '无法保存工具包配置');
                        } finally {
                          if (ctx.mounted) update(() => saving = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    ),
  );
}
