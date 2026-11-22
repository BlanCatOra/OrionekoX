import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AccessibilityPage extends StatefulWidget {
  const AccessibilityPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<AccessibilityPage> createState() => _AccessibilityPageState();
}

class _AccessibilityPageState extends State<AccessibilityPage> {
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

  bool get _highContrast =>
      widget.providers?.highContrast ?? _localHighContrast;

  bool get _semanticLabels =>
      widget.providers?.semanticLabels ?? _screenReaderHints;

  void _setSemanticLabels(bool value) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateSemanticLabels(value);
      return;
    }
    setState(() => _screenReaderHints = value);
  }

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
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '无障碍',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '增强边框对比度',
                trailing: OxSwitch(
                  value: _highContrast,
                  semanticLabel: '增强边框对比度',
                  onChanged: _setHighContrast,
                ),
              ),
              OxListTile(
                title: '语义标签增强',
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
        SizedBox(height: sp.lg),
        Text('边界效果对比', style: sectionStyle),
        SizedBox(height: sp.xs),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: t.radius.cardBorderRadius,
                  border: Border.all(
                    color: c.borderSubtle,
                    width: 0.9,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('标准边框', style: t.typography.cardTitle),
                    SizedBox(height: sp.xs),
                    Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: t.radius.controlBorderRadius,
                        border: Border.all(color: c.borderSubtle, width: 0.9),
                      ),
                      child: Text('按钮样例', style: t.typography.label),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: t.radius.cardBorderRadius,
                  border: Border.all(
                    color: c.contentPrimary.withValues(alpha: 0.65),
                    width: 1.6,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('高对比边框', style: t.typography.cardTitle),
                        ),
                        if (_highContrast)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 15,
                            color: c.brandPrimary,
                          ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: t.radius.controlBorderRadius,
                        border: Border.all(
                          color: c.contentPrimary.withValues(alpha: 0.65),
                          width: 1.5,
                        ),
                      ),
                      child: Text('按钮样例', style: t.typography.label),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
