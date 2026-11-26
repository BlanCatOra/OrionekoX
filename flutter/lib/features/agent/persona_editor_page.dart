import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 编辑全局与 Agent 专用提示词模块，预览发送时的系统提示词。
class PersonaEditorPage extends StatefulWidget {
  const PersonaEditorPage({super.key, this.providers, this.agentId});

  final OxAppProviders? providers;
  final String? agentId;

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  late List<OxPromptModule> _fallbackModules;
  final _pendingModuleSwitches = <(String?, String)>{};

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

  OxAgentSummary? get _targetAgent {
    final p = widget.providers;
    final id = widget.agentId;
    return id == null
        ? p?.currentAgent
        : p?.agents.where((a) => a.id == id).firstOrNull;
  }

  String get _composedPrompt {
    final p = widget.providers;
    final agent = _targetAgent;
    if (p != null && agent != null) {
      return p.composeModularSystemPrompt(agent);
    }
    return _fallbackModules
        .where((m) => m.enabled && m.content.trim().isNotEmpty)
        .map((m) => '## ${m.title}\n${m.content.trim()}')
        .join('\n\n');
  }

  Future<bool> _writeModule(
    OxPromptModule module, {
    String? agentId,
    bool remove = false,
  }) async {
    final p = widget.providers;
    if (p != null) {
      return agentId == null
          ? p.savePromptModule(module, remove: remove)
          : p.saveAgentPromptModule(agentId, module, remove: remove);
    }
    if (agentId != null) return false;
    final idx = _fallbackModules.indexWhere((m) => m.id == module.id);
    if (remove) {
      _fallbackModules.removeWhere(
        (entry) => entry.id == module.id && !entry.builtIn,
      );
    } else if (idx >= 0) {
      _fallbackModules[idx] = module;
    } else {
      _fallbackModules.add(module);
    }
    setState(() {});
    return true;
  }

