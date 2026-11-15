import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MemoryTimelinePage extends StatelessWidget {
  const MemoryTimelinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    const events = <Map<String, String>>[
      <String, String>{'time': '今天 19:00', 'event': '新增长期记忆', 'detail': 'material_ui 导入规范（置信 98%）'},
      <String, String>{'time': '昨天 21:15', 'event': '引用 4 次', 'detail': '360dp 窄屏防溢出规则'},
      <String, String>{'time': '上周', 'event': '标记过时', 'detail': '旧版 OxGlassBlurTier 整数参数'},
    ];

    return OxPageScaffold(
      title: '记忆时间线',
      subtitle: '形成、引用与过时轨迹',
      children: [
        ...events.map(
          (e) => Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(e['event']!, style: t.typography.cardTitle)),
                      OxBadge(label: e['time']!, tone: OxBadgeTone.neutral),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  Text(e['detail']!, style: t.typography.bodyMuted),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
