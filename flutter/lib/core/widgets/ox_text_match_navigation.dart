import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

class OxTextMatchNavigation extends StatelessWidget {
  const OxTextMatchNavigation({
    super.key,
    required this.selected,
    required this.count,
    required this.onSelected,
    this.loading = false,
  });

  final int selected, count;
  final bool loading;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Semantics(
        liveRegion: true,
        label: count > 0 ? '第 ${selected + 1} 处，共 $count 处匹配' : null,
        excludeSemantics: count > 0,
        child: Text(
          loading
              ? '查找中'
              : count == 0
              ? '未找到'
              : '${selected + 1} / $count',
          style: OxThemeScope.of(context).typography.label,
        ),
      ),
      if (count > 1) ...[
        IconButton(
          tooltip: '上一处匹配',
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
          onPressed: selected == 0 ? null : () => onSelected(selected - 1),
        ),
        IconButton(
          tooltip: '下一处匹配',
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: selected + 1 >= count
              ? null
              : () => onSelected(selected + 1),
        ),
      ],
    ],
  );
}
