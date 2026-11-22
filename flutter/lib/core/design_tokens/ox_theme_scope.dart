import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

import 'ox_appearance_types.dart';
import 'ox_skin_document.dart';
import 'ox_skin_projection.dart';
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

  bool get hasCommittedSkin => _committedConfig != null;

  OxAppearanceConfig? get committedConfig => _committedConfig;

  OxSkinDocument? get committedDocument => _committedDocument;

  OxThemeTokens get tokens {
    final cfg = _committedConfig;
    if (cfg == null) return OxThemes.of(value);
    return OxSkinProjection.project(
      cfg,
      baseVariant: value,
      document: _committedDocument,
    );
  }

  OxThemeTokens resolveTokens({
    double fontScale = 1.0,
    bool highContrast = false,
  }) {
    final cfg = _committedConfig;
    if (cfg == null) {
      return OxThemes.of(value)
          .withAccessibility(fontScale: fontScale, highContrast: highContrast);
    }
    final effectiveScale = (fontScale - 1.0).abs() > 0.005
        ? fontScale
        : cfg.fontScale;
    return OxSkinProjection.project(
      cfg.copyWith(fontScale: effectiveScale),
      baseVariant: value,
      document: _committedDocument,
      highContrast: highContrast,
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
    this.fontScale = 1.0,
    this.highContrast = false,
  });

  final OxThemeController controller;
  final Widget child;
  final double fontScale;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tokens = controller.resolveTokens(
          fontScale: fontScale,
          highContrast: highContrast,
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
