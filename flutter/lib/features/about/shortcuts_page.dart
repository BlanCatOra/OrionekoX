import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 键盘快捷键。
///
/// 只列代码里真实处理的按键：终端画布的物理按键与终端控制器的
/// 快捷键盘。全局快捷键（如 ⌘K 搜索、⌘N 新建会话）当前没有绑定，
/// 因此不列出——列出来就是承诺一个按了没反应的功能。
class ShortcutsPage extends StatelessWidget {
  const ShortcutsPage({super.key});

  /// 终端画布直接处理的物理按键。
  static const List<(String, String, IconData)> _terminalKeys =
      <(String, String, IconData)>[
    ('Enter / Num', '提交当前行', Icons.keyboard_return_rounded),
    ('Backspace', '删除前一个字符', Icons.backspace_outlined),
    ('Tab', '补全或插入制表符', Icons.keyboard_tab_rounded),
    ('Esc', '发送转义序列', Icons.exit_to_app_rounded),
    ('↑ ↓ ← →', '方向键与历史浏览', Icons.open_with_rounded),
  ];

  /// 终端快捷键盘上的按键。
  static const List<String> _shortcutPad = <String>[
    'Esc',
    'Tab',
    'Ctrl',
    'Alt',
    'Ctrl+C',
    '粘贴',
    '←',
    '↓',
    '↑',
    '→',
    'Home',
    'End',
    'PgUp',
    'PgDn',
  ];

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 13.0,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: c.contentPrimary.withValues(
        alpha: t.brightness == Brightness.dark ? 0.86 : 0.82,
      ),
    );

    return OxPageScaffold(
      title: '键盘快捷键',
      subtitle: '终端按键与外接键盘支持',
      children: [
        Text('终端画布物理按键', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _terminalKeys.length; i++)
                OxListTile(
                  leading: Icon(
                    _terminalKeys[i].$3,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                  title: _terminalKeys[i].$2,
                  showDivider: i < _terminalKeys.length - 1,
                  trailing: _KeycapBadge(label: _terminalKeys[i].$1),
                ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        Text('终端快捷键盘', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '以下为终端页底部浮空按键示意，可在终端设置调整顺序。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children:
                    _shortcutPad.map((k) => _KeycapBadge(label: k)).toList(),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 19,
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('全局快捷键', style: t.typography.cardTitle),
                    SizedBox(height: sp.xxs),
                    Text(
                      '当前版本没有绑定全局快捷键。搜索、新建会话等操作请用界面按钮。',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _KeycapBadge extends StatelessWidget {
  const _KeycapBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final OxThemeTokens t = OxThemeScope.of(context);
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 148),
      child: OxMaterialBevelFrame(
        backgroundColor: isDark
            ? c.surfaceMuted.withValues(alpha: 0.92)
            : Color.lerp(c.surfaceElevated, c.canvas, 0.36)!,
        borderRadius: 8,
        isDark: isDark,
        bottomRimColor: c.borderStrong.withValues(alpha: isDark ? 0.56 : 0.42),
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4.0),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.typography.mono.copyWith(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: c.contentPrimary,
          ),
        ),
      ),
    );
  }
}
