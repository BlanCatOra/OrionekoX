import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 在第一个可见帧后检查桌面合成器，再为当前窗口启用背景材质。
class OxLinuxGlassHost extends StatefulWidget {
  const OxLinuxGlassHost({super.key, required this.mode, required this.child});

  final OxBackdropMode mode;
  final Widget child;

  @override
  State<OxLinuxGlassHost> createState() => _OxLinuxGlassHostState();
}

class _OxLinuxGlassHostState extends State<OxLinuxGlassHost> {
  static final Future<bool> _support = _canCompositeBackdrop();
  bool _requested = false;
  bool _supported = false;

  @override
  void initState() {
    super.initState();
    _checkSupport();
  }

  @override
  void didUpdateWidget(OxLinuxGlassHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkSupport();
  }

  void _checkSupport() {
    if (_requested || !oxGlassEnabled || widget.mode == OxBackdropMode.opaque) {
      return;
    }
    _requested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final supported = await _support;
      if (mounted && supported) setState(() => _supported = true);
    });
  }

  @override
  Widget build(BuildContext context) => OxGlassScope(
    mode: _supported ? widget.mode : OxBackdropMode.opaque,
    child: widget.child,
  );
}

Future<bool> _canCompositeBackdrop() async {
  final env = Platform.environment;
  if (!ui.ImageFilter.isShaderFilterSupported ||
      env['FLUTTER_LINUX_RENDERER'] == 'software' ||
      const {
        '1',
        'true',
        'yes',
        'on',
      }.contains(env['LIBGL_ALWAYS_SOFTWARE']?.toLowerCase()) ||
      const {'llvmpipe', 'softpipe'}.contains(env['GALLIUM_DRIVER'])) {
    return false;
  }
  try {
    return await _checkLayers();
  } catch (_) {
    return false;
  }
}

// 用独立小场景检查后方黑白交界是否变模糊，以及滤镜内、滤镜后的前景能否保留。
Future<bool> _checkLayers() async {
  const width = 48, height = 16;
  final background = ui.PictureRecorder();
  final canvas = ui.Canvas(background);
  final paint = ui.Paint()..color = const ui.Color(0xff000000);
  canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 48, 16), paint);
  paint.color = const ui.Color(0xffffffff);
  canvas.drawRect(const ui.Rect.fromLTWH(24, 0, 24, 16), paint);
  final base = background.endRecording();

  ui.Picture marker(double x, ui.Color color) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
        .drawRect(ui.Rect.fromLTWH(x, 5, 6, 6), paint..color = color);
    return recorder.endRecording();
  }

  final inside = marker(10, const ui.Color(0xff00ff00));
  final after = marker(33, const ui.Color(0xffff0000));
  final builder = ui.SceneBuilder()..addPicture(ui.Offset.zero, base);
  final clip = builder.pushClipRect(
    const ui.Rect.fromLTWH(6, 2, 36, 12),
    clipBehavior: ui.Clip.hardEdge,
  );
  final filter = builder.pushBackdropFilter(
    ui.ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
  );
  builder
    ..addPicture(ui.Offset.zero, inside)
    ..pop()
    ..pop()
    ..addPicture(ui.Offset.zero, after);
  final scene = builder.build();
  ui.Image? image;
  try {
    image = await scene.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return false;
    final row = 8 * width * 4;
    int rgba(int x) => data.getUint32(row + x * 4);
    int red(int x) => data.getUint8(row + x * 4);
    return rgba(2) == 0x000000ff &&
        rgba(45) == 0xffffffff &&
        rgba(13) == 0x00ff00ff &&
        rgba(36) == 0xff0000ff &&
        red(23) > 12 &&
        red(23) < red(24) &&
        red(24) < 243;
  } finally {
    image?.dispose();
    scene.dispose();
    filter.dispose();
    clip.dispose();
    base.dispose();
    inside.dispose();
    after.dispose();
  }
}
