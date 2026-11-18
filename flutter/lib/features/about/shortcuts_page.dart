import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 键盘快捷键。
///
/// 只列代码里真实处理的按键：终端画布的物理按键与终端控制器的
/// 快捷键盘。全局快捷键（如 ⌘K 搜索、⌘N 新建会话）当前没有绑定，
/// 因此不列出——列出来就是承诺一个按了没反应的功能。
class ShortcutsPage extends StatelessWidget {
  const ShortcutsPage({super.key});

  /// 终端画布直接处理的物理按键。
  static const List<(String, String)> _terminalKeys = <(String, String)>[
    ('Enter / 小键盘 Enter', '提交当前行'),
    ('Backspace', '删除前一个字符'),
    ('Tab', '补全或插入制表符'),
    ('Esc', '发送转义序列'),
    ('↑ / ↓ / ← / →', '方向键与历史浏览'),
  ];

  /// 终端快捷键盘上的按键。
  static const List<String> _shortcutPad = <String>[
    'Esc',
    'Tab',
    'Ctrl',
    'Alt',
    '←',
    '↓',
    '↑',
    '→',
    'Ctrl+C',
    '粘贴',
    'Home',
    'End',
    'PgUp',
    'PgDn',
  ];

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '键盘快捷键',
      subtitle: '终端按键与外接键盘支持',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: _terminalKeys
                .map(
                  (e) => OxListTile(
                    title: e.$2,
                    trailing: OxBadge(label: e.$1),
                  ),
                )
                .toList(),
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('终端快捷键盘', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '终端页底部可切换这些按键，顺序可在终端设置里调整。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.xs,
                runSpacing: sp.xs,
                children: _shortcutPad
                    .map((k) => OxBadge(label: k))
                    .toList(),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('全局快捷键', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '当前版本没有绑定全局快捷键。搜索、新建会话等操作请用界面按钮。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
