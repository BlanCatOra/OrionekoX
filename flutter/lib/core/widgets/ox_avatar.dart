import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/widgets/ox_avatar_crop.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 精选低饱和编辑感头像色板（适配浅纸与深曜石主题）。
const List<Color> oxAvatarPalette = <Color>[
  Color(0xFF9E3B24), // 朱砂赭石
  Color(0xFF2F6F6D), // 青黛松绿
  Color(0xFF3E5C8A), // 靛蓝远山
  Color(0xFF8C6239), // 琥珀胡桃
  Color(0xFF6B4E71), // 紫檀雾岚
  Color(0xFF4A6B4E), // 苔藓森绿
  Color(0xFF7B4B52), // 绛红梅影
  Color(0xFF475569), // 岩灰曜石
];

/// 精选克制头像 Emoji 列表。
const List<String> oxAvatarEmojiPresets = <String>[
  '🐱',
  '🦊',
  '🦉',
  '🐙',
  '🦋',
  '🌿',
  '🌙',
  '✨',
  '🔮',
  '📚',
  '🧭',
  '⚡',
  '🎨',
  '☕',
  '🪐',
  '🐾',
];

/// 统一用户 / 智能体头像控件。
///
/// 支持四种规格字符串：
/// - `''`：按名称自动派生稳定的编辑感配色 + 首字徽记
/// - `'emoji:<字符>'`：浅着色底 + 清晰表情符号
/// - `'color:#RRGGBB'`：自定义强调色底 + 首字徽记
/// - `'image:<本地路径>'`：本地图片裁切渲染（文件缺失时优雅降级为首字徽记）
class OxAvatar extends StatelessWidget {
  const OxAvatar({
    super.key,
    required this.name,
    this.avatarSpec = '',
    this.previewBytes,
    this.size = 32.0,
    this.isAssistant = false,
    this.circular = false,
    this.roundness,
    this.showActiveRing = false,
    this.onTap,
    this.semanticLabel,
  });

  final String name;
  final String avatarSpec;
  final Uint8List? previewBytes;
  final double size;
  final bool isAssistant;
  final bool circular;
  final double? roundness;
  final bool showActiveRing;
  final VoidCallback? onTap;
  final String? semanticLabel;

