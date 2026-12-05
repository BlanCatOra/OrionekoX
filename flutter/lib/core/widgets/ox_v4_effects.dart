import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart' show OxGlassScope;

export 'package:ox_motion/ox_motion.dart' show OxInlineTextMorph;

/// 向下通知当前路由下方是否激活了可见的全局壁纸/纹理层。
///
/// 子页面脚手架（如 `OxPageScaffold`）据此透明透出底层壁纸，确保「全局生效」在每个页面真实可见。
class OxGlobalWallpaperScope extends InheritedWidget {
  const OxGlobalWallpaperScope({
    super.key,
    required this.active,
    this.hasPhoto = false,
    this.signature,
    required super.child,
  });

  final bool active;
  final bool hasPhoto;
  final Object? signature;

  static bool isActive(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<OxGlobalWallpaperScope>()
            ?.active ??
        false;
  }

  static bool showsPhoto(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<OxGlobalWallpaperScope>()
          ?.hasPhoto ??
      false;

  @override
  bool updateShouldNotify(OxGlobalWallpaperScope oldWidget) =>
      active != oldWidget.active ||
      hasPhoto != oldWidget.hasPhoto ||
      signature != oldWidget.signature;
}

/// 全局纸墨纹理、植物细线与自定义壁纸背景层。
///
/// 位于整套外壳与页面底层，使顶栏、抽屉、悬浮输入胶囊及弹层的实时模糊
/// 直接采样真实的纸纹、壁纸与页面滚动内容。
class OxPaperBackdrop extends StatelessWidget {
  const OxPaperBackdrop({
    super.key,
    required this.child,
    this.intensity = 1.0,
    this.preset = 'warmPaper',
    this.customImagePath = '',
    this.blurRadius = 0.0,
    this.dimOpacity = 0.0,
    this.showBotanical = true,
    this.baseColor,
  });

  final Widget child;
  final double intensity;
  final String preset;
  final String customImagePath;
  final double blurRadius;
  final double dimOpacity;
  final bool showBotanical;
  final Color? baseColor;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final isPaper = t.id == 'paper_ink' || t.id == 'paper_ink_dark';
    final effective = intensity.clamp(0.0, 1.0);
    final normalizedPreset = preset.trim().isEmpty ? 'warmPaper' : preset.trim();
    final hasCustomFile = effective > 0.01 &&
        customImagePath.isNotEmpty && File(customImagePath).existsSync();
    final isSolidNone = effective <= 0.01 || (!hasCustomFile &&
        (normalizedPreset == '纯色无背景' || normalizedPreset == '纯色无图'));

    return OxGlobalWallpaperScope(
      active: !isSolidNone,
      hasPhoto: hasCustomFile,
      signature: (
        normalizedPreset,
        hasCustomFile ? customImagePath : '',
        effective,
        blurRadius,
        dimOpacity,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: baseColor ?? t.colors.canvas,
          gradient: isSolidNone || baseColor != null ? null : t.canvasGradient,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasCustomFile)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Opacity(
                      opacity: (0.95 * effective).clamp(0.0, 1.0),
                      child: _buildCustomImageLayer(context),
                    ),
                  ),
                ),
              )
            else if (!isSolidNone &&
                (normalizedPreset == '深色渐变' || normalizedPreset == '深空极光'))
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: (0.78 * effective).clamp(0.0, 0.90),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: t.brightness == Brightness.dark
                              ? <Color>[
                                  const Color(0xFF1A2540),
                                  const Color(0xFF0E1424),
                                  const Color(0xFF090C14),
                                ]
                              : <Color>[
                                  t.colors.brandPrimary.withValues(alpha: 0.16),
                                  t.colors.info.withValues(alpha: 0.10),
                                  t.colors.canvas.withValues(alpha: 0.0),
                                ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (!isSolidNone &&
                (normalizedPreset == '浅灰纹理' || normalizedPreset == '墨韵云雾'))
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: (0.68 * effective).clamp(0.0, 0.85),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            t.colors.contentPrimary.withValues(alpha: 0.10),
                            t.colors.contentPrimary.withValues(alpha: 0.03),
                            t.colors.contentPrimary.withValues(alpha: 0.14),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (!isSolidNone && normalizedPreset == '蓝色棱纹')
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: (0.36 * effective).clamp(0.0, 0.55),
                    child: const OxFlutedTexture(
                      highlight: Color(0x52FFFFFF),
                      shadow: Color(0x3DA4C6E0),
                    ),
                  ),
                ),
              )
            else if (!isSolidNone &&
                (isPaper ||
                    normalizedPreset == '纸张纹理' ||
                    normalizedPreset == '星仪素纸' ||
                    normalizedPreset == 'warmPaper'))
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: false,
                      painter: _PaperGrainPainter(
                        opacity: (0.042 * effective).clamp(0.0, 0.065),
                      ),
                    ),
                  ),
                ),
              ),
            if (!isSolidNone && dimOpacity > 0.005)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Color.fromRGBO(
                      0,
                      0,
                      0,
                      (dimOpacity * 0.72).clamp(0.0, 0.8),
                    ),
                  ),
                ),
              ),
            OxImageTint(
              image: hasCustomFile ? FileImage(File(customImagePath)) : null,
              child: child,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomImageLayer(BuildContext context) {
    final img = Image.file(
      File(customImagePath),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (!OxGlassScope.allowsBlur(context) || blurRadius <= 0.5) {
      return img;
    }
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: blurRadius.clamp(0.0, 40.0),
        sigmaY: blurRadius.clamp(0.0, 40.0),
        tileMode: TileMode.clamp,
      ),
      child: img,
    );
  }
}

