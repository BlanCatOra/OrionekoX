import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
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
  });

  final OxThemeController themeController;
  final List<OxAppearancePreset> customPresets;
  final OxAppearanceConfig currentConfig;
  final void Function(OxAppearancePreset preset) onApplyCustomPreset;
  final void Function(String name) onSaveAsCustomPreset;
  final void Function(String id) onDeleteCustomPreset;
  final void Function(String jsonText) onImportJson;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('预设管理（内置 + 自定义）', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: OxThemeVariant.values.map((variant) {
              final active = themeController.value == variant;
              return OxButton(
                label: variant.name,
                tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
                onPressed: () => themeController.select(variant),
              );
            }).toList(),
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
                      onPressed: () => onApplyCustomPreset(preset),
                    ),
                    OxButton(
                      label: '删',
                      tone: OxButtonTone.ghost,
                      onPressed: () => onDeleteCustomPreset(preset.id),
                    ),
                  ],
                ),
              ),
            ),
          ],
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: [
              OxButton(
                label: '存为新预设',
                tone: OxButtonTone.secondary,
                onPressed: () => _openSavePresetSheet(context),
              ),
              OxButton(
                label: '导入 JSON',
                tone: OxButtonTone.ghost,
                onPressed: () => _openImportSheet(context),
              ),
              OxButton(
                label: '导出 JSON',
                tone: OxButtonTone.ghost,
                onPressed: () => OxSheet.show<void>(
                  context,
                  title: '导出外观预设 JSON',
                  child: Text(currentConfig.exportJson(), style: t.typography.mono),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openSavePresetSheet(BuildContext context) async {
    final ctrl = TextEditingController(text: '我的夜间预设');
    await OxSheet.show<void>(
      context,
      title: '保存为自定义预设',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxTextField(label: '预设名称', controller: ctrl),
          const SizedBox(height: 12),
          OxButton(
            label: '保存',
            expanded: true,
            onPressed: () {
              onSaveAsCustomPreset(ctrl.text.trim());
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openImportSheet(BuildContext context) async {
    final ctrl = TextEditingController(text: currentConfig.exportJson());
    await OxSheet.show<void>(
      context,
      title: '导入预设 JSON',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxTextField(label: '粘贴配置 JSON', controller: ctrl, maxLines: 4, mono: true),
          const SizedBox(height: 12),
          OxButton(
            label: '解析并应用',
            expanded: true,
            onPressed: () {
              onImportJson(ctrl.text);
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }
}
