import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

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
    this.showBotanical = true,
  });

  final Widget child;
  final double intensity;
  final String preset;
  final String customImagePath;
  final double blurRadius;
  final bool showBotanical;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final isPaper = t.id == 'paper_ink';
    final effective = intensity.clamp(0.0, 1.0);
    final normalizedPreset = preset.trim().isEmpty ? 'warmPaper' : preset.trim();
    final isSolidNone = normalizedPreset == '纯色无背景' || effective <= 0.01;
    final hasCustomFile =
        customImagePath.isNotEmpty && File(customImagePath).existsSync();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.colors.canvas,
        gradient: isSolidNone ? null : t.resolvedCanvasGradient,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCustomFile && effective > 0.01)
            Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: (0.85 * effective).clamp(0.0, 0.92),
                  child: _buildCustomImageLayer(),
                ),
              ),
            )
          else if (!isSolidNone && normalizedPreset == '深空极光')
            Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: (0.55 * effective).clamp(0.0, 0.75),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.55, -0.65),
                        radius: 1.35,
                        colors: <Color>[
                          t.colors.accent.withValues(alpha: 0.16),
                          t.colors.info.withValues(alpha: 0.12),
                          const Color(0x00000000),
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
                  child: const CustomPaint(painter: _FlutedRibsPainter()),
                ),
              ),
            )
          else if (!isSolidNone && isPaper) ...[
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _PaperGrainPainter(
                      opacity: (0.032 * effective).clamp(0.0, 0.052),
                    ),
                  ),
                ),
              ),
            ),
            if (showBotanical)
              Positioned(
                right: -23,
                bottom: 64,
                width: 185,
                height: 185,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _BotanicalSprigPainter(
                        opacity: (0.068 * effective).clamp(0.0, 0.095),
                      ),
                    ),
                  ),
                ),
              ),
          ],
          child,
        ],
      ),
    );
  }

  Widget _buildCustomImageLayer() {
    final img = Image.file(
      File(customImagePath),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (!oxGlassEnabled || blurRadius <= 0.5) {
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
      ..color = Color.fromRGBO(96, 78, 58, opacity)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    final lightSpeck = Paint()
      ..color = Color.fromRGBO(255, 253, 248, opacity * 1.4)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    const tile = 112.0;
    final cols = (size.width / tile).ceil();
    final rows = (size.height / tile).ceil();
    final darkPts = <Offset>[];
    final lightPts = <Offset>[];

    const pattern = <Offset>[
      Offset(12, 18),
      Offset(47, 9),
      Offset(88, 27),
      Offset(29, 54),
      Offset(73, 46),
      Offset(101, 79),
      Offset(17, 91),
      Offset(61, 88),
      Offset(42, 104),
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
      }
    }

    canvas.drawPoints(ui.PointMode.points, darkPts, darkSpeck);
    canvas.drawPoints(ui.PointMode.points, lightPts, lightSpeck);
  }

  @override
  bool shouldRepaint(_PaperGrainPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

class _BotanicalSprigPainter extends CustomPainter {
  const _BotanicalSprigPainter({this.opacity = 0.068});

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final sx = size.width / 170.0;
    final sy = size.height / 170.0;
    final paint = Paint()
      ..color = Color.fromRGBO(125, 104, 82, opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final stem = Path()
      ..moveTo(178 * sx, 138 * sy)
      ..cubicTo(132 * sx, 126 * sy, 94 * sx, 102 * sy, 42 * sx, 146 * sy)
      ..moveTo(118 * sx, 118 * sy)
      ..cubicTo(100 * sx, 94 * sy, 84 * sx, 78 * sy, 56 * sx, 70 * sy);

    final leaf1 = Path()
      ..moveTo(92 * sx, 118 * sy)
      ..cubicTo(86 * sx, 130 * sy, 74 * sx, 132 * sy, 71 * sx, 124 * sy)
      ..cubicTo(79 * sx, 118 * sy, 88 * sx, 116 * sy, 92 * sx, 118 * sy)
      ..close();

    final leaf2 = Path()
      ..moveTo(84 * sx, 86 * sy)
      ..cubicTo(76 * sx, 76 * sy, 80 * sx, 65 * sy, 89 * sx, 66 * sy)
      ..cubicTo(91 * sx, 75 * sy, 88 * sx, 82 * sy, 84 * sx, 86 * sy)
      ..close();

    final leaf3 = Path()
      ..moveTo(64 * sx, 132 * sy)
      ..cubicTo(54 * sx, 140 * sy, 44 * sx, 136 * sy, 45 * sx, 128 * sy)
      ..cubicTo(53 * sx, 126 * sy, 60 * sx, 129 * sy, 64 * sx, 132 * sy)
      ..close();

    canvas.drawPath(stem, paint);
    canvas.drawPath(leaf1, paint);
    canvas.drawPath(leaf2, paint);
    canvas.drawPath(leaf3, paint);
  }

  @override
  bool shouldRepaint(_BotanicalSprigPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

/// 连续按压微回弹反馈（参照 tactile-push-button 交互；减弱动效时即时还原）。
class OxPressScale extends StatefulWidget {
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
  State<OxPressScale> createState() => _OxPressScaleState();
}

class _OxPressScaleState extends State<OxPressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(const Duration(milliseconds: 140));
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = false),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: (_pressed && duration > Duration.zero) ? widget.pressedScale : 1.0,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 内联文字平滑形变切换（参照 inline-text-morph 交互：宽度与基线连续插值，减弱动效直切）。
class OxInlineTextMorph extends StatelessWidget {
  const OxInlineTextMorph({
    super.key,
    required this.text,
    this.style,
  });

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(const Duration(milliseconds: 210));
    if (duration == Duration.zero) {
      return Text(text, style: style, maxLines: 1);
    }
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) {
          final offsetAnim = Tween<Offset>(
            begin: const Offset(0, 0.26),
            end: Offset.zero,
          ).animate(anim);
          final scaleAnim = Tween<double>(begin: 0.93, end: 1.0).animate(anim);
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: offsetAnim,
              child: ScaleTransition(scale: scaleAnim, child: child),
            ),
          );
        },
        child: Text(
          text,
          key: ValueKey<String>(text),
          style: style,
          maxLines: 1,
          overflow: TextOverflow.visible,
        ),
      ),
    );
  }
}