class _PaperGrainPainter extends CustomPainter {
  const _PaperGrainPainter({required this.opacity});

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || opacity <= 0) return;
    final darkSpeck = Paint()
      ..color = Color.fromRGBO(108, 86, 62, opacity * 1.15)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    final lightSpeck = Paint()
      ..color = Color.fromRGBO(255, 253, 248, opacity * 1.55)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    final fiberPaint = Paint()
      ..color = Color.fromRGBO(118, 96, 72, opacity * 0.72)
      ..strokeWidth = 0.65
      ..strokeCap = StrokeCap.round;

    const tile = 88.0;
    final cols = (size.width / tile).ceil();
    final rows = (size.height / tile).ceil();
    final darkPts = <Offset>[];
    final lightPts = <Offset>[];

    const pattern = <Offset>[
      Offset(11, 15),
      Offset(33, 8),
      Offset(55, 21),
      Offset(77, 13),
      Offset(22, 41),
      Offset(66, 37),
      Offset(44, 58),
      Offset(81, 63),
      Offset(15, 74),
      Offset(58, 81),
    ];

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final ox = c * tile;
        final oy = r * tile;
        for (var i = 0; i < pattern.length; i++) {
          final p = Offset(ox + pattern[i].dx, oy + pattern[i].dy);
          if (p.dx <= size.width && p.dy <= size.height) {
            if (i.isEven) {
              darkPts.add(p);
            } else {
              lightPts.add(p);
            }
          }
        }
        // 棉麻宣纸短纤维微痕。
        final f1 = Offset(ox + 28, oy + 24);
        if (f1.dx + 4 <= size.width && f1.dy + 2 <= size.height) {
          canvas.drawLine(f1, Offset(f1.dx + 3.4, f1.dy + 1.1), fiberPaint);
        }
        final f2 = Offset(ox + 62, oy + 69);
        if (f2.dx + 3 <= size.width && f2.dy + 3 <= size.height) {
          canvas.drawLine(f2, Offset(f2.dx + 2.6, f2.dy - 1.8), fiberPaint);
        }
      }
    }

    canvas.drawPoints(ui.PointMode.points, darkPts, darkSpeck);
    canvas.drawPoints(ui.PointMode.points, lightPts, lightSpeck);
  }

  @override
  bool shouldRepaint(_PaperGrainPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

/// 连续按压物理回弹反馈（按下 150ms 收敛，松手弹簧回弹；减弱动效直接跳过）。
class OxPressScale extends StatelessWidget {
  const OxPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  Widget build(BuildContext context) {
    return OxSpringPress(
      onTap: onTap,
      pressedScale: pressedScale,
      child: child,
    );
  }
}

/// 用当前主题的棱纹玻璃显示连接与校验中的等待状态。
class OxBlueFlutedGlassBanner extends StatelessWidget {
  const OxBlueFlutedGlassBanner({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final dark = t.brightness == Brightness.dark;
    final glass =
        OxGlassScope.allowsBlur(context) &&
        t.glass.blurSigma > 0 &&
        !MediaQuery.highContrastOf(context);
    final blur = math.min(t.glass.blurSigma, 12.0);
    final radius = t.radius.controlBorderRadius;
    final fill = glass
        ? Color.lerp(
            c.surfaceElevated,
            c.brandPrimary,
            dark ? 0.12 : 0.07,
          )!.withValues(alpha: dark ? 0.84 : 0.76)
        : c.surfaceElevated;
    final body = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: c.borderSubtle,
          width: t.components.borderThin,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: OxSkeletonShimmer(
              enabled: glass,
              period: const Duration(milliseconds: 1850),
              baseColor: fill,
              highlightColor: c.rimHighlight.withValues(
                alpha: dark ? 0.14 : 0.34,
              ),
              child: ColoredBox(
                color: fill,
                child: glass
                    ? OxFlutedTexture(
                        highlight: c.rimHighlight.withValues(
                          alpha: dark ? 0.06 : 0.20,
                        ),
                        shadow: c.brandPrimary.withValues(
                          alpha: dark ? 0.08 : 0.045,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: t.spacing.md,
              vertical: t.spacing.sm,
            ),
            child: Row(
              children: [
                Icon(Icons.hourglass_empty_rounded, size: 16, color: c.accent),
                SizedBox(width: t.spacing.sm),
                Expanded(child: Text(label, style: t.typography.body)),
              ],
            ),
          ),
        ],
      ),
    );

    return Semantics(
      role: ui.SemanticsRole.loadingSpinner,
      child: ClipRRect(
        borderRadius: radius,
        child: glass
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: body,
              )
            : body,
      ),
    );
  }
}

