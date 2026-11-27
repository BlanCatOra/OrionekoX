import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

// 常驻记忆、召回摘要与本轮输入由请求组装器提供；这里编辑用户撰写的文本。
const _authored = [
  'system',
  'persona',
  'world',
  'tools',
  'examples',
  'style',
  'guard',
  'post_world',
];

Future<OxPromptProfile?> showOxProfileBlocks(
  BuildContext context,
  OxPromptProfile profile,
) => OxSheet.show<OxPromptProfile>(
  context,
  title: profile.name,
  child: _ProfileBlocks(profile: profile),
);

class _ProfileBlocks extends StatefulWidget {
  const _ProfileBlocks({required this.profile});
  final OxPromptProfile profile;
  @override
  State<_ProfileBlocks> createState() => _ProfileBlocksState();
}

class _ProfileBlocksState extends State<_ProfileBlocks> {
  late final original = {
    for (final block in widget.profile.blocks) block.key: block,
  };
  final edits = <String, OxProfileBlock>{};
  late String selected = _authored.firstWhere(
    original.containsKey,
    orElse: () => 'system',
  );
  late final text = TextEditingController(
    text: original[selected]?.content ?? '',
  );

  OxProfileBlock? get block => edits[selected] ?? original[selected];

  void _select(String key) {
    if (selected == key) return;
    setState(() {
      selected = key;
      text.text = block?.content ?? '';
    });
  }

  void _edit({String? content, bool? enabled}) {
    final saved = original[selected], current = block;
    final nextText = content ?? current?.content ?? '';
    final active = enabled ?? current?.enabled ?? true;
    setState(() {
      if ((saved == null && nextText.isEmpty) ||
          (nextText == saved?.content && active == saved?.enabled)) {
        edits.remove(selected);
        return;
      }
      edits[selected] = OxProfileBlock(
        key: selected,
        content: nextText,
        enabled: active,
        budget: saved?.budget ?? 0,
        role: saved?.role ?? 'auto',
        position: saved?.position ?? '',
      );
    });
  }

  void _apply() {
    final profile = widget.profile;
    final blocks = {...original, ...edits};
    Navigator.pop(
      context,
      OxPromptProfile.fromJson({
        ...profile.toJson(),
        'version': profile.version + 1,
        'blocks': [for (final b in blocks.values) b.toJson()],
      }),
    );
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OxChoiceChipGroup<String>(
          compact: true,
          scrollable: false,
          selectedValue: selected,
          items: [
            for (final key in _authored)
              OxSegmentItem(value: key, label: oxProfileBlockNames[key]!),
          ],
          onChanged: _select,
        ),
        SizedBox(height: t.spacing.md),
        OxTextField(
          controller: text,
          label: '提示词正文',
          minLines: 3,
          maxLines: 7,
          onChanged: (value) => _edit(content: value),
        ),
        if (block != null)
          OxListTile(
            title: '启用此块',
            showChevron: false,
            trailing: OxSwitch(
              value: block!.enabled,
              semanticLabel: '启用此块',
              onChanged: (value) => _edit(enabled: value),
            ),
          ),
        SizedBox(height: t.spacing.sm),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: t.spacing.sm,
          children: [
            OxButton(
              label: '取消',
              tone: OxButtonTone.ghost,
              onPressed: () => Navigator.pop(context),
            ),
            OxButton(label: '应用到草稿', onPressed: edits.isEmpty ? null : _apply),
          ],
        ),
      ],
    );
  }
}
