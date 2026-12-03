import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef SessionDeletionChoice = ({
  String id,
  String title,
  String agent,
  bool outsideFilter,
});

Future<Set<String>?> reviewSessionDeletion(
  BuildContext context,
  List<SessionDeletionChoice> choices,
) {
  final selected = choices.map((item) => item.id).toSet();
  return OxSheet.showWithHeader<Set<String>>(
    context,
    title: '删除对话',
    bodyBuilder: (header) => StatefulBuilder(
      builder: (context, update) {
        final t = OxThemeScope.of(context);
        final hidden = choices
            .where((item) => item.outsideFilter && selected.contains(item.id))
            .length;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  SliverToBoxAdapter(child: header),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: t.spacing.sm),
                      child: Text(
                        '已选 ${selected.length} 个对话${hidden == 0 ? '' : '，其中 $hidden 个在筛选结果外'}。消息也会删除。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: choices.length,
                    itemBuilder: (_, i) {
                      final item = choices[i];
                      final checked = selected.contains(item.id);
                      return OxListTile(
                        key: ValueKey(item.id),
                        title: item.title,
                        wrapTitle: true,
                        subtitle: [
                          if (item.outsideFilter) '筛选结果外',
                          item.agent,
                        ].join(' · '),
                        subtitleColor: item.outsideFilter ? t.colors.contentPrimary : null,
                        selected: checked,
                        toggled: checked,
                        trailing: Icon(
                          checked
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          color: checked ? t.colors.accent : t.colors.inkMuted,
                        ),
                        onTap: () => update(() {
                          if (!selected.remove(item.id)) selected.add(item.id);
                        }),
                        horizontalPadding: t.spacing.sm,
                        showDivider: i + 1 < choices.length,
                      );
                    },
                  ),
                ],
              ),
            ),
            SizedBox(height: t.spacing.sm),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: t.spacing.sm,
                runSpacing: t.spacing.xs,
                children: [
                  OxButton(
                    label: '取消',
                    tone: OxButtonTone.secondary,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  OxButton(
                    label: '删除',
                    tone: OxButtonTone.danger,
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(Set.of(selected)),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
