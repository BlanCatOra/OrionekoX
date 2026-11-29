import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MemoryRevisionTargets extends StatelessWidget {
  const MemoryRevisionTargets({
    super.key,
    required this.targets,
    required this.query,
    required this.onQuery,
    required this.onSelect,
  });

  final List<OxMemoryRecord> targets;
  final String query;
  final ValueChanged<String> onQuery;
  final ValueChanged<OxMemoryRecord> onSelect;

  @override
  Widget build(BuildContext context) {
    final needle = query.trim().toLowerCase();
    final matches = targets
        .where(
          (record) =>
              needle.isEmpty ||
              record.content.toLowerCase().contains(needle) ||
              record.id.toLowerCase().contains(needle),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxTextField(
          label: '查找要更新的记忆',
          initialValue: query,
          prefixIcon: Icons.search_rounded,
          showClearButton: true,
          onChanged: onQuery,
        ),
        SizedBox(height: OxThemeScope.of(context).spacing.sm),
        Expanded(
          child: ListView.builder(
            itemCount: matches.isEmpty ? 1 : matches.length,
            itemBuilder: (_, index) {
              if (matches.isEmpty) return const Text('没有匹配的记忆。');
              final row = matches[index];
              return OxListTile(
                title: row.content,
                subtitle:
                    '${row.layer.key} · ${row.effectiveSection.label} · 第 ${row.version} 版',
                showChevron: true,
                onTap: () {
                  if (ModalRoute.isCurrentOf(context) != true) return;
                  FocusScope.of(context).unfocus();
                  onSelect(row);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
