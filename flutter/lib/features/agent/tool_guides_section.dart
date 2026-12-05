import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_guides.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';

/// 随包内置的 6 份工具使用指南板块，在「提示词插件」与「工具与 MCP -> 内置工具」中复用。
class OxToolGuidesSection extends StatelessWidget {
  const OxToolGuidesSection({
    super.key,
    this.includeChatEffect = true,
    this.topPadding,
  });

  final bool includeChatEffect;
  final double? topPadding;

  @override
  Widget build(BuildContext context) {
    final entries = OxToolGuides.titles.entries.toList(growable: false);
    final sp = OxThemeScope.of(context).spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSectionHeader(title: '内置工具指南', topPadding: topPadding ?? sp.lg),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, entry) in entries.indexed)
                OxListTile(
                  title: entry.value,
                  subtitle: () {
                    final doc = OxToolGuides.catalog[entry.key];
                    return doc == null
                        ? null
                        : '${doc.description} · v${doc.version}';
                  }(),
                  leading: const Icon(Icons.menu_book_rounded, size: 19),
                  showChevron: true,
                  showDivider: index + 1 < entries.length,
                  onTap: () => _openGuide(context, entry.key, entry.value),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openGuide(
    BuildContext context,
    String fileName,
    String title,
  ) async {
    final doc = await OxToolGuides.read(
      fileName,
      includeChatEffect: includeChatEffect,
    );
    if (!context.mounted) return;
    if (doc == null) {
      OxToast.show(context, '未找到工具指南', tone: OxToastTone.error);
      return;
    }
    await showOxPromptDocument(
      context,
      title: title,
      text: doc.body,
      empty: '指南正文为空',
      searchLabel: '查找指南内容',
      copyLabel: '复制指南',
      copied: '已复制工具指南',
      notes: [
        '文件：$fileName · v${doc.version}',
        '用途：${doc.description}',
      ],
      showLength: true,
    );
  }
}
