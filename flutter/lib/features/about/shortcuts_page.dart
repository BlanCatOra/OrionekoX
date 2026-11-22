import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

class ShortcutsPage extends StatelessWidget {
  const ShortcutsPage({super.key});

  static const List<(String, String)> _terminalKeys = <(String, String)>[
    ('Enter', '提交当前命令'),
    ('Backspace', '删除前一个字符'),
    ('Tab', '补全或输入制表符'),
    ('Esc', '发送转义序列'),
    ('↑ ↓ ← →', '方向键与历史命令'),
  ];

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
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '终端快捷键',
      children: [
        Text('物理按键', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _terminalKeys.length; i++)
                OxListTile(
                  title: _terminalKeys[i].$2,
                  showDivider: i < _terminalKeys.length - 1,
                  trailing: _KeycapBadge(label: _terminalKeys[i].$1),
                ),
            ],
          ),
        ),
        SizedBox(height: sp.lg),
        Text('底部快捷按键栏', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _shortcutPad.map((k) => _KeycapBadge(label: k)).toList(),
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
    return OxMaterialBevelFrame(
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
          fontSize: t.typography.sp(11.5, max: 15.9),
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: c.contentPrimary,
        ),
      ),
    );
  }
}
