import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

/// 从当前显示的图片提取局部界面用色。
class OxImageTint extends StatefulWidget {
  const OxImageTint({super.key, required this.image, required this.child});

  final ImageProvider<Object>? image;
  final Widget child;

  static Color surface(
    BuildContext context,
    Color base, {
    required Color ink,
    double strength = 0.12,
    double opacity = 1,
  }) {
    final tint = context
        .dependOnInheritedWidgetOfExactType<_OxImageTintScope>()
        ?.color;
    if (tint == null || MediaQuery.highContrastOf(context)) return base;
    final candidate = Color.lerp(base, tint, strength)!;
    final translucent = candidate.withValues(alpha: opacity);
    final onDark = OxContrastAudit.alphaComposite(translucent, Colors.black);
    final onLight = OxContrastAudit.alphaComposite(translucent, Colors.white);
    return OxContrastAudit.contrastRatio(ink, onDark) >= 4.5 &&
            OxContrastAudit.contrastRatio(ink, onLight) >= 4.5
        ? candidate
        : base;
  }

  @override
  State<OxImageTint> createState() => _OxImageTintState();
}

class _OxImageTintState extends State<OxImageTint> {
  (ImageProvider<Object>, Brightness)? _source;
  Future<Color?>? _sample;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant OxImageTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolveImage();
  }

  void _resolveImage() {
    final theme = OxThemeScope.of(context);
    final image = widget.image;
    final source = image == null || MediaQuery.highContrastOf(context)
        ? null
        : (image, theme.brightness);
    if (_source == source) return;
    _source = source;
    _sample = source == null ? null : _extract(source.$1, source.$2);
  }

  Future<Color?> _extract(ImageProvider<Object> image, Brightness mode) async {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: image,
        brightness: mode,
      );
      return scheme.primary;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Color?>(
    future: _sample,
    builder: (context, snapshot) => _OxImageTintScope(
      color: snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null,
      child: widget.child,
    ),
  );
}

class _OxImageTintScope extends InheritedWidget {
  const _OxImageTintScope({required this.color, required super.child});

  final Color? color;

  @override
  bool updateShouldNotify(_OxImageTintScope oldWidget) =>
      color != oldWidget.color;
}