  static Color resolveSeedColor(String seed, {bool isAssistant = false}) {
    final trimmed = seed.trim();
    if (trimmed.isEmpty) {
      return isAssistant ? oxAvatarPalette[0] : oxAvatarPalette[2];
    }
    var hash = 0;
    for (final unit in trimmed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return oxAvatarPalette[hash % oxAvatarPalette.length];
  }

  static Color? parseHexColor(String hex) {
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return null;
  }

  static String formatHexColor(Color color) {
    final r = (color.r * 255.0).round().clamp(0, 255);
    final g = (color.g * 255.0).round().clamp(0, 255);
    final b = (color.b * 255.0).round().clamp(0, 255);
    return '#'
        '${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}';
  }

  static String extractInitial(String name, {bool isAssistant = false}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return isAssistant ? 'O' : '我';
    return trimmed.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final spec = avatarSpec.trim();

    final double cornerRadius = roundness != null
        ? size * roundness!.clamp(0.0, 1.0) / 2
        : circular
        ? size / 2
        : (t.id == 'terminal_mono'
              ? (size * 0.16).clamp(3.0, 8.0)
              : (size * 0.30).clamp(6.0, 16.0));
    final radius = BorderRadius.circular(cornerRadius);

    Widget inner;
    Color? borderColor;

    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(
      1,
      OxAvatarPhoto.maxOutputSide,
    );
    if (previewBytes != null) {
      inner = Image.memory(
        previewBytes!,
        width: size,
        height: size,
        cacheWidth: pixels,
        fit: BoxFit.cover,
      );
      borderColor = c.borderStrong.withValues(alpha: isDark ? 0.50 : 0.38);
    } else if (spec.startsWith('image:') && spec.length > 6) {
      final path = spec.substring(6).trim();
      final file = File(path);
      if (path.isNotEmpty && file.existsSync()) {
        inner = Image(
          image: ResizeImage(
            FileImage(file),
            width: pixels,
            height: pixels,
            policy: ResizeImagePolicy.fit,
          ),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildMonogram(
            t: t,
            bg: resolveSeedColor(name, isAssistant: isAssistant),
          ).face,
        );
        borderColor = c.borderStrong.withValues(alpha: isDark ? 0.50 : 0.38);
      } else {
        final badge = _buildMonogram(
          t: t,
          bg: resolveSeedColor(name, isAssistant: isAssistant),
        );
        inner = badge.face;
        borderColor = badge.edge;
      }
    } else if (spec.startsWith('emoji:') && spec.length > 6) {
      final emoji = spec.substring(6).trim();
      final tint = isAssistant ? c.surfaceTinted : c.surfaceElevated;
      inner = Container(
        width: size,
        height: size,
        color: tint,
        alignment: Alignment.center,
        child: _badgeGlyph(
          emoji.isEmpty ? '✨' : emoji,
          TextStyle(fontSize: (size * 0.52).clamp(12.0, 32.0), height: 1.05),
        ),
      );
      borderColor = c.borderStrong.withValues(alpha: isDark ? 0.48 : 0.38);
    } else {
      Color bg = resolveSeedColor(name, isAssistant: isAssistant);
      if (spec.startsWith('color:') && spec.length > 6) {
        bg = parseHexColor(spec.substring(6)) ?? bg;
      } else if (isAssistant && name.trim().toLowerCase().startsWith('ox')) {
        bg = c.brandPrimary;
      }
      final badge = _buildMonogram(t: t, bg: bg);
      inner = badge.face;
      borderColor = badge.edge;
    }

    Widget box = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: showActiveRing
              ? c.brandPrimary
              : (borderColor ?? c.borderDefault),
          width: showActiveRing ? 1.8 : 0.9,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          (cornerRadius - 0.8).clamp(0.0, size),
        ),
        child: inner,
      ),
    );

    if (onTap != null) {
      box = Semantics(
        container: true,
        excludeSemantics: true,
        button: true,
        label: semanticLabel ?? '更换$name头像',
        onTap: onTap,
        child: OxSpringPress(pressedScale: 0.92, onTap: onTap, child: box),
      );
    } else if (semanticLabel != null) {
      box = Semantics(label: semanticLabel, child: box);
    }

    return box;
  }

  Widget _badgeGlyph(String value, TextStyle style) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      value,
      style: style,
      maxLines: 1,
      softWrap: false,
      textScaler: TextScaler.noScaling,
    ),
  );

  ({Widget face, Color edge}) _buildMonogram({
    required OxThemeTokens t,
    required Color bg,
  }) {
    final surface = bg.a == 1.0
        ? bg
        : Color.alphaBlend(
            bg,
            Color.alphaBlend(
              t.colors.surface,
              t.colors.canvas.withValues(alpha: 1),
            ),
          );
    final lum = surface.computeLuminance();
    double contrast(Color ink) {
      final other = ink.computeLuminance();
      return other > lum
          ? (other + 0.05) / (lum + 0.05)
          : (lum + 0.05) / (other + 0.05);
    }

    final ink = t.colors.inkPrimary.withValues(alpha: 1);
    final paper = t.colors.canvas.withValues(alpha: 1);
    final inkRatio = contrast(ink), paperRatio = contrast(paper);
    final Color foreground;
    if (inkRatio >= 4.5 || paperRatio >= 4.5) {
      foreground = inkRatio >= paperRatio ? ink : paper;
    } else {
      foreground = (lum + 0.05) / 0.05 >= 1.05 / (lum + 0.05)
          ? Colors.black
          : Colors.white;
    }
    final edge = paperRatio < 1.65
        ? Color.lerp(surface, foreground, 0.32)!
        : bg.withValues(alpha: t.brightness == Brightness.dark ? 0.55 : 0.25);
    return (
      edge: edge,
      face: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: surface),
        alignment: Alignment.center,
        child: _badgeGlyph(
          extractInitial(name, isAssistant: isAssistant),
          TextStyle(
            fontSize: (size * 0.44).clamp(11.0, 28.0),
            fontWeight: FontWeight.w700,
            color: foreground,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

/// 统一头像选择器面板：直接调用系统相册选择器并保持圆形预览。
abstract final class OxAvatarPickerSheet {
  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String displayName,
    required String currentSpec,
    bool isAssistant = false,
    String? statePath,
  }) async {
    final choice = await edit(
      context,
      title: title,
      displayName: displayName,
      current: OxAvatarChoice(currentSpec),
      isAssistant: isAssistant,
    );
    if (choice == null || !context.mounted) return null;
    try {
      return await choice.persist(statePath);
    } on FileSystemException {
      if (context.mounted) OxToast.show(context, '头像未保存，请检查存储空间。');
      return null;
    }
  }

  static Future<OxAvatarChoice?> edit(
    BuildContext context, {
    required String title,
    required String displayName,
    required OxAvatarChoice current,
    bool isAssistant = false,
  }) async {
    if (ModalRoute.of(context)?.isCurrent == false) return null;
    FocusManager.instance.primaryFocus?.unfocus();
    var draft = current;
    bool picking = false;
    return OxSheet.show<OxAvatarChoice>(
      context,
      title: title,
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final sp = t.spacing;

          Future<void> pickImage() async {
            if (picking) return;
            setSheetState(() => picking = true);
            try {
              final choice = await OxAvatarCrop.pick(ctx);
              if (choice != null && ctx.mounted) {
                setSheetState(() => draft = choice);
              }
            } finally {
              if (ctx.mounted) setSheetState(() => picking = false);
            }
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Column(
                  children: <Widget>[
                    OxAvatar(
                      name: displayName,
                      avatarSpec: draft.spec,
                      previewBytes: draft.png,
                      size: 76,
                      circular: true,
                      isAssistant: isAssistant,
                      showActiveRing: true,
                    ),
                    SizedBox(height: sp.sm),
                    Text(
                      displayName.trim().isEmpty
                          ? (isAssistant ? 'Agent' : '我')
                          : displayName.trim(),
                      style: t.typography.cardTitle,
                    ),
                  ],
                ),
              ),
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  OxButton(
                    label: '从相册选择图片',
                    icon: Icons.photo_library_outlined,
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: picking ? null : pickImage,
                  ),
                  if (!draft.isEmpty)
                    OxButton(
                      label: '恢复默认',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: picking
                          ? null
                          : () => setSheetState(
                              () => draft = const OxAvatarChoice(''),
                            ),
                    ),
                ],
              ),
              SizedBox(height: sp.lg),
              OxButton(
                label: '使用此头像',
                expanded: true,
                onPressed: picking ? null : () => Navigator.of(ctx).pop(draft),
              ),
            ],
          );
        },
      ),
    );
  }
}
