import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show OxGlassScope;
import 'package:ox_motion/ox_motion.dart' show OxDotGrid;
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_display_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

class ShaderBackdropPanel extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final isPowerSave = config.glassTier != OxGlassPerformanceTier.highLive;
    final glassAlpha = (1.0 - config.glassStrength * 0.42).clamp(0.42, 1.0);
    final opaque =
        !OxGlassScope.allowsBlur(context) || MediaQuery.highContrastOf(context);
    final previewBlur = opaque || isPowerSave
        ? 0.0
        : (config.glassStrength * 14.0).clamp(0.0, 16.0);

    final face = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: opaque
            ? c.surface.withAlpha(255)
            : c.surface.withValues(alpha: glassAlpha),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderStrong.withValues(alpha: 0.45)),
      ),
      child: Text(
        '通透度 ${(config.glassStrength * 100).round()}%',
        style: t.typography.label.copyWith(
          color: c.contentPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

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
                  ColoredBox(color: c.surfaceMuted),
                  FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 0.53,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.brandPrimary.withValues(
                          alpha: t.brightness == Brightness.dark ? 0.35 : 0.27,
                        ),
                        borderRadius: const BorderRadiusDirectional.horizontal(
                          end: Radius.elliptical(26, 44),
                        ),
                      ),
                    ),
                  ),
                  OxDotGrid(color: c.contentSecondary.withValues(alpha: 0.55)),
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: previewBlur > 0
                          ? BackdropFilter(
                              filter: ui.ImageFilter.blur(
                                sigmaX: previewBlur,
                                sigmaY: previewBlur,
                              ),
                              child: face,
                            )
                          : face,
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
          if (onRefreshRateChanged case final change?) ...[
            SizedBox(height: sp.md),
            _DisplayRatePicker(preferred: preferredRefreshRate, change: change),
          ],
        ],
      ),
    );
  }
}

class _DisplayRatePicker extends StatefulWidget {
  const _DisplayRatePicker({required this.preferred, required this.change});
  final int preferred;
  final ValueChanged<int> change;

  @override
  State<_DisplayRatePicker> createState() => _DisplayRatePickerState();
}

class _DisplayRatePickerState extends State<_DisplayRatePicker>
    with WidgetsBindingObserver {
  Future<List<int>>? _rates;
  ui.FlutterView? _view;
  int _reported = 0;

  bool get _canChoose =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_canChoose) _rates = OxDisplayService.supportedRefreshRates();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.of(context);
    _reported = _view!.display.refreshRate.round();
  }

  @override
  void didChangeMetrics() {
    final rate = _view?.display.refreshRate.round() ?? 0;
    if (mounted && rate != _reported) setState(() => _reported = rate);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: t.spacing.md,
          runSpacing: t.spacing.xs,
          children: [
            Text('屏幕刷新率', style: t.typography.label),
            if (_reported > 0)
              Text(
                '当前 $_reported Hz',
                style: t.typography.label.copyWith(
                  color: t.colors.contentSecondary,
                ),
              ),
          ],
        ),
        if (_canChoose)
          FutureBuilder<List<int>>(
            future: _rates,
            builder: (context, snapshot) {
              final rates = snapshot.data ?? const <int>[];
              final Widget control;
              if (snapshot.connectionState != ConnectionState.done) {
                control = Text('正在读取档位…', style: t.typography.bodyMuted);
              } else if (rates.isEmpty) {
                final completed = _rates;
                control = Wrap(
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('未能读取刷新率档位', style: t.typography.bodyMuted),
                    OxButton(
                      label: '重试',
                      size: OxButtonSize.compact,
                      tone: OxButtonTone.secondary,
                      onPressed: () {
                        if (!identical(completed, _rates)) return;
                        final next = OxDisplayService.supportedRefreshRates();
                        setState(() {
                          _rates = next;
                        });
                      },
                    ),
                  ],
                );
              } else if (rates.length == 1) {
                control = Text(
                  '仅支持 ${rates.single} Hz',
                  style: t.typography.bodyMuted,
                );
              } else {
                control = OxSegmentedControl<int>(
                  items: [
                    const OxSegmentItem(value: 0, label: '自动'),
                    for (final rate in rates)
                      OxSegmentItem(value: rate, label: '$rate Hz'),
                  ],
                  selectedValue: rates.contains(widget.preferred)
                      ? widget.preferred
                      : 0,
                  onChanged: widget.change,
                );
              }
              return Padding(
                padding: EdgeInsets.only(top: t.spacing.xs),
                child: control,
              );
            },
          ),
        if (!_canChoose && _reported <= 0)
          Text('由系统管理', style: t.typography.bodyMuted),
      ],
    );
  }
}
