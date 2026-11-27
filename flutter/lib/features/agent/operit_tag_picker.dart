import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef OxOperitTagSelection = ({OxPromptModule? tag, int savedCount});

Future<OxOperitTagSelection?> pickOperitTags(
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
    final result = await OxSheet.show<OxOperitTagSelection>(
      context,
      title: '选择 Operit 标签',
      bodyHandlesScroll: true,
      child: _TagPicker(
        tags: tags,
        providers: providers,
        owner: owner,
        available: () => !stale,
      ),
    );
    return stale ? null : result;
  } finally {
    providers.removeListener(checkOwner);
  }
}

class _TagPicker extends StatefulWidget {
  const _TagPicker({
    required this.tags,
    required this.providers,
    required this.owner,
    required this.available,
  });
  final List<OxPromptModule> tags;
  final OxAppProviders providers;
  final String owner;
  final bool Function() available;

  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  String _query = '';
  bool _multiple = false, _saving = false;
  final _selected = <String>{};
  final _edits = <String, OxPromptModule>{};

  Future<void> _save(List<OxPromptModule> batch) async {
    if (_saving || batch.isEmpty || !widget.available()) return;
    final route = ModalRoute.of(context);
    setState(() => _saving = true);
    final ok = await widget.providers.addAgentPromptModules(
      widget.owner,
      batch,
      canCommit: () =>
          mounted && route?.isCurrent != false && widget.available(),
    );
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    if (ok) {
      Navigator.pop<OxOperitTagSelection>(context, (
        tag: null,
        savedCount: batch.length,
      ));
      return;
    }
    setState(() => _saving = false);
    OxToast.show(context, '未能导入，请核对当前模块后重试');
  }

  Future<void> _preview(OxPromptModule module) async {
    final edited = await _tagOptions(context, module);
    if (edited == null || !mounted || !widget.available()) return;
    setState(() {
      _edits[module.id] = edited;
      _selected.add(module.id);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.providers,
    builder: (context, _) {
      final modules = widget.providers
          .activeAgentById(widget.owner)
          ?.promptModules;
      final installed = {
        for (final m in modules ?? const <OxPromptModule>[]) m.id,
      };
      final available = widget.available() && modules != null && !_saving;
      final shown = _query.isEmpty
          ? widget.tags
          : widget.tags
                .where(
                  (m) =>
                      m.title.toLowerCase().contains(_query) ||
                      m.category.toLowerCase().contains(_query),
                )
                .toList();
      final batch = [
        for (final tag in widget.tags)
          if (_selected.contains(tag.id) && !installed.contains(tag.id))
            _edits[tag.id] ?? tag,
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.tags.length > 1)
            Row(
              children: [
                Expanded(
                  child: OxTextField(
                    hint: '查找名称或类别',
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
                OxButton(
                  label: _multiple ? '单选' : '多选',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: available
                      ? () => setState(() => _multiple = !_multiple)
                      : null,
                ),
              ],
            ),
          if (!widget.available())
            const Text('Agent 已变更，请重新选择标签')
          else if (shown.isEmpty)
            const Text('没有匹配的标签'),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final m = shown[i], present = installed.contains(m.id);
                final edited = _edits[m.id] ?? m;
                final selected =
                    _multiple && !present && _selected.contains(m.id);
                final parts = [
                  if (present) '已添加',
                  m.category,
                  if (selected && !edited.enabled) '停用',
                  if (selected && edited.tokenBudget > 0)
                    '${edited.tokenBudget} token',
                ];
                return OxListTile(
                  title: m.title,
                  subtitle: parts.join(' · '),
                  selected: selected,
                  showChevron: !_multiple && !present,
                  leading: _multiple && !present
                      ? Icon(
                          selected
                              ? Icons.check_box_outlined
                              : Icons.check_box_outline_blank,
                        )
                      : null,
                  trailing: _multiple && !present
                      ? OxIconButton(
                          icon: Icons.tune,
                          semanticLabel: '预览与设置 ${m.title}',
                          onPressed: available ? () => _preview(edited) : null,
                        )
                      : null,
                  onTap: !available || present
                      ? null
                      : () {
                          if (_multiple) {
                            setState(
                              () => selected
                                  ? _selected.remove(m.id)
                                  : _selected.add(m.id),
                            );
                          } else {
                            Navigator.pop<OxOperitTagSelection>(context, (
                              tag: m,
                              savedCount: 0,
                            ));
                          }
                        },
                );
              },
            ),
          ),
          if (_multiple)
            OxButton(
              label: '导入所选（${batch.length}）',
              onPressed: available && batch.isNotEmpty
                  ? () => _save(batch)
                  : null,
            ),
        ],
      );
    },
  );
}

Future<OxPromptModule?> _tagOptions(
  BuildContext context,
  OxPromptModule module,
) {
  var enabled = module.enabled;
  String? error;
  return OxSheet.show<OxPromptModule>(
    context,
    title: module.title,
    child: OxModalControllers(
      create: () => [
        TextEditingController(
          text: module.tokenBudget > 0 ? module.tokenBudget.toString() : '',
        ),
      ],
      builder: (context, ctrls) => StatefulBuilder(
        builder: (context, update) {
          final t = OxThemeScope.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (module.description.isNotEmpty)
                Text(
                  module.description,
                  style: t.typography.bodyMuted,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .32,
                ),
                child: OxExcerptReader(
                  text: module.content,
                  style: t.typography.body,
                  searchLabel: '查找标签正文',
                ),
              ),
              OxTextField(
                label: '模块正文预算',
                hint: '估算 token 数，留空时使用全文',
                controller: ctrls.first,
                keyboardType: TextInputType.number,
                errorText: error,
              ),
              OxListTile(
                title: '导入后启用',
                showChevron: false,
                trailing: OxSwitch(
                  value: enabled,
                  semanticLabel: '导入后启用',
                  onChanged: (value) => update(() => enabled = value),
                ),
              ),
              OxButton(
                label: '选用此标签',
                onPressed: () {
                  final input = ctrls.first.text.trim();
                  final budget = input.isEmpty ? 0 : int.tryParse(input);
                  if (budget == null || budget < 0) {
                    update(() => error = '请输入非负整数预算');
                    return;
                  }
                  Navigator.pop(
                    context,
                    module.copyWith(enabled: enabled, tokenBudget: budget),
                  );
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}
