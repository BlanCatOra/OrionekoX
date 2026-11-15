import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ThemePresetsPage extends StatelessWidget {
  const ThemePresetsPage({super.key, required this.controller});

  final OxThemeController controller;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '主题预设库',
      subtitle: '当前：${t.id}',
      children: [
        ...OxThemeVariant.values.map((v) {
          final active = controller.value == v;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => controller.select(v),
              child: Row(
                children: [
                  Expanded(
                    child: Text(v.name, style: t.typography.cardTitle),
                  ),
                  OxBadge(
                    label: active ? '使用中' : '应用',
                    tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
