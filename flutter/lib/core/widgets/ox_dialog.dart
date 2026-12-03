import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:ox_glass/ox_glass.dart'
    show OxFrostedSheetSurface, OxGlassReveal, OxGlassScope;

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
}) {
  return Builder(builder: (context) {
    final c = t.colors;
    final useGlass = OxGlassScope.allowsBlur(context) && t.glass.blurSigma > 0;
    return OxFrostedSheetSurface(
      tintColor: c.glassTint.withValues(alpha: c.glassTint.a * 0.94),
      fallbackColor: c.surfaceElevated,
      borderColor: useGlass ? c.glassBorder : c.borderStrong,
      highlightColor: c.glassHighlight,
      shadowColor: c.shadowColor,
      blurSigma: t.glass.blurSigma > 0 ? 12.0 : 0.0,
      borderRadius: borderRadius,
      borderWidth: t.components.borderThin,
      child: child,
    );
  });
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
  CurvedAnimation? _transition;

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
  void dispose() {
    _transition?.dispose();
    super.dispose();
  }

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
    final curved = _transition ??= CurvedAnimation(
      parent: animation,
      curve: OxMotionSpec.pageTransitionCurve,
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (_, modalChild) {
        final p = curved.value.clamp(0.0, 1.0);
        final scale = 0.98 + 0.02 * p;
        final dy = 8.0 * (1.0 - p);
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            child: OxGlassReveal(progress: p, child: modalChild!),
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
  final enterDuration = motion.scale(OxMotionSpec.inPageMoveDuration);
  final exitDuration = motion.scale(OxMotionSpec.enterDuration);
  final scrim = t.colors.surfaceOverlay.withValues(
    alpha: (t.glass.overlayScrimOpacity * 0.56).clamp(0.20, 0.72),
  );
  FocusManager.instance.primaryFocus?.unfocus();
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
            insetAnimationDuration: Duration.zero,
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
          insetAnimationDuration: Duration.zero,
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

  /// [selectInitialText] 打开后将焦点和选区放在输入框。
  /// [emptyErrorText] 在提交空白内容时保留弹窗，并显示字段错误。
  static Future<String?> prompt(
    BuildContext context, {
    required String title,
    String? label,
    String initialValue = '',
    String confirmLabel = '保存',
    String cancelLabel = '取消',
    bool obscureText = false,
    bool selectInitialText = false,
    String? emptyErrorText,
  }) => _prompt(
    context,
    title: title,
    label: label,
    initialValue: initialValue,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    obscureText: obscureText,
    selectInitialText: selectInitialText,
    emptyErrorText: emptyErrorText,
  );

  static Future<String?> _prompt(
    BuildContext context, {
    required String title,
    required String initialValue,
    required String confirmLabel,
    required String cancelLabel,
    String? label,
    String? detail,
    bool obscureText = false,
    bool numeric = false,
    bool selectInitialText = false,
    String? emptyErrorText,
  }) => _showStyledDialog<String>(
    context: context,
    t: OxThemeScope.of(context),
    motion: OxMotionScope.of(context),
    builder: (_) => _OxPrompt(
      title: title,
      label: label,
      detail: detail,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      obscureText: obscureText,
      numeric: numeric,
      selectInitialText: selectInitialText,
      emptyErrorText: emptyErrorText,
    ),
  );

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
    final raw = await _prompt(
      context,
      title: title,
      initialValue: '$initialValue',
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      detail: '允许范围：$min – $max${unit == null ? '' : ' $unit'}',
      numeric: true,
    );
    if (raw == null || raw.isEmpty) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null) return null;
    return parsed.clamp(min, max);
  }
}

class _OxPrompt extends StatefulWidget {
  const _OxPrompt({
    required this.title,
    required this.label,
    required this.detail,
    required this.initialValue,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.obscureText,
    required this.numeric,
    required this.selectInitialText,
    required this.emptyErrorText,
  });

  final String title, initialValue, confirmLabel, cancelLabel;
  final String? label, detail, emptyErrorText;
  final bool obscureText, numeric, selectInitialText;

  @override
  State<_OxPrompt> createState() => _OxPromptState();
}

