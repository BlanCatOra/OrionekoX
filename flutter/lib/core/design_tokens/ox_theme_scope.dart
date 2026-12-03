import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

import 'ox_appearance_types.dart';
import 'ox_skin_document.dart';
import 'ox_skin_projection.dart';
import 'ox_sun_schedule.dart';
import 'ox_themes.dart';
import 'ox_tokens.dart';

class OxThemeScope extends InheritedWidget {
  const OxThemeScope({super.key, required this.tokens, required super.child});

  final OxThemeTokens tokens;

  static OxThemeTokens of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxThemeScope>();
    if (scope != null) return scope.tokens;
    final ext = Theme.of(context).extension<OxThemeTokens>();
    return ext ?? OxThemes.paperInk;
  }

  static OxThemeTokens? maybeOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxThemeScope>();
    return scope?.tokens ?? Theme.of(context).extension<OxThemeTokens>();
  }

  @override
  bool updateShouldNotify(OxThemeScope oldWidget) {
    return tokens != oldWidget.tokens;
  }
}

class OxThemeController extends ValueNotifier<OxThemeVariant> {
  OxThemeController([super.initial = OxThemeVariant.paperInk]);

  OxAppearanceConfig? _committedConfig;
  OxSkinDocument? _committedDocument;
  OxBrightnessMode _brightnessMode = OxBrightnessMode.system;
  double _sunLatitude = 39.9042;
  double _sunLongitude = 116.4074;
  String _sunLocationLabel = '北京';

  bool get hasCommittedSkin => _committedConfig != null;

  OxAppearanceConfig? get committedConfig => _committedConfig;

  OxSkinDocument? get committedDocument => _committedDocument;

  OxBrightnessMode get brightnessMode => _brightnessMode;
  double get sunLatitude => _sunLatitude;
  double get sunLongitude => _sunLongitude;
  String get sunLocationLabel => _sunLocationLabel;

  void setBrightnessMode(OxBrightnessMode mode) {
    if (_brightnessMode == mode) return;
    _brightnessMode = mode;
    notifyListeners();
  }

  void setSunLocation({
    required double latitude,
    required double longitude,
    String? label,
  }) {
    _sunLatitude = latitude.clamp(-89.9, 89.9);
    _sunLongitude = longitude.clamp(-180.0, 180.0);
    if (label != null && label.trim().isNotEmpty) {
      _sunLocationLabel = label.trim();
    }
    notifyListeners();
  }

  bool isDarkActive({Brightness? platformBrightness, DateTime? now}) {
    switch (_brightnessMode) {
      case OxBrightnessMode.light:
        return false;
      case OxBrightnessMode.dark:
        return true;
      case OxBrightnessMode.sunSchedule:
        return OxSunSchedule.isNightNow(
          now: now,
          latitude: _sunLatitude,
          longitude: _sunLongitude,
        );
      case OxBrightnessMode.system:
        final b = platformBrightness ??
            ui.PlatformDispatcher.instance.platformBrightness;
        return b == Brightness.dark;
    }
  }

  DateTime? nextBrightnessChange(DateTime now) {
    if (_brightnessMode != OxBrightnessMode.sunSchedule) return null;
    return OxSunSchedule.nextTransition(
      now: now,
      latitude: _sunLatitude,
      longitude: _sunLongitude,
    );
  }

  OxThemeTokens get tokens => resolveTokens();

  bool? brightnessForSkin(
    OxAppearanceConfig config, {
    required OxThemeVariant variant,
    Brightness? platformBrightness,
  }) {
    if (_brightnessMode == OxBrightnessMode.system &&
        OxSkinProjection.hasCustomCanvas(config, variant)) {
      return null;
    }
    return isDarkActive(platformBrightness: platformBrightness);
  }

  OxAppearanceConfig? appearanceFor(Brightness brightness) {
    final config = _committedConfig;
    return config == null
        ? null
        : OxSkinProjection.configForBrightness(
            config,
            baseVariant: value,
            dark: brightness == Brightness.dark,
          );
  }

  OxThemeTokens resolveTokens({
    double? fontScale,
    double? bodyLineHeight,
    bool highContrast = false,
    Brightness? platformBrightness,
  }) {
    final dark = isDarkActive(platformBrightness: platformBrightness);
    final cfg = _committedConfig;
    final effectiveScale = OxAppearanceConfig.normalizeFontScale(
      fontScale ?? cfg?.fontScale ?? 1.0,
    );
    final OxThemeTokens tokens;
    if (cfg == null) {
      tokens = OxThemes.of(value, dark: dark)
          .withAccessibility(fontScale: effectiveScale, highContrast: highContrast);
    } else {
      final config = cfg.copyWith(fontScale: effectiveScale);
      tokens = OxSkinProjection.project(
        config,
        baseVariant: value,
        document: _committedDocument,
        highContrast: highContrast,
        dark: brightnessForSkin(
          config, variant: value, platformBrightness: platformBrightness,
        ),
      );
    }
    return bodyLineHeight == null
        ? tokens
        : tokens.copyWith(
            typography: tokens.typography.withBodyLineHeight(bodyLineHeight),
          );
  }

  void select(OxThemeVariant variant) {
    final hadOverride = _committedConfig != null || _committedDocument != null;
    _committedConfig = null;
    _committedDocument = null;
    if (value != variant) {
      value = variant;
    } else if (hadOverride) {
      notifyListeners();
    }
  }

  /// 应用已确认持久化的皮肤配置并通知全局宿主重绘。
  void applyCommittedSkin({
    required OxThemeVariant variant,
    required OxAppearanceConfig config,
    OxSkinDocument? document,
  }) {
    _committedConfig = config;
    _committedDocument = document?.copy();
    if (value != variant) {
      value = variant;
    } else {
      notifyListeners();
    }
  }

  /// 清除已确认的自定义皮肤覆盖，恢复为基础变体默认继承。
  void clearCommittedSkin({OxThemeVariant? variant}) {
    final target = variant ?? value;
    final changed =
        _committedConfig != null ||
        _committedDocument != null ||
        value != target;
    _committedConfig = null;
    _committedDocument = null;
    if (value != target) {
      value = target;
    } else if (changed) {
      notifyListeners();
    }
  }
}

class OxThemeHost extends StatelessWidget {
  const OxThemeHost({
    super.key,
    required this.controller,
    required this.child,
    this.fontScale,
    this.bodyLineHeight,
    this.highContrast = false,
  });

  final OxThemeController controller;
  final Widget child;
  final double? fontScale;
  final double? bodyLineHeight;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final platformBrightness = MediaQuery.maybePlatformBrightnessOf(context);
        final tokens = controller.resolveTokens(
          fontScale: fontScale,
          bodyLineHeight: bodyLineHeight,
          highContrast: highContrast,
          platformBrightness: platformBrightness,
        );
        final motion = OxMotionScope.of(context);
        return AnimatedTheme(
          data: OxThemes.toMaterialTheme(tokens),
          duration: motion.scale(OxMotionSpec.moveDuration),
          curve: OxMotionSpec.standardCurve,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: OxThemes.systemOverlayStyle(tokens),
            child: OxThemeScope(tokens: tokens, child: child),
          ),
        );
      },
    );
  }
}
