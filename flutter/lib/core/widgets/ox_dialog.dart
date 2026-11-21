import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

/// 在弹层与对话框子树内持有 [TextEditingController] 生命周期。
///
/// 路由退出动画彻底结束并卸载节点时才由 [State.dispose] 统一释放，
/// 消除关闭瞬间提前释放导致的重建异常与灰块闪烁。
class OxModalControllers extends StatefulWidget {
  const OxModalControllers({
    super.key,
    required this.create,
    required this.builder,
  });

  final List<TextEditingController> Function() create;
  final Widget Function(
    BuildContext context,
    List<TextEditingController> controllers,
  ) builder;

  @override
  State<OxModalControllers> createState() => _OxModalControllersState();
}

class _OxModalControllersState extends State<OxModalControllers> {
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = widget.create();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _controllers);
  }
}

Widget _wrapModalScope({
  required OxThemeTokens t,
  required OxMotionConfig motion,
  required Widget child,
}) {
  return OxMotionScope(
    config: motion,
    child: Theme(
      data: OxThemes.toMaterialTheme(t),
      child: OxThemeScope(tokens: t, child: child),
    ),
  );
}

Widget _wrapModalGlass({
  required OxThemeTokens t,
  required BorderRadius borderRadius,
  required Widget child,
  bool topOnlyBorder = false,
}) {
  final c = t.colors;
  final useGlass = oxGlassEnabled && t.glass.blurSigma > 0;
  final bg = useGlass ? c.glassTint : c.surfaceElevated;
  final borderSide = BorderSide(
    color: useGlass ? c.glassBorder : c.borderStrong,
    width: t.components.borderThin,
  );
  final highlight = c.glassHighlight;

  final decorated = DecoratedBox(
    decoration: BoxDecoration(
      color: bg,
      borderRadius: borderRadius,
      border: topOnlyBorder
          ? Border(top: borderSide, left: borderSide, right: borderSide)
          : Border.fromBorderSide(borderSide),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: c.shadowColor,
          blurRadius: 36,
          offset: const Offset(0, 14),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 1,
            child: ColoredBox(color: highlight),
          ),
          child,
        ],
      ),
    ),
  );

  if (!useGlass) {
    return decorated;
  }
  return ClipRRect(
    borderRadius: borderRadius,
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: decorated,
    ),
  );
}