class _OxPromptState extends State<_OxPrompt> {
  late final _controller = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initialValue,
      selection: widget.selectInitialText
          ? TextSelection(baseOffset: 0, extentOffset: widget.initialValue.length)
          : const TextSelection.collapsed(offset: -1),
    ),
  );
  late final _focus = widget.emptyErrorText == null ? null : FocusNode();
  String? _error;

  void _submit() {
    if (ModalRoute.isCurrentOf(context) == false) return;
    final text = _controller.text;
    final trimmed = text.trim();
    if (widget.emptyErrorText case final error? when trimmed.isEmpty) {
      setState(() => _error = error);
      _focus?.requestFocus();
      return;
    }
    Navigator.of(context).pop(widget.obscureText ? text : trimmed);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final numeric = widget.numeric;
    final detail = widget.detail;
    return Dialog(
      insetAnimationDuration: Duration.zero,
      backgroundColor: const Color(0x00000000),
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: numeric ? 380 : 420),
        child: _wrapModalGlass(
          t: t,
          borderRadius: BorderRadius.circular((t.radius.lg + 6).clamp(8.0, 28.0)),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: EdgeInsets.all(sp.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, style: t.typography.cardTitle),
                if (detail != null) ...[
                  const SizedBox(height: 6),
                  Text(detail, style: t.typography.topBarSubtitle),
                ],
                SizedBox(height: sp.md),
                OxTextField(
                  label: widget.label,
                  controller: _controller,
                  focusNode: _focus,
                  errorText: _error,
                  obscureText: widget.obscureText,
                  mono: numeric,
                  autofocus: numeric || widget.selectInitialText,
                  keyboardType: numeric ? TextInputType.number : null,
                  semanticLabel: numeric ? widget.title : null,
                  hint: numeric ? widget.initialValue : null,
                  textInputAction: TextInputAction.done,
                  onChanged: (value) {
                    if (_error != null && value.trim().isNotEmpty) {
                      setState(() => _error = null);
                    }
                  },
                  onSubmitted: (_) => _submit(),
                ),
                SizedBox(height: sp.lg),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: sp.sm,
                    runSpacing: sp.sm,
                    children: [
                      OxButton(
                        label: widget.cancelLabel,
                        tone: OxButtonTone.secondary,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      OxButton(label: widget.confirmLabel, onPressed: _submit),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

abstract final class OxSheet {
  static final _backdrops = Expando<_OxSheetBackdrop>();

  static _OxSheetBackdrop _backdropFor(NavigatorState navigator) =>
      _backdrops[navigator] ??= _OxSheetBackdrop();

  /// 当前导航器中面板对底层页面的景深进度，范围为 0 到 1。
  static ValueListenable<double> backdropOf(BuildContext context) =>
      _backdropFor(Navigator.of(context));

  /// [bodyHandlesScroll] 固定面板标题，并把剩余高度交给带滚动区的正文。
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required Widget child,
    BuildContext? trigger,
    bool bodyHandlesScroll = false,
  }) {
    return _show<T>(
      context,
      title: title,
      trigger: trigger,
      bodyHandlesScroll: bodyHandlesScroll,
      bodyBuilder: (header) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (bodyHandlesScroll) Flexible(child: child) else child,
        ],
      ),
    );
  }

  /// 将面板标题及关闭按钮交给自带滚动区的正文排版。
  static Future<T?> showWithHeader<T>(
    BuildContext context, {
    required String title,
    required Widget Function(Widget header) bodyBuilder,
    BuildContext? trigger,
  }) {
    return _show<T>(
      context,
      title: title,
      bodyHandlesScroll: true,
      bodyBuilder: bodyBuilder,
      trigger: trigger,
    );
  }

  static Future<T?> _show<T>(
    BuildContext context, {
    required String title,
    required bool bodyHandlesScroll,
    required Widget Function(Widget header) bodyBuilder,
    BuildContext? trigger,
  }) {
    final control = trigger?.findRenderObject();
    final triggerBounds =
        control is RenderBox && control.attached && control.hasSize
        ? control.localToGlobal(Offset.zero) & control.size
        : null;
    final navigator = Navigator.of(context);
    FocusManager.instance.primaryFocus?.unfocus();
    return navigator.push<T>(
      _OxSpringSheetRoute<T>(
        title: title,
        triggerBounds: triggerBounds,
        tokens: OxThemeScope.of(context),
        motion: OxMotionScope.of(context),
        backdrop: _backdropFor(navigator),
        hostSafeBottom: MediaQuery.viewPaddingOf(context).bottom,
        closingKeyboard: View.of(context).viewInsets.bottom > 0,
        bodyHandlesScroll: bodyHandlesScroll,
        bodyBuilder: bodyBuilder,
      ),
    );
  }
}