/// 浅蓝竖纹棱镜玻璃加载条（参照 blue-fluted-glass 交互；加载结束立即交接页面）。
class OxBlueFlutedGlassBanner extends StatefulWidget {
  const OxBlueFlutedGlassBanner({
    super.key,
    required this.label,
  });

  final String label;

  @override
  State<OxBlueFlutedGlassBanner> createState() =>
      _OxBlueFlutedGlassBannerState();
}

class _OxBlueFlutedGlassBannerState extends State<OxBlueFlutedGlassBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweepCtrl;

  @override
  void initState() {
    super.initState();
    _sweepCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _sweepCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final t = OxThemeScope.of(context);
    final reduce = !motion.enabled || motion.reduceMotion;
    if (reduce && _sweepCtrl.isAnimating) {
      _sweepCtrl.stop();
    } else if (!reduce && !_sweepCtrl.isAnimating) {
      _sweepCtrl.repeat();
    }

    final box = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          colors: <Color>[Color(0xC7E2ECF5), Color(0xD1CBDFF0)],
        ),
        border: Border.all(color: const Color(0x8C9ABCD6)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Stack(
          children: [
            const Positioned.fill(
              child: CustomPaint(painter: _FlutedRibsPainter()),
            ),
            if (!reduce)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _sweepCtrl,
                  builder: (context, _) {
                    final dx = _sweepCtrl.value * 2.4 - 1.2;
                    return FractionalTranslation(
                      translation: Offset(dx, 0),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(-0.4, -0.2),
                            end: Alignment(0.4, 0.2),
                            colors: <Color>[
                              Color(0x00FFFFFF),
                              Color(0xA6FFFFFF),
                              Color(0x00FFFFFF),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Color(0xFF3B6E9C)),
                      backgroundColor: Color(0x403F709A),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: t.typography.body.copyWith(
                        fontSize: 13.5,
                        color: const Color(0xFF2D4356),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!oxGlassEnabled || t.glass.blurSigma <= 0) {
      return box;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: box,
      ),
    );
  }
}

class _FlutedRibsPainter extends CustomPainter {
  const _FlutedRibsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final highlight = Paint()..color = const Color(0x52FFFFFF);
    final shadow = Paint()..color = const Color(0x3DA4C6E0);
    for (double x = 0; x < size.width; x += 9.0) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3.0, size.height), highlight);
      canvas.drawRect(Rect.fromLTWH(x + 3.0, 0, 3.0, size.height), shadow);
    }
  }

  @override
  bool shouldRepaint(_FlutedRibsPainter oldDelegate) => false;
}

