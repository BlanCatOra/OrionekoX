import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MemorySourcePage extends StatelessWidget {
  const MemorySourcePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '记忆来源追溯',
      subtitle: 'm1 → 示例会话 · 项目资料',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const OxBadge(label: '原话摘录', tone: OxBadgeTone.accent),
              SizedBox(height: sp.sm),
              Text(
                '“不要用 package:material_ui/material_ui.dart，Flutter 3.50 已废弃。”',
                style: t.typography.body,
              ),
              SizedBox(height: sp.sm),
              Text('来源文件：项目资料.md · 2026-11-14 17:26',
                  style: t.typography.topBarSubtitle),
            ],
          ),
        ),
      ],
    );
  }
}
