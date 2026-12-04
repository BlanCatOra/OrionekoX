import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart' show OxPageScaffold;
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/settings/phone_system_approval_sheet.dart';

class _ToolEntry {
  _ToolEntry({
    required this.name,
    required this.source,
    required this.permissions,
    this.enabled = true,
  });

  final String name;
  final String source;
  final List<String> permissions;
  bool enabled;
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key, this.providers, this.selected});

  final OxToolRegistration? selected;

  /// 全局状态容器；传入后显示真实工具注册表。
  final OxAppProviders? providers;

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  final _savingOperitTools = <String>{};

  /// 演示数据：仅在没有 providers 时使用。
  late final List<_ToolEntry> _demoTools = <_ToolEntry>[
    _ToolEntry(
      name: 'workspace_reader',
      source: '内置',
      permissions: <String>['读文件'],
    ),
    _ToolEntry(
      name: 'shell_runner',
      source: '内置',
      permissions: <String>['读文件', '写文件', '执行命令'],
      enabled: false,
    ),
    _ToolEntry(
      name: 'web_fetch_mcp',
      source: 'MCP · fetch-server',
      permissions: <String>['访问网络'],
    ),
    _ToolEntry(
      name: 'report_writing',
      source: 'Skill',
      permissions: <String>['读文件', '写文件'],
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onProvidersChanged);
  }

  @override
  void didUpdateWidget(ToolsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers) {
      oldWidget.providers?.removeListener(_onProvidersChanged);
      widget.providers?.addListener(_onProvidersChanged);
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    super.dispose();
  }

  void _onProvidersChanged() {
    if (mounted) setState(() {});
  }

  /// 真实工具列表；没有 providers 时用演示数据。
  List<OxToolSpec> get _liveTools =>
      widget.providers?.toolRegistry.tools ?? const <OxToolSpec>[];

  Future<void> _setTool(
    OxToolSpec tool, {
    bool? enabled,
    OxToolPolicy? policy,
  }) async {
    final providers = widget.providers;
    if (providers == null) return;
    if (providers.toolRegistry.byName(tool.name)?.registration !=
        tool.registration) {
      setState(() {});
      OxToast.show(context, '这项工具已移除或来源已更改。');
      return;
    }
    if (tool.source == OxToolSource.operit) {
      if (!_savingOperitTools.add(tool.name)) return;
      setState(() {});
      try {
        await providers.setOperitToolPolicy(
          tool,
          enabled: enabled,
          policy: policy,
        );
      } on FormatException catch (error) {
        if (mounted) OxToast.show(context, error.message);
      } on Exception {
        if (mounted) OxToast.show(context, '保存失败，请重试');
      } finally {
        _savingOperitTools.remove(tool.name);
        if (mounted) setState(() {});
      }
      return;
    }
    providers.revokeToolGrants(tool.name);
    if (enabled != null) providers.toolRegistry.setEnabled(tool.name, enabled);
    if (policy != null) providers.toolRegistry.setPolicy(tool.name, policy);
    providers.persistNow();
    if (tool.name == 'memory_search') providers.notifyMemoryChanged();
    setState(() {});
  }

  OxToolPolicy _nextPolicy(OxToolPolicy current) => switch (current) {
    OxToolPolicy.auto => OxToolPolicy.ask,
    OxToolPolicy.ask => OxToolPolicy.deny,
    OxToolPolicy.deny => OxToolPolicy.auto,
  };

  OxBadgeTone _permTone(String p) {
    if (p == '执行命令') return OxBadgeTone.danger;
    if (p == '写文件' || p == '访问网络') return OxBadgeTone.warning;
    return OxBadgeTone.neutral;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    if (widget.selected case final target?) {
      final tool = widget.providers?.toolRegistry.byName(target.name);
      return OxPageScaffold(
        title: '工具设置',
        children: [
          if (tool != null && tool.registration == target)
            _buildTool(t, tool)
          else
            OxEmptyState(
              title: '这项工具已移除或来源已更改',
              actionHint: '返回搜索查看当前登记的工具。',
              actionLabel: '返回搜索',
              onAction: () => OxTopBarBackAction.popContext(context),
            ),
        ],
      );
    }

    final totalToolCount = widget.providers == null
        ? _demoTools.length
        : _liveTools.length;
    final enabledToolCount = widget.providers == null
        ? _demoTools.where((tool) => tool.enabled).length
        : _liveTools.where((tool) => tool.enabled).length;
    final guardedToolCount = widget.providers == null
        ? _demoTools.where((tool) => tool.permissions.contains('执行命令')).length
        : _liveTools.where((tool) => tool.policy != OxToolPolicy.auto).length;
    final isDark = t.brightness == Brightness.dark;
    final liveMcpServers = widget.providers?.mcpServers;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OxGlassMetricTile(
                          eyebrow: '已启用工具',
                          value: '$enabledToolCount/$totalToolCount',
                          caption: '已启用工具边界',
                          leadingIcon: Icons.build_circle_outlined,
                          backgroundColor: c.surfaceElevated,
                          foregroundColor: c.contentPrimary,
                          mutedColor: c.contentSecondary,
                          accentColor: c.brandPrimary,
                          isDark: isDark,
                        ),
                      ),
                      SizedBox(width: sp.sm),
                      Expanded(
                        child: OxGlassMetricTile(
                          eyebrow: '高危守护',
                          value: '$guardedToolCount',
                          caption: '需确认或受限策略',
                          leadingIcon: Icons.shield_outlined,
                          backgroundColor: c.surfaceElevated,
                          foregroundColor: c.contentPrimary,
                          mutedColor: c.contentSecondary,
                          accentColor: c.statusWarning,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: sp.sectionGap),
                  Text('可用工具与权限边界', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  if (widget.providers == null)
                    ..._demoTools.map((tool) => _buildDemoTool(t, tool))
                  else if (_liveTools.isEmpty)
                    OxEmptyState(
                      title: '尚无已登记工具',
                      actionHint: '工具在首次连接后端或加载 MCP 服务器后出现。',
                      actionLabel: '返回',
                      onAction: () => Navigator.of(context).maybePop(),
                    )
                  else
                    ..._liveTools.map((tool) => _buildTool(t, tool)),
                  SizedBox(height: sp.sectionGap),
                  if (widget.providers case final app?) ...[
                    _buildSharedToolsSection(t, app),
                    SizedBox(height: sp.sectionGap),
                  ],
                  Text('MCP 服务器', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  if (liveMcpServers == null)
                    OxMaterialBevelFrame(
                      backgroundColor: c.surfaceElevated,
                      borderRadius: t.radius.lg,
                      isDark: isDark,
                      padding: EdgeInsets.zero,
                      child: OxListTile(
                        leading: Icon(
                          Icons.dns_outlined,
                          size: 19,
                          color: c.inkMuted,
                        ),
                        title: 'fetch-server (stdio)',
                        subtitle: 'uvx mcp-server-fetch · 演示节点',
                        trailing: const OxBadge(
                          label: '在线',
                          tone: OxBadgeTone.success,
                        ),
                        showDivider: false,
                        onTap: () {},
                      ),
                    )
                  else if (liveMcpServers.isEmpty)
                    OxMaterialBevelFrame(
                      backgroundColor: c.surfaceElevated,
                      borderRadius: t.radius.lg,
                      isDark: isDark,
                      padding: EdgeInsets.all(sp.md),
                      child: Row(
                        children: [
                          Icon(Icons.dns_outlined, size: 19, color: c.inkMuted),
                          SizedBox(width: sp.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '尚未配置 MCP 服务器',
                                  style: t.typography.cardTitle.copyWith(
                                    fontSize: t.typography.sp(14, max: 19.3),
                                  ),
                                ),
                                SizedBox(height: sp.xs / 2),
                                Text(
                                  '前往 设置 → MCP 服务器 接入本地 stdio 或远端工具服务。',
                                  style: t.typography.bodyMuted,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    OxMaterialBevelFrame(
                      backgroundColor: c.surfaceElevated,
                      borderRadius: t.radius.lg,
                      isDark: isDark,
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < liveMcpServers.length; i++)
                            OxListTile(
                              leading: Icon(
                                Icons.dns_outlined,
                                size: 19,
                                color: liveMcpServers[i].enabled
                                    ? c.brandPrimary
                                    : c.inkMuted,
                              ),
                              title: liveMcpServers[i].name,
                              subtitle: <String>[
                                liveMcpServers[i].command,
                                ...liveMcpServers[i].arguments,
                              ].join(' ').trim(),
                              trailing: OxBadge(
                                label: liveMcpServers[i].enabled
                                    ? '已启用'
                                    : '已停用',
                                tone: liveMcpServers[i].enabled
                                    ? OxBadgeTone.success
                                    : OxBadgeTone.neutral,
                              ),
                              showDivider: i < liveMcpServers.length - 1,
                              onTap: () {},
                            ),
                        ],
                      ),
                    ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _sharedCapabilityLabels = <(String, String)>[
    ('web_search', '网页搜索'),
    ('web_fetch', '网页读取'),
    ('ocr', '图片 OCR'),
    ('stt', '语音识别（STT）'),
    ('tts', '语音合成（TTS）'),
  ];

  Widget _buildSharedToolsSection(OxThemeTokens t, OxAppProviders app) {
    final c = t.colors;
    final sp = t.spacing;
    final candidates = app.officialDeepSeekProviders;
    final active = app.sharedToolProvider;
    final caps = app.sharedToolCapabilities;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('共享工具服务', style: t.typography.sectionTitle),
        SizedBox(height: sp.xs),
        Text(
          '启用后，其他模型调用对应工具时会消耗该 DeepSeek 账户余额，并向 DeepSeek 发送搜索词、网页地址、图片或音频；默认关闭。',
          style: t.typography.bodyMuted,
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (candidates.isEmpty)
                Text(
                  '尚未配置已填密钥的 DeepSeek 官方 Provider（api.deepseek.com）。',
                  style: t.typography.bodyMuted,
                )
              else ...[
                Wrap(
                  spacing: sp.xs,
                  runSpacing: sp.xs,
                  children: [
                    OxButton(
                      label: '关闭',
                      tone: active == null
                          ? OxButtonTone.primary
                          : OxButtonTone.secondary,
                      onPressed: () => app.setSharedToolProvider(
                        providerId: '',
                        capabilities: const {},
                      ),
                    ),
                    for (final p in candidates)
                      OxButton(
                        label: p.name,
                        tone: active?.id == p.id
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => app.setSharedToolProvider(
                          providerId: p.id,
                          capabilities: active?.id == p.id
                              ? caps
                              : OxAppProviders.sharedDeepSeekCapabilities,
                        ),
                      ),
                  ],
                ),
                if (active != null) ...[
                  SizedBox(height: sp.sm),
                  for (final entry in _sharedCapabilityLabels)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: sp.xs / 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(entry.$2, style: t.typography.body),
                          ),
                          Switch(
                            activeThumbColor: c.brandPrimary,
                            value: caps.contains(entry.$1),
                            onChanged: (enabled) {
                              final next = Set<String>.of(caps);
                              if (enabled) {
                                next.add(entry.$1);
                              } else {
                                next.remove(entry.$1);
                              }
                              app.setSharedToolProvider(
                                providerId: active.id,
                                capabilities: next,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTool(OxThemeTokens t, OxToolSpec tool) {
    final sp = t.spacing;
    final providers = widget.providers;
    final phoneSystem = tool.source == OxToolSource.builtin &&
        tool.name == OxPhoneSystemTool.name && OxSystemAssistant.isAndroid;
    final displayPolicy = providers != null &&
        providers.hasFullToolGrant(providers.currentAgentId, tool)
        ? OxToolPolicy.auto : tool.displayPolicy;
    final systemAgent = phoneSystem
        ? providers?.activeAgentById(providers.currentAgentId)
        : null;
    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.selected != null ||
                            tool.source == OxToolSource.operit ||
                            tool.mcpLabel.isNotEmpty
                        ? tool.displayName
                        : [
                            tool.name,
                            tool.source.label,
                            if (tool.server.isNotEmpty) tool.server,
                          ].join(' · '),
                    style: t.typography.cardTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OxButton(
                  label: tool.switchLabel,
                  tone: tool.enabled
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  onPressed: _savingOperitTools.contains(tool.name)
                      ? null
                      : () => _setTool(tool, enabled: !tool.enabled),
                ),
              ],
            ),
            if (widget.selected != null || tool.packageName.isNotEmpty)
              Text(
                widget.selected != null ? tool.displaySource : tool.packageName,
                style: t.typography.bodyMuted,
              ),
            SizedBox(height: sp.xs),
            Text(tool.description, style: t.typography.bodyMuted),
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.xs + 2,
              runSpacing: sp.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!phoneSystem || tool.policy == OxToolPolicy.deny)
                  OxButton(
                    label: phoneSystem
                        ? '解除全局禁止'
                        : '策略：${displayPolicy.label}',
                    tone: tool.policy == OxToolPolicy.deny
                        ? OxButtonTone.secondary
                        : OxButtonTone.ghost,
                    onPressed: _savingOperitTools.contains(tool.name)
                        ? null
                        : () => _setTool(
                            tool,
                            policy: phoneSystem
                                ? OxToolPolicy.ask
                                : _nextPolicy(displayPolicy),
                          ),
                  ),
                if (systemAgent != null && !providers!.agentUsesHarness(systemAgent))
                  OxButton(
                    label: '系统操作审批',
                    tone: OxButtonTone.ghost,
                    onPressed: () => showPhoneSystemApprovals(
                      context, providers, systemAgent.id,
                    ),
                  ),
                if (tool.source == OxToolSource.operit ||
                    tool.mcpLabel.isNotEmpty)
                  OxButton(
                    label: '调用信息',
                    tone: OxButtonTone.ghost,
                    onPressed: () => OxSheet.show<void>(
                      context,
                      title: '调用信息',
                      child: SelectableText('${tool.name}\n${tool.server}'),
                    ),
                  ),
                if (widget.selected != null && tool.permissions.isEmpty)
                  Text(tool.permissionLabel, style: t.typography.bodyMuted),
                ...tool.permissions.map(
                  (p) => OxBadge(label: p, tone: _permTone(p)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 演示工具卡片：只在没有 providers 时使用。
  Widget _buildDemoTool(OxThemeTokens t, _ToolEntry tool) {
    final sp = t.spacing;
    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${tool.name} · ${tool.source}',
                    style: t.typography.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OxButton(
                  label: tool.enabled ? '已启用' : '已停用',
                  tone: tool.enabled
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  onPressed: () => setState(() => tool.enabled = !tool.enabled),
                ),
              ],
            ),
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.xs + 2,
              runSpacing: sp.xs,
              children: tool.permissions
                  .map((p) => OxBadge(label: p, tone: _permTone(p)))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = ConstrainedBox(
      constraints: BoxConstraints(minHeight: sp.topBarHeight),
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '工具与 MCP',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '权限按能力显式标注',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        decoration: BoxDecoration(
          color: c.actionSurface,
          border: Border(
            bottom: BorderSide(color: c.border.withValues(alpha: 0.78)),
          ),
        ),
        child: inner,
      ),
    );
  }
}
