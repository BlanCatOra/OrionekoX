import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class ThemeEditorPanel extends StatelessWidget {
  const ThemeEditorPanel({
    super.key,
    required this.config,
    required this.onChanged,
    this.customCanvasBrightness,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;
  final Brightness? customCanvasBrightness;

  static String _hexLabel(int argb) => (argb >>> 24) == 255
      ? OxColorParser.toHexRgb(argb)
      : OxColorParser.toHexArgb(argb);

  static Color _sampleInk(Color background) {
    const dark = Color(0xFF181714);
    const light = Color(0xFFF7F9FC);
    final darkRatio = OxContrastAudit.contrastRatio(dark, background);
    final lightRatio = OxContrastAudit.contrastRatio(light, background);
    if (darkRatio >= lightRatio && darkRatio >= 4.5) return dark;
    if (lightRatio >= 4.5) return light;
    return OxContrastAudit.contrastRatio(Colors.black, background) >= 4.5
        ? Colors.black
        : Colors.white;
  }

  static Color? _readColorInput(String raw, double alpha) {
    final color = OxColorParser.tryParse(raw);
    if (color == null) return null;
    final value = raw.trim().toLowerCase();
    final hasAlpha =
        value == 'transparent' ||
        value.startsWith('rgba(') ||
        (value.startsWith('#') && value.length == 9) ||
        (value.startsWith('0x') && value.length == 10);
    return hasAlpha ? color : color.withValues(alpha: alpha);
  }

  static const List<Map<String, Object>> _accentChoices = <Map<String, Object>>[
    <String, Object>{'name': '砖红', 'hex': 0xFF9E3B24},
    <String, Object>{'name': '浅蓝', 'hex': 0xFF6BA6FF},
    <String, Object>{'name': '终端绿', 'hex': 0xFF4ADE80},
    <String, Object>{'name': '琥珀黄', 'hex': 0xFFD97706},
    <String, Object>{'name': '深绿', 'hex': 0xFF2E6B47},
  ];

  static const List<Map<String, Object>> _surfaceChoices =
      <Map<String, Object>>[
        <String, Object>{'name': '暖白', 'hex': 0xFFFDFBF7},
        <String, Object>{'name': '纯白', 'hex': 0xFFFFFFFF},
        <String, Object>{'name': '深灰蓝', 'hex': 0xFF161922},
        <String, Object>{'name': '炭黑', 'hex': 0xFF111411},
      ];

  static const List<Map<String, Object>> _canvasChoices = <Map<String, Object>>[
    <String, Object>{'name': '暖米白', 'hex': 0xFFF4EFE4},
    <String, Object>{'name': '浅米色', 'hex': 0xFFF6F2E9},
    <String, Object>{'name': '深蓝黑', 'hex': 0xFF0D0F16},
    <String, Object>{'name': '纯黑', 'hex': 0xFF060806},
  ];

  static const List<Map<String, Object>> _inkChoices = <Map<String, Object>>[
    <String, Object>{'name': '深褐黑', 'hex': 0xFF1C1B18},
    <String, Object>{'name': '深青灰', 'hex': 0xFF0E2A24},
    <String, Object>{'name': '浅灰白', 'hex': 0xFFF2F4F8},
    <String, Object>{'name': '青白', 'hex': 0xFFE2ECE2},
  ];

  Future<void> _openColorPickerSheet(
    BuildContext context, {
    required String title,
    required List<Map<String, Object>> choices,
    required int currentHex,
    required void Function(int hex) onPick,
  }) async {
    String? parseError;
    HSLColor hsl = HSLColor.fromColor(Color(currentHex));
    await OxSheet.show<void>(
      context,
      title: title,
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: _hexLabel(currentHex)),
        ],
        builder: (_, ctrls) {
          final hexCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final sheetTokens = OxThemeScope.of(sheetCtx);
              final previewColor = hsl.toColor();
              final previewHex = _hexLabel(previewColor.toARGB32());
              final sampleBackground = Color.alphaBlend(
                previewColor,
                sheetTokens.colors.surfaceElevated,
              );

              void updateHsl(HSLColor next) {
                setSheetState(() {
                  hsl = next;
                  parseError = null;
                  hexCtrl.text = _hexLabel(next.toColor().toARGB32());
                });
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 48,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: sampleBackground,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sheetTokens.colors.borderStrong.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    ),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      previewHex,
                      style: sheetTokens.typography.mono.copyWith(
                        fontWeight: FontWeight.w600,
                        color: _sampleInk(sampleBackground),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OxParameterSlider(
                    label: '色相',
                    value: hsl.hue.clamp(0.0, 360.0),
                    min: 0,
                    max: 360,
                    formatValue: (v) => '${v.round()}°',
                    activeColor: HSLColor.fromAHSL(1.0, hsl.hue, 0.82, 0.52).toColor(),
                    trackGradient: const LinearGradient(
                      colors: <Color>[
                        Color(0xFFFF3B30),
                        Color(0xFFFFCC00),
                        Color(0xFF34C759),
                        Color(0xFF00C7BE),
                        Color(0xFF007AFF),
                        Color(0xFFAF52DE),
                        Color(0xFFFF3B30),
                      ],
                    ),
                    onChanged: (v) => updateHsl(hsl.withHue(v)),
                  ),
                  const SizedBox(height: 8),
                  OxParameterSlider(
                    label: '饱和度',
                    value: hsl.saturation.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    formatValue: (v) => '${(v * 100).round()}%',
                    activeColor: previewColor,
                    trackGradient: LinearGradient(
                      colors: <Color>[
                        hsl.withSaturation(0.0).toColor(),
                        hsl.withSaturation(1.0).toColor(),
                      ],
                    ),
                    onChanged: (v) => updateHsl(hsl.withSaturation(v)),
                  ),
                  const SizedBox(height: 8),
                  OxParameterSlider(
                    label: '亮度',
                    value: hsl.lightness.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    formatValue: (v) => '${(v * 100).round()}%',
                    activeColor: previewColor,
                    trackGradient: LinearGradient(
                      colors: <Color>[
                        hsl.withLightness(0.05).toColor(),
                        hsl.withLightness(0.50).toColor(),
                        hsl.withLightness(0.95).toColor(),
                      ],
                    ),
                    onChanged: (v) => updateHsl(hsl.withLightness(v)),
                  ),
                  const SizedBox(height: 8),
                  OxParameterSlider(
                    label: '不透明度',
                    value: hsl.alpha,
                    min: 0,
                    max: 1,
                    formatValue: (v) => '${(v * 100).round()}%',
                    activeColor: sheetTokens.colors.accentInk,
                    trackGradient: LinearGradient(
                      colors: [
                        sheetTokens.colors.surfaceElevated,
                        hsl.withAlpha(1).toColor(),
                      ],
                    ),
                    onChanged: (v) => updateHsl(hsl.withAlpha(v)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: choices.map((c) {
                      final hex = c['hex']! as int;
                      final color = Color(hex);
                      final name = c['name']! as String;
                      final ink = _sampleInk(color);
                      final active =
                          (hex & 0x00FFFFFF) ==
                          (previewColor.toARGB32() & 0x00FFFFFF);
                      void select() => updateHsl(
                        HSLColor.fromColor(color).withAlpha(hsl.alpha),
                      );
                      return OxKeyboardAction(
                        onActivate: select,
                        child: Semantics(
                          button: true,
                          selected: active,
                          label: name,
                          onTap: select,
                          child: GestureDetector(
                            excludeFromSemantics: true,
                            behavior: HitTestBehavior.opaque,
                            onTap: select,
                            child: AnimatedContainer(
                              duration: OxMotionScope.of(sheetCtx).microDuration,
                              curve: OxMotionSpec.microCurve,
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: sheetTokens.radius.controlBorderRadius,
                                border: Border.all(
                                  color: active ? ink : ink.withValues(alpha: 0.22),
                                  width: 1.5,
                                ),
                              ),
                              child: Center(
                                widthFactor: 1,
                                child: ExcludeSemantics(
                                  child: Text(
                                    name,
                                    style: sheetTokens.typography.label.copyWith(
                                      fontSize: sheetTokens.typography.sp(12, max: 16),
                                      fontWeight: FontWeight.w600,
                                      color: ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  SizedBox(height: sheetTokens.spacing.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: OxTextField(
                          label: 'HEX 颜色',
                          hint: '#RRGGBB / #AARRGGBB',
                          controller: hexCtrl,
                          mono: true,
                          onChanged: (raw) {
                            final parsed = _readColorInput(raw, hsl.alpha);
                            if (parsed != null) {
                              setSheetState(() {
                                hsl = HSLColor.fromColor(parsed);
                                parseError = null;
                              });
                            }
                          },
                        ),
                      ),
                      SizedBox(width: sheetTokens.spacing.sm),
                      OxButton(
                        label: '应用',
                        tone: OxButtonTone.primary,
                        onPressed: () {
                          final parsed = _readColorInput(
                            hexCtrl.text,
                            hsl.alpha,
                          );
                          if (parsed == null) {
                            setSheetState(() {
                              parseError = '请输入合法 HEX（如 #9E3B24）';
                            });
                            return;
                          }
                          onPick(parsed.toARGB32());
                          Navigator.of(sheetCtx).pop();
                        },
                      ),
                    ],
                  ),
                  if (parseError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      parseError!,
                      style: sheetTokens.typography.bodyMuted.copyWith(
                        color: sheetTokens.colors.danger,
                      ),
                    ),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSwatchTile(
    BuildContext context, {
    required OxThemeTokens tokens,
    required String label,
    required Color color,
    required VoidCallback onTap,
    Key? tileKey,
  }) {
    final sp = tokens.spacing;
    final isDark = tokens.brightness == Brightness.dark;
    final hexLabel = _hexLabel(color.toARGB32());
    return GestureDetector(
      key: tileKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.sm + 2, vertical: 6.5),
        decoration: BoxDecoration(
          color: tokens.colors.surfaceSubtle,
          borderRadius: tokens.radius.controlBorderRadius,
          border: Border.all(color: tokens.colors.borderDefault),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              padding: const EdgeInsets.all(2.0),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF070A12)
                    : const Color(0xFFE5DED0),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? const Color(0x66FFFFFF)
                      : const Color(0x48000000),
                  width: 1.0,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5.5),
                  border: Border.all(
                    color: isDark
                        ? const Color(0x99FFFFFF)
                        : const Color(0x66000000),
                    width: 1.0,
                  ),
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: tokens.typography.label.copyWith(
                      fontSize: tokens.typography.sp(12.5, max: 17.2),
                      fontWeight: FontWeight.w500,
                      color: tokens.colors.contentPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    hexLabel,
                    style: tokens.typography.mono.copyWith(
                      fontSize: tokens.typography.sp(12.0, max: 16.6),
                      letterSpacing: 0.25,
                      color: tokens.colors.contentPrimary.withValues(
                        alpha: isDark ? 0.72 : 0.68,
                      ),
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: tokens.colors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final isDark = t.brightness == Brightness.dark;
    final accentColor = Color(config.accentHex);
    final sliderColor = isDark ? t.colors.accentInk : accentColor;
    final canvasHex = config.canvasHex ?? t.colors.canvas.toARGB32();
    final inkHex = config.inkHex ?? t.colors.inkPrimary.toARGB32();

    return OxCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('色彩与版式', style: t.typography.sectionTitle),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 10.0;
              final textSize = MediaQuery.textScalerOf(context)
                  .scale(t.typography.sp(12, max: 16.6));
              final width = constraints.maxWidth >= 270 && textSize <= 16
                  ? (constraints.maxWidth - gap) / 2
                  : constraints.maxWidth;
              final swatches = [
                _buildSwatchTile(
                  context,
                  tileKey: const ValueKey<String>('ox_swatch_accent'),
                  tokens: t,
                  label: '强调色',
                  color: accentColor,
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择强调色',
                    choices: _accentChoices,
                    currentHex: config.accentHex,
                    onPick: (hex) => onChanged(config.copyWith(accentHex: hex)),
                  ),
                ),
                _buildSwatchTile(
                  context,
                  tileKey: const ValueKey<String>('ox_swatch_surface'),
                  tokens: t,
                  label: '卡片底色',
                  color: Color(config.surfaceHex),
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择卡片底色',
                    choices: _surfaceChoices,
                    currentHex: config.surfaceHex,
                    onPick: (hex) =>
                        onChanged(config.copyWith(surfaceHex: hex)),
                  ),
                ),
                _buildSwatchTile(
                  context,
                  tileKey: const ValueKey<String>('ox_swatch_canvas'),
                  tokens: t,
                  label: '页面底色',
                  color: Color(canvasHex),
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择页面底色',
                    choices: _canvasChoices,
                    currentHex: canvasHex,
                    onPick: (hex) => onChanged(config.copyWith(canvasHex: hex)),
                  ),
                ),
                _buildSwatchTile(
                  context,
                  tileKey: const ValueKey<String>('ox_swatch_ink'),
                  tokens: t,
                  label: '正文色',
                  color: Color(inkHex),
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择正文色',
                    choices: _inkChoices,
                    currentHex: inkHex,
                    onPick: (hex) => onChanged(config.copyWith(inkHex: hex)),
                  ),
                ),
              ];
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final swatch in swatches)
                    SizedBox(width: width, child: swatch),
                ],
              );
            },
          ),
          if (customCanvasBrightness case final brightness?) ...[
            SizedBox(height: t.spacing.xs),
            Text(
              brightness == Brightness.dark
                  ? '自定义页面底色用于深色外观'
                  : '自定义页面底色用于浅色外观',
              style: t.typography.bodyMuted,
            ),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: t.colors.borderSubtle),
          const SizedBox(height: 8),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_radius'),
            label: '卡片圆角',
            value: config.customRadius.clamp(0.0, 32.0),
            min: 0,
            max: 32,
            defaultValue: 14.0,
            formatValue: (v) => '${v.round()}dp',
            lowHint: '0dp',
            highHint: '32dp',
            activeColor: sliderColor,
            onChanged: (v) => onChanged(config.copyWith(customRadius: v)),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: t.colors.borderSubtle),
          const SizedBox(height: 8),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_spacing_scale'),
            label: '间距密度',
            value: config.customSpacingScale.clamp(0.7, 1.5),
            min: 0.7,
            max: 1.5,
            defaultValue: 1.0,
            formatValue: (v) => '${v.toStringAsFixed(2)}x',
            lowHint: '0.7×',
            highHint: '1.5×',
            activeColor: sliderColor,
            onChanged: (v) => onChanged(config.copyWith(customSpacingScale: v)),
          ),
        ],
      ),
    );
  }
}
