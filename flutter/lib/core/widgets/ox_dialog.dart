import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:ox_glass/ox_glass.dart'
    show OxFrostedSheetSurface, oxGlassEnabled;

/// 当前底部弹簧面板展开进度（0.0 = 无弹层，1.0 = 完全展开）。
///
/// 供根壳层实时同步执行「背景退后 0.92x + 顶角圆化 + 压暗」景深联动，
/// 并随手指下拉/回弹/关闭实时双向跟随。
final ValueNotifier<double> oxSheetBackdropProgress = ValueNotifier<double>(0.0);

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
  return OxFrostedSheetSurface(
    tintColor: c.glassTint,
    fallbackColor: c.surfaceElevated,
    borderColor: useGlass ? c.glassBorder : c.borderStrong,
    highlightColor: c.glassHighlight,
    shadowColor: c.shadowColor,
    blurSigma: t.glass.blurSigma > 0 ? 12.0 : 0.0,
    borderRadius: borderRadius,
    borderWidth: t.components.borderThin,
    topOnlyBorder: topOnlyBorder,
    child: child,
  );
}

class _OxDialogRoute<T> extends PopupRoute<T> {
  _OxDialogRoute({
    required this.enterDuration,
    required this.exitDuration,
    required this.scrimColor,
    required this.label,
    required this.pageBuilder,
  });

  final Duration enterDuration;
  final Duration exitDuration;
  final Color scrimColor;
  final String label;
  final WidgetBuilder pageBuilder;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => label;

  @override
  Color get barrierColor => scrimColor;

  @override
  Duration get transitionDuration => enterDuration;

  @override
  Duration get reverseTransitionDuration => exitDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return pageBuilder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (enterDuration == Duration.zero) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: OxMotionSpec.enterCurve,
      reverseCurve: OxMotionSpec.exitCurve,
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (_, modalChild) {
        final p = curved.value.clamp(0.0, 1.0);
        final alpha = (p * 1.4).clamp(0.0, 1.0);
        final scale = 0.96 + 0.04 * p;
        final dy = 8.0 * (1.0 - p);
        return Opacity(
          opacity: alpha,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: modalChild),
          ),
        );
      },
    );
  }
}

