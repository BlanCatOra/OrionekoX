import 'dart:async';

import 'package:flutter/services.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/services/settings/ox_skin_documents.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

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
    this.onImportFile,
    this.onPickImportFile,
    this.activeVariant,
    this.onSelectVariant,
    this.exportJsonBuilder,
    this.importNotice,
    this.importNoticeIsWarning = false,
    this.themeComparison,
  });

  final OxThemeController themeController;
  final OxThemeVariant? activeVariant;
  final void Function(OxThemeVariant variant)? onSelectVariant;
  final List<OxAppearancePreset> customPresets;
  final OxAppearanceConfig currentConfig;
  final Future<OxSkinExport> Function()? exportJsonBuilder;
  final String? importNotice;
  final bool importNoticeIsWarning;
  final Widget? themeComparison;
  final void Function(OxAppearancePreset preset) onApplyCustomPreset;
  final void Function(String name) onSaveAsCustomPreset;
  final void Function(String id) onDeleteCustomPreset;

  /// 解析并导入 JSON；成功返回 null，输入损坏或非法时返回错误说明文本。
  final FutureOr<String?> Function(String jsonText, bool Function() current)
  onImportJson;
  final FutureOr<String?> Function(OxSkinImportFile file, bool Function() current)?
  onImportFile;
  final Future<OxSkinImportFile?> Function()? onPickImportFile;

  Future<OxSkinExport> _resolvedExportJson() =>
      exportJsonBuilder?.call() ??
      OxSkinTransfer.export(
        OxSkinProjection.syncConfigToDocument(
          currentConfig,
          baseVariant: activeVariant ?? themeController.value,
        ),
      );

  String _variantLabel(OxThemeVariant variant) {
    return switch (variant) {
      OxThemeVariant.paperInk => '纸墨',
      OxThemeVariant.obsidianGlass => '深色玻璃',
      OxThemeVariant.terminalMono => '深色终端',
      OxThemeVariant.orreryAstral => '星仪素纸',
    };
  }

  ({Color canvas, Color card, Color accent, Color ink}) _variantSwatch(
    OxThemeVariant variant,
    bool dark,
  ) {
    final tokens = OxThemes.of(variant, dark: dark);
    return (
      canvas: tokens.colors.canvas,
      card: tokens.colors.surfaceElevated,
      accent: tokens.colors.brandPrimary,
      ink: tokens.colors.contentPrimary,
    );
  }

  void _selectTheme(OxThemeVariant variant) {
    if (onSelectVariant != null) {
      onSelectVariant!(variant);
    } else {
      themeController.select(variant);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final selectedVariant = activeVariant ?? themeController.value;

    final isDarkActive = t.brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('日夜模式', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              AnimatedBuilder(
                animation: themeController,
                builder: (ctx, _) {
                  final mode = themeController.brightnessMode;
                  final sunTimes = OxSunSchedule.computeSunTimes(
                    date: DateTime.now(),
                    latitude: themeController.sunLatitude,
                    longitude: themeController.sunLongitude,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OxSegmentedControl<OxBrightnessMode>(
                        items: const <OxSegmentItem<OxBrightnessMode>>[
                          OxSegmentItem(
                            value: OxBrightnessMode.system,
                            label: '跟随系统',
                          ),
                          OxSegmentItem(
                            value: OxBrightnessMode.light,
                            label: '浅色',
                          ),
                          OxSegmentItem(
                            value: OxBrightnessMode.dark,
                            label: '深色',
                          ),
                          OxSegmentItem(
                            value: OxBrightnessMode.sunSchedule,
                            label: '日出日落',
                          ),
                        ],
                        selectedValue: mode,
                        onChanged: themeController.setBrightnessMode,
                      ),
                      OxAnimatedSize(
                        duration: OxMotionScope.of(ctx)
                            .scale(OxMotionSpec.inPageMoveDuration),
                        curve: OxMotionSpec.inPageMoveCurve,
                        alignment: Alignment.topCenter,
                        child: mode == OxBrightnessMode.sunSchedule
                            ? Padding(
                                padding: EdgeInsets.only(top: sp.sm),
                                child: Container(
                                  padding: EdgeInsets.all(sp.sm),
                                  decoration: BoxDecoration(
                                    color: t.colors.surfaceSubtle,
                                    borderRadius: t.radius.controlBorderRadius,
                                    border: Border.all(
                                      color: t.colors.borderSubtle,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${themeController.sunLocationLabel} · 日出 ${OxSunSchedule.formatHm(sunTimes.sunrise)} · 日落 ${OxSunSchedule.formatHm(sunTimes.sunset)}',
                                              style: t.typography.bodyMuted,
                                            ),
                                          ),
                                          OxButton(
                                            label: '获取定位',
                                            icon: Icons.my_location_rounded,
                                            tone: OxButtonTone.secondary,
                                            size: OxButtonSize.compact,
                                            onPressed: () async {
                                              final loc = await OxSunSchedule
                                                  .fetchDeviceLocation();
                                              if (!ctx.mounted) return;
                                              if (loc != null) {
                                                themeController.setSunLocation(
                                                  latitude: loc.lat,
                                                  longitude: loc.lon,
                                                  label:
                                                      '当前位置 (${loc.lat.toStringAsFixed(1)}°, ${loc.lon.toStringAsFixed(1)}°)',
                                                );
                                                OxToast.show(
                                                  ctx,
                                                  '已同步本机定位并更新日出日落时刻',
                                                  tone: OxToastTone.success,
                                                );
                                              } else {
                                                OxToast.show(
                                                  ctx,
                                                  '未获取到系统定位，请先授予位置权限或直接点选下方城市',
                                                  tone: OxToastTone.warning,
                                                );
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: sp.xs),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final city
                                              in OxSunSchedule.cityPresets)
                                            OxButton(
                                              label: city.name,
                                              tone: themeController
                                                          .sunLocationLabel ==
                                                      city.name
                                                  ? OxButtonTone.primary
                                                  : OxButtonTone.ghost,
                                              size: OxButtonSize.compact,
                                              onPressed: () =>
                                                  themeController.setSunLocation(
                                                latitude: city.lat,
                                                longitude: city.lon,
                                                label: city.name,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  );
                },
              ),
              SizedBox(height: sp.md),
              Divider(height: 1, color: t.colors.borderSubtle),
              SizedBox(height: sp.md),
              Text('预设主题', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Row(
                children: [
                  for (var i = 0; i < OxThemeVariant.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final variant = OxThemeVariant.values[i];
                          final active = variant == selectedVariant;
                          final sw = _variantSwatch(variant, isDarkActive);
                          return Semantics(
                            button: true,
                            selected: active,
                            label: '预览主题 ${_variantLabel(variant)}',
                            child: OxPressScale(
                              pressedScale: 0.95,
                              onTap: () => _selectTheme(variant),
                              child: AnimatedContainer(
                                duration:
                                    OxMotionScope.of(context).microDuration,
                                height: 42,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: sw.canvas,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active
                                        ? t.colors.brandPrimary
                                        : t.colors.borderDefault,
                                    width: active ? 2.0 : 0.9,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: sw.accent,
                                          ),
                                        ),
                                        const Spacer(),
                                        if (active)
                                          Icon(
                                            Icons.check_circle_rounded,
                                            size: 12,
                                            color: sw.accent,
                                          ),
                                      ],
                                    ),
                                    Container(
                                      height: 12,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: sw.card,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Container(
                                          width: 24,
                                          height: 3,
                                          decoration: BoxDecoration(
                                            color: sw.ink.withValues(
                                              alpha: 0.55,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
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
                onChanged: _selectTheme,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OxCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('外观方案管理', style: t.typography.sectionTitle),
              if (customPresets.isNotEmpty) ...[
                SizedBox(height: sp.sm),
                ...customPresets.map(
                  (preset) => OxListTile(
                    leading: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(preset.config.accentHex),
                        borderRadius: BorderRadius.circular(
                          (preset.config.customRadius * 0.5).clamp(4.0, 12.0),
                        ),
                        border: Border.all(
                          color: t.colors.borderStrong.withValues(alpha: 0.35),
                        ),
                      ),
                    ),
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
                          label: '删除',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: () async {
                            final ok = await OxDialog.confirm(
                              context,
                              title: '删除自定义预设',
                              message:
                                  '将永久删除预设「${preset.name}」，不影响当前已生效外观。',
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
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      expanded: true,
                      onPressed: () => _openSavePresetSheet(context),
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: OxButton(
                      label: '导入主题',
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
              if (themeComparison case final comparison?) ...[
                SizedBox(height: sp.md),
                comparison,
              ],
            ],
          ),
        ),
      ],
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
    var picking = false;
    await OxSheet.show<void>(
      context,
      title: '导入外观方案',
      child: OxModalControllers(
        create: () => <TextEditingController>[TextEditingController()],
        builder: (_, ctrls) {
          final ctrl = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final sheetTokens = OxThemeScope.of(sheetCtx);
              bool current() =>
                  sheetCtx.mounted &&
                  ModalRoute.of(sheetCtx)?.isCurrent == true;
              Future<void> preview(FutureOr<String?> Function() load) async {
                if (picking) return;
                setSheetState(() => picking = true);
                try {
                  final error = await load();
                  if (!sheetCtx.mounted || !current()) return;
                  if (error == null) {
                    Navigator.of(sheetCtx).pop();
                  } else {
                    setSheetState(() => errorText = error);
                  }
                } finally {
                  if (current()) setSheetState(() => picking = false);
                }
              }

              Future<void> pickFile() async {
                if (picking) return;
                setSheetState(() => picking = true);
                OxSkinImportFile? file;
                try {
                  file = await onPickImportFile!();
                } on OxSkinImportException catch (error) {
                  if (sheetCtx.mounted) {
                    setSheetState(() => errorText = error.message);
                  }
                } finally {
                  if (sheetCtx.mounted) setSheetState(() => picking = false);
                }
                if (sheetCtx.mounted &&
                    ModalRoute.of(sheetCtx)?.isCurrent == true &&
                    file != null) {
                  final selected = file;
                  await preview(() => onImportFile != null
                      ? onImportFile!(selected, current)
                      : onImportJson(selected.json, current));
                }
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OxTextField(
                    label: '粘贴配置 JSON',
                    hint: '{"schema":"oxskin/1", ...}',
                    controller: ctrl,
                    inputFormatters: [
                      TextInputFormatter.withFunction((oldValue, next) {
                        final text = next.text;
                        if (text.length > OxSkinTransfer.maxClipboardChars &&
                            (text.length > OxSkinTransfer.maxTextBytes ||
                                text.contains('data:image/'))) {
                          scheduleMicrotask(() {
                            if (current()) {
                              setSheetState(
                                () => errorText = '带图片的大主题请通过“选择文件”导入。',
                              );
                            }
                          });
                          return oldValue;
                        }
                        return next;
                      }),
                    ],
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
                  if (onPickImportFile != null) ...[
                    const SizedBox(height: 8),
                    Text('支持 .oxtheme 主题包和 JSON 文件', style: sheetTokens.typography.bodyMuted),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (onPickImportFile != null) ...[
                        Expanded(
                          child: OxButton(
                            label: '选择文件',
                            tone: OxButtonTone.secondary,
                            expanded: true,
                            busy: picking,
                            onPressed: picking ? null : pickFile,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: OxButton(
                          label: '解析并应用',
                          expanded: true,
                          onPressed: picking ? null : () => preview(() => onImportJson(ctrl.text, current)),
                        ),
                      ),
                    ],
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
    final transfer = _resolvedExportJson();
    var saving = false;
    String? error;
    await OxSheet.show<void>(
      context,
      title: '导出外观预设 JSON',
      child: StatefulBuilder(
        builder: (sheetCtx, update) => FutureBuilder<OxSkinExport>(
          future: transfer,
          builder: (ctx, snapshot) {
            final t = OxThemeScope.of(ctx);
            final doc = snapshot.data;
            if (doc == null) {
              if (snapshot.hasError) {
                return Text(
                  snapshot.error is OxSkinImportException
                      ? (snapshot.error! as OxSkinImportException).message
                      : '主题导出失败，请重试。',
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            Future<void> save(bool toFile) async {
              if (saving) return;
              update(() {
                saving = true;
                error = null;
              });
              try {
                final bool done;
                if (toFile) {
                  done = await OxSkinDocuments.save(doc);
                } else {
                  await Clipboard.setData(ClipboardData(text: doc.json));
                  done = true;
                }
                if (done &&
                    ctx.mounted &&
                    ModalRoute.of(ctx)?.isCurrent == true) {
                  Navigator.of(ctx).pop();
                  if (context.mounted) {
                    OxToast.show(context, toFile ? '已保存主题文件' : '已复制外观 JSON');
                  }
                }
              } catch (e) {
                if (ctx.mounted) {
                  update(
                    () => error = e is OxSkinImportException
                        ? e.message
                        : '操作失败，请重试。',
                  );
                }
              } finally {
                if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                  update(() => saving = false);
                }
              }
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (doc.imageBytes == 0 && doc.json.length <= 32768)
                  SelectableText(
                    doc.json,
                    key: const ValueKey<String>('ox_skin_export_json'),
                    style: t.typography.mono,
                  )
                else if (doc.imageBytes > 0)
                  Text('主题中包含壁纸图片。', style: t.typography.body)
                else
                  Text('主题文档已准备好。', style: t.typography.body),
                if (doc.needsReselection)
                  Text(
                    '旧壁纸保存在原设备上。如需附上图片，请重新选图再导出。',
                    style: t.typography.bodyMuted,
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: t.typography.bodyMuted.copyWith(
                      color: t.colors.danger,
                    ),
                  ),
                SizedBox(height: t.spacing.md),
                Wrap(
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.sm,
                  children: [
                    OxButton(
                      label: '保存 JSON 文件',
                      onPressed: saving ? null : () => save(true),
                    ),
                    if (doc.canCopy)
                      OxButton(
                        label: '复制 JSON',
                        tone: OxButtonTone.secondary,
                        onPressed: saving ? null : () => save(false),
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
}
