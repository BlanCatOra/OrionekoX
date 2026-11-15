import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'ox_themes.dart';
import 'ox_tokens.dart';

class OxThemeScope extends InheritedWidget {
  const OxThemeScope({
    super.key,
    required this.tokens,
    required super.child,
  });

  final OxThemeTokens tokens;

  static OxThemeTokens of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxThemeScope>();
    if (scope != null) return scope.tokens;
    final ext = Theme.of(context).extension<OxThemeTokens>();
    return ext ?? OxThemes.obsidianGlass;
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
  OxThemeController([super.initial = OxThemeVariant.obsidianGlass]);

  OxThemeTokens get tokens => OxThemes.of(value);

  void select(OxThemeVariant variant) {
    if (value != variant) {
      value = variant;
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
    return ValueListenableBuilder<OxThemeVariant>(
      valueListenable: controller,
      builder: (context, variant, _) {
        final tokens = OxThemes.of(variant).withAccessibility(
          fontScale: fontScale,
          highContrast: highContrast,
        );
        return Theme(
          data: OxThemes.toMaterialTheme(tokens),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: OxThemes.systemOverlayStyle(tokens),
            child: OxThemeScope(
              tokens: tokens,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
