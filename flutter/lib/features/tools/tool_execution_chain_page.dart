import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/tools/operit_arguments_sheet.dart';
import 'package:orionekox/features/tools/operit_environment_sheet.dart';
import 'package:orionekox/features/tools/operit_prompt_sheet.dart';

part 'tool_log_history.dart';

enum _ToolViewTab { builtin, extensions, logs }

class ToolExecutionChainPage extends StatefulWidget {
  const ToolExecutionChainPage({
    super.key,
    this.providers,
    this.runtime,
    this.filePicker,
    this.history,
    this.onOpenCall,
  });

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final OxFilePickerService? filePicker;
  final PageStorageBucket? history;
  final ValueChanged<OxToolLogTarget>? onOpenCall;

  @override
  State<ToolExecutionChainPage> createState() => _ToolExecutionChainPageState();
}

class _ToolExecutionChainPageState extends State<ToolExecutionChainPage> {
  _ToolViewTab _viewTab = _ToolViewTab.builtin;
  static const _pageSize = 24;
  final _logQuery = TextEditingController();
  late final ScrollController _logScroll;
  int _shown = _pageSize;
  ({OxChatRuntimeController runtime, int revision, String agent})? _logOwner;
  ({OxChatRuntimeController runtime, int revision, String agent})? get _owner {
    final runtime = widget.runtime;
    return runtime == null
        ? null
        : (
            runtime: runtime,
            revision: runtime.sessionSelectionRevision,
            agent: runtime.activeSession.agentId,
          );
  }

  String? _searched;
  RegExp? _logPattern;
  Expando<_ToolLogMatch> _matches = Expando<_ToolLogMatch>();
  bool _readingOperitPackage = false;
  bool _runningOperitTool = false;
  OxOperitLinuxTrial? _linuxTrial;
  int _operitPackagesRevision = 0;
  Future<List<OxInstalledOperitPackage>>? _operitPackages;

