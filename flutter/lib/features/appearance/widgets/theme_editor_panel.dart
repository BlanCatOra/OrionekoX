import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class ThemeEditorPanel extends StatelessWidget {
  const ThemeEditorPanel({
    super.key,
    required this.config,
    required this.onChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;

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
    await OxSheet.show<void>(
      context,
      title: title,
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: OxColorParser.toHexRgb(currentHex)),
        ],
        builder: (_, ctrls) {
          final hexCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
          final sheetTokens = OxThemeScope.of(sheetCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: choices.map((c) {
                  final hex = c['hex']! as int;
                  final active =
                      (hex & 0x00FFFFFF) == (currentHex & 0x00FFFFFF);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      onPick(hex);
                      Navigator.of(sheetCtx).pop();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Color(hex),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: active
                              ? sheetTokens.colors.accent
                              : const Color(0x44000000),
                          width: active ? 2 : 1,
                        ),
                      ),
                      child: Text(
                        c['name']! as String,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(hex).computeLuminance() > 0.5
                              ? const Color(0xFF1C1B18)
                              : const Color(0xFFF2F4F8),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              SizedBox(height: sheetTokens.spacing.md),
              Row(
                children: [
                  Expanded(
                    child: OxTextField(
                      label: 'HEX 颜色',
                      hint: '#RRGGBB 或 #AARRGGBB',
                      controller: hexCtrl,
                      mono: true,
                    ),
                  ),
                  SizedBox(width: sheetTokens.spacing.sm),
                  OxButton(
                    label: '应用',
                    tone: OxButtonTone.tintedCapsule,
                    onPressed: () {
                      final parsed = OxColorParser.tryParse(hexCtrl.text);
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
    return Expanded(
      child: GestureDetector(
        key: tileKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(sp.sm),
          decoration: BoxDecoration(
            color: tokens.colors.surfaceSubtle,
            borderRadius: tokens.radius.controlBorderRadius,
            border: Border.all(color: tokens.colors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: tokens.colors.borderStrong),
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Text(
                  label,
                  style: tokens.typography.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final accentColor = Color(config.accentHex);
    final canvasHex = config.canvasHex ?? t.colors.canvas.toARGB32();
    final inkHex = config.inkHex ?? t.colors.inkPrimary.toARGB32();

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('颜色与圆角', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Row(
            children: [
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
              SizedBox(width: sp.sm),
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
                  onPick: (hex) => onChanged(config.copyWith(surfaceHex: hex)),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.xs),
          Row(
            children: [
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
              SizedBox(width: sp.sm),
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
            ],
          ),
          SizedBox(height: sp.md),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_radius'),
            label: '圆角',
            value: config.customRadius.clamp(0.0, 32.0),
            min: 0,
            max: 32,
            defaultValue: 14.0,
            valueLabel: '${config.customRadius.round()}dp',
            description: config.customRadius <= 6
                ? '直角利落，适合紧凑信息与终端风格'
                : (config.customRadius <= 18
                    ? '温润均衡，适合卡片与表单日常阅读'
                    : '柔和圆润，强化浮层与胶囊质感'),
            lowHint: '直角 0dp',
            highHint: '圆润 32dp',
            activeColor: accentColor,
            onChanged: (v) => onChanged(config.copyWith(customRadius: v)),
          ),
          SizedBox(height: sp.xs),
          OxParameterSlider(
            sliderKey: const ValueKey<String>('ox_slider_spacing_scale'),
            label: '间距密度',
            value: config.customSpacingScale.clamp(0.7, 1.5),
            min: 0.7,
            max: 1.5,
            defaultValue: 1.0,
            valueLabel: '${config.customSpacingScale.toStringAsFixed(2)}x',
            description: config.customSpacingScale < 0.9
                ? '紧凑排版，同屏显示更多内容'
                : (config.customSpacingScale <= 1.12
                    ? '标准留白，平衡密度与舒适度'
                    : '宽松留白，减少长文阅读压迫感'),
            lowHint: '紧凑 0.7x',
            highHint: '宽松 1.5x',
            activeColor: accentColor,
            onChanged: (v) => onChanged(config.copyWith(customSpacingScale: v)),
          ),
        ],
      ),
    );
  }
}
