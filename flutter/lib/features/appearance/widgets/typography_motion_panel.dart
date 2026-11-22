import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class TypographyMotionPanel extends StatelessWidget {
  const TypographyMotionPanel({
    super.key,
    required this.config,
    required this.onChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;

  static const List<({String id, String label, String sample, String? family, List<String> fallback})>
  _uiFonts = <({String id, String label, String sample, String? family, List<String> fallback})>[
    (
      id: 'System',
      label: '系统无衬线',
      sample: 'Aa 简洁清晰',
      family: uiFontFamily,
      fallback: cjkFontFallback,
    ),
    (
      id: 'Noto Sans SC',
      label: 'Noto Sans SC',
      sample: 'Aa 现代黑体',
      family: 'Noto Sans SC',
      fallback: cjkFontFallback,
    ),
    (
      id: 'Noto Serif SC',
      label: 'Noto Serif SC',
      sample: 'Aa 典雅衬线',
      family: 'Noto Serif SC',
      fallback: serifCjkFallback,
    ),
  ];

  static const List<({String id, String label, String sample})> _monoFonts =
      <({String id, String label, String sample})>[
        (id: 'IBM Plex Mono', label: 'IBM Plex Mono', sample: '0x2A -> fn()'),
        (id: 'JetBrains Mono', label: 'JetBrains Mono', sample: '0x2A -> fn()'),
        (id: 'Fira Code', label: 'Fira Code', sample: '0x2A -> fn()'),
        (id: 'monospace', label: '系统等宽', sample: '0x2A -> fn()'),
      ];

  String? _buildFontAvailabilityNote() {
    final notes = <String>[];
    if (config.customFontPath != null && config.customFontPath!.isNotEmpty) {
      final n = OxSkinAssetAuditor.checkFontFile(
        config.customFontPath!,
        isCodeFont: false,
      );
      notes.add(n.message);
    } else if (config.extensions['unavailableFontPath'] != null) {
      notes.add(
        '导入界面字体不可用（${config.extensions['unavailableFontPath']}），已回退默认字体',
      );
    } else if (config.extensions['unavailableUiFont'] != null) {
      notes.add(
        '未内置字体「${config.extensions['unavailableUiFont']}」，已回退默认字体',
      );
    }

    if (config.customCodeFontPath != null &&
        config.customCodeFontPath!.isNotEmpty) {
      final n = OxSkinAssetAuditor.checkFontFile(
        config.customCodeFontPath!,
        isCodeFont: true,
      );
      notes.add(n.message);
    } else if (config.extensions['unavailableCodeFontPath'] != null) {
      notes.add(
        '导入代码字体不可用（${config.extensions['unavailableCodeFontPath']}），已回退等宽字体',
      );
    } else if (config.extensions['unavailableMonoFont'] != null) {
      notes.add(
        '未内置代码字体「${config.extensions['unavailableMonoFont']}」，已回退等宽字体',
      );
    }

    if (notes.isEmpty) return null;
    return notes.join('；');
  }

  String _weightLabel(int weight) {
    if (weight <= 300) return '300 纤细';
    if (weight <= 400) return '400 常规';
    if (weight <= 500) return '500 中等';
    if (weight <= 600) return '600 半粗';
    return '700 粗体';
  }

  Future<void> _openUiFontPicker(BuildContext context) async {
    await OxSheet.show<void>(
      context,
      title: '界面字体',
      child: Builder(
        builder: (sheetCtx) {
          final t = OxThemeScope.of(sheetCtx);
          final c = t.colors;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: _uiFonts.map((f) {
              final selected = config.uiFontFamily == f.id;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  onChanged(
                    config.copyWith(
                      uiFontFamily: f.id,
                      clearCustomFontPath: true,
                      extensions: <String, dynamic>{
                        ...config.extensions,
                        'unavailableUiFont': null,
                        'unavailableFontPath': null,
                      },
                    ),
                  );
                  Navigator.of(sheetCtx).pop();
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? c.accentSoft : c.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: selected ? c.brandPrimary : c.borderDefault,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          f.sample,
                          style: t.typography.body.copyWith(
                            fontFamily: f.family,
                            fontFamilyFallback: f.fallback,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        f.label,
                        style: t.typography.label.copyWith(
                          color: selected
                              ? c.brandPrimary
                              : c.contentSecondary,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Future<void> _openMonoFontPicker(BuildContext context) async {
    await OxSheet.show<void>(
      context,
      title: '代码字体',
      child: Builder(
        builder: (sheetCtx) {
          final t = OxThemeScope.of(sheetCtx);
          final c = t.colors;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: _monoFonts.map((f) {
              final selected = config.monoFontFamily == f.id;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  onChanged(
                    config.copyWith(
                      monoFontFamily: f.id,
                      clearCustomCodeFontPath: true,
                      extensions: <String, dynamic>{
                        ...config.extensions,
                        'unavailableMonoFont': null,
                        'unavailableCodeFontPath': null,
                      },
                    ),
                  );
                  Navigator.of(sheetCtx).pop();
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? c.accentSoft : c.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: selected ? c.brandPrimary : c.borderDefault,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          f.sample,
                          style: t.typography.mono.copyWith(
                            fontFamily: f.id,
                            fontFamilyFallback: monoFallback,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      Text(
                        f.label,
                        style: t.typography.label.copyWith(
                          color: selected
                              ? c.brandPrimary
                              : c.contentSecondary,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final fontNote = _buildFontAvailabilityNote();

    return Column(
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('字体与排版', style: t.typography.sectionTitle),
                  ),
                  if ((config.fontScale - 1.0).abs() > 0.02 ||
                      (config.lineHeight - 1.6).abs() > 0.02 ||
                      config.fontWeightValue != 400)
                    OxButton(
                      label: '恢复默认',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () => onChanged(
                        config.copyWith(
                          fontScale: 1.0,
                          lineHeight: 1.6,
                          fontWeightValue: 400,
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(sp.sm),
                decoration: BoxDecoration(
                  color: t.colors.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: t.colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实时排版示例（${config.uiFontFamily}）',
                      key: const ValueKey<String>('ox_typography_body_sample'),
                      style: t.typography.body,
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      'code(${config.monoFontFamily}): OxThemeScope.of(context);',
                      key: const ValueKey<String>('ox_typography_mono_sample'),
                      style: t.typography.mono,
                    ),
                  ],
                ),
              ),
              SizedBox(height: sp.sm),
              OxChoiceChipGroup<String>(
                scrollable: false,
                compact: true,
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'compact', label: '紧凑信息'),
                  OxSegmentItem(value: 'standard', label: '标准均衡'),
                  OxSegmentItem(value: 'reading', label: '舒朗阅读'),
                  OxSegmentItem(value: 'large', label: '长辈大字'),
                ],
                selectedValue: config.fontScale <= 0.93
                    ? 'compact'
                    : (config.fontScale >= 1.28
                        ? 'large'
                        : (config.fontScale >= 1.10 ? 'reading' : 'standard')),
                onChanged: (preset) {
                  switch (preset) {
                    case 'compact':
                      onChanged(
                        config.copyWith(fontScale: 0.90, lineHeight: 1.45),
                      );
                    case 'reading':
                      onChanged(
                        config.copyWith(fontScale: 1.15, lineHeight: 1.75),
                      );
                    case 'large':
                      onChanged(
                        config.copyWith(fontScale: 1.35, lineHeight: 1.80),
                      );
                    default:
                      onChanged(
                        config.copyWith(fontScale: 1.00, lineHeight: 1.60),
                      );
                  }
                },
              ),
              if (fontNote != null) ...[
                SizedBox(height: sp.xs),
                Text(
                  fontNote,
                  key: const ValueKey<String>('ox_font_availability_status'),
                  style: t.typography.topBarSubtitle.copyWith(
                    color: t.colors.warning,
                  ),
                ),
              ],
              SizedBox(height: sp.xs),
              OxListTile(
                title: '界面字体',
                horizontalPadding: 0,
                trailing: Text(
                  config.uiFontFamily,
                  style: t.typography.bodyMuted,
                ),
                showChevron: true,
                onTap: () => _openUiFontPicker(context),
              ),
              OxListTile(
                title: '代码字体',
                horizontalPadding: 0,
                trailing: Text(
                  config.monoFontFamily,
                  style: t.typography.mono.copyWith(
                    color: t.colors.contentSecondary,
                  ),
                ),
                showChevron: true,
                showDivider: false,
                onTap: () => _openMonoFontPicker(context),
              ),
              SizedBox(height: sp.sm),
              OxParameterSlider(
                sliderKey: const ValueKey<String>('ox_slider_font_weight'),
                label: '字重',
                value: config.fontWeightValue.clamp(300, 700).toDouble(),
                min: 300,
                max: 700,
                divisions: 4,
                defaultValue: 400,
                valueLabel: _weightLabel(config.fontWeightValue),
                lowHint: '300',
                highHint: '700',
                onChanged: (v) => onChanged(
                  config.copyWith(fontWeightValue: ((v / 100).round() * 100)),
                ),
              ),
              SizedBox(height: sp.xs),
              OxParameterSlider(
                sliderKey: const ValueKey<String>('ox_slider_font_scale'),
                label: '字号缩放',
                value: config.fontScale.clamp(0.8, 1.5),
                min: 0.8,
                max: 1.5,
                defaultValue: 1.0,
                valueLabel: '${config.fontScale.toStringAsFixed(2)}x',
                lowHint: '0.8x',
                highHint: '1.5x',
                onChanged: (v) => onChanged(config.copyWith(fontScale: v)),
              ),
              SizedBox(height: sp.xs),
              OxParameterSlider(
                sliderKey: const ValueKey<String>('ox_slider_line_height'),
                label: '行高倍率',
                value: config.lineHeight.clamp(0.8, 2.2),
                min: 0.8,
                max: 2.2,
                defaultValue: 1.6,
                valueLabel: config.lineHeight.toStringAsFixed(2),
                lowHint: '0.8',
                highHint: '2.2',
                onChanged: (v) => onChanged(config.copyWith(lineHeight: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('动效控制', style: t.typography.sectionTitle),
              OxListTile(
                title: '启用交互动效',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: config.motionEnabled,
                  semanticLabel: '启用交互动效',
                  onChanged: (v) =>
                      onChanged(config.copyWith(motionEnabled: v)),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                horizontalPadding: 0,
                showDivider: false,
                trailing: OxSwitch(
                  value: config.reduceMotion,
                  semanticLabel: '减弱动态效果',
                  onChanged: (v) => onChanged(config.copyWith(reduceMotion: v)),
                ),
              ),
              SizedBox(height: sp.xs),
              OxParameterSlider(
                sliderKey: const ValueKey<String>('ox_slider_motion_scale'),
                label: '动效时长倍率',
                value: config.motionScale.clamp(0.5, 2.0),
                min: 0.5,
                max: 2.0,
                divisions: 6,
                defaultValue: 1.0,
                valueLabel: '${config.motionScale.toStringAsFixed(1)}x',
                lowHint: '0.5x',
                highHint: '2.0x',
                onChanged: (v) => onChanged(config.copyWith(motionScale: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
