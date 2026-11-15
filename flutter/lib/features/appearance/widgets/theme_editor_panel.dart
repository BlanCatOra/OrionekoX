import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
    <String, Object>{'name': '朱砂红', 'hex': 0xFF9E3B24},
    <String, Object>{'name': '冰川蓝', 'hex': 0xFF6BA6FF},
    <String, Object>{'name': '终端绿', 'hex': 0xFF4ADE80},
    <String, Object>{'name': '琥珀金', 'hex': 0xFFD97706},
    <String, Object>{'name': '松烟青', 'hex': 0xFF2E6B47},
  ];

  static const List<Map<String, Object>> _surfaceChoices = <Map<String, Object>>[
    <String, Object>{'name': '暖宣纸', 'hex': 0xFFFDFBF7},
    <String, Object>{'name': '纯白素纸', 'hex': 0xFFFFFFFF},
    <String, Object>{'name': '黑曜石', 'hex': 0xFF161922},
    <String, Object>{'name': '磷光黑', 'hex': 0xFF111411},
  ];

  Future<void> _openColorPickerSheet(
    BuildContext context, {
    required String title,
    required List<Map<String, Object>> choices,
    required int currentHex,
    required void Function(int hex) onPick,
  }) async {
    await OxSheet.show<void>(
      context,
      title: title,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: choices.map((c) {
          final hex = c['hex']! as int;
          final active = hex == currentHex;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              onPick(hex);
              Navigator.of(context).pop();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Color(hex),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: active ? const Color(0xFFFFFFFF) : const Color(0x44000000),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final accentColor = Color(config.accentHex);

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('主题编辑器（点击色块取色）', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择强调色',
                    choices: _accentChoices,
                    currentHex: config.accentHex,
                    onPick: (hex) => onChanged(config.copyWith(accentHex: hex)),
                  ),
                  child: Container(
                    padding: EdgeInsets.all(sp.sm),
                    decoration: BoxDecoration(
                      color: t.colors.surfaceSubtle,
                      borderRadius: t.radius.controlBorderRadius,
                      border: Border.all(color: t.colors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: accentColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        SizedBox(width: sp.sm),
                        Expanded(
                          child: Text(
                            '强调色',
                            style: t.typography.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openColorPickerSheet(
                    context,
                    title: '选择卡片底色',
                    choices: _surfaceChoices,
                    currentHex: config.surfaceHex,
                    onPick: (hex) => onChanged(config.copyWith(surfaceHex: hex)),
                  ),
                  child: Container(
                    padding: EdgeInsets.all(sp.sm),
                    decoration: BoxDecoration(
                      color: t.colors.surfaceSubtle,
                      borderRadius: t.radius.controlBorderRadius,
                      border: Border.all(color: t.colors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Color(config.surfaceHex),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: t.colors.borderStrong),
                          ),
                        ),
                        SizedBox(width: sp.sm),
                        Expanded(
                          child: Text(
                            '卡片底色',
                            style: t.typography.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.md),
          Text('圆角：${config.customRadius.round()}dp', style: t.typography.label),
          Slider(
            value: config.customRadius,
            min: 2,
            max: 24,
            activeColor: accentColor,
            onChanged: (v) => onChanged(config.copyWith(customRadius: v)),
          ),
          Text('间距密度：${config.customSpacingScale.toStringAsFixed(2)}x',
              style: t.typography.label),
          Slider(
            value: config.customSpacingScale,
            min: 0.8,
            max: 1.3,
            activeColor: accentColor,
            onChanged: (v) => onChanged(config.copyWith(customSpacingScale: v)),
          ),
        ],
      ),
    );
  }
}
