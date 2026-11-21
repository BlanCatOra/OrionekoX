import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';

class PresetManagerPanel extends StatelessWidget {
  const PresetManagerPanel({
    super.key,
    required this.themeController,
    required this.customPresets,
    required this.currentConfig,
    required this.onApplyCustomPreset,
    required this.onSaveAsCustomPreset,
    required this.onDeleteCustomPreset,
    required this.onImportJson,
    this.activeVariant,
    this.onSelectVariant,
    this.exportJsonBuilder,
    this.importNotice,
    this.importNoticeIsWarning = false,
  });

  final OxThemeController themeController;
  final OxThemeVariant? activeVariant;
  final void Function(OxThemeVariant variant)? onSelectVariant;
  final List<OxAppearancePreset> customPresets;
  final OxAppearanceConfig currentConfig;
  final String Function()? exportJsonBuilder;
  final String? importNotice;
  final bool importNoticeIsWarning;
  final void Function(OxAppearancePreset preset) onApplyCustomPreset;
  final void Function(String name) onSaveAsCustomPreset;
  final void Function(String id) onDeleteCustomPreset;

  /// 解析并导入 JSON；成功返回 null，输入损坏或非法时返回错误说明文本。
  final String? Function(String jsonText) onImportJson;

  String _resolvedExportJson() =>
      exportJsonBuilder?.call() ?? currentConfig.exportJson(pretty: true);

  String _variantLabel(OxThemeVariant variant) {
    return switch (variant) {
      OxThemeVariant.paperInk => '浅色纸墨',
      OxThemeVariant.obsidianGlass => '深色玻璃',
      OxThemeVariant.terminalMono => '深色终端',
      OxThemeVariant.orreryAstral => '星仪素纸',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final selectedVariant = activeVariant ?? themeController.value;

    return OxCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('预设主题', style: t.typography.sectionTitle),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ThemePresetsPage(controller: themeController),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '标本画廊',
                        style: t.typography.label.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: t.colors.accentInk,
                        ),
                      ),
                      const SizedBox(width: 1),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: t.colors.accentInk,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          OxSegmentedControl<OxThemeVariant>(
            items: OxThemeVariant.values
                .map(
                  (variant) => OxSegmentItem<OxThemeVariant>(
                    value: variant,
                    label: _variantLabel(variant),
                  ),
                )
                .toList(),
            selectedValue: selectedVariant,
            onChanged: (variant) {
              if (onSelectVariant != null) {
                onSelectVariant!(variant);
              } else {
                themeController.select(variant);
              }
            },
          ),
          if (customPresets.isNotEmpty) ...[
            SizedBox(height: sp.md),
            Text('用户自定义预设', style: t.typography.label),
            SizedBox(height: sp.xs),
            ...customPresets.map(
              (preset) => OxListTile(
                title: preset.name,
                subtitle:
                    '圆角 ${preset.config.customRadius.round()}dp · ${preset.config.uiFontFamily}',
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    OxButton(
                      label: '应用',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () => onApplyCustomPreset(preset),
                    ),
                    OxButton(
                      label: '删',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () async {
                        final ok = await OxDialog.confirm(
                          context,
                          title: '删除自定义预设',
                          message: '将永久删除预设「${preset.name}」，不影响当前已生效外观。',
                          confirmLabel: '确认删除',
                          destructive: true,
                        );
                        if (!ok) return;
                        onDeleteCustomPreset(preset.id);
                        if (context.mounted) {
                          OxToast.show(
                            context,
                            '已删除预设「${preset.name}」',
                            tone: OxToastTone.success,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (importNotice != null && importNotice!.trim().isNotEmpty) ...[
            SizedBox(height: sp.sm),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(sp.sm),
              decoration: BoxDecoration(
                color: importNoticeIsWarning
                    ? t.colors.warning.withValues(alpha: 0.14)
                    : t.colors.accentSoft,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(
                  color: importNoticeIsWarning
                      ? t.colors.warning
                      : t.colors.border,
                ),
              ),
              child: Text(
                importNotice!,
                key: const ValueKey<String>('ox_skin_import_notice'),
                style: t.typography.bodyMuted.copyWith(
                  color: t.colors.inkPrimary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OxButton(
                  label: '存为新预设',
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => _openSavePresetSheet(context),
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: OxButton(
                  label: '导入 JSON',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => _openImportSheet(context),
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: OxButton(
                  label: '导出 JSON',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  expanded: true,
                  onPressed: () => _openExportSheet(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openSavePresetSheet(BuildContext context) async {
    await OxSheet.show<void>(
      context,
      title: '保存为自定义预设',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: '自定义改版方案'),
        ],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls.first;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(label: '预设名称', controller: ctrl),
              const SizedBox(height: 12),
              OxButton(
                label: '保存',
                expanded: true,
                onPressed: () {
                  final trimmed = ctrl.text.trim();
                  if (trimmed.isEmpty) return;
                  onSaveAsCustomPreset(trimmed);
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openImportSheet(BuildContext context) async {
    String? errorText;
    await OxSheet.show<void>(
      context,
      title: '导入预设 JSON',
      child: OxModalControllers(
        create: () => <TextEditingController>[TextEditingController()],
        builder: (_, ctrls) {
          final ctrl = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final sheetTokens = OxThemeScope.of(sheetCtx);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OxTextField(
                    label: '粘贴配置 JSON',
                    hint: '{"schema":"oxskin/1", ...}',
                    controller: ctrl,
                    maxLines: 5,
                    mono: true,
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      key: const ValueKey<String>('ox_skin_import_error'),
                      style: sheetTokens.typography.bodyMuted.copyWith(
                        color: sheetTokens.colors.danger,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OxButton(
                    label: '解析并应用',
                    expanded: true,
                    onPressed: () {
                      final err = onImportJson(ctrl.text);
                      if (err != null) {
                        setSheetState(() => errorText = err);
                        return;
                      }
                      Navigator.of(sheetCtx).pop();
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openExportSheet(BuildContext context) async {
    final jsonOut = _resolvedExportJson();
    await OxSheet.show<void>(
      context,
      title: '导出外观预设 JSON',
      child: Builder(
        builder: (sheetCtx) {
          final t = OxThemeScope.of(sheetCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                jsonOut,
                key: const ValueKey<String>('ox_skin_export_json'),
                style: t.typography.mono,
              ),
              SizedBox(height: t.spacing.md),
              Row(
                children: [
                  Expanded(
                    child: OxButton(
                      label: '复制 JSON',
                      tone: OxButtonTone.tintedCapsule,
                      expanded: true,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: jsonOut));
                        Navigator.of(sheetCtx).pop();
                        OxToast.show(context, '已复制外观 JSON');
                      },
                    ),
                  ),
                  SizedBox(width: t.spacing.xs),
                  OxCopyFeedbackButton.clipboard(
                    textToCopy: jsonOut,
                    semanticLabel: '快速复制 JSON',
                    badgeBackgroundColor: t.colors.contentPrimary,
                    badgeTextColor: t.colors.surface,
                    idleIcon: Icon(
                      Icons.content_copy_rounded,
                      size: 18,
                      color: t.colors.contentSecondary,
                    ),
                    copiedIcon: Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: t.colors.statusSuccess,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