Future<T?> _showStyledDialog<T>({
  required BuildContext context,
  required OxThemeTokens t,
  required OxMotionConfig motion,
  required WidgetBuilder builder,
}) {
  final enterDuration = motion.scale(OxMotionSpec.enterDuration);
  final exitDuration = motion.scale(OxMotionSpec.exitDuration);
  final scrim = t.colors.surfaceOverlay.withValues(
    alpha: (t.glass.overlayScrimOpacity * 0.56).clamp(0.20, 0.72),
  );
  return Navigator.of(context, rootNavigator: true).push<T>(
    _OxDialogRoute<T>(
      enterDuration: enterDuration,
      exitDuration: exitDuration,
      scrimColor: scrim,
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      pageBuilder: (dialogContext) {
        return _wrapModalScope(
          t: t,
          motion: motion,
          child: Builder(builder: builder),
        );
      },
    ),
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
    final radius = BorderRadius.circular((t.radius.lg + 6).clamp(8.0, 28.0));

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
              horizontal: 20,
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
    final radius = BorderRadius.circular((t.radius.lg + 6).clamp(8.0, 28.0));

    await _showStyledDialog<void>(
      context: context,
      t: t,
      motion: motion,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0x00000000),
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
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
    final radius = BorderRadius.circular((t.radius.lg + 6).clamp(8.0, 28.0));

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
                horizontal: 20,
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
  static Future<int?> promptInt(
    BuildContext context, {
    required String title,
    required int initialValue,
    required int min,
    required int max,
    String? unit,
    String confirmLabel = '确定',
    String cancelLabel = '取消',
  }) async {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final sp = t.spacing;
    final radius = BorderRadius.circular((t.radius.lg + 6).clamp(8.0, 28.0));

    final raw = await _showStyledDialog<String>(
      context: context,
      t: t,
      motion: motion,
      builder: (dialogContext) {
        return OxModalControllers(
          create: () => <TextEditingController>[
            TextEditingController(text: '$initialValue'),
          ],
          builder: (ctx, ctrls) {
            final ctrl = ctrls.first;
            return Dialog(
              backgroundColor: const Color(0x00000000),
              elevation: 0,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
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
                        const SizedBox(height: 6),
                        Text(
                          '允许范围：$min – $max${unit != null ? ' $unit' : ''}',
                          style: t.typography.topBarSubtitle,
                        ),
                        SizedBox(height: sp.md),
                        OxTextField(
                          controller: ctrl,
                          mono: true,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          hint: '$initialValue',
                        ),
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
    if (raw == null || raw.isEmpty) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null) return null;
    return parsed.clamp(min, max);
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
    return Navigator.of(context, rootNavigator: false).push<T>(
      _OxSpringSheetRoute<T>(
        title: title,
        tokens: t,
        motion: motion,
        hostSafeBottom: hostSafeBottom,
        child: child,
      ),
    );
  }
}

class _OxSpringSheetRoute<T> extends PopupRoute<T> {
  _OxSpringSheetRoute({
    required this.title,
    required this.tokens,
    required this.motion,
    required this.hostSafeBottom,
    required this.child,
  });

  final String title;
  final OxThemeTokens tokens;
  final OxMotionConfig motion;
  final double hostSafeBottom;
  final Widget child;

  static int _activeSheetDepth = 0;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭面板';

  @override
  Duration get transitionDuration =>
      motion.scale(const Duration(milliseconds: 400));

  @override
  Duration get reverseTransitionDuration =>
      motion.scale(OxMotionSpec.exitDuration);

  @override
  AnimationController createAnimationController() {
    return AnimationController(
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      vsync: navigator!,
    );
  }

  @override
  void install() {
    super.install();
    _activeSheetDepth++;
  }

  @override
  void dispose() {
    _activeSheetDepth = math.max(0, _activeSheetDepth - 1);
    if (_activeSheetDepth == 0) {
      oxSheetBackdropProgress.value = 0.0;
    }
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _wrapModalScope(
      t: tokens,
      motion: motion,
      child: Material(
        type: MaterialType.transparency,
        child: _OxSpringSheetHost(
          title: title,
          tokens: tokens,
          motion: motion,
          hostSafeBottom: hostSafeBottom,
          routeAnimation: animation,
          onDismiss: () => Navigator.of(context).maybePop(),
          child: child,
        ),
      ),
    );
  }
}

class _OxSpringSheetHost extends StatefulWidget {
  const _OxSpringSheetHost({
    required this.title,
    required this.tokens,
    required this.motion,
    required this.hostSafeBottom,
    required this.routeAnimation,
    required this.onDismiss,
    required this.child,
  });

  final String title;
  final OxThemeTokens tokens;
  final OxMotionConfig motion;
  final double hostSafeBottom;
  final Animation<double> routeAnimation;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<_OxSpringSheetHost> createState() => _OxSpringSheetHostState();
}

class _OxSpringSheetHostState extends State<_OxSpringSheetHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dragCtrl;
  final GlobalKey _sheetKey = GlobalKey();
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _dragCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    widget.routeAnimation.addListener(_syncBackdrop);
    _dragCtrl.addListener(_syncBackdrop);
    _syncBackdrop();
  }

  @override
  void dispose() {
    widget.routeAnimation.removeListener(_syncBackdrop);
    _dragCtrl.removeListener(_syncBackdrop);
    _dragCtrl.dispose();
    super.dispose();
  }

  double get _measuredHeight {
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size.height > 40) {
      return box.size.height;
    }
    return 420.0;
  }

  void _syncBackdrop() {
    final routeVal = widget.routeAnimation.value.clamp(0.0, 1.0);
    final dragDown = _dragCtrl.value.clamp(0.0, _measuredHeight);
    final dragFactor = (1.0 - dragDown / _measuredHeight).clamp(0.0, 1.0);
    final next = (routeVal * dragFactor).clamp(0.0, 1.0);
    if ((oxSheetBackdropProgress.value - next).abs() > 0.001) {
      oxSheetBackdropProgress.value = next;
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_dismissing) return;
    final dy = details.delta.dy;
    final cur = _dragCtrl.value;
    if (cur + dy < 0) {
      // 向上拉施加平滑非线性橡皮筋阻力，永不生硬撞墙
      final over = -(cur + dy);
      final damped = 28.0 * (1.0 - math.exp(-over / 110.0));
      _dragCtrl.value = -damped;
    } else {
      _dragCtrl.value = (cur + dy).clamp(-28.0, _measuredHeight * 1.15);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (_dismissing) return;
    final v = details.velocity.pixelsPerSecond.dy;
    final h = _measuredHeight;
    final shouldClose = _dragCtrl.value >= h / 3.0 ||
        (v >= 650.0 && _dragCtrl.value > 16.0);
    if (shouldClose) {
      _dismissing = true;
      OxHaptics.trigger(
        OxHapticKind.tap,
        enabled: widget.motion.hapticsEnabled,
      );
      widget.onDismiss();
      return;
    }
    if (!widget.motion.physicsEnabled) {
      _dragCtrl.value = 0.0;
      return;
    }
    _dragCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.sheetSpring,
        _dragCtrl.value,
        0.0,
        v / 1000.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final c = t.colors;
    final sp = t.spacing;
    final sheetRadius = BorderRadius.vertical(
      top: Radius.circular((t.radius.lg + 10).clamp(14.0, 32.0)),
    );
    final maxScrimAlpha =
        (t.glass.overlayScrimOpacity * 0.72).clamp(0.32, 0.72);
    final kbHeight = OxKeyboardGeometry.of(context).keyboardHeight;
    final sheetSafeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final baseSafeBottom = sheetSafeBottom > widget.hostSafeBottom
        ? sheetSafeBottom
        : widget.hostSafeBottom;
    final effectiveBottom = kbHeight > baseSafeBottom
        ? kbHeight
        : (baseSafeBottom < 20.0 ? 20.0 : baseSafeBottom);

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.routeAnimation,
        _dragCtrl,
      ]),
      builder: (context, sheetChild) {
        final raw = widget.routeAnimation.value.clamp(0.0, 1.0);
        // 进场用弹簧感缓出曲线，退场用干脆缓入曲线
        final curved = widget.routeAnimation.status == AnimationStatus.reverse
            ? OxMotionSpec.exitCurve.transform(raw)
            : Curves.easeOutBack
                .transform(raw)
                .clamp(0.0, 1.015);
        final dragOffset = _dragCtrl.value;
        final h = _measuredHeight;
        final dragFraction =
            (1.0 - dragOffset.clamp(0.0, h) / h).clamp(0.0, 1.0);
        final scrimAlpha = (raw * dragFraction * maxScrimAlpha).clamp(0.0, 0.8);
        final slideFrac = (1.0 - curved).clamp(-0.02, 1.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _dismissing ? null : widget.onDismiss,
              child: ColoredBox(
                color: c.surfaceOverlay.withValues(alpha: scrimAlpha),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionalTranslation(
                translation: Offset(0, slideFrac),
                child: Transform.translate(
                  offset: Offset(0, dragOffset),
                  child: sheetChild,
                ),
              ),
            ),
          ],
        );
      },
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        namesRoute: true,
        label: widget.title,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          onVerticalDragCancel: () {
            if (!mounted || _dismissing) return;
            _dragCtrl.value = 0.0;
          },
          child: KeyedSubtree(
            key: _sheetKey,
            child: _wrapModalGlass(
              t: t,
              borderRadius: sheetRadius,
              topOnlyBorder: true,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  sp.pageHorizontal,
                  12,
                  sp.pageHorizontal,
                  sp.lg + 8 + effectiveBottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.84,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 38,
                          height: 4.5,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: c.borderStrong.withValues(alpha: 0.48),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              widget.title,
                              style: t.typography.sectionTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          OxIconButton(
                            icon: Icons.close_rounded,
                            semanticLabel: '关闭面板',
                            color: c.inkMuted,
                            iconSize: t.components.iconMd,
                            onPressed: widget.onDismiss,
                          ),
                        ],
                      ),
                      SizedBox(height: sp.md),
                      Flexible(
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: widget.child,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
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
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;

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
        elevation: 6,
        margin: EdgeInsets.fromLTRB(
          t.spacing.pageHorizontal,
          0,
          t.spacing.pageHorizontal,
          14 + (bottomSafe > 0 ? 4 : 0),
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
