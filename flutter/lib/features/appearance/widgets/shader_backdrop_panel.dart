import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_display_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class ShaderBackdropPanel extends StatefulWidget {
  const ShaderBackdropPanel({
    super.key,
    required this.config,
    required this.onChanged,
    this.preferredRefreshRate = 0,
    this.onRefreshRateChanged,
  });

  final OxAppearanceConfig config;
  final void Function(OxAppearanceConfig next) onChanged;
  final int preferredRefreshRate;
  final ValueChanged<int>? onRefreshRateChanged;

  @override
  State<ShaderBackdropPanel> createState() => _ShaderBackdropPanelState();
}

class _ShaderBackdropPanelState extends State<ShaderBackdropPanel>
    with WidgetsBindingObserver {
  late final _rates = OxDisplayService.supportedRefreshRates();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final onChanged = widget.onChanged;
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final isPowerSave = config.glassTier != OxGlassPerformanceTier.highLive;
    final glassAlpha = (1.0 - config.glassStrength * 0.42).clamp(0.42, 1.0);
    final previewBlur = isPowerSave
        ? 0.0
        : (config.glassStrength * 14.0).clamp(0.0, 16.0);

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('玻璃材质与性能', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          ClipRRect(
            borderRadius: t.radius.controlBorderRadius,
            child: SizedBox(
              height: 64,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[
                          c.brandPrimary.withValues(alpha: 0.38),
                          c.canvas,
                          c.statusInfo.withValues(alpha: 0.30),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: previewBlur,
                          sigmaY: previewBlur,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.surface.withValues(alpha: glassAlpha),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: c.borderStrong.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '通透度 ${(config.glassStrength * 100).round()}%',
                            style: t.typography.label.copyWith(
                              color: c.contentPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: sp.md),
          OxParameterSlider(
            label: '玻璃强度',
            value: config.glassStrength.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            defaultValue: 0.65,
            formatValue: (v) => '${(v * 100).round()}%',
            lowHint: '0%',
            highHint: '100%',
            onChanged: (v) => onChanged(config.copyWith(glassStrength: v)),
          ),
          SizedBox(height: sp.sm),
          Text('性能模式', style: t.typography.label),
          SizedBox(height: sp.xs),
          OxSegmentedControl<bool>(
            items: const <OxSegmentItem<bool>>[
              OxSegmentItem(value: false, label: '实时'),
              OxSegmentItem(value: true, label: '省电'),
            ],
            selectedValue: isPowerSave,
            onChanged: (powerSave) => onChanged(
              config.copyWith(
                glassTier: powerSave
                    ? OxGlassPerformanceTier.balancedStatic
                    : OxGlassPerformanceTier.highLive,
              ),
            ),
          ),
          if (widget.onRefreshRateChanged case final change?) ...[
            SizedBox(height: sp.md),
            Row(
              children: [
                Expanded(child: Text('屏幕刷新率', style: t.typography.label)),
                if (View.of(context).display.refreshRate case final hz when hz > 0)
                  Text('当前 ${hz.round()} Hz', style: t.typography.label.copyWith(color: c.contentSecondary)),
              ],
            ),
            FutureBuilder<List<int>>(
              future: _rates,
              builder: (context, snapshot) {
                final rates = snapshot.data ?? const <int>[];
                if (rates.length <= 1) return const SizedBox.shrink();
                return Padding(
                  padding: EdgeInsets.only(top: sp.xs),
                  child: OxSegmentedControl<int>(
                    items: [
                      const OxSegmentItem(value: 0, label: '自动'),
                      for (final rate in rates) OxSegmentItem(value: rate, label: '$rate Hz'),
                    ],
                    selectedValue: rates.contains(widget.preferredRefreshRate)
                        ? widget.preferredRefreshRate : 0,
                    onChanged: change,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
