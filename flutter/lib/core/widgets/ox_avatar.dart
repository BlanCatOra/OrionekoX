import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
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
    this.size = 32.0,
    this.isAssistant = false,
    this.circular = false,
    this.showActiveRing = false,
    this.onTap,
    this.semanticLabel,
  });

  final String name;
  final String avatarSpec;
  final double size;
  final bool isAssistant;
  final bool circular;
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
    final firstRune = trimmed.runes.first;
    final ch = String.fromCharCode(firstRune);
    return ch.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final spec = avatarSpec.trim();

    final double cornerRadius = circular
        ? size / 2
        : (t.id == 'terminal_mono'
              ? (size * 0.16).clamp(3.0, 8.0)
              : (size * 0.30).clamp(6.0, 16.0));
    final radius = BorderRadius.circular(cornerRadius);

    Widget inner;
    Color? borderColor;

    if (spec.startsWith('image:') && spec.length > 6) {
      final path = spec.substring(6).trim();
      final file = File(path);
      if (path.isNotEmpty && file.existsSync()) {
        inner = Image.file(
          file,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildMonogram(
            t: t,
            bg: resolveSeedColor(name, isAssistant: isAssistant),
          ),
        );
        borderColor = c.borderStrong.withValues(alpha: isDark ? 0.50 : 0.38);
      } else {
        inner = _buildMonogram(
          t: t,
          bg: resolveSeedColor(name, isAssistant: isAssistant),
        );
      }
    } else if (spec.startsWith('emoji:') && spec.length > 6) {
      final emoji = spec.substring(6).trim();
      final tint = isAssistant ? c.surfaceTinted : c.surfaceElevated;
      inner = Container(
        width: size,
        height: size,
        color: tint,
        alignment: Alignment.center,
        child: Text(
          emoji.isEmpty ? '✨' : emoji,
          style: TextStyle(fontSize: (size * 0.52).clamp(12.0, 32.0), height: 1.05),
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
      inner = _buildMonogram(t: t, bg: bg);
      borderColor = bg.withValues(alpha: isDark ? 0.55 : 0.25);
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
        borderRadius: BorderRadius.circular((cornerRadius - 0.8).clamp(0.0, size)),
        child: inner,
      ),
    );

    if (onTap != null) {
      box = OxSpringPress(
        pressedScale: 0.92,
        onTap: onTap,
        child: Semantics(
          button: true,
          label: semanticLabel ?? '更换$name头像',
          child: box,
        ),
      );
    } else if (semanticLabel != null) {
      box = Semantics(label: semanticLabel, child: box);
    }

    return box;
  }

  Widget _buildMonogram({required dynamic t, required Color bg}) {
    final initial = extractInitial(name, isAssistant: isAssistant);
    final isLightBg = bg.computeLuminance() > 0.58;
    final fg = isLightBg ? const Color(0xFF1A1918) : const Color(0xFFFDFCFB);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            bg,
            Color.lerp(bg, const Color(0xFF000000), 0.16)!,
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: (size * 0.44).clamp(11.0, 28.0),
          fontWeight: FontWeight.w700,
          color: fg,
          height: 1.0,
        ),
      ),
    );
  }
}

/// 统一头像选择器面板：支持相册照片、表情符号、首字主题色与恢复默认。
abstract final class OxAvatarPickerSheet {
  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String displayName,
    required String currentSpec,
    bool isAssistant = false,
  }) async {
    String draft = currentSpec;
    return OxSheet.show<String>(
      context,
      title: title,
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final c = t.colors;
          final sp = t.spacing;

          Future<void> pickImage() async {
            final res = await OxFilePickerService().pickFiles(
              allowMultiple: false,
            );
            if (!ctx.mounted) return;
            if (res.outcome == OxPickOutcome.selected && res.files.isNotEmpty) {
              final f = res.files.first;
              if (f.path.trim().isNotEmpty) {
                setSheetState(() => draft = 'image:${f.path.trim()}');
              }
            } else if (res.message != null) {
              OxToast.show(ctx, res.message!);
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
                      avatarSpec: draft,
                      size: 68,
                      isAssistant: isAssistant,
                      showActiveRing: true,
                    ),
                    SizedBox(height: sp.sm),
                    Text(
                      displayName.trim().isEmpty
                          ? (isAssistant ? '智能体' : '我')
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
                    onPressed: pickImage,
                  ),
                  if (draft.isNotEmpty)
                    OxButton(
                      label: '恢复默认首字',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () => setSheetState(() => draft = ''),
                    ),
                ],
              ),
              SizedBox(height: sp.md),
              Text(
                '表情头像',
                style: t.typography.label.copyWith(color: c.contentSecondary),
              ),
              SizedBox(height: sp.xs + 2),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final emoji in oxAvatarEmojiPresets)
                    _AvatarPresetCell(
                      selected: draft == 'emoji:$emoji',
                      semanticLabel: '选择表情 $emoji',
                      onTap: () => setSheetState(() => draft = 'emoji:$emoji'),
                      child: Text(emoji, style: const TextStyle(fontSize: 20)),
                    ),
                ],
              ),
              SizedBox(height: sp.md),
              Text(
                '首字色卡',
                style: t.typography.label.copyWith(color: c.contentSecondary),
              ),
              SizedBox(height: sp.xs + 2),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  for (final color in oxAvatarPalette)
                    _AvatarPresetCell(
                      selected:
                          draft.toLowerCase() ==
                          'color:${OxAvatar.formatHexColor(color)}'.toLowerCase(),
                      semanticLabel: '选择头像色 ${OxAvatar.formatHexColor(color)}',
                      onTap: () => setSheetState(
                        () => draft = 'color:${OxAvatar.formatHexColor(color)}',
                      ),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: sp.lg),
              OxButton(
                label: '使用此头像',
                expanded: true,
                onPressed: () => Navigator.of(ctx).pop(draft),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AvatarPresetCell extends StatelessWidget {
  const _AvatarPresetCell({
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: OxSpringPress(
        pressedScale: 0.90,
        onTap: onTap,
        child: AnimatedContainer(
          duration: OxMotionScope.of(context).microDuration,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: selected ? c.surfaceTinted : c.surfaceElevated,
            borderRadius: t.radius.controlBorderRadius,
            border: Border.all(
              color: selected ? c.brandPrimary : c.borderDefault,
              width: selected ? 1.6 : 0.9,
            ),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}
