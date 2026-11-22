import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';

enum _ToolViewTab { builtin, extensions, logs }

class ToolExecutionChainPage extends StatefulWidget {
  const ToolExecutionChainPage({super.key, this.providers, this.runtime});

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<ToolExecutionChainPage> createState() => _ToolExecutionChainPageState();
}

class _ToolExecutionChainPageState extends State<ToolExecutionChainPage> {
  _ToolViewTab _viewTab = _ToolViewTab.builtin;

  @override
  void initState() {
    super.initState();
    widget.providers?.ensureBuiltinTools();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  List<OxToolSpec> get _builtinTools =>
      widget.providers?.toolRegistry.tools
          .where((t) => t.source == OxToolSource.builtin)
          .toList() ??
      const <OxToolSpec>[];

  List<({String toolName, String args, String output, int durationMs, bool ok})>
      get _callLogs {
    final rt = widget.runtime;
    if (rt == null) return const [];
    final out =
        <({String toolName, String args, String output, int durationMs, bool ok})>[];
    for (final msg in rt.messages) {
      for (final trace in msg.toolChain) {
        out.add((
          toolName: trace.toolName,
          args: trace.argsSummary,
          output: trace.outputSummary,
          durationMs: trace.durationMs,
          ok: trace.success,
        ));
      }
    }
    return out.reversed.toList();
  }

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

  Widget _buildBuiltinTab(OxThemeTokens t) {
    final sp = t.spacing;
    final tools = _builtinTools;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tools.length; i++) ...[
          Builder(
            builder: (_) {
              final spec = tools[i];
              final pres = OxToolPresentation.resolve(spec.name);
              final isOn = spec.enabled && spec.policy != OxToolPolicy.deny;
              final c = t.colors;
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
                              if (pres.title != spec.name) ...[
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
                          semanticLabel: spec.name,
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
                      items: const <OxSegmentItem<OxToolPolicy>>[
                        OxSegmentItem(value: OxToolPolicy.auto, label: '自动允许'),
                        OxSegmentItem(value: OxToolPolicy.ask, label: '执行前询问'),
                        OxSegmentItem(value: OxToolPolicy.deny, label: '禁止'),
                      ],
                      selectedValue:
                          spec.enabled ? spec.policy : OxToolPolicy.deny,
                      onChanged: (p) => _setToolPolicy(spec, p),
                    ),
                  ],
                ),
              );
            },
          ),
          if (i < tools.length - 1) SizedBox(height: sp.sm),
        ],
      ],
    );
  }

  Widget _buildExtensionsTab(OxThemeTokens t) {
    final sp = t.spacing;
    final mcpCount = widget.providers?.mcpServers.length ?? 0;
    final mcpTools = widget.providers?.toolRegistry.tools
            .where((tool) => tool.source == OxToolSource.mcp)
            .toList() ??
        const <OxToolSpec>[];
    final skillCount = widget.providers?.skillStore.skills.length ?? 0;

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
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) =>
                        SkillsManagePage(providers: widget.providers),
                  ),
                ),
              ),
            ],
          ),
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
                          mcpTools[i].name,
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
                    semanticLabel: mcpTools[i].name,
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
    final sp = t.spacing;
    final logs = _callLogs;
    if (logs.isEmpty) {
      return OxCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text('当前会话暂无工具调用记录', style: t.typography.bodyMuted),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < logs.length; i++) ...[
          Builder(
            builder: (_) {
              final log = logs[i];
              final pres = OxToolPresentation.resolve(log.toolName);
              final c = t.colors;
              return OxCard(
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
                            color: (log.ok ? c.statusSuccess : c.statusError)
                                .withValues(
                                  alpha: t.brightness == Brightness.dark
                                      ? 0.16
                                      : 0.10,
                                ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            pres.icon,
                            size: 15,
                            color: log.ok ? c.statusSuccess : c.statusError,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pres.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: pres.title == log.toolName
                                    ? t.typography.mono.copyWith(
                                        fontWeight: FontWeight.w600,
                                      )
                                    : t.typography.body.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                              ),
                              if (pres.title != log.toolName)
                                Text(
                                  log.toolName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.mono.copyWith(
                                    color: c.inkMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        OxBadge(
                          label: log.ok ? '成功' : '失败',
                          tone: log.ok
                              ? OxBadgeTone.success
                              : OxBadgeTone.danger,
                        ),
                        SizedBox(width: sp.xs),
                        Text(
                          '${log.durationMs}ms',
                          style: t.typography.mono.copyWith(
                            color: c.contentSecondary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (log.args.isNotEmpty) ...[
                      SizedBox(height: sp.xs),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(t.radius.sm),
                          border: Border.all(color: c.borderSubtle),
                        ),
                        child: Text(
                          log.args,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.mono.copyWith(
                            color: c.contentSecondary,
                          ),
                        ),
                      ),
                    ],
                    if (log.output.isNotEmpty) ...[
                      SizedBox(height: sp.xs),
                      Text(
                        log.output,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.bodyMuted,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          if (i < logs.length - 1) SizedBox(height: sp.sm),
        ],
      ],
    );
  }
}