  Future<void> _openModuleEditor({
    OxPromptModule? existing,
    String? agentId,
  }) async {
    final categories = <String>{
      '人设',
      '工具',
      '记忆',
      '应用',
      '自定义',
      ?existing?.category,
    };
    final agent = _targetAgent;
    final variables = agent == null
        ? const <String>['{{assistant_name}}', '{{user_nickname}}']
        : widget.providers!.promptVariablesForAgent(agent).keys;
    var category = existing?.category ?? '自定义';
    var saving = false;
    await OxSheet.show<void>(
      context,
      title: existing == null ? '新增提示词模块' : '编辑模块 · ${existing.title}',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.content ?? ''),
          TextEditingController(text: existing?.description ?? ''),
        ],
        builder: (ctx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
          final descriptionCtrl = ctrls[2];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              Future<void> submit(
                OxPromptModule module, {
                bool remove = false,
              }) async {
                if (saving) return;
                setSheetState(() => saving = true);
                final saved = await _writeModule(
                  module,
                  agentId: agentId,
                  remove: remove,
                );
                if (!ctx.mounted) return;
                if (!saved) {
                  setSheetState(() => saving = false);
                  OxToast.show(ctx, '无法保存提示词模块，请重试');
                  return;
                }
                Navigator.of(ctx).pop();
                if (!remove && mounted) {
                  OxToast.show(
                    context,
                    '已保存「${module.title}」',
                    tone: OxToastTone.success,
                  );
                }
              }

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
                        selectedValue: category,
                        onChanged: (cat) => setSheetState(() => category = cat),
                      ),
                      SizedBox(height: sp.sm),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: variables
                            .map(
                              (token) => OxButton(
                                label: '+ $token',
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: () {
                                  final cur = contentCtrl.text;
                                  contentCtrl.text = cur.isEmpty
                                      ? token
                                      : '$cur $token';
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
                      SizedBox(height: sp.xs),
                      OxTextField(label: '模块说明', controller: descriptionCtrl),
                      SizedBox(height: sp.md),
                      Row(
                        children: [
                          if (existing != null && !existing.builtIn) ...[
                            OxButton(
                              label: '删除',
                              tone: OxButtonTone.danger,
                              size: OxButtonSize.compact,
                              onPressed: saving
                                  ? null
                                  : () => submit(existing, remove: true),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: OxButton(
                              label: '保存模块',
                              expanded: true,
                              onPressed: saving
                                  ? null
                                  : () {
                                      final title = titleCtrl.text.trim();
                                      final content = contentCtrl.text.trim();
                                      if (title.isEmpty || content.isEmpty) {
                                        OxToast.show(ctx, '请填写模块名称与内容');
                                        return;
                                      }
                                      unawaited(
                                        submit(
                                          OxPromptModule(
                                            id:
                                                existing?.id ??
                                                'mod_custom_${DateTime.now().millisecondsSinceEpoch}',
                                            title: title,
                                            category: category,
                                            content: content,
                                            description: descriptionCtrl.text
                                                .trim(),
                                            enabled: existing?.enabled ?? true,
                                            builtIn: existing?.builtIn ?? false,
                                          ),
                                        ),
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

  Widget _moduleCard(
    BuildContext context,
    OxPromptModule module, {
    String? agentId,
  }) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final switchKey = (agentId, module.id);
    final saving = _pendingModuleSwitches.contains(switchKey);
    return OxCard(
      onTap: saving
          ? null
          : () => _openModuleEditor(existing: module, agentId: agentId),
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
                        module.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                    ),
                    SizedBox(width: sp.xs),
                    OxBadge(
                      label: module.category,
                      tone: module.enabled
                          ? OxBadgeTone.accent
                          : OxBadgeTone.neutral,
                    ),
                  ],
                ),
              ),
              OxSwitch(
                value: module.enabled,
                semanticLabel: '启用 ${module.title}',
                onChanged: saving
                    ? null
                    : (enabled) async {
                        setState(() => _pendingModuleSwitches.add(switchKey));
                        final p = widget.providers;
                        final saved = p == null
                            ? await _writeModule(
                                module.copyWith(enabled: enabled),
                                agentId: agentId,
                              )
                            : await p.setPromptModuleEnabled(
                                module.id,
                                enabled,
                                agentId: agentId,
                              );
                        if (!mounted) return;
                        setState(() => _pendingModuleSwitches.remove(switchKey));
                        if (!saved) {
                          OxToast.show(this.context, '无法保存提示词模块，请重试');
                        }
                      },
              ),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            module.description.isEmpty ? module.content : module.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: t.typography.bodyMuted,
          ),
        ],
      ),
    );
  }

  Future<void> _openOxMdSheet() async {
    final t = OxThemeScope.of(context);
    final agent = _targetAgent;
    final oxMd = agent == null
        ? '# OX.md\n\n本机桌面工具、记忆系统（L0–L3）与 Agent 操控协议清单。'
        : widget.providers!.buildAgentOxMdContext(agent);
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
    final name = _targetAgent?.name;
    OxSheet.show<void>(
      context,
      title: name == null ? '合成后系统提示词' : '系统提示词 · $name',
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
                  composed.isEmpty ? '系统提示词为空' : composed,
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
    final agent = _targetAgent;
    final enabledCount = modules.where((m) => m.enabled).length;

    return OxPageScaffold(
      title: '人设与资料',
      subtitle: '全局系统提示词模块 · 已启用 $enabledCount/${modules.length} 项',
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
          title: '全局模块',
          trailing: OxBadge(label: '共 ${_composedPrompt.length} 字'),
        ),
        for (final module in modules) ...[
          _moduleCard(context, module),
          SizedBox(height: sp.sm),
        ],
        if (agent != null) ...[
          OxSectionHeader(
            title: '${agent.name} 的模块',
            trailing: OxButton(
              label: '添加模块',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => _openModuleEditor(agentId: agent.id),
            ),
          ),
          for (final module in agent.promptModules) ...[
            _moduleCard(context, module, agentId: agent.id),
            SizedBox(height: sp.sm),
          ],
        ],
      ],
    );
  }
}