  @override
  void initState() {
    super.initState();
    _logOwner = _owner;
    final saved = widget.history?.readState(context, identifier: 'calls');
    double offset = 0;
    if (saved is _ToolLogView) {
      _viewTab = _ToolViewTab.logs;
      if (saved.session == widget.runtime?.activeSessionId &&
          saved.revision == _logOwner?.revision &&
          saved.agent == widget.runtime?.activeSession.agentId) {
        _logQuery.text = saved.query;
        _shown = saved.count;
        offset = saved.offset;
      }
    }
    _logScroll = ScrollController(
      initialScrollOffset: offset,
      keepScrollOffset: false,
    );
    _operitPackagesRevision = widget.providers?.operitPackagesRevision ?? 0;
    widget.providers?.ensureBuiltinTools();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant ToolExecutionChainPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers != oldWidget.providers) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.ensureBuiltinTools();
      widget.providers?.addListener(_onChanged);
      _operitPackagesRevision = widget.providers?.operitPackagesRevision ?? 0;
      _operitPackages = null;
    }
    if (widget.runtime != oldWidget.runtime) {
      oldWidget.runtime?.removeListener(_onChanged);
      widget.runtime?.addListener(_onChanged);
      _refreshLogOwner();
    }
  }

  @override
  void dispose() {
    _logQuery.dispose();
    _logScroll.dispose();
    _linuxTrial?.cancel();
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    _refreshLogOwner();
    setState(() {
      final revision = widget.providers?.operitPackagesRevision ?? 0;
      if (revision != _operitPackagesRevision) {
        _operitPackagesRevision = revision;
        _operitPackages = null;
      }
    });
  }

  void _refreshLogOwner() {
    if (_logOwner == _owner) return;
    _logOwner = _owner;
    _logQuery.clear();
    _shown = _pageSize;
    if (_logScroll.hasClients) _logScroll.jumpTo(0);
  }

  List<OxToolSpec> get _builtinTools =>
      widget.providers?.toolRegistry.tools
          .where((t) => t.source == OxToolSource.builtin)
          .toList() ??
      const <OxToolSpec>[];

  void _setToolPolicy(OxToolSpec spec, OxToolPolicy policy) {
    final reg = widget.providers?.toolRegistry;
    if (reg == null) return;
    reg.upsert(
      spec.copyWith(
        policy: policy,
        enabled: policy != OxToolPolicy.deny,
      ),
    );
    widget.providers?.persistNow();
    setState(() {});
  }

  void _toggleTool(OxToolSpec spec, bool enabled) {
    final reg = widget.providers?.toolRegistry;
    if (reg == null) return;
    reg.upsert(
      spec.copyWith(
        enabled: enabled,
        policy: enabled
            ? (spec.policy == OxToolPolicy.deny
                ? OxToolPolicy.ask
                : spec.policy)
            : OxToolPolicy.deny,
      ),
    );
    widget.providers?.persistNow();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '工具与 MCP',
      scrollController: _viewTab == _ToolViewTab.logs ? _logScroll : null,
      children: [
        OxSegmentedControl<_ToolViewTab>(
          items: const <OxSegmentItem<_ToolViewTab>>[
            OxSegmentItem(value: _ToolViewTab.builtin, label: '内置工具'),
            OxSegmentItem(value: _ToolViewTab.extensions, label: 'MCP 与技能'),
            OxSegmentItem(value: _ToolViewTab.logs, label: '调用记录'),
          ],
          selectedValue: _viewTab,
          onChanged: (next) => setState(() => _viewTab = next),
        ),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _viewTab,
          child: switch (_viewTab) {
            _ToolViewTab.builtin => _buildBuiltinTab(t),
            _ToolViewTab.extensions => _buildExtensionsTab(t),
            _ToolViewTab.logs => _buildLogsTab(t),
          },
        ),
      ],
    );
  }

  void _applyPermissionMode(OxToolPermissionMode mode) {
    final p = widget.providers;
    if (p == null) return;
    p.setToolPermissionMode(mode);
    final reg = p.toolRegistry;
    final tools = reg.tools.where((spec) => spec.source != OxToolSource.operit && spec.source != OxToolSource.mcp);
    if (mode == OxToolPermissionMode.readOnly) {
      for (final spec in tools) {
        final isRead = spec.name.contains('read') ||
            spec.name.contains('list') ||
            spec.name.contains('search') ||
            spec.name.contains('memory_search') ||
            spec.name.contains('time');
        reg.upsert(
          spec.copyWith(
            enabled: isRead,
            policy: isRead ? OxToolPolicy.auto : OxToolPolicy.deny,
          ),
        );
      }
    } else if (mode == OxToolPermissionMode.workspaceFull) {
      for (final spec in tools) {
        final isShell = spec.name.contains('shell') ||
            spec.name.contains('exec') ||
            spec.name.contains('terminal');
        reg.upsert(
          spec.copyWith(
            enabled: !isShell,
            policy: isShell ? OxToolPolicy.ask : OxToolPolicy.auto,
          ),
        );
      }
    } else if (mode == OxToolPermissionMode.full) {
      for (final spec in tools) {
        reg.upsert(spec.copyWith(enabled: true, policy: OxToolPolicy.auto));
      }
    }
    p.persistNow();
    setState(() {});
  }

  Future<void> _saveCurrentAsCustomProfile() async {
    final p = widget.providers;
    if (p == null) return;
    final name = await OxDialog.prompt(
      context,
      title: '保存自定义权限组',
      label: '输入你的权限组名称（由你自己命名）',
      confirmLabel: '保存',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    final allowed = _builtinTools
        .where((s) => s.enabled && s.policy != OxToolPolicy.deny)
        .map((s) => s.name)
        .toList();
    final profile = OxCustomPermissionProfile(
      id: 'perm_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      allowedPermissions: allowed,
    );
    p.upsertCustomPermissionProfile(profile);
    OxToast.show(context, '已保存权限组「${profile.name}」', tone: OxToastTone.success);
  }

  Widget _buildBuiltinTab(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final p = widget.providers;
    final tools = _builtinTools;
    final mode = p?.toolPermissionMode ?? OxToolPermissionMode.readOnly;
    final customProfiles = p?.customPermissionProfiles ?? const [];

    if (tools.isEmpty) {
      return OxCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text('暂无已注册内置工具', style: t.typography.bodyMuted),
          ),
        ),
      );
    }

    final modeDesc = switch (mode) {
      OxToolPermissionMode.readOnly => '仅允许读取文件、检索记忆与时间等只读操作，禁止写入与命令执行。',
      OxToolPermissionMode.workspaceFull => '允许在工作区内自由读写与管理桌面卡片，终端命令默认需确认。',
      OxToolPermissionMode.full => '自动允许全部已启用工具与本地终端执行，适合完全托管任务。',
      OxToolPermissionMode.custom => '按下方分类逐项勾选并保存为你自定义的命名权限组。',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('工具权限策略', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              OxChoiceChipGroup<OxToolPermissionMode>(
                scrollable: false,
                compact: true,
                items: const <OxSegmentItem<OxToolPermissionMode>>[
                  OxSegmentItem(
                    value: OxToolPermissionMode.readOnly,
                    label: '只读',
                  ),
                  OxSegmentItem(
                    value: OxToolPermissionMode.workspaceFull,
                    label: '工作区内完全',
                  ),
                  OxSegmentItem(
                    value: OxToolPermissionMode.full,
                    label: '完全',
                  ),
                  OxSegmentItem(
                    value: OxToolPermissionMode.custom,
                    label: '自定义',
                  ),
                ],
                selectedValue: mode,
                onChanged: _applyPermissionMode,
              ),
              SizedBox(height: sp.xs),
              Text(modeDesc, style: t.typography.bodyMuted),
              if (customProfiles.isNotEmpty) ...[
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final prof in customProfiles)
                      OxButton(
                        label: prof.name,
                        tone: p?.activeCustomPermissionProfileId == prof.id
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          p?.setToolPermissionMode(
                            OxToolPermissionMode.custom,
                            customProfileId: prof.id,
                          );
                          final set = prof.allowedPermissions;
                          for (final s in tools) {
                            final allow = set.contains(s.name);
                            p?.toolRegistry.upsert(
                              s.copyWith(
                                enabled: allow,
                                policy: allow
                                    ? OxToolPolicy.auto
                                    : OxToolPolicy.deny,
                              ),
                            );
                          }
                          p?.persistNow();
                          setState(() {});
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (mode == OxToolPermissionMode.custom) ...[
          SizedBox(height: sp.md),
          Row(
            children: [
              Expanded(
                child: Text('自定义工具清单', style: t.typography.sectionTitle),
              ),
              OxButton(
                label: '保存为自定义组',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _saveCurrentAsCustomProfile,
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          for (var i = 0; i < tools.length; i++) ...[
            Builder(
              builder: (_) {
                final spec = tools[i];
                final pres = OxToolPresentation.resolve(spec.name, mcpLabel: spec.mcpLabel);
                final isOn = spec.enabled && spec.policy != OxToolPolicy.deny;
                return OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: (isOn ? c.accent : c.inkMuted).withValues(
                                alpha: t.brightness == Brightness.dark
                                    ? 0.16
                                    : 0.10,
                              ),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: (isOn ? c.accent : c.borderDefault)
                                    .withValues(alpha: 0.28),
                                width: 0.8,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              pres.icon,
                              size: 17,
                              color: isOn ? c.accentInk : c.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pres.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: pres.title == spec.name
                                      ? t.typography.mono.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: c.contentPrimary,
                                        )
                                      : t.typography.cardTitle,
                                ),
                                if (pres.showIdentifier(spec.name)) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    spec.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.mono.copyWith(
                                      color: c.inkMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OxSwitch(
                            value: isOn,
                            semanticLabel: pres.title,
                            onChanged: (v) => _toggleTool(spec, v),
                          ),
                        ],
                      ),
                      SizedBox(height: sp.xs),
                      Text(
                        spec.description,
                        style: t.typography.bodyMuted,
                      ),
                      SizedBox(height: sp.sm),
                      OxChoiceChipGroup<OxToolPolicy>(
                        scrollable: false,
                        compact: true,
                        items: <OxSegmentItem<OxToolPolicy>>[
                          if (spec.source != OxToolSource.mcp)
                            const OxSegmentItem(value: OxToolPolicy.auto, label: '自动允许'),
                          const OxSegmentItem(value: OxToolPolicy.ask, label: '执行前询问'),
                          const OxSegmentItem(value: OxToolPolicy.deny, label: '禁止'),
                        ],
                        selectedValue:
                            spec.enabled ? spec.policy : OxToolPolicy.deny,
                        onChanged: (pol) => _setToolPolicy(spec, pol),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (i < tools.length - 1) SizedBox(height: sp.sm),
          ],
        ],
      ],
    );
  }

  Future<void> _previewOperitPackage() async {
    if (_readingOperitPackage) return;
    setState(() => _readingOperitPackage = true);
    final providers = widget.providers;
    final store = providers?.operitChatTools?.store;
    try {
      final selection = await (widget.filePicker ?? OxFilePickerService())
          .pickFiles(allowMultiple: false);
      if (!mounted) return;
      if (selection.files.isEmpty) {
        if (selection.outcome != OxPickOutcome.cancelled) {
          OxToast.show(context, selection.message ?? '无法读取所选文件');
        }
        return;
      }
      final file = selection.files.first;
      final draft = await store?.prepare(file);
      final package =
          draft?.package ?? await OxOperitToolPackageReader().read(file);
      final existing = draft == null ? null : store!.find(store.keyFor(draft));
      if (!mounted || providers != widget.providers) return;
      setState(() => _readingOperitPackage = false);
      await _showOperitPackage(
        package,
        action: draft == null || package.executionIssue != null
            ? null
            : existing == null
            ? '保存工具包'
            : '替换工具包',
        success: '已保存工具包',
        submit: draft == null || package.executionIssue != null
            ? null
            : (_) async {
                await providers!.installOperitPackage(
                  draft,
                  replacing: existing,
                );
                return true;
              },
      );
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } on Exception {
      if (mounted) OxToast.show(context, '无法读取或保存所选工具包');
    } finally {
      if (mounted && _readingOperitPackage) {
        setState(() => _readingOperitPackage = false);
      }
    }
  }

  Future<void> _showOperitPackage(
    OxOperitToolPackage package, {
    String? action,
    required String success,
    Future<bool> Function(BuildContext)? submit,
    bool inDesktopLibrary = false,
    OxInstalledOperitPackage? runnable,
    OxInstalledOperitPackage? linuxTrialPackage,
    OxInstalledOperitPackage? promptPackage,
  }) async {
    final t = OxThemeScope.of(context);
    final providers = widget.providers;
    final tools = providers?.operitChatTools;
    final enable =
        runnable != null && tools != null && !tools.isEnabled(runnable);
    final desktop = Theme.of(context).platform == TargetPlatform.linux;
    final trialPackage = desktop ? linuxTrialPackage : runnable;
    final configurablePackage = trialPackage ?? (desktop ? promptPackage : null);
    OxOperitLinuxTrial? activeTrial;
    String? activeTool;
    var saving = false;
    String? error;
    final message = await OxSheet.show<String>(
      context,
      title: package.name,
      child: StatefulBuilder(
        builder: (sheetContext, update) {
          Future<void> save(
            Future<bool> Function() submit,
            String success,
          ) async {
            if (saving) return;
            final route = ModalRoute.of(sheetContext);
            update(() {
              saving = true;
              error = null;
            });
            try {
              if (!mounted || widget.providers != providers) {
                throw const FormatException('页面已更改，请重新打开工具包');
              }
              if (await submit() &&
                  sheetContext.mounted &&
                  route?.isCurrent == true) {
                Navigator.of(sheetContext).pop(success);
              }
            } on FormatException catch (e) {
              error = e.message;
            } on Exception {
              error = '保存失败，请重试';
            } finally {
              if (sheetContext.mounted) update(() => saving = false);
            }
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  if (Theme.of(context).platform == TargetPlatform.linux) package.id,
                  if (package.version.isNotEmpty) package.version,
                  '${package.tools.length} 个工具',
                ].join(' · '),
                style: t.typography.bodyMuted,
              ),
              if (package.executionIssue case final issue?) ...[
                SizedBox(height: t.spacing.sm),
                OxStatusBanner(
                  title: 'TypeScript 编译未完成',
                  message: issue,
                  tone: OxStatusTone.error,
                ),
              ],
              if (inDesktopLibrary)
                Text('本机工具包库 · 各 Agent 共用清单', style: t.typography.bodyMuted),
              if (linuxTrialPackage != null && package.environment.isEmpty)
                Text('脚本可使用本轮参数和包内模块。', style: t.typography.bodyMuted),
              if (package.environment.isNotEmpty) ...[
                SizedBox(height: t.spacing.sm),
                if (configurablePackage != null && tools != null)
                  OxButton(label: '工具包配置', tone: OxButtonTone.secondary,
                    onPressed: saving ? null : () async {
                      try {
                        final saved = await _editOperitEnvironment(sheetContext, tools.store, configurablePackage);
                        if (saved == true && sheetContext.mounted) update(() => error = null);
                      } on FormatException catch (e) {
                        if (sheetContext.mounted) update(() => error = e.message);
                      }
                    },
                  )
                else
                  Text('配置项：${package.environment.map((f) => f.name).join('、')}',
                    style: t.typography.bodyMuted),
              ],
              if (promptPackage != null && providers != null) ...[
                SizedBox(height: t.spacing.sm),
                OxButton(
                  label: '对话预处理',
                  tone: OxButtonTone.secondary,
                  onPressed: saving ? null : () => showOperitPromptSettings(
                    sheetContext, providers, promptPackage,
                    isCurrentPage: () => mounted && widget.providers == providers,
                  ),
                ),
                SizedBox(height: t.spacing.sm),
                OxButton(
                  label: '工具调用生命周期',
                  tone: OxButtonTone.secondary,
                  onPressed: saving ? null : () => showOperitPromptSettings(
                    sheetContext, providers, promptPackage,
                    isCurrentPage: () => mounted && widget.providers == providers,
                    toolLifecycle: true,
                  ),
                ),
              ],
              if (runnable != null && tools != null) ...[
                SizedBox(height: t.spacing.sm),
                OxButton(
                  label: enable ? '在对话中启用' : '停用对话工具',
                  tone: OxButtonTone.secondary,
                  onPressed: saving
                      ? null
                      : () => save(() async {
                          await providers!.setOperitPackageEnabled(
                            runnable,
                            enabled: enable,
                          );
                          return true;
                        }, enable ? '已在对话中启用' : '已停用对话工具'),
                ),
              ],
              if (action != null && submit != null) ...[
                SizedBox(height: t.spacing.sm),
                OxButton(
                  label: action,
                  onPressed: saving
                      ? null
                      : () => save(() => submit(sheetContext), success),
                ),
              ],
              if (saving) Text('正在保存…', style: t.typography.bodyMuted),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(error!, style: t.typography.body),
                ),
              if (package.tools.isEmpty)
                Text('清单未声明工具', style: t.typography.bodyMuted),
              for (final tool in package.tools)
                Padding(
                  padding: EdgeInsets.only(top: t.spacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tool.advice ? '${tool.name} · 说明' : tool.name,
                        style: t.typography.sectionTitle,
                      ),
                      if (tool.description.isNotEmpty)
                        Text(
                          tool.description,
                          style: t.typography.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (tool.parameters.isNotEmpty)
                        Text(
                          tool.parameters.join(' · '),
                          style: t.typography.bodyMuted,
                        ),
                      if (trialPackage != null && tools != null &&
                          OxOperitScriptRunner.canRun(trialPackage, tool))
                        OxButton(
                          label: activeTool == tool.name ? '取消试运行' : '试运行',
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: saving ? null : activeTrial != null
                              ? (activeTool == tool.name ? activeTrial!.cancel : null)
                              : () => _tryOperitTool(
                                  sheetContext, tools.store, trialPackage, tool,
                                  linuxTrial: linuxTrialPackage == null ? null : OxOperitLinuxTrial(),
                                  onTrialChanged: (trial) {
                                    if (sheetContext.mounted) {
                                      update(() {
                                        activeTrial = trial;
                                        activeTool = trial == null ? null : tool.name;
                                      });
                                    }
                                  },
                                ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
    activeTrial?.cancel();
    if (mounted && message != null && providers == widget.providers) {
      OxToast.show(context, message);
    }
  }

  Future<void> _openSavedOperitPackage(
    OxInstalledOperitPackage installed,
  ) async {
    final providers = widget.providers!;
    final platform = Theme.of(context).platform;
    final linuxWorker = platform == TargetPlatform.linux &&
        await OxOperitLinuxTrial.available();
    final linuxTrial = linuxWorker && OxOperitChatTools.supports(installed);
    if (!mounted || providers != widget.providers) return;
    final canEnable = (platform == TargetPlatform.android || linuxTrial) &&
        OxOperitChatTools.supportsChat(installed);
    final enabled = providers.operitChatTools?.isEnabled(installed) == true;
    await _showOperitPackage(
      installed.package,
      action: '移除工具包',
      inDesktopLibrary: platform == TargetPlatform.linux,
      runnable: canEnable || enabled ? installed : null,
      linuxTrialPackage: linuxTrial ? installed : null,
      promptPackage: (platform != TargetPlatform.linux || linuxWorker) &&
              installed.filename.toLowerCase().endsWith('.toolpkg')
          ? installed
          : null,
      success: '已移除工具包',
      submit: (sheetContext) async {
        final confirmed = await OxDialog.confirm(
          sheetContext,
          title: '移除工具包',
          message: installed.package.name,
          confirmLabel: '移除',
          destructive: true,
        );
        if (!confirmed) return false;
        if (!mounted || widget.providers != providers) {
          throw const FormatException('页面已更改，请重新打开工具包');
        }
        await providers.removeOperitPackage(installed);
        return true;
      },
    );
  }

  Future<bool?> _editOperitEnvironment(BuildContext context, OxOperitPackageStore store,
      OxInstalledOperitPackage package) async {
    final app = widget.providers;
    final linux = Theme.of(context).platform == TargetPlatform.linux;
    final saved = await showOperitEnvironment(context, store, package);
    if (saved == true && linux && app != null) {
      try {
        await app.registerGrantedOperitTools(package);
      } on Exception {
        throw const FormatException('配置已保存。聊天工具登记失败，请重新打开工具包配置并保存重试。');
      }
    }
    return saved;
  }

  Future<void> _tryOperitTool(
    BuildContext sheetContext,
    OxOperitPackageStore store,
    OxInstalledOperitPackage installed,
    OxOperitTool tool, {
    OxOperitLinuxTrial? linuxTrial,
    required ValueChanged<OxOperitLinuxTrial?> onTrialChanged,
  }) async {
    final route = ModalRoute.of(sheetContext);
    bool isCurrent() => mounted && route?.isCurrent == true;
    if (_runningOperitTool) return;
    _runningOperitTool = true;
    try {
      if (linuxTrial != null) {
        final package = store.currentInstallation(installed);
        final missing = package.missingEnvironment(package.package.environmentFor(tool.name).values);
        if (missing.isNotEmpty) {
          final configured = await _editOperitEnvironment(sheetContext, store, package);
          if (configured != true || !sheetContext.mounted || !isCurrent()) return;
        }
      }
      final arguments = await showOperitArguments(sheetContext, tool);
      if (arguments == null || !sheetContext.mounted || !isCurrent()) return;
      late final String output;
      try {
        if (linuxTrial != null) {
          _linuxTrial = linuxTrial;
          onTrialChanged(linuxTrial);
        }
        output = await OxOperitScriptRunner(store).run(
          installed, tool, arguments, linuxRun: linuxTrial,
          manualLinuxTrial: linuxTrial != null,
          checkCurrent: () {
            if (!isCurrent() || linuxTrial?.cancelled == true) {
              throw const FormatException('试运行已结束');
            }
          },
        );
      } finally {
        if (linuxTrial != null && identical(_linuxTrial, linuxTrial)) {
          _linuxTrial = null;
          onTrialChanged(null);
        }
      }
      if (!sheetContext.mounted || !isCurrent() || linuxTrial?.cancelled == true) return;
      await OxSheet.show<void>(sheetContext, title: '工具结果', child: SelectableText(output));
    } on FormatException catch (error) {
      if (sheetContext.mounted && isCurrent() && linuxTrial?.cancelled != true) {
        await OxSheet.show<void>(sheetContext, title: '运行失败', child: Text(error.message));
      }
    } on Exception {
      if (sheetContext.mounted && isCurrent() && linuxTrial?.cancelled != true) {
        await OxSheet.show<void>(sheetContext, title: '运行失败', child: const Text('无法运行所选工具'));
      }
    } finally {
      _runningOperitTool = false;
    }
  }

  Widget _buildExtensionsTab(OxThemeTokens t) {
    final sp = t.spacing;
    final packagesFuture = _operitPackages ??= widget.providers?.operitChatTools?.listPackages();
    final mcpCount = widget.providers?.mcpServers.length ?? 0;
    final providers = widget.providers;
    final mcpTools = providers?.registeredForAgent(providers.currentAgentId)
            .where((tool) => tool.source == OxToolSource.mcp)
            .toList() ??
        const <OxToolSpec>[];
    final skillCount =
        providers?.skillStore.skills.where((skill) => skill.hasBody).length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.hub_outlined,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                title: 'MCP 服务器',
                trailing: Text(
                  '$mcpCount 个',
                  style: t.typography.bodyMuted,
                ),
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => McpServersPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.extension_outlined,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                title: 'Skills 技能包',
                trailing: Text(
                  '$skillCount 个',
                  style: t.typography.bodyMuted,
                ),
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) =>
                        SkillsManagePage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(Icons.inventory_2_outlined, size: 20,
                    color: t.colors.contentSecondary),
                title: _readingOperitPackage
                    ? '正在读取工具包…'
                    : '预览 Operit 工具包',
                showChevron: true,
                showDivider: false,
                onTap: _readingOperitPackage ? null : _previewOperitPackage,
              ),
            ],
          ),
        ),
        if (packagesFuture != null)
          FutureBuilder<List<OxInstalledOperitPackage>>(
            key: ObjectKey(packagesFuture),
            future: packagesFuture,
            builder: (context, snapshot) {
              final packages = snapshot.data;
              if (packages == null || packages.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: EdgeInsets.only(top: sp.md),
                child: OxCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final installed in packages)
                      OxListTile(
                        title: installed.package.name,
                        trailing: Text(
                          widget.providers?.operitChatTools?.isEnabled(installed) == true
                              ? '对话已启用'
                              : '已保存',
                          style: t.typography.bodyMuted,
                        ),
                        showChevron: true,
                        onTap: () => _openSavedOperitPackage(installed),
                      ),
                  ]),
                ),
              );
            },
          ),
        if (mcpTools.isNotEmpty) ...[
          SizedBox(height: sp.md),
          for (var i = 0; i < mcpTools.length; i++) ...[
            OxCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [mcpTools[i].packageName, mcpTools[i].displayName].where((s) => s.isNotEmpty).join(' · '),
                          style: t.typography.mono.copyWith(
                            fontWeight: FontWeight.w600,
                            color: t.colors.contentPrimary,
                          ),
                        ),
                        if (mcpTools[i].description.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            mcpTools[i].description,
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  OxSwitch(
                    value: mcpTools[i].enabled &&
                        mcpTools[i].policy != OxToolPolicy.deny,
                    semanticLabel: mcpTools[i].displayName,
                    onChanged: (v) => _toggleTool(mcpTools[i], v),
                  ),
                ],
              ),
            ),
            if (i < mcpTools.length - 1) SizedBox(height: sp.sm),
          ],
        ],
      ],
    );
  }

  Widget _buildLogsTab(OxThemeTokens t) {
    final runtime = widget.runtime;
    final query = _logQuery.text.trim();
    if (_searched != query) {
      _searched = query;
      _logPattern = query.isEmpty ? null : OxSearchText.literal(query);
      _matches = Expando<_ToolLogMatch>();
    }
    final pattern = _logPattern;
    final rows = <Widget>[];
    var more = false;
    if (runtime != null) {
      final questions = {
        for (final m in runtime.messages)
          if (m.isUser) m.id: m.text,
      };
      search:
      for (final message in runtime.messages.reversed) {
        if (message.isUser) continue;
        for (var i = message.toolChain.length - 1; i >= 0; i--) {
          final log = message.toolChain[i];
          final hit = pattern == null ? null : _matches[log] ??= _matchLog(log, pattern);
          if (hit != null && !hit.found) continue;
          if (rows.length == _shown) {
            more = true;
            break search;
          }
          final target = OxToolLogTarget(runtime, message.id, log, i, query);
          rows.add(
            Padding(
              padding: EdgeInsets.only(bottom: t.spacing.sm),
              child: _ToolLogCard(
                log: log,
                detailed: false,
                hit: hit,
                origin: OxSearchText.snippet(
                  questions[message.turnId] ?? message.text,
                ),
                step: message.toolChain.length > 1 ? i + 1 : null,
                onTap: () => _openCall(target),
              ),
            ),
          );
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxTextField(
          controller: _logQuery,
          hint: '查找工具、输入或结果',
          showClearButton: true,
          prefixIcon: Icons.search,
          onChanged: (_) => setState(() => _shown = _pageSize),
        ),
        SizedBox(height: t.spacing.sm),
        if (rows.isEmpty)
          OxCard(
            child: Text(
              query.isEmpty ? '当前会话暂无工具调用记录' : '没有匹配的调用记录',
              style: t.typography.bodyMuted,
            ),
          ),
        ...rows,
        if (more)
          OxButton(
            label: '查看更多调用',
            tone: OxButtonTone.secondary,
            onPressed: () => setState(() => _shown += _pageSize),
          ),
      ],
    );
  }

  void _openCall(OxToolLogTarget target) {
    final runtime = widget.runtime;
    if (runtime == null) return;
    final chain = target.findMessage(runtime)?.toolChain;
    if (chain == null || _traceIndex(chain, target.trace, target.index) < 0) {
      return;
    }
    widget.history?.writeState(context, (
      session: target.session,
      agent: target.agent,
      revision: target.revision,
      query: _logQuery.text,
      count: _shown,
      offset: _logScroll.hasClients ? _logScroll.offset : 0.0,
    ), identifier: 'calls');
    FocusManager.instance.primaryFocus?.unfocus();
    final open = widget.onOpenCall;
    if (open != null) {
      open(target);
    } else if (widget.providers case final providers?) {
      Navigator.of(context).push(
        OxPageRoute<void>(
          builder: (context) => MessageToolLogsPage(
            providers: providers,
            runtime: runtime,
            agentId: target.agent,
            sessionId: target.session,
            messageId: target.message,
            focusCall: target,
          ),
        ),
      );
    }
  }
}

