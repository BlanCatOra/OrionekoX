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
  bool get _highContrast => widget.providers?.highContrast ?? false;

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
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '无障碍设置',
      subtitle: '对比度与读屏优化',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '增强边框对比度',
                subtitle: '提高卡片与按钮边界辨识度',
                trailing: Switch(
                  value: _highContrast,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setHighContrast,
                ),
              ),
              OxListTile(
                title: '语义标签增强',
                subtitle: '为图标按钮补充屏幕阅读器描述',
                trailing: Switch(
                  value: _semanticLabels,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setSemanticLabels,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