/// 6 位数字验证码胶囊输入控件（参照 otp-verification 交互：自动前进、退格回跳、整串粘贴、出错微震保留输入）。
class OxOtpCapsuleInput extends StatefulWidget {
  const OxOtpCapsuleInput({
    super.key,
    required this.onChanged,
    this.onSubmitted,
    this.shakeEpoch = 0,
    this.hasError = false,
  });

  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final int shakeEpoch;
  final bool hasError;

  @override
  State<OxOtpCapsuleInput> createState() => OxOtpCapsuleInputState();
}

class OxOtpCapsuleInputState extends State<OxOtpCapsuleInput>
    with SingleTickerProviderStateMixin {
  static const int _length = 6;
  late final List<TextEditingController> _ctrls;
  late final List<FocusNode> _nodes;
  late final AnimationController _shakeCtrl;

  @override
  void initState() {
    super.initState();
    _ctrls = List<TextEditingController>.generate(
      _length,
      (_) => TextEditingController(),
    );
    _nodes = List<FocusNode>.generate(
      _length,
      (i) => FocusNode()..addListener(() {
        if (mounted) setState(() {});
      }),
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
    final motion = OxMotionScope.of(context);
    if (!motion.enabled || motion.reduceMotion) return;
    _shakeCtrl.forward(from: 0);
  }

  void focusFirstEmpty() {
    for (var i = 0; i < _length; i++) {
      if (_ctrls[i].text.isEmpty) {
        _nodes[i].requestFocus();
        return;
      }
    }
    _nodes[_length - 1].requestFocus();
  }

  void setCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '').split('');
    for (var i = 0; i < _length; i++) {
      final ch = i < digits.length ? digits[i] : '';
      _ctrls[i].text = ch;
    }
    final focusIdx = digits.length.clamp(0, _length - 1);
    _nodes[focusIdx].requestFocus();
    _emit();
  }

  String get currentCode => _ctrls.map((c) => c.text).join();

  void _emit() {
    widget.onChanged(currentCode);
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    for (final c in _ctrls) {
      c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';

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
            color: isPaper ? const Color(0xDBFFFEFB) : c.surfaceElevated,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.hasError ? c.accent : c.border,
              width: widget.hasError ? 1.4 : 1.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F2A2118),
                blurRadius: 20,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: List<Widget>.generate(_length, (i) {
              final focused = _nodes[i].hasFocus;
              return Expanded(
                child: Semantics(
                  textField: true,
                  label: '第 ${i + 1} 位验证码',
                  child: Container(
                    decoration: BoxDecoration(
                      border: i < _length - 1
                          ? Border(right: BorderSide(color: c.border))
                          : null,
                    ),
                    child: Focus(
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.backspace &&
                            _ctrls[i].text.isEmpty &&
                            i > 0) {
                          _ctrls[i - 1].clear();
                          _nodes[i - 1].requestFocus();
                          _emit();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: _ctrls[i],
                        focusNode: _nodes[i],
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        textInputAction: i == _length - 1
                            ? TextInputAction.done
                            : TextInputAction.next,
                        style: t.typography.mono.copyWith(
                          fontSize: 20,
                          fontWeight:
                              focused ? FontWeight.w700 : FontWeight.w600,
                          color: focused ? c.accent : c.inkPrimary,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 8),
                          counterText: '',
                        ),
                        onChanged: (val) {
                          final clean = val.replaceAll(RegExp(r'\D'), '');
                          if (clean.length > 1) {
                            setCode(clean);
                            return;
                          }
                          if (clean.length == 1 && i < _length - 1) {
                            _nodes[i + 1].requestFocus();
                          }
                          _emit();
                        },
                        onSubmitted: (_) =>
                            widget.onSubmitted?.call(currentCode),
                      ),
                    ),
                  ),
                ),
              );
            }),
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
        fontSize: 12,
      ),
      waitDuration: const Duration(milliseconds: 360),
      child: child,
    );
  }
}
