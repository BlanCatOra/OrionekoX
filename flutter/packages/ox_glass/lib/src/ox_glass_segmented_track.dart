import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';
import 'ox_material_craft.dart';

/// [OxGlassSegmentedTrack] 的单个分段选项定义。
@immutable
class OxGlassSegmentOption<T> {
  const OxGlassSegmentOption({
    required this.value,
    required this.label,
    this.icon,
    this.semanticLabel,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? semanticLabel;
}

/// 光学毛玻璃同心分段滑轨。
///
/// 外轨采用 [OxGlassSurface]，内层激活胶囊通过 [OxConcentricRadius.inner]
/// 自动推导同心圆角，并随选项切换平滑滑移，尊重系统减弱动效偏好。
class OxGlassSegmentedTrack<T> extends StatelessWidget {
  const OxGlassSegmentedTrack({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    required this.trackTint,
    required this.trackBorderColor,
    required this.activePillColor,
    required this.activeTextColor,
    required this.inactiveTextColor,
    this.activePillBorderColor,
    this.trackFallbackColor,
    this.blurTier = OxGlassBlurTier.none,
    this.height = 38.0,
    this.outerRadius = 14.0,
    this.inset = 3.0,
    this.reduceMotion = false,
    this.duration = const Duration(milliseconds: 240),
  });

  final List<OxGlassSegmentOption<T>> options;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final Color trackTint;
  final Color trackBorderColor;
  final Color activePillColor;
  final Color activeTextColor;
  final Color inactiveTextColor;
  final Color? activePillBorderColor;
  final Color? trackFallbackColor;
  final OxGlassBlurTier blurTier;
  final double height;
  final double outerRadius;
  final double inset;
  final bool reduceMotion;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final idx = options.indexWhere((o) => o.value == selectedValue);
    final activeIndex = idx < 0 ? 0 : idx;
    final effectiveReduce =
        reduceMotion || MediaQuery.disableAnimationsOf(context);
    final animDuration = effectiveReduce ? Duration.zero : duration;
    final innerRadius = OxConcentricRadius.compute(outerRadius, inset);
    final alignX = options.length <= 1
        ? 0.0
        : -1.0 + (2.0 * activeIndex / (options.length - 1));

    return OxGlassSurface(
      tier: blurTier,
      tintColor: trackTint,
      fallbackColor: trackFallbackColor ?? trackTint,
      borderColor: trackBorderColor,
      borderRadius: BorderRadius.circular(outerRadius),
      padding: EdgeInsets.all(inset),
      child: SizedBox(
        height: height - inset * 2,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: AnimatedAlign(
                alignment: Alignment(alignX, 0.0),
                duration: animDuration,
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1.0 / options.length,
                  heightFactor: 1.0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: activePillColor,
                      borderRadius: BorderRadius.circular(innerRadius),
                      border: activePillBorderColor != null
                          ? Border.all(
                              color: activePillBorderColor!,
                              width: 0.75,
                            )
                          : null,
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 6,
                          offset: Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: <Widget>[
                for (var i = 0; i < options.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == activeIndex,
                      label: options[i].semanticLabel ?? options[i].label,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (i != activeIndex) {
                            onChanged(options[i].value);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                if (options[i].icon != null) ...<Widget>[
                                  Icon(
                                    options[i].icon,
                                    size: 14,
                                    color: i == activeIndex
                                        ? activeTextColor
                                        : inactiveTextColor,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    options[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.15,
                                      fontWeight: i == activeIndex
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: i == activeIndex
                                          ? activeTextColor
                                          : inactiveTextColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
