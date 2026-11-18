import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ThemeEditorPage extends StatefulWidget {
  const ThemeEditorPage({super.key, this.providers});

  /// 全局状态容器；传入后氛围切换写回真实主题。
  final OxAppProviders? providers;

  @override
  State<ThemeEditorPage> createState() => _ThemeEditorPageState();
}

class _ThemeEditorPageState extends State<ThemeEditorPage> {
  /// 卡片圆角的本地演示值；有 providers 时以全局状态为准。
  double _radius = 12.0;

  @override
  void initState() {
    super.initState();
    widget.providers?.themeController.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.themeController.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 氛围名与主题变体的对应关系。
  static const Map<String, OxThemeVariant> _moodToVariant =
      <String, OxThemeVariant>{
        '暖纸朱砂': OxThemeVariant.paperInk,
        '深空冰蓝': OxThemeVariant.obsidianGlass,
        '荧光终端': OxThemeVariant.terminalMono,
      };

  /// 当前氛围：有 providers 时由真实主题反推。
  String get _mood {
    final controller = widget.providers?.themeController;
    if (controller == null) return '暖纸朱砂';
    for (final entry in _moodToVariant.entries) {
      if (entry.value == controller.value) return entry.key;
    }
    return '暖纸朱砂';
  }

  /// 切换氛围：有 providers 时写回真实主题。
  void _setMood(String mood) {
    final controller = widget.providers?.themeController;
    final variant = _moodToVariant[mood];
    if (controller != null && variant != null) {
      controller.select(variant);
      return;
    }
    setState(() {});
  }

  /// 卡片圆角：有 providers 时读真实状态。
  double get _cardRadius => widget.providers?.cardRadius ?? _radius;

  /// 修改卡片圆角：有 providers 时写回。
  void _setCardRadius(double value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateCardRadius(value);
      return;
    }
    setState(() => _radius = value);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '主题编辑器',
      subtitle: '按氛围而非调色盘微调',
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('实时预览 · $_mood', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '圆角 ${_radius.round()}dp · 令牌驱动渲染',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Wrap(
          spacing: sp.sm,
          runSpacing: sp.sm,
          children: <String>['暖纸朱砂', '深空冰蓝', '荧光终端'].map((m) {
            return OxButton(
              label: m,
              tone: _mood == m ? OxButtonTone.primary : OxButtonTone.secondary,
              onPressed: () => _setMood(m),
            );
          }).toList(),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('卡片圆角：${_cardRadius.round()}dp', style: t.typography.label),
              Slider(
                value: _cardRadius.clamp(2.0, 24.0),
                min: 2,
                max: 24,
                activeColor: t.colors.accent,
                onChanged: _setCardRadius,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
