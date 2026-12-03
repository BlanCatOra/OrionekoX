import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class SunScheduleControl extends StatefulWidget {
  const SunScheduleControl({super.key, required this.themeController});

  final OxThemeController themeController;

  @override
  State<SunScheduleControl> createState() => _SunScheduleControlState();
}

enum _LocationStatus { locating, unavailable }

class _SunScheduleControlState extends State<SunScheduleControl> {
  static const _modes = <OxSegmentItem<OxBrightnessMode>>[
    OxSegmentItem(value: OxBrightnessMode.system, label: '跟随系统'),
    OxSegmentItem(value: OxBrightnessMode.light, label: '浅色'),
    OxSegmentItem(value: OxBrightnessMode.dark, label: '深色'),
    OxSegmentItem(value: OxBrightnessMode.sunSchedule, label: '日出日落'),
  ];
  static final _cities = [
    for (final city in OxSunSchedule.cityPresets)
      OxSegmentItem(value: city.name, label: city.name),
  ];

  ({Object token, int revision, _LocationStatus status})? _location;

  OxThemeController get _theme => widget.themeController;

  _LocationStatus? get _locationStatus =>
      _location?.revision == _theme.sunSettingsRevision
      ? _location?.status
      : null;

  Future<void> _locate() async {
    final theme = _theme;
    if (theme.brightnessMode != OxBrightnessMode.sunSchedule ||
        _locationStatus == _LocationStatus.locating) {
      return;
    }
    final token = Object();
    final revision = theme.sunSettingsRevision;
    setState(
      () => _location = (
        token: token,
        revision: revision,
        status: _LocationStatus.locating,
      ),
    );
    final location = await OxSunSchedule.fetchDeviceLocation();
    if (!mounted ||
        !identical(theme, _theme) ||
        !identical(_location?.token, token) ||
        theme.sunSettingsRevision != revision) {
      return;
    }
    setState(
      () => _location = location == null
          ? (
              token: token,
              revision: revision,
              status: _LocationStatus.unavailable,
            )
          : null,
    );
    if (location case final coordinates?) {
      theme.setSunLocation(
        latitude: coordinates.lat,
        longitude: coordinates.lon,
        label:
            '当前位置 (${coordinates.lat.toStringAsFixed(1)}°, '
            '${coordinates.lon.toStringAsFixed(1)}°)',
      );
    }
  }

  void _selectCity(String name) {
    if (_theme.brightnessMode != OxBrightnessMode.sunSchedule) return;
    final city = OxSunSchedule.cityPresets.firstWhere(
      (city) => city.name == name,
    );
    _theme.setSunLocation(latitude: city.lat, longitude: city.lon, label: name);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _theme,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSegmentedControl<OxBrightnessMode>(
          items: _modes,
          selectedValue: _theme.brightnessMode,
          onChanged: _theme.setBrightnessMode,
          stackWhenNarrow: true,
        ),
        OxAnimatedSize(
          duration: OxMotionSpec.inPageMoveDuration,
          curve: OxMotionSpec.inPageMoveCurve,
          child: _theme.brightnessMode == OxBrightnessMode.sunSchedule
              ? _buildSchedule(context)
              : const SizedBox.shrink(),
        ),
      ],
    ),
  );

  Widget _buildSchedule(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final times = OxSunSchedule.computeSunTimes(
      date: DateTime.now(),
      latitude: _theme.sunLatitude,
      longitude: _theme.sunLongitude,
    );
    final status = _locationStatus;
    final locating = status == _LocationStatus.locating;
    final unavailable = status == _LocationStatus.unavailable;

    return Padding(
      padding: EdgeInsets.only(top: sp.sm),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(sp.sm),
        decoration: BoxDecoration(
          color: t.colors.surfaceSubtle,
          borderRadius: t.radius.controlBorderRadius,
          border: Border.all(color: t.colors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_theme.sunLocationLabel, style: t.typography.label),
                  SizedBox(height: sp.xxs),
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.xxs,
                    children: [
                      Text(
                        '日出 ${OxSunSchedule.formatHm(times.sunrise)}',
                        style: t.typography.bodyMuted,
                      ),
                      Text(
                        '日落 ${OxSunSchedule.formatHm(times.sunset)}',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: sp.xs),
            Wrap(
              spacing: sp.sm,
              runSpacing: sp.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (locating || unavailable)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      locating ? '正在定位…' : '暂时无法获取定位。',
                      style: t.typography.bodyMuted,
                    ),
                  ),
                OxButton(
                  label: locating
                      ? '取消定位'
                      : unavailable
                      ? '重试定位'
                      : '获取定位',
                  icon: locating ? null : Icons.my_location_rounded,
                  tone: locating ? OxButtonTone.ghost : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: locating
                      ? () => setState(() => _location = null)
                      : _locate,
                ),
              ],
            ),
            SizedBox(height: sp.xs),
            OxChoiceChipGroup(
              items: _cities,
              selectedValue: _theme.sunLocationLabel,
              compact: true,
              onChanged: _selectCity,
            ),
          ],
        ),
      ),
    );
  }
}
