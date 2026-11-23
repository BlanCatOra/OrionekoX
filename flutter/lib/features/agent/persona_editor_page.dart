import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_builtin_tools.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 人设与资料（插件化系统提示词工坊 + OX.md 应用操控协议）。
///
/// 每个提示词片段均可独立开关、编辑、增删，系统自动拼接为当前 Agent 的系统提示词；
/// 同步提供实时生成的 OX.md 能力与协议文档（原桌面入口已迁移至此）。
class PersonaEditorPage extends StatefulWidget {
  const PersonaEditorPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  late List<OxPromptModule> _fallbackModules;

  @override
  void initState() {
    super.initState();
    _fallbackModules = List<OxPromptModule>.of(OxPromptModule.defaultModules());
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  List<OxPromptModule> get _modules =>
      widget.providers?.promptModules ?? _fallbackModules;

  String get _composedPrompt {
    final p = widget.providers;
    if (p != null) {
      return p.composeModularSystemPrompt(p.currentAgent);
    }
    return _fallbackModules
        .where((m) => m.enabled && m.content.trim().isNotEmpty)
        .map((m) => '## ${m.title}\n${m.content.trim()}')
        .join('\n\n');
  }

  void _upsertModule(OxPromptModule module) {
    final p = widget.providers;
    if (p != null) {
      p.upsertPromptModule(module);
      return;
    }
    final idx = _fallbackModules.indexWhere((m) => m.id == module.id);
    if (idx >= 0) {
      _fallbackModules[idx] = module;
    } else {
      _fallbackModules.add(module);
    }
    setState(() {});
  }

  void _removeModule(String id) {
    final p = widget.providers;
    if (p != null) {
      p.removePromptModule(id);
      return;
    }
    _fallbackModules.removeWhere((m) => m.id == id && !m.builtIn);
    setState(() {});
  }

  Future<void> _openModuleEditor({OxPromptModule? existing}) async {
    const categories = <String>['人设', '工具', '记忆', '应用', '自定义'];
    var category = existing?.category ?? '自定义';
    await OxSheet.show<void>(
      context,
      title: existing == null ? '新增提示词模块' : '编辑模块 · ${existing.title}',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.content ?? ''),
        ],
        builder: (ctx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OxTextField(
                        label: '模块名称',
                        hint: '例如：代码评审规范、写作风格资料',
                        controller: titleCtrl,
                      ),
                      SizedBox(height: sp.sm),
                      Text('模块分类', style: t.typography.label),
                      SizedBox(height: sp.xs),
                      OxChoiceChipGroup<String>(
                        scrollable: false,
                        compact: true,
                        items: categories
                            .map((cat) => OxSegmentItem(value: cat, label: cat))
                            .toList(),
                        selectedValue: categories.contains(category)
                            ? category
                            : '自定义',
                        onChanged: (cat) => setSheetState(() => category = cat),
                      ),
                      SizedBox(height: sp.sm),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: const <String>[
                          '{{assistant_name}}',
                          '{{current_date}}',
                          '{{workspace_root}}',
                          '{{user_locale}}',
                        ]
                            .map(
                              (token) => OxButton(
                                label: '+ $token',
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: () {
                                  final cur = contentCtrl.text;
                                  contentCtrl.text =
                                      cur.isEmpty ? token : '$cur $token';
                                  setSheetState(() {});
                                },
                              ),
                            )
                            .toList(),
                      ),
                      SizedBox(height: sp.xs),
                      OxTextField(
                        label: '提示词内容',
                        hint: '编写注入给 Agent 的人设、规则或参考资料…',
                        controller: contentCtrl,
                        maxLines: 5,
                      ),
                      SizedBox(height: sp.md),
                      Row(
                        children: [
                          if (existing != null && !existing.builtIn) ...[
                            OxButton(
                              label: '删除',
                              tone: OxButtonTone.danger,
                              size: OxButtonSize.compact,
                              onPressed: () {
                                _removeModule(existing.id);
                                Navigator.of(ctx).pop();
                              },
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: OxButton(
                              label: '保存模块',
                              expanded: true,
                              onPressed: () {
                                final title = titleCtrl.text.trim();
                                final content = contentCtrl.text.trim();
                                if (title.isEmpty || content.isEmpty) {
                                  OxToast.show(ctx, '请填写模块名称与内容');
                                  return;
                                }
                                _upsertModule(
                                  OxPromptModule(
                                    id: existing?.id ??
                                        'mod_custom_${DateTime.now().millisecondsSinceEpoch}',
                                    title: title,
                                    category: category,
                                    content: content,
                                    enabled: existing?.enabled ?? true,
                                    builtIn: existing?.builtIn ?? false,
                                  ),
                                );
                                Navigator.of(ctx).pop();
                                OxToast.show(
                                  context,
                                  '已保存「$title」',
                                  tone: OxToastTone.success,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openOxMdSheet() async {
    final t = OxThemeScope.of(context);
    final p = widget.providers;
    p?.ensureBuiltinTools();
    final oxMd = p != null
        ? OxBuiltinTools.buildOxMdContext(
            registry: p.toolRegistry,
            memoryCount: p.memoryStore.allRecords.length,
            deskAppCount: p.homeAppsStore.apps.length,
          )
        : '# OX.md\n\n本机桌面工具、记忆系统（L0–L3）与 Agent 操控协议清单。';
    await OxSheet.show<void>(
      context,
      title: 'OX.md（Agent 应用操控协议）',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.colors.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: t.colors.borderDefault),
                ),
                child: SelectableText(
                  oxMd,
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(11.8, max: 16.0),
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '复制 OX.md',
                icon: Icons.copy_rounded,
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: oxMd)));
                  OxToast.show(context, '已复制 OX.md', tone: OxToastTone.success);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPreviewSheet() {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final composed = _composedPrompt;
    OxSheet.show<void>(
      context,
      title: '合成后系统提示词（${composed.length} 字）',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(t.radius.sm),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: SelectableText(
                  composed.isEmpty ? '（尚未启用任何提示词模块）' : composed,
                  style: t.typography.body,
                ),
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '复制合成提示词',
                icon: Icons.copy_rounded,
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: composed)));
                  OxToast.show(context, '已复制系统提示词', tone: OxToastTone.success);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final modules = _modules;
    final enabledCount = modules.where((m) => m.enabled).length;

    return OxPageScaffold(
      title: '人设与资料',
      subtitle: '插件化系统提示词 · 已启用 $enabledCount/${modules.length} 个模块',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxButton(
            label: '预览',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _openPreviewSheet,
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '新增',
            icon: Icons.add_rounded,
            size: OxButtonSize.compact,
            onPressed: () => _openModuleEditor(),
          ),
        ],
      ),
      children: [
        OxCard(
          onTap: _openOxMdSheet,
          padding: EdgeInsets.all(sp.md),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.brandPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.description_outlined,
                  size: 19,
                  color: c.accentInk,
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('OX.md 实时协议文档', style: t.typography.cardTitle),
                    const SizedBox(height: 2),
                    Text(
                      '查看当前自动生成的桌面工具、记忆系统与 Agent 操控清单',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: c.contentSecondary,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxSectionHeader(
          title: '插件化系统提示词模块',
          trailing: OxBadge(label: '共 ${_composedPrompt.length} 字'),
        ),
        for (var i = 0; i < modules.length; i++) ...[
          OxCard(
            onTap: () => _openModuleEditor(existing: modules[i]),
            padding: EdgeInsets.all(sp.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              modules[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.cardTitle,
                            ),
                          ),
                          SizedBox(width: sp.xs),
                          OxBadge(
                            label: modules[i].category,
                            tone: modules[i].enabled
                                ? OxBadgeTone.accent
                                : OxBadgeTone.neutral,
                          ),
                        ],
                      ),
                    ),
                    OxSwitch(
                      value: modules[i].enabled,
                      semanticLabel: '启用 ${modules[i].title}',
                      onChanged: (v) =>
                          _upsertModule(modules[i].copyWith(enabled: v)),
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Text(
                  modules[i].content,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.bodyMuted,
                ),
              ],
            ),
          ),
          if (i < modules.length - 1) SizedBox(height: sp.sm),
        ],
      ],
    );
  }
}