Future<T?> _showStyledDialog<T>({
  required BuildContext context,
  required OxThemeTokens t,
  required OxMotionConfig motion,
  required WidgetBuilder builder,
}) {
  final enterDuration = motion.expandDuration;
  final scrim = t.colors.surfaceOverlay.withValues(
    alpha: (t.glass.overlayScrimOpacity * 0.56).clamp(0.20, 0.72),
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: scrim,
    transitionDuration: enterDuration,
    pageBuilder: (dialogContext, _, _) {
      return _wrapModalScope(
        t: t,
        motion: motion,
        child: Builder(builder: builder),
      );
    },
    transitionBuilder: (ctx, animation, _, child) {
      if (enterDuration == Duration.zero) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: OxMotionSpec.expandCollapseCurve,
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

abstract final class OxDialog {
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = '确认',
    String cancelLabel = '取消',
    bool destructive = false,
  }) async {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final sp = t.spacing;
    final radius = BorderRadius.circular(22);

    final result = await _showStyledDialog<bool>(
      context: context,
      t: t,
      motion: motion,
      builder: (dialogContext) {
        return Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: title,
          child: Dialog(
            backgroundColor: const Color(0x00000000),
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _wrapModalGlass(
                t: t,
                borderRadius: radius,
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(sp.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: t.typography.cardTitle),
                      SizedBox(height: sp.sm),
                      Text(message, style: t.typography.bodyMuted),
                      SizedBox(height: sp.lg),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: <Widget>[
                            OxButton(
                              label: cancelLabel,
                              tone: OxButtonTone.secondary,
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(false),
                            ),
                            OxButton(
                              label: confirmLabel,
                              tone: destructive
                                  ? OxButtonTone.danger
                                  : OxButtonTone.primary,
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    return result ?? false;
  }

  static Future<void> alert(
    BuildContext context, {
    required String title,
    required String message,
    String closeLabel = '知道了',
  }) async {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final sp = t.spacing;
    final radius = BorderRadius.circular(22);

    await _showStyledDialog<void>(
      context: context,
      t: t,
      motion: motion,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0x00000000),
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _wrapModalGlass(
              t: t,
              borderRadius: radius,
              child: Padding(
                padding: EdgeInsets.all(sp.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: t.typography.cardTitle),
                    SizedBox(height: sp.sm),
                    Text(message, style: t.typography.bodyMuted),
                    SizedBox(height: sp.lg),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OxButton(
                        label: closeLabel,
                        tone: OxButtonTone.tintedCapsule,
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static Future<String?> prompt(
    BuildContext context, {
    required String title,
    String? label,
    String initialValue = '',
    String confirmLabel = '保存',
    String cancelLabel = '取消',
  }) {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final sp = t.spacing;
    final radius = BorderRadius.circular(22);

    return _showStyledDialog<String>(
      context: context,
      t: t,
      motion: motion,
      builder: (dialogContext) {
        return OxModalControllers(
          create: () => <TextEditingController>[
            TextEditingController(text: initialValue),
          ],
          builder: (ctx, ctrls) {
            final ctrl = ctrls.first;
            return Dialog(
              backgroundColor: const Color(0x00000000),
              elevation: 0,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 22,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _wrapModalGlass(
                  t: t,
                  borderRadius: radius,
                  child: Padding(
                    padding: EdgeInsets.all(sp.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: t.typography.cardTitle),
                        SizedBox(height: sp.md),
                        OxTextField(label: label, controller: ctrl),
                        SizedBox(height: sp.lg),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            OxButton(
                              label: cancelLabel,
                              tone: OxButtonTone.secondary,
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(null),
                            ),
                            SizedBox(width: sp.sm),
                            OxButton(
                              label: confirmLabel,
                              onPressed: () => Navigator.of(
                                dialogContext,
                              ).pop(ctrl.text.trim()),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

abstract final class OxSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final hostSafeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final c = t.colors;
    final sp = t.spacing;
    const sheetRadius = BorderRadius.vertical(top: Radius.circular(24));
    final scrim = c.surfaceOverlay.withValues(
      alpha: (t.glass.overlayScrimOpacity * 0.50).clamp(0.18, 0.68),
    );

    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: const Color(0x00000000),
      barrierColor: scrim,
      elevation: 0,
      isScrollControlled: true,
      sheetAnimationStyle: AnimationStyle(
        duration: motion.expandDuration,
        reverseDuration: motion.expandDuration,
        curve: OxMotionSpec.expandCollapseCurve,
        reverseCurve: Curves.easeIn,
      ),
      builder: (sheetContext) {
        final kbHeight = OxKeyboardGeometry.of(sheetContext).keyboardHeight;
        final sheetSafeBottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final baseSafeBottom =
            sheetSafeBottom > hostSafeBottom ? sheetSafeBottom : hostSafeBottom;
        final effectiveBottom =
            kbHeight > baseSafeBottom ? kbHeight : (baseSafeBottom < 20.0 ? 20.0 : baseSafeBottom);
        return _wrapModalScope(
          t: t,
          motion: motion,
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            namesRoute: true,
            label: title,
            child: _wrapModalGlass(
              t: t,
              borderRadius: sheetRadius,
              topOnlyBorder: true,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  sp.lg,
                  10,
                  sp.lg,
                  sp.lg + 8 + effectiveBottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight:
                        MediaQuery.of(sheetContext).size.height * 0.84,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: c.borderStrong.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              title,
                              style: t.typography.sectionTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: '关闭面板',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => Navigator.of(sheetContext).pop(),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 40,
                                  minHeight: 40,
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.close,
                                  size: t.components.iconMd,
                                  color: c.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: sp.md),
                      Flexible(
                        child: SingleChildScrollView(child: child),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 轻提示语义级别。
enum OxToastTone { info, success, warning, error }

abstract final class OxToast {
  static void show(
    BuildContext context,
    String message, {
    OxToastTone tone = OxToastTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final (Color accent, IconData? icon) = switch (tone) {
      OxToastTone.info => (c.borderStrong, null),
      OxToastTone.success => (c.statusSuccess, Icons.check_circle_outline),
      OxToastTone.warning => (c.statusWarning, Icons.warning_amber_rounded),
      OxToastTone.error => (c.statusError, Icons.error_outline),
    };

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          t.spacing.pageHorizontal,
          0,
          t.spacing.pageHorizontal,
          14,
        ),
        duration: duration,
        backgroundColor: c.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: t.radius.cardBorderRadius,
          side: BorderSide(
            color: tone == OxToastTone.info
                ? c.borderStrong
                : accent.withValues(alpha: 0.55),
            width: t.components.borderThin,
          ),
        ),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: c.brandPrimary,
                onPressed: onAction,
              )
            : null,
        content: Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: t.components.iconSm, color: accent),
              SizedBox(width: t.spacing.sm),
            ],
            Expanded(child: Text(message, style: t.typography.body)),
          ],
        ),
      ),
    );
  }
}
