import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
        '导入界面字体文件不可用（${config.extensions['unavailableFontPath']}），已回退至 IBM Plex Sans',
      );
    } else if (config.extensions['unavailableUiFont'] != null) {
      notes.add(
        '未内置界面字体「${config.extensions['unavailableUiFont']}」，已回退至 IBM Plex Sans',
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
        '导入代码字体文件不可用（${config.extensions['unavailableCodeFontPath']}），已回退至等宽回退链',
      );
    } else if (config.extensions['unavailableMonoFont'] != null) {
      notes.add(
        '未内置代码字体「${config.extensions['unavailableMonoFont']}」，已回退至等宽回退链',
      );
    }

    if (notes.isEmpty) return null;
    return notes.join('；');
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
              Text('字体与排版', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(sp.sm),
                decoration: BoxDecoration(
                  color: t.colors.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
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
              SizedBox(height: sp.sm),
              OxChoiceChipGroup<String>(
                items: <String>['System', 'Noto Sans SC', 'Noto Serif SC']
                    .map((f) => OxSegmentItem<String>(value: f, label: '界面: $f'))
                    .toList(),
                selectedValue: config.uiFontFamily,
                onChanged: (f) => onChanged(
                  config.copyWith(
                    uiFontFamily: f,
                    clearCustomFontPath: true,
                    extensions: <String, dynamic>{
                      ...config.extensions,
                      'unavailableUiFont': null,
                      'unavailableFontPath': null,
                    },
                  ),
                ),
              ),
              SizedBox(height: sp.sm),
              OxChoiceChipGroup<String>(
                items: <String>[
                  'IBM Plex Mono',
                  'JetBrains Mono',
                  'Fira Code',
                  'monospace',
                ].map((m) => OxSegmentItem<String>(value: m, label: '代码: $m')).toList(),
                selectedValue: config.monoFontFamily,
                onChanged: (m) => onChanged(
                  config.copyWith(
                    monoFontFamily: m,
                    clearCustomCodeFontPath: true,
                    extensions: <String, dynamic>{
                      ...config.extensions,
                      'unavailableMonoFont': null,
                      'unavailableCodeFontPath': null,
                    },
                  ),
                ),
              ),
              SizedBox(height: sp.sm),
              OxSegmentedControl<int>(
                items: <int>[400, 500, 600]
                    .map((w) => OxSegmentItem<int>(value: w, label: '字重 $w'))
                    .toList(),
                selectedValue: config.fontWeightValue,
                onChanged: (w) =>
                    onChanged(config.copyWith(fontWeightValue: w)),
              ),
              SizedBox(height: sp.sm),
              OxParameterSlider(
                sliderKey: const ValueKey<String>('ox_slider_font_scale'),
                label: '字号缩放',
                value: config.fontScale.clamp(0.8, 1.5),
                min: 0.8,
                max: 1.5,
                defaultValue: 1.0,
                valueLabel: '${config.fontScale.toStringAsFixed(2)}x',
                description: '全局调整正文、标题与代码块文字大小（实时预览）',
                lowHint: '偏小 0.8x',
                highHint: '大字 1.5x',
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
                description: '控制正文行间距，中文长文建议保持在 1.50–1.75',
                lowHint: '紧凑 0.8',
                highHint: '舒展 2.2',
                onChanged: (v) => onChanged(config.copyWith(lineHeight: v)),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('动效控制', style: t.typography.sectionTitle),
              OxListTile(
                title: '启用交互动效',
                subtitle: '页面切换、展开折叠与弹层过渡',
                trailing: OxSwitch(
                  value: config.motionEnabled,
                  semanticLabel: '启用交互动效',
                  onChanged: (v) =>
                      onChanged(config.copyWith(motionEnabled: v)),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                subtitle: '保留状态反馈，移除位移与缩放',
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
                description: '调节全局过渡节奏，1.0x 为标准时长（转场 280ms / 微交互 150ms）',
                lowHint: '轻快 0.5x',
                highHint: '舒缓 2.0x',
                onChanged: (v) => onChanged(config.copyWith(motionScale: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
