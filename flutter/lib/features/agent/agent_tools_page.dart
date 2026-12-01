import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/phone_system_approval_sheet.dart';

class AgentToolsPage extends StatefulWidget {
  const AgentToolsPage({
    super.key,
    required this.providers,
    required this.agentId,
  });

  final OxAppProviders providers;
  final String agentId;

  @override
  State<AgentToolsPage> createState() => _AgentToolsPageState();
}

class _AgentToolsPageState extends State<AgentToolsPage> {
  late final _original = widget.providers.activeAgentById(widget.agentId);
  late final _disabled = <String>{...?_original?.disabledTools};
  late String _policy = _original?.toolPolicy ?? 'auto';
  bool _saving = false;

  Future<void> _save() async {
    final before = _original;
    if (_saving || before == null) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.providers.saveAgentProfile(
        before,
        before.copyWith(
          disabledTools: Set.unmodifiable(_disabled),
          toolPolicy: _policy,
        ),
      );
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      if (saved) {
        Navigator.of(context).pop();
      } else {
        OxToast.show(context, '工具设置未保存，请重试');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _tool(
    OxToolSpec tool, {
    bool sharedMemory = false,
    bool systemApproval = false,
    required bool divider,
  }) {
    final t = OxThemeScope.of(context);
    final blocked = !tool.enabled || tool.policy == OxToolPolicy.deny;
    final ask = tool.displayPolicy == OxToolPolicy.ask;
    final canToggle = !blocked && _policy != 'never' && !(sharedMemory && ask);
    final status = switch ((
      tool.enabled,
      tool.policy,
      sharedMemory && ask,
      ask,
    )) {
      (false, _, _, _) => '全局已停用',
      (_, OxToolPolicy.deny, _, _) => '全局策略禁止使用',
      (_, _, true, _) => '全局要求逐次确认，无法自动共享记忆',
      (_, _, _, true) when !systemApproval => '调用前确认',
      _ => null,
    };
    final subtitle = [
      if (tool.packageName.isNotEmpty) tool.packageName,
      ?status,
    ].join(' · ');
    return OxListTile(
      title: systemApproval ? '系统操作审批' : tool.displayName,
      subtitle: subtitle.isEmpty ? null : subtitle,
      showChevron: systemApproval || tool.description.trim().isNotEmpty,
      showDivider: divider,
      onTap: _saving
          ? null
          : systemApproval
          ? () => showPhoneSystemApprovals(
              context,
              widget.providers,
              widget.agentId,
            )
          : tool.description.trim().isEmpty
          ? null
          : () => OxSheet.show<void>(
              context,
              title: tool.displayName,
              child: SelectableText(tool.description, style: t.typography.body),
            ),
      trailing: OxSwitch(
        value: canToggle && !tool.disabledFor(_disabled),
        semanticLabel: systemApproval
            ? '启用系统操作'
            : tool.packageName.isEmpty
            ? tool.displayName
            : '${tool.packageName} · ${tool.displayName}',
        onChanged: !canToggle || _saving
            ? null
            : (enabled) => setState(() {
                if (enabled) {
                  _disabled.removeAll([tool.name, tool.agentPreferenceKey]);
                } else {
                  _disabled.add(tool.agentPreferenceKey);
                }
              }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.providers,
    builder: (context, _) {
      final app = widget.providers;
      final agent = app.activeAgentById(widget.agentId);
      if (agent == null) {
        return const OxPageScaffold(
          title: '本机工具',
          children: [Text('此 Agent 已归档或移除')],
        );
      }
      final t = OxThemeScope.of(context);
      final harness = app.agentUsesHarness(agent);
      final tools = [
        for (final tool in app.registeredForAgent(agent.id))
          if (tool.source != OxToolSource.mcp &&
              (!harness ||
                  (tool.source == OxToolSource.builtin &&
                      tool.name == 'memory_search')))
            tool,
      ];
      final phoneSystem = tools
          .where(
            (tool) =>
                tool.source == OxToolSource.builtin &&
                tool.name == OxPhoneSystemTool.name,
          )
          .firstOrNull;
      tools.remove(phoneSystem);
      final showSystemApproval =
          phoneSystem != null && OxSystemAssistant.isAndroid;
      return OxPageScaffold(
        title: '本机工具',
        trailing: OxButton(
          label: '保存',
          tone: OxButtonTone.tintedCapsule,
          size: OxButtonSize.compact,
          onPressed: _saving ? null : _save,
        ),
        children: [
          OxSectionHeader(title: agent.name),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '允许 Agent 调用工具',
                  showDivider: showSystemApproval,
                  trailing: OxSwitch(
                    value: _policy != 'never',
                    semanticLabel: '启用 Agent 工具',
                    onChanged: _saving
                        ? null
                        : (enabled) => setState(
                            () => _policy = enabled ? 'auto' : 'never',
                          ),
                  ),
                ),
                if (showSystemApproval)
                  _tool(phoneSystem, systemApproval: true, divider: false),
              ],
            ),
          ),
          if (tools.isNotEmpty) ...[
            OxSectionHeader(
              title: harness ? 'Harness 本机记忆工具' : '工具',
              topPadding: t.spacing.lg,
            ),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, tool) in tools.indexed)
                    _tool(
                      tool,
                      sharedMemory: harness,
                      divider: i + 1 < tools.length,
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}
