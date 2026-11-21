import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FontSettingsPage extends StatefulWidget {
  const FontSettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后字号缩放写回真实状态。
  final OxAppProviders? providers;

  @override
  State<FontSettingsPage> createState() => _FontSettingsPageState();
}

class _FontSettingsPageState extends State<FontSettingsPage> {
  double _lineHeight = 1.45;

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
  double get _scale => widget.providers?.fontScale ?? 1.0;

  /// 修改字号缩放：有 providers 时写回。
  void _setScale(double value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateFontScale(value);
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '字体设置',
      subtitle:
          '缩放 ${_scale.toStringAsFixed(2)}x · 行高 ${_lineHeight.toStringAsFixed(2)}',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '正文预览：保持简洁与可读性。',
                style: t.typography.body.copyWith(
                  fontSize: 14 * _scale,
                  height: _lineHeight,
                ),
              ),
              SizedBox(height: sp.sm),
              Text(
                'code_preview: OxThemeScope.of(context);',
                style: t.typography.mono.copyWith(fontSize: 12.5 * _scale),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxParameterSlider(
                label: '字号缩放',
                description: '等比缩放全局正文、标题与代码字体',
                value: _scale.clamp(0.85, 1.3),
                min: 0.85,
                max: 1.3,
                defaultValue: 1.0,
                valueLabel: '${_scale.toStringAsFixed(2)}x',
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
                valueLabel: '${_lineHeight.toStringAsFixed(2)}x',
                onChanged: (v) => setState(() => _lineHeight = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
