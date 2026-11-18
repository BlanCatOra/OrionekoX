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
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: <String>['System', 'Noto Sans SC', 'Noto Serif SC']
                    .map((f) {
                      return OxButton(
                        label: '界面: $f',
                        tone: config.uiFontFamily == f
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => onChanged(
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
                      );
                    })
                    .toList(),
              ),
              SizedBox(height: sp.xs),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children:
                    <String>[
                      'IBM Plex Mono',
                      'JetBrains Mono',
                      'Fira Code',
                      'monospace',
                    ].map((m) {
                      return OxButton(
                        label: '代码: $m',
                        tone: config.monoFontFamily == m
                            ? OxButtonTone.primary
                            : OxButtonTone.ghost,
                        onPressed: () => onChanged(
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
                      );
                    }).toList(),
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: <int>[400, 500, 600].map((w) {
                  return OxButton(
                    label: '字重 $w',
                    tone: config.fontWeightValue == w
                        ? OxButtonTone.primary
                        : OxButtonTone.ghost,
                    onPressed: () =>
                        onChanged(config.copyWith(fontWeightValue: w)),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.sm),
              Text(
                '字号缩放：${config.fontScale.toStringAsFixed(2)}x',
                style: t.typography.label,
              ),
              Slider(
                key: const ValueKey<String>('ox_slider_font_scale'),
                value: config.fontScale.clamp(0.8, 1.5),
                min: 0.8,
                max: 1.5,
                activeColor: t.colors.accent,
                onChanged: (v) => onChanged(config.copyWith(fontScale: v)),
              ),
              Text(
                '行高倍率：${config.lineHeight.toStringAsFixed(2)}',
                style: t.typography.label,
              ),
              Slider(
                key: const ValueKey<String>('ox_slider_line_height'),
                value: config.lineHeight.clamp(0.8, 2.2),
                min: 0.8,
                max: 2.2,
                activeColor: t.colors.accent,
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
                trailing: Switch(
                  value: config.motionEnabled,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) =>
                      onChanged(config.copyWith(motionEnabled: v)),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                subtitle: '保留状态反馈，移除位移与缩放',
                trailing: Switch(
                  value: config.reduceMotion,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => onChanged(config.copyWith(reduceMotion: v)),
                ),
              ),
              Text(
                '时长倍率：${config.motionScale.toStringAsFixed(1)}x',
                style: t.typography.label,
              ),
              Slider(
                key: const ValueKey<String>('ox_slider_motion_scale'),
                value: config.motionScale.clamp(0.5, 2.0),
                min: 0.5,
                max: 2.0,
                divisions: 6,
                activeColor: t.colors.accent,
                onChanged: (v) => onChanged(config.copyWith(motionScale: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