/// 6 位数字验证码胶囊输入控件（参照 otp-verification 交互：自动前进、退格回跳、整串粘贴、出错微震保留输入）。
class OxOtpCapsuleInput extends StatefulWidget {
  const OxOtpCapsuleInput({
    super.key,
    required this.onChanged,
    this.onSubmitted,
    this.initialCode = '',
    this.shakeEpoch = 0,
    this.hasError = false,
    this.enabled = true,
  });

  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String initialCode;
  final int shakeEpoch;
  final bool hasError;
  final bool enabled;

  @override
  State<OxOtpCapsuleInput> createState() => OxOtpCapsuleInputState();
}

class OxOtpCapsuleInputState extends State<OxOtpCapsuleInput>
    with SingleTickerProviderStateMixin {
  static const int _length = 6;
  late final TextEditingController _controller;
  final _focus = FocusNode();
  late final AnimationController _shakeCtrl;

  String _digits(String text) {
    final code = text.replaceAll(RegExp(r'\D'), '');
    return code.length > _length ? code.substring(0, _length) : code;
  }

  TextEditingValue _editValue(String code) => TextEditingValue(
    text: code,
    selection: TextSelection.collapsed(offset: code.length),
  );

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController.fromValue(
      _editValue(_digits(widget.initialCode)),
    );
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
  }

  @override
  void didUpdateWidget(OxOtpCapsuleInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeEpoch != oldWidget.shakeEpoch) {
      triggerShake();
    }
  }

  void triggerShake() {
    final duration = OxMotionScope.of(context)
        .scale(const Duration(milliseconds: 340));
    if (duration == Duration.zero) return;
    _shakeCtrl
      ..duration = duration
      ..forward(from: 0);
  }

  void focusFirstEmpty() {
    _controller.selection = TextSelection.collapsed(offset: currentCode.length);
    _focus.requestFocus();
  }

  void setCode(String raw) {
    _controller.value = _editValue(_digits(raw));
    _focus.requestFocus();
    widget.onChanged(currentCode);
  }

  String get currentCode => _controller.text;

  @override
  void dispose() {
    _shakeCtrl.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final digitStyle = t.typography.mono.copyWith(
      fontSize: t.typography.sp(20, max: 26.4),
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    final measure = TextPainter(
      text: TextSpan(text: '0', style: digitStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final digitWidth = measure.width;
    final slotHeight = math.max(46.0, measure.height + 16);
    measure.dispose();

    return Semantics(
      container: true,
      label: '6 位配对验证码',
      child: AnimatedBuilder(
        animation: _shakeCtrl,
        builder: (context, child) {
          final dx = _shakeCtrl.isAnimating
              ? math.sin(_shakeCtrl.value * math.pi * 4) *
                    (1.0 - _shakeCtrl.value) *
                    6.0
              : 0.0;
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.hasError ? c.statusError : c.borderDefault,
              width: widget.hasError
                  ? t.components.borderFocus
                  : t.components.borderThin,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: c.shadowColor,
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: SizedBox(
            height: slotHeight,
            child: LayoutBuilder(
              builder: (context, bounds) => Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([_controller, _focus]),
                      builder: (context, _) {
                        final input = _controller.value;
                        final selection = input.selection;
                        final active =
                            (selection.isValid
                                    ? selection.extentOffset
                                    : input.text.length)
                                .clamp(0, _length - 1);
                        return Row(
                          textDirection: TextDirection.ltr,
                          children: [
                            for (var i = 0; i < _length; i++)
                              Expanded(
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    border: i < _length - 1
                                        ? Border(
                                            right: BorderSide(color: c.border),
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    i < input.text.length ? input.text[i] : '',
                                    style: digitStyle.copyWith(
                                      color: _focus.hasFocus && i == active
                                          ? c.accent
                                          : c.inkPrimary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  TextField(
                    controller: _controller,
                    focusNode: _focus,
                    enabled: widget.enabled,
                    textDirection: TextDirection.ltr,
                    textAlignVertical: TextAlignVertical.center,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    autocorrect: false,
                    enableSuggestions: false,
                    cursorColor: c.accent,
                    style: digitStyle.copyWith(
                      color: Colors.transparent,
                      letterSpacing: math.max(
                        0.0,
                        bounds.maxWidth / _length - digitWidth,
                      ),
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(_length),
                    ],
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: widget.onChanged,
                    onSubmitted: widget.onSubmitted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻量化流体提示气泡（参照 fluid-tooltip 交互，支持长按与键盘焦点且不挡输入）。
class OxFluidTooltip extends StatelessWidget {
  const OxFluidTooltip({
    super.key,
    required this.message,
    required this.child,
  });

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final base = t.typography.topBarSubtitle;
    return Tooltip(
      message: message,
      preferBelow: false,
      verticalOffset: 18,
      decoration: BoxDecoration(
        color: t.colors.inkPrimary.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      textStyle: base.copyWith(
        color: t.colors.accentOn,
        fontSize: t.typography.sp(12, max: 16.6),
      ),
      waitDuration: const Duration(milliseconds: 360),
      child: child,
    );
  }
}
