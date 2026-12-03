import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';

enum _FontScalePreset {
  theme('跟随主题'),
  compact('紧凑', OxAppearanceConfig.minFontScale),
  standard('标准', 1.0),
  comfortable('舒适', 1.15),
  large('大字', 1.30);

  const _FontScalePreset(this.title, [this.scale]);

  final String title;
  final double? scale;

  String get label {
    final value = scale;
    return value == null ? title : '$title ${value.toStringAsFixed(2)}x';
  }
}

class FontSettingsPage extends StatefulWidget {
  const FontSettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后字号缩放写回真实状态。
  final OxAppProviders? providers;

  @override
  State<FontSettingsPage> createState() => _FontSettingsPageState();
}

class _FontSettingsPageState extends State<FontSettingsPage> {
  double _lineHeight = 1.45;
  double? _localScale;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 当前字号缩放：有 providers 时读真实状态。
  double get _scale => widget.providers?.fontScale ?? _localScale ?? 1.0;
  double? get _scaleOverride => widget.providers == null
      ? _localScale
      : widget.providers!.fontScaleOverride;

  /// 修改字号缩放：有 providers 时写回。
  void _setScale(double? value, {bool exact = false}) {
    final providers = widget.providers;
    if (providers == null) {
      setState(() => _localScale = value);
    } else if (value == null) {
      providers.followThemeFontScale();
    } else {
      providers.updateFontScale(value, exact: exact);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final scale = _scale;
    final overrideScale = _scaleOverride;
    final selectedPreset = _FontScalePreset.values
        .where((preset) => preset.scale == overrideScale)
        .firstOrNull;
    final scaleValue = scale.toStringAsFixed(2);
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );
    final detailStyle = t.typography.mono.copyWith(
      fontSize: 11.5,
      color: c.inkMuted,
    );

    Widget sectionHeading(String title, [String? detail]) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: sp.sm,
      runSpacing: sp.xs,
      children: [
        Text(title, style: sectionStyle),
        if (detail != null) Text(detail, style: detailStyle),
      ],
    );

    return OxPageScaffold(
      title: '字体设置',
      subtitle: '缩放 ${scaleValue}x · 行高 ${_lineHeight.toStringAsFixed(2)}',
      children: [
        sectionHeading(
          '实时排版样本',
          '${(14 * scale).toStringAsFixed(1)}sp / LH ${_lineHeight.toStringAsFixed(2)}',
        ),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '本地智能体工作台',
                style: t.typography.cardTitle.copyWith(
                  fontSize: (16 * scale).clamp(13.0, 22.0),
                  height: 1.3,
                ),
              ),
              SizedBox(height: sp.xs),
              Text(
                '正文预览：保持简洁与可读性。在长文阅读与多轮对话中，舒适的字号与行高让视线从容流动。',
                style: t.typography.body.copyWith(
                  fontSize: 14 * scale,
                  height: _lineHeight,
                ),
              ),
              SizedBox(height: sp.sm),
              OxCodeBlockCard(
                code:
                    'final tokens = OxThemeScope.of(context);\nfinal scale = ${scale.toStringAsFixed(2)}; // live preview',
                language: 'dart',
                title: 'typography_specimen.dart',
                showLineNumbers: false,
                showCopyButton: false,
                surfaceColor: c.surfaceSubtle,
                headerColor: c.surfaceMuted,
                borderColor: c.borderDefault,
                mutedColor: c.contentSecondary,
                copyBadgeBg: c.contentPrimary,
                copyBadgeFg: c.surface,
                successColor: c.statusSuccess,
                monoStyle: t.typography.mono.copyWith(
                  fontSize: (12.0 * scale).clamp(10.0, 17.0),
                ),
                labelStyle: t.typography.label,
                palette: OxSyntaxPalette.resolve(
                  brightness: t.brightness,
                  themeId: t.id,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        sectionHeading(
          '快捷预设',
          selectedPreset == null ? '自定义 ${scaleValue}x' : null,
        ),
        SizedBox(height: sp.xs),
        OxChoiceChipGroup<_FontScalePreset?>(
          items: [
            for (final preset in _FontScalePreset.values)
              OxSegmentItem(value: preset, label: preset.label),
          ],
          selectedValue: selectedPreset,
          onChanged: (preset) {
            if (preset != null) _setScale(preset.scale, exact: true);
          },
          compact: true,
        ),
        SizedBox(height: sp.md),
        Text('精细调节', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxParameterSlider(
                label: '字号缩放',
                description: '等比缩放全局正文、标题与代码字体',
                value: scale,
                min: OxAppearanceConfig.minFontScale,
                max: OxAppearanceConfig.maxFontScale,
                defaultValue: 1.0,
                formatValue: (v) => '${v.toStringAsFixed(2)}x',
                lowHint:
                    '${OxAppearanceConfig.minFontScale.toStringAsFixed(2)}x',
                highHint:
                    '${OxAppearanceConfig.maxFontScale.toStringAsFixed(2)}x',
                onChanged: _setScale,
              ),
              SizedBox(height: sp.sm),
              OxParameterSlider(
                label: '行高倍率',
                description: '控制正文多行排版的纵向呼吸间距',
                value: _lineHeight,
                min: 1.2,
                max: 1.8,
                defaultValue: 1.45,
                formatValue: (v) => '${v.toStringAsFixed(2)}x',
                lowHint: '1.20x 紧密',
                highHint: '1.80x 舒朗',
                onChanged: (v) => setState(() => _lineHeight = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
