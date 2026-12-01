import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/home_apps/ox_companion_art.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxCompanionPortrait extends StatefulWidget {
  const OxCompanionPortrait({
    super.key,
    required this.content,
    this.imageBytes,
    this.rasterSide = 1024,
    this.fileRevision = 0,
    this.missingLabel = '选择形象',
    this.onMissing,
    this.onAvailabilityChanged,
    this.onContactChanged,
    this.onTap,
    this.onHold,
    this.onDragEnd,
  }) : assert(rasterSide >= 1 && rasterSide <= 1024);

  final String content;
  final Uint8List? imageBytes;
  final int rasterSide;
  final int fileRevision;
  final String missingLabel;
  final VoidCallback? onMissing;
  final ValueChanged<bool>? onAvailabilityChanged;
  final ValueChanged<bool>? onContactChanged;
  final ValueChanged<Offset>? onTap, onHold;
  final void Function(Offset from, Offset to)? onDragEnd;

  @override
  State<OxCompanionPortrait> createState() => _OxCompanionPortraitState();
}

class _OxCompanionPortraitState extends State<OxCompanionPortrait> {
  _Artwork? _art;
  Offset? _dragFrom;
  int? _contactPointer;
  bool _loading = false, _missing = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _requestArtwork();
  }

  @override
  void didUpdateWidget(OxCompanionPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.content != oldWidget.content ||
        widget.imageBytes != oldWidget.imageBytes ||
        widget.fileRevision != oldWidget.fileRevision ||
        widget.rasterSide != oldWidget.rasterSide) {
      _requestArtwork();
    }
  }

  void _requestArtwork() {
    ++_revision;
    _art?.image.dispose();
    _art = null;
    _dragFrom = null;
    _missing = widget.imageBytes == null && widget.content.trim().isEmpty;
    if (_isSvg && !_missing) {
      _art = _Artwork.cachedSvg(widget.content, widget.rasterSide);
    }
    if (_missing || _art != null) {
      final revision = _revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _revision) {
          widget.onAvailabilityChanged?.call(_art != null);
        }
      });
    } else if (!_loading) {
      unawaited(_loadLatest());
    }
  }

  void _endContact(PointerEvent event) {
    if (_contactPointer != event.pointer) return;
    _contactPointer = null;
    widget.onContactChanged?.call(false);
  }

  bool get _isSvg =>
      widget.imageBytes == null && !widget.content.startsWith('image:');

  Future<void> _loadLatest() async {
    _loading = true;
    while (mounted && !_missing && _art == null) {
      final revision = _revision;
      _Artwork? result;
      try {
        result = await _Artwork.load(
          widget.content,
          widget.imageBytes,
          widget.rasterSide,
        );
      } catch (_) {
        // 损坏、缺失或不受支持的形象可从设置重新选择。
      }
      if (!mounted || revision != _revision) {
        result?.image.dispose();
        continue;
      }
      if (result != null && _isSvg) {
        result.cacheSvg(widget.content, widget.rasterSide);
      }
      setState(() {
        _art = result;
        _missing = result == null;
      });
      widget.onAvailabilityChanged?.call(result != null);
      break;
    }
    _loading = false;
  }

  @override
  void dispose() {
    _art?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final art = _art;
    if (art == null) {
      if (!_missing) {
        return const Center(
          child: Icon(Icons.hourglass_empty, size: 20, semanticLabel: '正在读取形象'),
        );
      }
      if (widget.onMissing == null) return const Icon(Icons.image_outlined);
      return OxButton(
        label: widget.missingLabel,
        icon: Icons.image_outlined,
        tone: OxButtonTone.secondary,
        onPressed: widget.onMissing,
      );
    }
    return AspectRatio(
      aspectRatio: art.size.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          final fitted = applyBoxFit(BoxFit.contain, art.size, viewport);
          final rect = Alignment.center.inscribe(
            fitted.destination,
            Offset.zero & viewport,
          );
          final painter = _ArtworkPainter(art, rect);
          final image = CustomPaint(size: viewport, painter: painter);
          if (widget.onTap == null &&
              widget.onHold == null &&
              widget.onDragEnd == null) {
            return image;
          }
          Offset relative(Offset position) => Offset(
            ((position.dx - rect.left) / rect.width).clamp(0, 1),
            ((position.dy - rect.top) / rect.height).clamp(0, 1),
          );
          final activate = widget.onTap == null
              ? null
              : () => widget.onTap!(art.visiblePoint);
          return Semantics(
            label: '陪伴形象',
            image: true,
            button: true,
            onTap: activate,
            onLongPress: widget.onHold == null
                ? null
                : () => widget.onHold!(art.visiblePoint),
            child: OxKeyboardAction(
              onActivate: activate,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                opaque: false,
                hitTestBehavior: HitTestBehavior.deferToChild,
                child: GestureDetector(
                  key: ValueKey(_revision),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.deferToChild,
                  dragStartBehavior: DragStartBehavior.down,
                  onTapUp: widget.onTap == null
                      ? null
                      : (d) {
                          if (painter.hitTest(d.localPosition)) {
                            widget.onTap!(relative(d.localPosition));
                          }
                        },
                  onLongPressStart: widget.onHold == null
                      ? null
                      : (d) {
                          widget.onHold!(relative(d.localPosition));
                        },
                  onPanStart: widget.onDragEnd == null
                      ? null
                      : (d) {
                          _dragFrom = relative(d.localPosition);
                        },
                  onPanCancel: () => _dragFrom = null,
                  onPanEnd: widget.onDragEnd == null
                      ? null
                      : (d) {
                          final from = _dragFrom;
                          _dragFrom = null;
                          if (from != null) {
                            widget.onDragEnd!(from, relative(d.localPosition));
                          }
                        },
                  child: Listener(
                    onPointerDown: (event) {
                      if (_contactPointer != null ||
                          widget.onContactChanged == null) {
                        return;
                      }
                      _contactPointer = event.pointer;
                      widget.onContactChanged!(true);
                    },
                    onPointerUp: _endContact,
                    onPointerCancel: (event) {
                      _dragFrom = null;
                      _endContact(event);
                    },
                    child: image,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Artwork {
  _Artwork(this.image, this.size, this.mask, this.visiblePoint);

  final ui.Image image;
  final Size size;
  final Uint8List mask;
  final Offset visiblePoint;

  // 页面、设置与桌面卡片共用近期 SVG，照片每次按当前文件读取。
  static final _recent = <(String, int), _Artwork>{};
  static int _cachedPixels = 0;
  int get _pixels => image.width * image.height;
  _Artwork _clone() => _Artwork(image.clone(), size, mask, visiblePoint);

  static _Artwork? cachedSvg(String svg, int side) {
    final key = (svg, side);
    final cached = _recent.remove(key);
    if (cached == null) return null;
    _recent[key] = cached;
    return cached._clone();
  }

  void cacheSvg(String svg, int side) {
    final key = (svg, side);
    if (_recent.containsKey(key)) return;
    while (_recent.length >= 12 || _cachedPixels + _pixels > 2 * 1024 * 1024) {
      final oldest = _recent.remove(_recent.keys.first)!;
      _cachedPixels -= oldest._pixels;
      oldest.image.dispose();
    }
    _cachedPixels += _pixels;
    _recent[key] = _clone();
  }

  static Future<_Artwork> load(
    String content,
    Uint8List? bytes,
    int side,
  ) async {
    final (
      ui.Image image,
      Size size,
    ) = bytes != null || content.startsWith('image:')
        ? await _rasterImage(
            bytes ?? await _readFile(content.substring(6)),
            side,
          )
        : await _rasterSvg(content, side);
    try {
      final pixels = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final count = image.width * image.height;
      final mask = Uint8List((count + 7) ~/ 8);
      var first = -1;
      for (var i = 0; i < count; ++i) {
        if (pixels.getUint8(i * 4 + 3) != 0) {
          mask[i >> 3] |= 1 << (i & 7);
          if (first == -1) first = i;
        }
      }
      if (first == -1) throw const FormatException('形象中没有可见图形。');
      final center = (image.height ~/ 2) * image.width + image.width ~/ 2;
      final index = (mask[center >> 3] & (1 << (center & 7))) != 0
          ? center
          : first;
      return _Artwork(
        image,
        size,
        mask,
        Offset(
          (index % image.width + .5) / image.width,
          (index ~/ image.width + .5) / image.height,
        ),
      );
    } catch (_) {
      image.dispose();
      rethrow;
    }
  }

  static Future<Uint8List> _readFile(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException('所选形象已不可读取。');
    }
    final file = await File(path).open();
    try {
      final length = await file.length();
      if (length <= 0 || length > OxWallpaperPhoto.maxBytes) {
        throw const FormatException('形象图片应在 16 MiB 以内。');
      }
      final bytes = await file.read(length);
      if (bytes.length != length) throw const FormatException('形象图片不完整。');
      return bytes;
    } finally {
      await file.close();
    }
  }

  static Future<(ui.Image, Size)> _rasterImage(
    Uint8List bytes,
    int side,
  ) async {
    if (bytes.isEmpty || bytes.length > OxWallpaperPhoto.maxBytes) {
      throw const FormatException('形象图片应在 16 MiB 以内。');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width, height = descriptor.height;
      if (width <= 0 ||
          height <= 0 ||
          width > OxWallpaperPhoto.maxSide ||
          height > OxWallpaperPhoto.maxSide ||
          width * height > OxWallpaperPhoto.maxPixels) {
        throw const FormatException('形象图片尺寸过大。');
      }
      final scale = math.min(1.0, side / math.max(width, height));
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      return (
        (await codec.getNextFrame()).image,
        Size(width.toDouble(), height.toDouble()),
      );
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<(ui.Image, Size)> _rasterSvg(String svg, int side) async {
    final root = OxCompanionArt.parseSvg(svg);
    final info = await vg.loadPicture(
      SvgStringLoader(root.toXmlString()),
      null,
    );
    try {
      final size = info.size;
      if (!size.isFinite || size.isEmpty) {
        throw const FormatException('形象尺寸无效。');
      }
      final scale = side / math.max(size.width, size.height);
      final width = math.max(1, (size.width * scale).round());
      final height = math.max(1, (size.height * scale).round());
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..scale(width / size.width, height / size.height)
        ..drawPicture(info.picture);
      final picture = recorder.endRecording();
      try {
        return (await picture.toImage(width, height), size);
      } finally {
        picture.dispose();
      }
    } finally {
      info.picture.dispose();
    }
  }
}

class _ArtworkPainter extends CustomPainter {
  const _ArtworkPainter(this.art, this.rect);

  final _Artwork art;
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    final source = Rect.fromLTWH(
      0,
      0,
      art.image.width.toDouble(),
      art.image.height.toDouble(),
    );
    canvas.drawImageRect(art.image, source, rect, Paint());
  }

  @override
  bool hitTest(Offset position) {
    if (!rect.contains(position)) return false;
    final x = ((position.dx - rect.left) * art.image.width / rect.width)
        .floor()
        .clamp(0, art.image.width - 1);
    final y = ((position.dy - rect.top) * art.image.height / rect.height)
        .floor()
        .clamp(0, art.image.height - 1);
    final i = y * art.image.width + x;
    return (art.mask[i >> 3] & (1 << (i & 7))) != 0;
  }

  @override
  bool shouldRepaint(_ArtworkPainter oldDelegate) =>
      oldDelegate.art != art || oldDelegate.rect != rect;
}
