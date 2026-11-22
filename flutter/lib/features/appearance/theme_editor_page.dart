import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

class ThemeEditorPage extends StatefulWidget {
  const ThemeEditorPage({super.key, this.providers});

  /// 全局状态容器；传入后氛围切换写回真实主题。
  final OxAppProviders? providers;

  @override
  State<ThemeEditorPage> createState() => _ThemeEditorPageState();
}

class _ThemeEditorPageState extends State<ThemeEditorPage> {
  /// 卡片圆角与预设的本地演示值；有 providers 时以全局状态为准。
  double _radius = 12.0;
  String _localMood = '浅色纸墨';

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.providers?.themeController.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.providers?.themeController.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 预设名与主题变体的对应关系。
  static const Map<String, OxThemeVariant> _moodToVariant =
      <String, OxThemeVariant>{
        '浅色纸墨': OxThemeVariant.paperInk,
        '深色玻璃': OxThemeVariant.obsidianGlass,
        '深色终端': OxThemeVariant.terminalMono,
        '星仪素纸': OxThemeVariant.orreryAstral,
      };

  /// 当前预设主题：有 providers 时由真实主题反推。
  String get _mood {
    final controller = widget.providers?.themeController;
    if (controller == null) return _localMood;
    for (final entry in _moodToVariant.entries) {
      if (entry.value == controller.value) return entry.key;
    }
    return '浅色纸墨';
  }

  /// 切换预设主题：有 providers 时写回真实主题。
  void _setMood(String mood) {
    final controller = widget.providers?.themeController;
    final variant = _moodToVariant[mood];
    if (controller != null && variant != null) {
      controller.select(variant);
      return;
    }
    setState(() => _localMood = mood);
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
    final c = t.colors;
    final sp = t.spacing;
    final liveRadius = _cardRadius.clamp(2.0, 24.0);
    final swatches = <({String label, Color color})>[
      (label: '画布', color: c.canvas),
      (label: '卡片', color: c.surface),
      (label: '主墨', color: c.contentPrimary),
      (label: '强调', color: c.brandPrimary),
    ];

    return OxPageScaffold(
      title: '主题编辑器',
      subtitle: '四套主题预设与实时卡片圆角标本',
      children: [
        // 实时圆角与色彩令牌标本卡（随卡片圆角滑块实时形变）
        OxMaterialBevelFrame(
          backgroundColor: c.surface,
          borderRadius: liveRadius,
          isDark: t.brightness == Brightness.dark,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '实时预览 · $_mood',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.cardTitle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OxBadge(
                    label: '${liveRadius.round()}dp',
                    tone: OxBadgeTone.accent,
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              Text(
                '圆角 ${liveRadius.round()}dp · 令牌驱动渲染（${t.id}）',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final sw in swatches)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(
                          (liveRadius * 0.55).clamp(4.0, 12.0),
                        ),
                        border: Border.all(
                          color: c.borderDefault,
                          width: 0.75,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: sw.color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c.borderStrong.withValues(alpha: 0.45),
                                width: 0.7,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            sw.label,
                            style: t.typography.label.copyWith(
                              fontSize: t.typography.sp(11.0, max: 15.2),
                              color: c.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxSegmentedControl<String>(
          items: const <OxSegmentItem<String>>[
            OxSegmentItem(value: '浅色纸墨', label: '浅色纸墨'),
            OxSegmentItem(value: '深色玻璃', label: '深色玻璃'),
            OxSegmentItem(value: '深色终端', label: '深色终端'),
            OxSegmentItem(value: '星仪素纸', label: '星仪素纸'),
          ],
          selectedValue: _mood,
          onChanged: _setMood,
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: OxParameterSlider(
            label: '卡片圆角',
            description: '调小偏硬朗卡片轮廓，调大偏柔和胶囊风格',
            value: liveRadius,
            min: 2,
            max: 24,
            defaultValue: 14.0,
            valueLabel: '${liveRadius.round()}dp',
            lowHint: '2dp 锐角',
            highHint: '24dp 柔润',
            onChanged: _setCardRadius,
          ),
        ),
      ],
    );
  }
}