/// 系统返回键和 Escape 进入面板的上一级；关闭按钮、遮罩及下拉仍请求关闭面板。
class OxSheetBackStep extends StatefulWidget {
  const OxSheetBackStep({
    super.key,
    required this.onBack,
    required this.child,
    this.onClosed,
  });

  final VoidCallback onBack;
  final VoidCallback? onClosed;
  final Widget child;

  @override
  State<OxSheetBackStep> createState() => _OxSheetBackStepState();
}

class _OxSheetBackStepState extends State<OxSheetBackStep>
    implements PopEntry<Object?> {
  _OxSpringSheetRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final next = route is _OxSpringSheetRoute<Object?> ? route : null;
    if (identical(next, _route)) return;
    _route?.unregisterPopEntry(this);
    _route = next;
    _route?.registerPopEntry(this);
  }

  @override
  ValueListenable<bool> get canPopNotifier => _route!._dismissing;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      widget.onClosed?.call();
    } else if (_route?._dismissing.value == false) {
      widget.onBack();
    }
  }

  @override
  void onPopInvoked(bool didPop) => onPopInvokedWithResult(didPop, null);

  @override
  void dispose() {
    _route?.unregisterPopEntry(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _OxSheetBackdrop extends ValueNotifier<double> {
  _OxSheetBackdrop() : super(0);

  final _openSheets = <Object, double>{};
  bool _postFramePending = false;

  void update(Object sheet, double progress) {
    _openSheets[sheet] = progress;
    _publish();
  }

  void remove(Object sheet) {
    _openSheets.remove(sheet);
    _publish();
  }

  void _publish() {
    final next = _openSheets.values.fold(0.0, math.max);
    if (value == next) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      value = next;
    } else if (!_postFramePending) {
      _postFramePending = true;
      binding.addPostFrameCallback((_) {
        _postFramePending = false;
        _publish();
      });
    }
  }
}

class _OxSpringSheetRoute<T> extends PopupRoute<T> {
  _OxSpringSheetRoute({
    required this.title,
    required this.triggerBounds,
    required this.tokens,
    required this.motion,
    required this.backdrop,
    required this.hostSafeBottom,
    required bool closingKeyboard,
    required this.bodyHandlesScroll,
    required this.bodyBuilder,
  }) : _closingKeyboard = closingKeyboard,
       _opened = triggerBounds == null ? null : (Stopwatch()..start());

  final String title;
  final Rect? triggerBounds;
  final Stopwatch? _opened;
  bool _repeatedTriggerTap = false;
  final OxThemeTokens tokens;
  final OxMotionConfig motion;
  final _OxSheetBackdrop backdrop;
  final double hostSafeBottom;
  bool _closingKeyboard;
  final bool bodyHandlesScroll;
  final Widget Function(Widget header) bodyBuilder;

  static const double _maxLift = 16;
  static const double _minDragProgress = 0.001;
  static const double _dismissVelocity = 650;
  static const double _minFlingDistance = 16;

  late final AnimationController _lift;
  double? _dragTravel;
  double? _popVelocity;
  final _dismissing = ValueNotifier(false);

  bool get _canInteract => isCurrent && !_dismissing.value;
  double get _progress => animation!.value;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get barrierDismissible => true;

  @override
  bool get semanticsDismissible => false;

  @override
  Duration get transitionDuration =>
      motion.scale(OxMotionSpec.springReferenceDuration);

  @override
  Duration get reverseTransitionDuration =>
      motion.scale(OxMotionSpec.exitDuration);

  @override
  void install() {
    super.install();
    _lift = AnimationController.unbounded(vsync: navigator!);
    if (_closingKeyboard) FocusManager.instance.addListener(_checkEditor);
    if (motion.physicsEnabled) {
      animation!.addListener(_syncBackdrop);
    }
  }

  @override
  void dispose() {
    if (motion.physicsEnabled) {
      animation!.removeListener(_syncBackdrop);
      backdrop.remove(this);
    }
    _acceptKeyboard();
    _dismissing.dispose();
    _lift.dispose();
    super.dispose();
  }

  // 面板从屏幕底部进场，忽略上一页正在收起的键盘。
  // 若新编辑框直接接手输入，系统可能始终不发高度为零的帧。
  void _checkEditor() {
    final field = FocusManager.instance.primaryFocus?.context;
    if (field == null ||
        field.findAncestorStateOfType<EditableTextState>() == null ||
        ModalRoute.of(field) != this) {
      return;
    }
    _acceptKeyboard();
    changedExternalState();
  }

  void _acceptKeyboard() {
    if (!_closingKeyboard) return;
    _closingKeyboard = false;
    FocusManager.instance.removeListener(_checkEditor);
  }

  void _syncBackdrop() => backdrop.update(this, _progress);

  @override
  Simulation? createSimulation({required bool forward}) {
    if (!forward) {
      _dragTravel = null;
      _settleLift();
    }
    if (!motion.physicsEnabled) return null;
    final spring = forward
        ? OxMotionSpec.sheetSpring
        : OxMotionSpec.sheetExitSpring;
    return _springTo(
      target: forward ? 1.0 : 0.0,
      velocity: forward ? 0 : _popVelocity ?? controller!.velocity,
      spring: spring,
    );
  }

  ScrollSpringSimulation _springTo({
    required double target,
    required double velocity,
    required SpringDescription spring,
  }) {
    return ScrollSpringSimulation(
      motion.scaleSpring(spring),
      _progress,
      target,
      velocity,
      tolerance: const Tolerance(distance: 0.001, velocity: 0.025),
    );
  }

  void beginDrag(double height) {
    if (!_canInteract) return;
    controller!.stop();
    _lift.stop();
    final lift = _lift.value.clamp(0.0, _maxLift * 0.99);
    _dragTravel = lift > 0
        ? -lift / (1 - lift / _maxLift)
        : (1 - _progress) * height;
  }

  void updateDrag(double delta, double height) {
    final travel = _dragTravel;
    if (!_canInteract || travel == null) return;
    final next = (travel + delta).clamp(-420.0, height);
    _dragTravel = next;
    controller!.value = (1 - next / height).clamp(_minDragProgress, 1.0);
    final upward = math.max(0.0, -next);
    _lift.value = motion.physicsEnabled
        ? _maxLift * upward / (_maxLift + upward)
        : 0;
  }

  Future<void> endDrag(double velocity, double height) async {
    final travel = _dragTravel;
    _dragTravel = null;
    if (!_canInteract || travel == null) return;

    final progressVelocity = (-velocity / height).clamp(-8.0, 8.0);
    if (travel >= height / 3 ||
        (travel > _minFlingDistance && velocity >= _dismissVelocity)) {
      if (await _requestDismiss(velocity: progressVelocity)) {
        OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
        return;
      }
    }
    if (_canInteract) _settle(progressVelocity, velocity);
  }

  void cancelDrag() {
    if (_dragTravel == null) return;
    _dragTravel = null;
    if (_canInteract) _settle(0, 0);
  }

  void _settle(double progressVelocity, double liftVelocity) {
    if (!motion.physicsEnabled) {
      controller!.value = 1;
      return;
    }
    if (_progress < 1) {
      controller!.animateWith(
        _springTo(
          target: 1,
          velocity: progressVelocity,
          spring: OxMotionSpec.sheetSpring,
        ),
      );
    }
    final resistance = 1 - _lift.value / _maxLift;
    _settleLift(velocity: -liftVelocity * resistance * resistance);
  }

  void _settleLift({double velocity = 0}) {
    if (_lift.value == 0) return;
    _lift.animateWith(
      ScrollSpringSimulation(
        motion.scaleSpring(OxMotionSpec.sheetSpring),
        _lift.value,
        0,
        velocity,
        tolerance: const Tolerance(distance: 0.1, velocity: 2),
      ),
    );
  }

  Future<bool> _requestDismiss({double? velocity}) async {
    if (!_canInteract) return false;
    _dismissing.value = true;
    _popVelocity = velocity;
    try {
      await navigator!.maybePop<T>();
      return !isActive;
    } finally {
      if (navigator != null) _dismissing.value = false;
      _popVelocity = null;
    }
  }

  @override
  Widget buildModalBarrier() {
    final c = tokens.colors;
    final scrimAlpha = (tokens.glass.overlayScrimOpacity * 0.72).clamp(
      0.32,
      0.72,
    );
    return AnimatedBuilder(
      animation: animation!,
      builder: (context, _) {
        final barrier = ModalBarrier(
          color: c.surfaceOverlay.withValues(alpha: _progress * scrimAlpha),
          dismissible: true,
          barrierSemanticsDismissible: semanticsDismissible,
          onDismiss: () {
            if (!_repeatedTriggerTap) _requestDismiss();
          },
        );
        final trigger = triggerBounds;
        if (trigger == null) return barrier;
        return Listener(
          onPointerDown: (event) {
            _repeatedTriggerTap = _opened!.elapsed < kDoubleTapTimeout &&
                trigger.contains(event.position);
          },
          child: barrier,
        );
      },
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset == 0) _acceptKeyboard();
    final keyboardHeight = _closingKeyboard ? 0.0 : inset;
    final safeInsets = MediaQuery.viewPaddingOf(context);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final safeBottom = math.max(safeInsets.bottom, hostSafeBottom);
    final restingBottom = tokens.spacing.lg + 8 + math.max(20.0, safeBottom);
    return _wrapModalScope(
      t: tokens,
      motion: motion,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            safeInsets.left,
            safeInsets.top,
            safeInsets.right,
            keyboardHeight,
          ),
          child: ClipRect(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(640.0, constraints.maxWidth),
                      maxHeight: math.min(
                        viewportHeight * 0.84,
                        constraints.maxHeight,
                      ),
                    ),
                    child: _OxSheetPanel(
                      route: this,
                      bottomPadding: math.max(
                        tokens.spacing.md,
                        restingBottom - keyboardHeight,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OxSheetPanel extends StatefulWidget {
  const _OxSheetPanel({required this.route, required this.bottomPadding});

  final _OxSpringSheetRoute<dynamic> route;
  final double bottomPadding;

  @override
  State<_OxSheetPanel> createState() => _OxSheetPanelState();
}

class _OxSheetPanelState extends State<_OxSheetPanel> {
  final _surfaceKey = GlobalKey();
  late final _content = _buildContent();

  Widget _body({required EdgeInsets padding, required Widget child}) {
    if (widget.route.bodyHandlesScroll) {
      return Padding(padding: padding, child: child);
    }
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: padding,
      child: child,
    );
  }

  double get _height {
    final box = _surfaceKey.currentContext?.findRenderObject() as RenderBox?;
    return box != null && box.hasSize ? math.max(1.0, box.size.height) : 1.0;
  }

  Widget _dragRegion(Widget child) {
    final route = widget.route;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onVerticalDragStart: (_) => route.beginDrag(_height),
      onVerticalDragUpdate: (details) =>
          route.updateDrag(details.primaryDelta ?? 0, _height),
      onVerticalDragEnd: (details) =>
          route.endDrag(details.primaryVelocity ?? 0, _height),
      onVerticalDragCancel: route.cancelDrag,
      child: child,
    );
  }

  Widget _buildContent() {
    final route = widget.route;
    final t = route.tokens;
    final c = t.colors;
    final sp = t.spacing;
    final titleBar = Column(
      children: [
        _dragRegion(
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
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                route.title,
                style: t.typography.sectionTitle,
                maxLines: route.bodyHandlesScroll ? 2 : null,
                overflow: route.bodyHandlesScroll
                    ? TextOverflow.ellipsis
                    : TextOverflow.visible,
              ),
            ),
            OxIconButton(
              icon: Icons.close_rounded,
              semanticLabel: '关闭面板',
              color: c.inkMuted,
              iconSize: t.components.iconMd,
              onPressed: route._requestDismiss,
            ),
          ],
        ),
      ],
    );
    return route.bodyBuilder(
      Padding(
        padding: EdgeInsets.only(bottom: sp.md),
        child: route.bodyHandlesScroll ? titleBar : _dragRegion(titleBar),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final t = route.tokens;
    final sp = t.spacing;
    final radius = BorderRadius.vertical(
      top: Radius.circular((t.radius.lg + 10).clamp(14.0, 32.0)),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([route.animation!, route._lift]),
      builder: (context, child) {
        return FractionalTranslation(
          translation: Offset(0, 1 - route._progress),
          child: Transform.translate(
            offset: Offset(
              0,
              -route._lift.value.clamp(0.0, _OxSpringSheetRoute._maxLift),
            ),
            child: child,
          ),
        );
      },
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        namesRoute: true,
        label: route.title,
        child: _dragRegion(
          SizedBox(
            key: _surfaceKey,
            width: double.infinity,
            child: _wrapModalGlass(
              t: t,
              borderRadius: radius,
              child: _body(
                padding: EdgeInsets.fromLTRB(
                  sp.pageHorizontal,
                  12,
                  sp.pageHorizontal,
                  widget.bottomPadding,
                ),
                child: MediaQuery.removeViewInsets(
                  context: context,
                  removeBottom: true,
                  child: _content,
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
  static bool get usesDesktopPlacement =>
      !kIsWeb &&
      const {
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }.contains(defaultTargetPlatform);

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
        margin: usesDesktopPlacement
            ? null
            : EdgeInsets.fromLTRB(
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
