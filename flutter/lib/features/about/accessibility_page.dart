import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AccessibilityPage extends StatefulWidget {
  const AccessibilityPage({super.key, this.providers});

  /// 全局状态容器；传入后高对比度写回真实状态。
  final OxAppProviders? providers;

  @override
  State<AccessibilityPage> createState() => _AccessibilityPageState();
}

class _AccessibilityPageState extends State<AccessibilityPage> {
  /// 语义标签增强的本地演示值；有 providers 时以全局状态为准。
  bool _screenReaderHints = true;
  bool _localHighContrast = false;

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

  /// 高对比度：有 providers 时读真实状态。
  bool get _highContrast =>
      widget.providers?.highContrast ?? _localHighContrast;

  /// 语义标签增强：有 providers 时读真实状态。
  bool get _semanticLabels =>
      widget.providers?.semanticLabels ?? _screenReaderHints;

  /// 修改语义标签增强：有 providers 时写回。
  void _setSemanticLabels(bool value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateSemanticLabels(value);
      return;
    }
    setState(() => _screenReaderHints = value);
  }

  /// 修改高对比度：有 providers 时写回。
  void _setHighContrast(bool value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateHighContrast(value);
      return;
    }
    setState(() => _localHighContrast = value);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '无障碍设置',
      subtitle: '对比度与读屏优化',
      children: [
        Text('视觉与读屏增强', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.contrast_rounded,
                  size: 20,
                  color: _highContrast ? c.accent : c.contentSecondary,
                ),
                title: '增强边框对比度',
                subtitle: '提高卡片与按钮边界辨识度',
                trailing: OxSwitch(
                  value: _highContrast,
                  semanticLabel: '增强边框对比度',
                  onChanged: _setHighContrast,
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.record_voice_over_outlined,
                  size: 20,
                  color: _semanticLabels ? c.accent : c.contentSecondary,
                ),
                title: '语义标签增强',
                subtitle: '为图标按钮补充屏幕阅读器描述',
                showDivider: false,
                trailing: OxSwitch(
                  value: _semanticLabels,
                  semanticLabel: '语义标签增强',
                  onChanged: _setSemanticLabels,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text('边界清晰度预览', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          highlighted: _highContrast,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _highContrast ? '已启用高对比描边' : '标准柔和描边',
                      style: t.typography.cardTitle,
                    ),
                  ),
                  OxBadge(
                    label: _highContrast ? '高对比' : '默认',
                    tone: _highContrast
                        ? OxBadgeTone.accent
                        : OxBadgeTone.neutral,
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              Text(
                '全站文字均遵循 WCAG AA 对比度基线，且在开启系统「减弱动态」或高对比度时自动适配。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.md),
              Divider(height: 1, color: c.borderSubtle),
              SizedBox(height: sp.sm),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('正文阅读对比度', style: t.typography.cardTitle),
                        const SizedBox(height: 2),
                        Text(
                          '纸墨 14.2:1 · 玻璃 16.4:1 · 四套主题 ≥ AA',
                          style: t.typography.mono.copyWith(
                            fontSize: 11.5,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const OxBadge(label: 'AAA', tone: OxBadgeTone.success),
                ],
              ),
              SizedBox(height: sp.sm),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('最小交互触控热区', style: t.typography.cardTitle),
                        const SizedBox(height: 2),
                        Text(
                          '按钮 48dp · 列表行 48dp · 胶囊 ≥42dp',
                          style: t.typography.mono.copyWith(
                            fontSize: 11.5,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const OxBadge(label: '48dp', tone: OxBadgeTone.neutral),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
