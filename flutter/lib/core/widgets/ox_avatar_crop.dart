import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';

class OxAvatarCrop extends StatefulWidget {
  const OxAvatarCrop({super.key, required this.path});
  final String path;

  static Future<OxAvatarChoice?> pick(BuildContext context) async {
    final picker = OxFilePickerService();
    final picked = await picker.pickImages(avatar: true);
    if (picked.outcome != OxPickOutcome.selected || picked.files.isEmpty) {
      if (context.mounted && picked.message != null) {
        OxToast.show(context, picked.message!);
      }
      return null;
    }
    final path = picked.files.first.path;
    try {
      if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
        return null;
      }
      return await Navigator.of(context).push<OxAvatarChoice>(
        OxSwipeBackRoute(
          edgeWidth: 16,
          builder: (_) => OxAvatarCrop(path: path),
        ),
      );
    } finally {
      await picker.releaseAvatarSource(path);
    }
  }

  @override
  State<OxAvatarCrop> createState() => _OxAvatarCropState();
}

class _OxAvatarCropState extends State<OxAvatarCrop> {
  ui.Image? _image;
  Offset _center = Offset.zero;
  double _zoom = 1;
  double _startZoom = 1;
  Offset _anchor = Offset.zero;
  String? _error;
  bool _saving = false;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final image = await OxAvatarPhoto.read(widget.path);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _image = image;
        _center = Offset(image.width / 2, image.height / 2);
      });
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开这张图片，请返回后重新选择。');
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Size get _size => Size(_image!.width.toDouble(), _image!.height.toDouble());
  Rect get _source => OxAvatarPhoto.cropRect(_size, _center, _zoom);

  void _position(double zoom, Offset center) {
    if (_saving) return;
    setState(() {
      _zoom = zoom.clamp(1.0, 4.0);
      _center = OxAvatarPhoto.cropRect(_size, center, _zoom).center;
      _error = null;
    });
  }

  Future<void> _done() async {
    final image = _image;
    if (image == null || _saving) return;
    setState(() => _saving = true);
    try {
      final png = await OxAvatarPhoto.render(image, _source);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(OxAvatarChoice.photo(png));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '无法生成头像，请重试。';
        });
      }
    }
  }

  Widget _viewport(ui.Image image, double side) {
    final rect = _source;
    final t = OxThemeScope.of(context);
    final moves = <CustomSemanticsAction, VoidCallback>{};
    void move(String label, Offset shift) {
      final target = OxAvatarPhoto.cropRect(
        _size,
        _center + shift * rect.width * .12,
        _zoom,
      ).center;
      if (target != _center) {
        moves[CustomSemanticsAction(label: label)] = () =>
            _position(_zoom, target);
      }
    }

    move('向左取景', const Offset(-1, 0));
    move('向右取景', const Offset(1, 0));
    move('向上取景', const Offset(0, -1));
    move('向下取景', const Offset(0, 1));
    return Semantics(
      label: '头像裁剪区域',
      value:
          '横向 ${(100 * _center.dx / image.width).round()}%，纵向 ${(100 * _center.dy / image.height).round()}%',
      customSemanticsActions: moves,
      child: GestureDetector(
        excludeFromSemantics: true,
        onScaleStart: (d) {
          _startZoom = _zoom;
          _anchor = rect.topLeft + d.localFocalPoint * (rect.width / side);
          setState(() => _moving = true);
        },
        onScaleUpdate: (d) {
          final next = (_startZoom * d.scale).clamp(1.0, 4.0);
          final span = _size.shortestSide / next;
          _position(
            next,
            _anchor - (d.localFocalPoint / side - const Offset(.5, .5)) * span,
          );
        },
        onScaleEnd: (_) => setState(() => _moving = false),
        child: SizedBox.square(
          dimension: side,
          child: CustomPaint(
            painter: _CropPainter(image, rect, _moving, t.colors.accentOn),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final image = _image;
    return Scaffold(
      backgroundColor: t.colors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: t.spacing.pageHorizontal,
              ),
              child: Row(
                children: [
                  const OxTopBarBackAction(),
                  Expanded(
                    child: Text('裁剪头像', style: t.typography.topBarTitle),
                  ),
                  OxButton(
                    label: '完成',
                    size: OxButtonSize.compact,
                    busy: _saving,
                    onPressed: image == null || _saving ? null : _done,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(t.spacing.pageHorizontal),
                child: LayoutBuilder(
                  builder: (context, box) {
                    if (image == null) {
                      return Center(
                        child: _error == null
                            ? const CircularProgressIndicator()
                            : Text(_error!, style: t.typography.body),
                      );
                    }
                    final side = math.min(
                      520.0,
                      math.min(box.maxWidth, box.maxHeight),
                    );
                    return Center(child: _viewport(image, side));
                  },
                ),
              ),
            ),
            if (image != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  t.spacing.pageHorizontal,
                  0,
                  t.spacing.pageHorizontal,
                  t.spacing.md,
                ),
                child: Column(
                  children: [
                    if (_error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: t.typography.body),
                      ),
                    Row(
                      children: [
                        Text('缩放', style: t.typography.label),
                        Expanded(
                          child: Slider(
                            min: 1,
                            max: 4,
                            value: _zoom,
                            label: '${_zoom.toStringAsFixed(1)} 倍',
                            semanticFormatterCallback: (v) =>
                                '${v.toStringAsFixed(1)} 倍',
                            onChanged: _saving
                                ? null
                                : (v) => _position(v, _center),
                          ),
                        ),
                        Text(
                          '${_zoom.toStringAsFixed(1)}×',
                          style: t.typography.mono,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.rect, this.grid, this.line);
  final ui.Image image;
  final Rect rect;
  final bool grid;
  final Color line;
  @override
  void paint(Canvas canvas, Size size) {
    OxAvatarPhoto.paint(canvas, image, rect, size);
    if (!grid) return;
    final guide = Paint()
      ..color = line.withValues(alpha: .65)
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      canvas.drawLine(
        Offset(size.width * f, 0),
        Offset(size.width * f, size.height),
        guide,
      );
      canvas.drawLine(
        Offset(0, size.height * f),
        Offset(size.width, size.height * f),
        guide,
      );
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image ||
      old.rect != rect ||
      old.grid != grid ||
      old.line != line;
}
