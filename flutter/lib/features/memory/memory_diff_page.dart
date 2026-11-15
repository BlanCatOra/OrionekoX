import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MemoryDiffPage extends StatelessWidget {
  const MemoryDiffPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '记忆版本对比',
      subtitle: 'm2 · 由会话 #12 修正',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const OxBadge(label: 'v1 · 3 个月前 · 置信 42%', tone: OxBadgeTone.warning),
              SizedBox(height: sp.sm),
              Text(
                '- OxGlassSurface(tier: 2)',
                style: t.typography.mono.copyWith(color: t.colors.danger),
              ),
              SizedBox(height: sp.md),
              const OxBadge(label: 'v2 · 当前 · 置信 98%', tone: OxBadgeTone.success),
              SizedBox(height: sp.sm),
              Text(
                '+ OxGlassSurface(tier: OxGlassBlurTier.live)',
                style: t.typography.mono.copyWith(color: t.colors.success),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