class _ToolLogCard extends StatelessWidget {
  const _ToolLogCard({
    required this.log,
    required this.detailed,
    this.step,
    this.onTap,
    this.pattern,
    this.onRead,
    this.onSources,
    this.onHooks,
    this.hit,
    this.origin,
  });
  final OxToolCallTrace log;
  final bool detailed;
  final int? step;
  final String? origin;
  final _ToolLogMatch? hit;
  final VoidCallback? onTap;
  final RegExp? pattern;
  final ValueChanged<bool>? onRead;
  final VoidCallback? onSources;
  final VoidCallback? onHooks;

  Widget _text(String text, TextStyle style, {required bool result}) {
    if (detailed && !(result && onSources != null) && text.length <= OxTextPassage.pageLength) {
      return SelectableText(text, style: style);
    }
    final excerpt = Text(
      (result ? hit?.output : hit?.args) ?? OxSearchText.snippet(text, pattern?.firstMatch(text)),
      maxLines: result ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!detailed) return excerpt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        excerpt,
        TextButton(
          onPressed: () => onRead?.call(result),
          child: Text(result ? '查看完整结果' : '查看完整输入'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final pres = OxToolPresentation.forTrace(log);
    final c = t.colors;
    final outcome = log.resolvedOutcome;
    final statusColor = oxToolOutcomeColor(outcome, c);
    final stackStatus =
        MediaQuery.sizeOf(context).width < 400 ||
        MediaQuery.textScalerOf(context).scale(14) > 20;
    final status = Wrap(
      spacing: sp.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OxBadge(label: outcome.label, tone: oxToolOutcomeTone(outcome)),
        if (log.durationMs > 0)
          Text(
            '${log.durationMs}ms',
            style: t.typography.mono.copyWith(
              color: c.contentSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
    return OxCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: statusColor.withValues(
                    alpha: t.brightness == Brightness.dark ? 0.16 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(pres.icon, size: 15, color: statusColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (origin != null && origin!.isNotEmpty)
                      Text(
                        origin!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.label,
                      ),
                    if (step != null)
                      Text('第 $step 步', style: t.typography.label),
                    Text(
                      pres.title,
                      maxLines: detailed ? null : 1,
                      overflow: detailed ? null : TextOverflow.ellipsis,
                      style: pres.title == log.toolName
                          ? t.typography.mono.copyWith(
                              fontWeight: FontWeight.w600,
                            )
                          : t.typography.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                    ),
                    if (pres.showIdentifier(log.toolName))
                      Text(
                        log.toolName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(color: c.inkMuted),
                      ),
                    if (stackStatus) status,
                  ],
                ),
              ),
              if (!stackStatus) const SizedBox(width: 6),
              if (!stackStatus) status,
            ],
          ),
          if (log.argsSummary.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(t.radius.sm),
                border: Border.all(color: c.borderSubtle),
              ),
              child: _text(log.argsSummary, t.typography.mono, result: false),
            ),
          ],
          if (log.visibleOutput.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            _text(log.visibleOutput, t.typography.bodyMuted, result: true),
          ],
          if (onSources != null)
            OxButton(
              label: log.toolName == 'memory_add'
                  ? '记忆保存回执'
                  : '记忆来源 · ${log.memorySources!.records.length}',
              icon: Icons.menu_book_outlined,
              size: OxButtonSize.compact,
              tone: OxButtonTone.secondary,
              onPressed: onSources,
            ),
          if (onHooks != null)
            OxButton(
              label: '工具调用回执 · ${log.operitHooks.length}',
              icon: Icons.history_rounded,
              size: OxButtonSize.compact,
              tone: OxButtonTone.secondary,
              onPressed: onHooks,
            ),
        ],
      ),
    );
  }
}
