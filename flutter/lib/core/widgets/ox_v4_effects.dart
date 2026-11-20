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
    final isSolidNone =
        normalizedPreset == '纯色无背景' ||
        normalizedPreset == '纯色无图' ||
        effective <= 0.01;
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
          else if (!isSolidNone &&
              (normalizedPreset == '深色渐变' || normalizedPreset == '深空极光'))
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
                    isComplex: true,
                    willChange: false,
                    painter: _PaperGrainPainter(
                      opacity: (0.032 * effective).clamp(0.0, 0.052),
                    ),
                  ),
                ),
              ),
            ),
            if (showBotanical) ...[
              Positioned(
                top: 24,
                left: -12,
                width: 152,
                height: 142,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: false,
                      painter: _TopBotanicalPainter(
                        opacity: (0.088 * effective).clamp(0.0, 0.12),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -14,
                bottom: 52,
                width: 176,
                height: 176,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      willChange: false,
                      painter: _BotanicalSprigPainter(
                        opacity: (0.125 * effective).clamp(0.0, 0.17),
                      ),
                    ),
                  ),
                ),
              ),
            ],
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

class _TopBotanicalPainter extends CustomPainter {
  const _TopBotanicalPainter({this.opacity = 0.08});

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final sx = size.width / 150.0;
    final sy = size.height / 140.0;
    final stemPaint = Paint()
      ..color = Color.fromRGBO(125, 104, 82, opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final twig = Path()
      ..moveTo(14 * sx, 0)
      ..cubicTo(22 * sx, 38 * sy, 48 * sx, 68 * sy, 86 * sx, 94 * sy)
      ..moveTo(42 * sx, 58 * sy)
      ..cubicTo(30 * sx, 76 * sy, 22 * sx, 96 * sy, 24 * sx, 114 * sy);

    final leafA = Path()
      ..moveTo(64 * sx, 78 * sy)
      ..cubicTo(78 * sx, 72 * sy, 92 * sx, 78 * sy, 96 * sx, 87 * sy)
      ..cubicTo(82 * sx, 88 * sy, 70 * sx, 84 * sy, 64 * sx, 78 * sy)
      ..close();

    final leafB = Path()
      ..moveTo(31 * sx, 74 * sy)
      ..cubicTo(16 * sx, 80 * sy, 14 * sx, 92 * sy, 22 * sx, 97 * sy)
      ..cubicTo(28 * sx, 90 * sy, 31 * sx, 82 * sy, 31 * sx, 74 * sy)
      ..close();

    canvas.drawPath(twig, stemPaint);
    canvas.drawPath(leafA, stemPaint);
    canvas.drawPath(leafB, stemPaint);
  }

  @override
  bool shouldRepaint(_TopBotanicalPainter oldDelegate) =>
      oldDelegate.opacity != opacity;
}

class _BotanicalSprigPainter extends CustomPainter {
  const _BotanicalSprigPainter({this.opacity = 0.125});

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
    final veinPaint = Paint()
      ..color = Color.fromRGBO(125, 104, 82, opacity * 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..strokeCap = StrokeCap.round;

    final stem = Path()
      ..moveTo(176 * sx, 138 * sy)
      ..cubicTo(132 * sx, 126 * sy, 94 * sx, 102 * sy, 42 * sx, 146 * sy)
      ..moveTo(118 * sx, 118 * sy)
      ..cubicTo(100 * sx, 94 * sy, 84 * sx, 74 * sy, 56 * sx, 64 * sy);

    final leaf1 = Path()
      ..moveTo(92 * sx, 118 * sy)
      ..cubicTo(86 * sx, 132 * sy, 73 * sx, 135 * sy, 69 * sx, 125 * sy)
      ..cubicTo(78 * sx, 118 * sy, 88 * sx, 116 * sy, 92 * sx, 118 * sy)
      ..close();

    final leaf2 = Path()
      ..moveTo(86 * sx, 84 * sy)
      ..cubicTo(77 * sx, 72 * sy, 82 * sx, 59 * sy, 92 * sx, 61 * sy)
      ..cubicTo(94 * sx, 71 * sy, 90 * sx, 79 * sy, 86 * sx, 84 * sy)
      ..close();

    final leaf3 = Path()
      ..moveTo(64 * sx, 132 * sy)
      ..cubicTo(53 * sx, 142 * sy, 42 * sx, 137 * sy, 43 * sx, 128 * sy)
      ..cubicTo(52 * sx, 125 * sy, 60 * sx, 128 * sy, 64 * sx, 132 * sy)
      ..close();

    final veins = Path()
      ..moveTo(90 * sx, 119 * sy)
      ..lineTo(74 * sx, 126 * sy)
      ..moveTo(86 * sx, 82 * sy)
      ..lineTo(89 * sx, 67 * sy)
      ..moveTo(62 * sx, 131 * sy)
      ..lineTo(48 * sx, 131 * sy);

    canvas.drawPath(stem, paint);
    canvas.drawPath(leaf1, paint);
    canvas.drawPath(leaf2, paint);
    canvas.drawPath(leaf3, paint);
    canvas.drawPath(veins, veinPaint);
    canvas.drawCircle(Offset(54 * sx, 63 * sy), 1.6 * sx, paint);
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
