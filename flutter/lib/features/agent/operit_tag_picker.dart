import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<OxPromptModule?> pickOperitTag(
  BuildContext context,
  OxAppProviders providers,
  String owner,
) async {
  final route = ModalRoute.of(context);
  final selected = providers.currentAgentId;
  bool stale = false;
  void checkOwner() {
    if (providers.currentAgentId != selected ||
        providers.activeAgentById(owner) == null) {
      stale = true;
    }
  }

  providers.addListener(checkOwner);
  try {
    final doc = await OxWorkspaceDocuments.open(extensions: ['json']);
    if (doc == null || !context.mounted || stale || route?.isCurrent == false) {
      return null;
    }
    final source = doc.utf8Bom ? '\uFEFF${doc.content}' : doc.content;
    final tags = source.length > 64 * 1024
        ? await compute(OxOperitRoleImporter.parsePromptTags, source)
        : OxOperitRoleImporter.parsePromptTags(source);
    if (!context.mounted || stale || route?.isCurrent == false) return null;
    var query = '';
    final tag = await OxSheet.show<OxPromptModule>(
      context,
      title: '选择 Operit 标签',
      bodyHandlesScroll: true,
      child: StatefulBuilder(
        builder: (sheet, update) => ListenableBuilder(
          listenable: providers,
          builder: (context, _) {
            final ownerModules = providers
                .activeAgentById(owner)
                ?.promptModules;
            final installed = {
              for (final m in ownerModules ?? const <OxPromptModule>[]) m.id,
            };
            final shown = query.isEmpty
                ? tags
                : tags
                      .where(
                        (m) =>
                            m.title.toLowerCase().contains(query) ||
                            m.category.toLowerCase().contains(query),
                      )
                      .toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tags.length > 1)
                  OxTextField(
                    hint: '查找名称或类别',
                    onChanged: (v) =>
                        update(() => query = v.trim().toLowerCase()),
                  ),
                if (shown.isEmpty) const Text('没有匹配的标签'),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (ctx, i) {
                      final m = shown[i], present = installed.contains(m.id);
                      return OxListTile(
                        title: m.title,
                        subtitle: present ? '已添加 · ${m.category}' : m.category,
                        showChevron: !present,
                        onTap: present || stale || ownerModules == null
                            ? null
                            : () => Navigator.pop(sheet, m),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    return stale ? null : tag;
  } finally {
    providers.removeListener(checkOwner);
  }
}
