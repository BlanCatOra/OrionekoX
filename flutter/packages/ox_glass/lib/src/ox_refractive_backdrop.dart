import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';

/// 在圆角玻璃边缘折射实时背景，子控件保持原有像素位置。
class OxRefractiveBackdrop extends StatefulWidget {
  const OxRefractiveBackdrop({
    super.key,
    required this.radius,
    required this.blurSigma,
    required this.child,
  }) : assert(radius >= 0),
       assert(blurSigma >= 0);

  /// 圆角半径，以逻辑像素计。
  final double radius;

  /// 背景高斯模糊的标准差。
  final double blurSigma;
  final Widget child;

  @override
  State<OxRefractiveBackdrop> createState() => _OxRefractiveBackdropState();
}

class _OxRefractiveBackdropState extends State<OxRefractiveBackdrop> {
  static ui.FragmentProgram? _loaded;
  static Future<ui.FragmentProgram?>? _loading;
  ui.FragmentProgram? _program;
  bool _requested = false;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _effect;
  static const _transparent = ui.ColorFilter.mode(
    Color(0x00000000),
    BlendMode.src,
  );
  static const _rimWidth = 11.0;
  late ui.FlutterView _view;
  late ui.ImageFilter _blur;
  late ImageFilterConfig _config;
  (Rect, double, double, Size)? _geometry;

  static Future<ui.FragmentProgram?> _load() async {
    try {
      return _loaded = await ui.FragmentProgram.fromAsset(
        'packages/ox_glass/shaders/rounded_refraction.frag',
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _program = _loaded;
    _configure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OxGlassScope.of(context) != OxBackdropMode.refractive ||
        _requested ||
        _program != null ||
        !ui.ImageFilter.isShaderFilterSupported) {
      return;
    }
    _requested = true;
    (_loading ??= _load()).then((program) {
      if (!mounted || program == null) return;
      setState(() {
        _program = program;
        _configure();
      });
    });
  }

  @override
  void didUpdateWidget(OxRefractiveBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.blurSigma != oldWidget.blurSigma ||
        widget.radius != oldWidget.radius) {
      _configure();
    }
  }

  void _configure() {
    _geometry = null;
    _blur = ui.ImageFilter.blur(
      sigmaX: widget.blurSigma,
      sigmaY: widget.blurSigma,
    );
    _config = _LocationFilter(_resolve);
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  // 背景采样使用绘制位置，布局坐标在此换算为物理像素。
  ui.ImageFilter _resolve() {
    final box = context.findRenderObject() as RenderBox;
    final transform = box.getTransformTo(null);
    final origin = MatrixUtils.transformPoint(transform, Offset.zero);
    final x = MatrixUtils.transformPoint(transform, Offset(box.size.width, 0));
    final y = MatrixUtils.transformPoint(transform, Offset(0, box.size.height));
    if (box.size.isEmpty ||
        !origin.isFinite ||
        !x.isFinite ||
        !y.isFinite ||
        (x.dy - origin.dy).abs() > 0.01 ||
        (y.dx - origin.dx).abs() > 0.01 ||
        x.dx <= origin.dx ||
        y.dy <= origin.dy) {
      return _transparent;
    }
    final dpr = _view.devicePixelRatio;
    final bounds = Rect.fromLTRB(
      origin.dx * dpr,
      origin.dy * dpr,
      x.dx * dpr,
      y.dy * dpr,
    );
    final scale = bounds.width / box.size.width;
    if ((scale - bounds.height / box.size.height).abs() > 0.01) {
      return _transparent;
    }
    final radius = widget.radius * scale;
    final key = (bounds, radius, scale, _view.physicalSize);
    if (_geometry == key) return _effect!;
    final shader = _program!.fragmentShader()
      ..setFloat(2, bounds.left)
      ..setFloat(3, bounds.top)
      ..setFloat(4, bounds.width)
      ..setFloat(5, bounds.height)
      ..setFloat(6, radius)
      ..setFloat(7, _rimWidth * scale)
      ..setFloat(8, _view.physicalSize.width)
      ..setFloat(9, _view.physicalSize.height)
      ..setFloat(10, 6 * widget.blurSigma * scale + 4);
    _shader?.dispose();
    _shader = shader;
    _geometry = key;
    return _effect = ui.ImageFilter.shader(
      shader,
      filterQuality: ui.FilterQuality.low,
    );
  }

  @override
  Widget build(BuildContext context) {
    _view = View.of(context);
    final corners = BorderRadius.circular(widget.radius);
    final mode = OxGlassScope.of(context);
    if (mode == OxBackdropMode.opaque) return widget.child;
    if (mode == OxBackdropMode.blur || _program == null || widget.radius <= 0) {
      return ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(filter: _blur, child: widget.child),
      );
    }
    return ClipRRect(
      borderRadius: corners,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: _blur,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned.fill(
            child: ClipPath(
              clipper: _RimClipper(widget.radius, _rimWidth),
              child: BackdropFilter(
                filterConfig: _config,
                child: const SizedBox.expand(),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _RimClipper extends CustomClipper<Path> {
  const _RimClipper(this.radius, this.width);
  final double radius;
  final double width;
  @override
  Path getClip(Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).scaleRadii();
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(shape);
    final inside = shape.deflate(width);
    if (!inside.isEmpty) path.addRRect(inside);
    return path;
  }

  @override
  bool shouldReclip(_RimClipper old) =>
      radius != old.radius || width != old.width;
}

class _LocationFilter implements ImageFilterConfig {
  const _LocationFilter(this.forPaint);
  final ui.ImageFilter Function() forPaint;
  @override
  ui.ImageFilter resolve(ImageFilterContext context) => forPaint();
  @override
  ui.ImageFilter? get filter => null;
  @override
  String get debugShortDescription => 'rounded refraction';
}
