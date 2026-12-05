import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_mihomo_controller.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/core/services/network/ox_tailscale_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class NetworkProxyPage extends StatefulWidget {
  const NetworkProxyPage({super.key, required this.providers});

  final OxAppProviders providers;

  @override
  State<NetworkProxyPage> createState() => _NetworkProxyPageState();
}

class _NetworkProxyPageState extends State<NetworkProxyPage> {
  final _runtime = OxAppProxyRuntime.instance;

  late final TextEditingController _noProxyCtrl;
  late final TextEditingController _manualHostCtrl;
  late final TextEditingController _manualPortCtrl;
  late final TextEditingController _manualUserCtrl;
  late final TextEditingController _manualPassCtrl;
  late final TextEditingController _mihomoBinCtrl;
  late final TextEditingController _tsHostnameCtrl;
  late final TextEditingController _tsLoginServerCtrl;
  late final TextEditingController _tsAuthKeyCtrl;
  late final TextEditingController _tsExitNodeCtrl;

  OxProxyConnectivityResult? _connectivityResult;
  bool _testingConnectivity = false;
  bool _busyAction = false;
  String? _bannerNotice;

  @override
  void initState() {
    super.initState();
    final cfg = widget.providers.networkProxy;
    _noProxyCtrl = TextEditingController(text: cfg.noProxy);
    _manualHostCtrl = TextEditingController(text: cfg.host);
    _manualPortCtrl = TextEditingController(text: '${cfg.port}');
    _manualUserCtrl = TextEditingController(text: cfg.username);
    _manualPassCtrl = TextEditingController(text: cfg.password);
    _mihomoBinCtrl =
        TextEditingController(text: cfg.mihomo.binaryPathOverride ?? '');
    _tsHostnameCtrl = TextEditingController(text: cfg.tailscale.hostname);
    _tsLoginServerCtrl = TextEditingController(text: cfg.tailscale.loginServer);
    _tsAuthKeyCtrl = TextEditingController(text: cfg.tailscale.authKey);
    _tsExitNodeCtrl = TextEditingController(text: cfg.tailscale.exitNode);

    widget.providers.addListener(_onStateChanged);
    _runtime.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_onStateChanged);
    _runtime.removeListener(_onStateChanged);
    _noProxyCtrl.dispose();
    _manualHostCtrl.dispose();
    _manualPortCtrl.dispose();
    _manualUserCtrl.dispose();
    _manualPassCtrl.dispose();
    _mihomoBinCtrl.dispose();
    _tsHostnameCtrl.dispose();
    _tsLoginServerCtrl.dispose();
    _tsAuthKeyCtrl.dispose();
    _tsExitNodeCtrl.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  OxNetworkProxyConfig get _cfg => widget.providers.networkProxy;

  Future<void> _save(OxNetworkProxyConfig next, {String? notice}) async {
    setState(() {
      _busyAction = true;
      if (notice != null) _bannerNotice = notice;
    });
    try {
      await widget.providers.updateNetworkProxy(next);
    } finally {
      if (mounted) {
        setState(() => _busyAction = false);
      }
    }
  }

  Future<void> _testConnectivity() async {
    setState(() => _testingConnectivity = true);
    try {
      final result = await _runtime.testConnectivity();
      if (mounted) setState(() => _connectivityResult = result);
    } finally {
      if (mounted) setState(() => _testingConnectivity = false);
    }
  }

  Future<bool?> _showTwoFieldSheet({
    required String title,
    required TextEditingController nameCtrl,
    required TextEditingController valueCtrl,
    required String valueLabel,
    required String valueHint,
    required String confirmLabel,
    int valueMaxLines = 2,
    bool monoValue = false,
  }) =>
      OxSheet.show<bool>(
        context,
        title: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxTextField(
              controller: nameCtrl,
              label: '配置名称',
            ),
            const SizedBox(height: 12),
            OxTextField(
              controller: valueCtrl,
              label: valueLabel,
              hint: valueHint,
              minLines: valueMaxLines > 1 ? 2 : 1,
              maxLines: valueMaxLines,
              mono: monoValue,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OxButton(
                    label: '取消',
                    tone: OxButtonTone.secondary,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OxButton(
                    label: confirmLabel,
                    tone: OxButtonTone.primary,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Future<void> _importSubscriptionDialog() async {
    final nameCtrl = TextEditingController(text: '订阅配置');
    final urlCtrl = TextEditingController();
    final ok = await _showTwoFieldSheet(
      title: '导入订阅 URL',
      nameCtrl: nameCtrl,
      valueCtrl: urlCtrl,
      valueLabel: '订阅链接 (Clash YAML / Base64 / VLESS)',
      valueHint: 'https://...',
      confirmLabel: '拉取并导入',
      valueMaxLines: 2,
      monoValue: true,
    );
    if (ok != true) return;
    final url = urlCtrl.text.trim();
    if (url.isEmpty) return;

    setState(() {
      _busyAction = true;
      _bannerNotice = '正在拉取订阅…';
    });
    try {
      final fetched = await OxMihomoController.fetchSubscription(url);
      final id = 'sub_${DateTime.now().millisecondsSinceEpoch}';
      final profile = OxMihomoProfile(
        id: id,
        name: nameCtrl.text.trim().isEmpty ? '订阅配置' : nameCtrl.text.trim(),
        sourceType: fetched.sourceType,
        subscriptionUrl: url,
        rawYaml: fetched.rawYaml,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        uploadBytes: fetched.uploadBytes,
        downloadBytes: fetched.downloadBytes,
        totalBytes: fetched.totalBytes,
        expireMs: fetched.expireMs,
      );
      final nextProfiles = [..._cfg.mihomo.profiles, profile];
      await _save(
        _cfg.copyWith(
          mode: _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode,
          mihomo: _cfg.mihomo.copyWith(
            profiles: nextProfiles,
            activeProfileId: id,
          ),
        ),
        notice: '订阅导入成功：${profile.name}',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _bannerNotice = '订阅导入失败：$e');
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _importShareLinksDialog() async {
    final nameCtrl = TextEditingController(text: '节点链接导入');
    final linksCtrl = TextEditingController();
    final ok = await _showTwoFieldSheet(
      title: '导入分享链接 (VLESS / Trojan / SS / VMess / Hy2)',
      nameCtrl: nameCtrl,
      valueCtrl: linksCtrl,
      valueLabel: '分享链接（每行一条或 Base64）',
      valueHint: 'vless://uuid@host:443?security=reality&...#Node',
      confirmLabel: '解析并生成配置',
      valueMaxLines: 5,
      monoValue: true,
    );
    if (ok != true) return;
    try {
      final proxies = OxProxyLinkParser.parseShareInput(linksCtrl.text);
      final yaml = OxProxyLinkParser.buildMihomoYamlFromProxies(proxies);
      final id = 'links_${DateTime.now().millisecondsSinceEpoch}';
      final profile = OxMihomoProfile(
        id: id,
        name: nameCtrl.text.trim().isEmpty ? '节点链接导入' : nameCtrl.text.trim(),
        sourceType: 'shareLinks',
        rawYaml: yaml,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _save(
        _cfg.copyWith(
          mode: _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode,
          mihomo: _cfg.mihomo.copyWith(
            profiles: [..._cfg.mihomo.profiles, profile],
            activeProfileId: id,
          ),
        ),
        notice: '已解析 ${proxies.length} 个节点并设为当前配置',
      );
    } catch (e) {
      if (mounted) setState(() => _bannerNotice = '链接解析失败：$e');
    }
  }

  Future<void> _importRawYamlDialog() async {
    final nameCtrl = TextEditingController(text: '自定义 YAML');
    final yamlCtrl = TextEditingController();
    final ok = await _showTwoFieldSheet(
      title: '粘贴 Clash / Mihomo YAML',
      nameCtrl: nameCtrl,
      valueCtrl: yamlCtrl,
      valueLabel: 'YAML 内容',
      valueHint: 'proxies:\n  - name: ...',
      confirmLabel: '保存配置',
      valueMaxLines: 6,
      monoValue: true,
    );
    if (ok != true || yamlCtrl.text.trim().isEmpty) return;
    final id = 'yaml_${DateTime.now().millisecondsSinceEpoch}';
    final profile = OxMihomoProfile(
      id: id,
      name: nameCtrl.text.trim().isEmpty ? '自定义 YAML' : nameCtrl.text.trim(),
      sourceType: 'yaml',
      rawYaml: yamlCtrl.text.trim(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _save(
      _cfg.copyWith(
        mode: _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode,
        mihomo: _cfg.mihomo.copyWith(
          profiles: [..._cfg.mihomo.profiles, profile],
          activeProfileId: id,
        ),
      ),
      notice: '已保存配置：${profile.name}',
    );
  }

  Future<void> _refreshActiveSubscription(OxMihomoProfile profile) async {
    if (profile.subscriptionUrl.trim().isEmpty) return;
    setState(() {
      _busyAction = true;
      _bannerNotice = '正在更新订阅 ${profile.name}…';
    });
    try {
      final fetched =
          await OxMihomoController.fetchSubscription(profile.subscriptionUrl);
      final updated = profile.copyWith(
        rawYaml: fetched.rawYaml,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        uploadBytes: fetched.uploadBytes,
        downloadBytes: fetched.downloadBytes,
        totalBytes: fetched.totalBytes,
        expireMs: fetched.expireMs,
      );
      final nextProfiles = _cfg.mihomo.profiles
          .map((p) => p.id == profile.id ? updated : p)
          .toList();
      await _save(
        _cfg.copyWith(
          mihomo: _cfg.mihomo.copyWith(profiles: nextProfiles),
        ),
        notice: '订阅已更新：${profile.name}',
      );
    } catch (e) {
      if (mounted) setState(() => _bannerNotice = '订阅更新失败：$e');
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = OxThemeScope.of(context).colors;
    final cfg = _cfg;
    final showMihomo = cfg.mode == OxProxyMode.mihomo ||
        cfg.mode == OxProxyMode.tailscaleAndMihomo;
    final showTailscale = cfg.mode == OxProxyMode.tailscaleOnly ||
        cfg.mode == OxProxyMode.tailscaleAndMihomo;
    final showManual = cfg.mode == OxProxyMode.manual;

    return OxPageScaffold(
      title: '网络与代理',
      children: [
        _buildStatusCard(c, cfg),
        const SizedBox(height: 16),
        _buildModeCard(c, cfg),
        const SizedBox(height: 16),
        _buildScopesCard(c, cfg),
        if (showMihomo) ...[
          const SizedBox(height: 16),
          _buildMihomoCard(c, cfg),
        ],
        if (showTailscale) ...[
          const SizedBox(height: 16),
          _buildTailscaleCard(c, cfg),
        ],
        if (showManual) ...[
          const SizedBox(height: 16),
          _buildManualCard(c, cfg),
        ],
      ],
    );
  }

  Widget _buildStatusCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    final activeHttp = _runtime.activeHttpProxyUrl;
    final activeSocks = _runtime.activeSocksProxyUrl;
    final ts = _runtime.tailscale;
    final err = _runtime.lastError.isNotEmpty
        ? _runtime.lastError
        : (_runtime.mihomoSnapshot.lastError ?? '');

    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, size: 18, color: t.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '纯应用内用户态 · 不占用系统 VPN 槽位',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: t.inkPrimary,
                  ),
                ),
              ),
              if (_runtime.isReconciling || _busyAction)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '当前模式：${cfg.mode.label}',
            style: TextStyle(color: t.inkSecondary, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            '回环 HTTP 代理：${activeHttp ?? '未启用'}',
            style: TextStyle(color: t.inkSecondary, fontSize: 13),
          ),
          if (activeSocks != null) ...[
            const SizedBox(height: 2),
            Text(
              '回环 SOCKS5： $activeSocks',
              style: TextStyle(color: t.inkSecondary, fontSize: 13),
            ),
          ],
          if (ts != null && ts.isRunning) ...[
            const SizedBox(height: 2),
            Text(
              'Tailscale：${ts.backendState} · ${ts.tailscaleIp.isEmpty ? ts.magicDnsName : ts.tailscaleIp}'
              '${ts.advertisingExitNode ? ' · Exit Node 已广播' : ''}',
              style: TextStyle(color: t.inkSecondary, fontSize: 13),
            ),
          ],
          if (_bannerNotice != null && _bannerNotice!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _bannerNotice!,
              style: TextStyle(color: t.accent, fontSize: 12),
            ),
          ],
          if (err.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              err,
              style: TextStyle(color: t.danger, fontSize: 12),
            ),
            if (_runtime.mihomo.recentLogs.isNotEmpty) ...[
              const SizedBox(height: 4),
              SelectableText(
                _runtime.mihomo.recentLogs
                    .skip(
                      _runtime.mihomo.recentLogs.length > 5
                          ? _runtime.mihomo.recentLogs.length - 5
                          : 0,
                    )
                    .join('\n'),
                style: OxThemeScope.of(context).typography.mono.copyWith(
                  color: t.inkSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ],
          if (_connectivityResult != null) ...[
            const SizedBox(height: 8),
            Text(
              _connectivityResult!.ok
                  ? '连通性正常：HTTP ${_connectivityResult!.statusCode} (${_connectivityResult!.elapsedMs} ms)'
                  : '连通性失败：${_connectivityResult!.error ?? 'HTTP ${_connectivityResult!.statusCode}'}',
              style: TextStyle(
                color: _connectivityResult!.ok ? t.success : t.danger,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxButton(
                label: _testingConnectivity ? '测试中…' : '测试连通性',
                onPressed: _testingConnectivity ? null : _testConnectivity,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    final typo = OxThemeScope.of(context).typography;
    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('代理引擎模式', style: typo.sectionTitle),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in OxProxyMode.values)
                OxButton(
                  label: mode.label,
                  size: OxButtonSize.compact,
                  tone: cfg.mode == mode
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  onPressed: () => _save(cfg.copyWith(mode: mode)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScopesCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    final scopes = cfg.scopes;
    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '应用内生效范围',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: t.inkPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _switchRow(
            title: 'API 请求',
            subtitle: '模型请求、Web 搜索/抓取、OCR、语音、MCP HTTP、更新检查',
            value: scopes.apiRequests,
            onChanged: (v) => _save(
              cfg.copyWith(scopes: scopes.copyWith(apiRequests: v)),
            ),
          ),
          _switchRow(
            title: '本机 Shell',
            subtitle: 'shell_exec 与本机交互终端会话环境变量',
            value: scopes.shell,
            onChanged: (v) => _save(
              cfg.copyWith(scopes: scopes.copyWith(shell: v)),
            ),
          ),
          _switchRow(
            title: '容器 CLI',
            subtitle: 'Ubuntu proot 容器命令、容器终端与容器内 MCP',
            value: scopes.containerCli,
            onChanged: (v) => _save(
              cfg.copyWith(scopes: scopes.copyWith(containerCli: v)),
            ),
          ),
          _switchRow(
            title: '其他工具 (MCP / Host / 浏览器)',
            subtitle: '桌面 Host、本地 MCP stdio 与内嵌 Chromium',
            value: scopes.other,
            onChanged: (v) => _save(
              cfg.copyWith(scopes: scopes.copyWith(other: v)),
            ),
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _noProxyCtrl,
            label: '绕过列表 (NO_PROXY，逗号分隔)',
            hint: 'localhost,127.0.0.1,::1,100.64.0.0/10,.local',
            maxLines: 2,
            mono: true,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: '保存 NO_PROXY',
              onPressed: () => _save(
                cfg.copyWith(noProxy: _noProxyCtrl.text.trim()),
                notice: '已更新 NO_PROXY',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMihomoCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    final mihomoCfg = cfg.mihomo;
    final activeProfile = mihomoCfg.activeProfile;
    final snap = _runtime.mihomoSnapshot;
    final groups = snap.groups
        .where((g) => g.type.toLowerCase() != 'compatible')
        .toList();
    final activeGroupName = groups.any((g) => g.name == mihomoCfg.selectedGroup)
        ? mihomoCfg.selectedGroup
        : (groups.isNotEmpty ? groups.first.name : mihomoCfg.selectedGroup);
    final activeGroup =
        groups.where((g) => g.name == activeGroupName).firstOrNull;

    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Mihomo 代理面板（支持 VLESS / Reality / 订阅）',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: t.inkPrimary,
                  ),
                ),
              ),
              if (snap.running)
                Text(
                  snap.version.isNotEmpty ? snap.version : '运行中',
                  style: TextStyle(color: t.success, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 10),
          OxSegmentedControl<OxMihomoRuleMode>(
            items: [
              for (final rule in OxMihomoRuleMode.values)
                OxSegmentItem(value: rule, label: rule.label),
            ],
            selectedValue: mihomoCfg.ruleMode,
            onChanged: (rule) async {
              await _runtime.setMihomoRuleMode(rule);
              await _save(
                cfg.copyWith(mihomo: mihomoCfg.copyWith(ruleMode: rule)),
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxButton(
                label: '导入订阅 URL',
                onPressed: _importSubscriptionDialog,
              ),
              OxButton(
                label: '导入 vless:// 链接',
                onPressed: _importShareLinksDialog,
              ),
              OxButton(
                label: '粘贴 YAML',
                onPressed: _importRawYamlDialog,
              ),
            ],
          ),
          if (mihomoCfg.profiles.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '配置文件',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: t.inkSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            for (final (index, profile) in mihomoCfg.profiles.indexed)
              OxListTile(
                leading: Icon(
                  activeProfile?.id == profile.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 19,
                  color: activeProfile?.id == profile.id
                      ? t.accent
                      : t.inkSecondary,
                ),
                title: profile.name,
                subtitle: profile.subscriptionUrl.isNotEmpty
                    ? profile.subscriptionUrl
                    : profile.sourceType,
                showDivider: index + 1 < mihomoCfg.profiles.length,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (profile.subscriptionUrl.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.refresh, size: 19),
                        tooltip: '更新订阅',
                        onPressed: () => _refreshActiveSubscription(profile),
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 19),
                      tooltip: '删除配置',
                      onPressed: () {
                        final remaining = mihomoCfg.profiles
                            .where((p) => p.id != profile.id)
                            .toList();
                        _save(
                          cfg.copyWith(
                            mihomo: mihomoCfg.copyWith(
                              profiles: remaining,
                              activeProfileId: remaining.isNotEmpty
                                  ? remaining.first.id
                                  : null,
                              clearActiveProfileId: remaining.isEmpty,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                onTap: () => _save(
                  cfg.copyWith(
                    mihomo: mihomoCfg.copyWith(activeProfileId: profile.id),
                  ),
                ),
              ),
          ],
          if (groups.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  '代理组与节点',
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: t.inkSecondary,
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
                OxButton(
                  label: '刷新节点',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => _runtime.refreshMihomoSnapshot(),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in groups)
                  OxButton(
                    label: '${g.name} (${g.now})',
                    size: OxButtonSize.compact,
                    tone: g.name == activeGroupName
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => _save(
                      cfg.copyWith(
                        mihomo: mihomoCfg.copyWith(selectedGroup: g.name),
                      ),
                    ),
                  ),
              ],
            ),
            if (activeGroup != null) ...[
              const SizedBox(height: 8),
              for (final (index, nodeName) in activeGroup.all.indexed)
                OxListTile(
                  leading: Icon(
                    activeGroup.now == nodeName
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                    size: 18,
                    color: activeGroup.now == nodeName
                        ? t.accent
                        : t.inkSecondary,
                  ),
                  title: nodeName,
                  subtitle: snap.nodes[nodeName]?.type ?? '',
                  showDivider: index + 1 < activeGroup.all.length,
                  trailing: OxButton(
                    label: snap.nodes[nodeName]?.delayMs != null
                        ? '${snap.nodes[nodeName]!.delayMs} ms'
                        : '测速',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: () => _runtime.testMihomoNodeDelay(nodeName),
                  ),
                  onTap: () async {
                    await _runtime.selectMihomoNode(activeGroup.name, nodeName);
                    final updatedNodes =
                        Map<String, String>.from(mihomoCfg.selectedNodes)
                          ..[activeGroup.name] = nodeName;
                    await widget.providers.updateNetworkProxy(
                      cfg.copyWith(
                        mihomo: mihomoCfg.copyWith(selectedNodes: updatedNodes),
                      ),
                    );
                  },
                ),
            ],
          ],
          const SizedBox(height: 12),
          OxTextField(
            controller: _mihomoBinCtrl,
            label: 'ox-mihomo 内核路径覆盖（留空自动探测）',
            hint: '/path/to/ox-mihomo',
            mono: true,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: '保存内核路径',
              onPressed: () => _save(
                cfg.copyWith(
                  mihomo: mihomoCfg.copyWith(
                    binaryPathOverride: _mihomoBinCtrl.text.trim(),
                  ),
                ),
                notice: '已保存 Mihomo 内核路径',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTailscaleCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    final tsCfg = cfg.tailscale;
    final ts = _runtime.tailscale;
    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '内置 Tailscale (Userspace tsnet)',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: t.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          if (ts != null) ...[
            Text(
              '状态：${ts.backendState.isEmpty ? (ts.isRunning ? 'Running' : 'Stopped') : ts.backendState}',
              style: TextStyle(color: t.inkSecondary, fontSize: 13),
            ),
            if (ts.tailscaleIp.isNotEmpty)
              Text(
                'Tailscale IP：${ts.tailscaleIp} (${ts.magicDnsName})',
                style: TextStyle(color: t.inkSecondary, fontSize: 13),
              ),
            if (ts.authUrl.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(
                '登录授权链接：${ts.authUrl}',
                style: TextStyle(color: t.accent, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OxButton(
                    label: '在浏览器中打开登录',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.primary,
                    onPressed: () {
                      final uri = Uri.tryParse(ts.authUrl);
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                  ),
                  OxButton(
                    label: '复制登录链接',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: ts.authUrl)),
                  ),
                ],
              ),
            ] else if (ts.isRunning &&
                ts.backendState == 'NeedsLogin' &&
                ts is OxTailscaleService) ...[
              const SizedBox(height: 6),
              OxButton(
                label: '获取登录链接',
                size: OxButtonSize.compact,
                tone: OxButtonTone.secondary,
                onPressed: () => ts.triggerLogin(),
              ),
            ],
            if (ts.lastError.isNotEmpty)
              Text(
                ts.lastError,
                style: TextStyle(color: t.danger, fontSize: 12),
              ),
          ],
          const SizedBox(height: 8),
          _switchRow(
            title: 'Enable Exit Node',
            subtitle: '作为出口节点广播 (Advertise Exit Node，纯用户态)',
            value: tsCfg.enableExitNode,
            onChanged: (v) => _save(
              cfg.copyWith(tailscale: tsCfg.copyWith(enableExitNode: v)),
            ),
          ),
          _switchRow(
            title: '允许局域网直连 (Allow LAN Access)',
            value: tsCfg.allowLanAccess,
            onChanged: (v) => _save(
              cfg.copyWith(tailscale: tsCfg.copyWith(allowLanAccess: v)),
            ),
          ),
          _switchRow(
            title: '接受 Tailnet MagicDNS',
            value: tsCfg.acceptDns,
            onChanged: (v) => _save(
              cfg.copyWith(tailscale: tsCfg.copyWith(acceptDns: v)),
            ),
          ),
          OxTextField(
            controller: _tsHostnameCtrl,
            label: '节点主机名 (Hostname)',
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _tsLoginServerCtrl,
            label: '控制服务器 (Tailscale / Headscale URL)',
            mono: true,
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _tsAuthKeyCtrl,
            obscureText: true,
            label: 'Auth Key（可选，已加密存入凭据库）',
            hint: 'tskey-auth-...',
            mono: true,
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _tsExitNodeCtrl,
            label: '使用远端 Exit Node（IP 或节点名，留空则不经远端出口）',
          ),
          if (ts is OxTailscaleService && ts.exitNodeOptions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OxButton(
                  label: '不使用远端出口',
                  size: OxButtonSize.compact,
                  tone: tsCfg.exitNode.trim().isEmpty
                      ? OxButtonTone.primary
                      : OxButtonTone.secondary,
                  onPressed: () {
                    _tsExitNodeCtrl.text = '';
                    _save(cfg.copyWith(tailscale: tsCfg.copyWith(exitNode: '')));
                  },
                ),
                for (final peer in ts.exitNodeOptions)
                  OxButton(
                    label:
                        '${peer.hostName.isNotEmpty ? peer.hostName : peer.displayTarget}'
                        '${peer.online ? '' : ' (离线)'}',
                    size: OxButtonSize.compact,
                    tone: (tsCfg.exitNode.trim() == peer.displayTarget ||
                            tsCfg.exitNode.trim() == peer.hostName)
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () {
                      _tsExitNodeCtrl.text = peer.displayTarget;
                      _save(
                        cfg.copyWith(
                          tailscale:
                              tsCfg.copyWith(exitNode: peer.displayTarget),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxButton(
                label: '保存并应用 Tailscale',
                onPressed: () => _save(
                  cfg.copyWith(
                    tailscale: tsCfg.copyWith(
                      hostname: _tsHostnameCtrl.text.trim().isEmpty
                          ? 'orionekox'
                          : _tsHostnameCtrl.text.trim(),
                      loginServer: _tsLoginServerCtrl.text.trim().isEmpty
                          ? 'https://controlplane.tailscale.com'
                          : _tsLoginServerCtrl.text.trim(),
                      authKey: _tsAuthKeyCtrl.text.trim(),
                      exitNode: _tsExitNodeCtrl.text.trim(),
                    ),
                  ),
                  notice: '已应用 Tailscale 配置',
                ),
              ),
              if (ts != null && ts.isRunning)
                OxButton(
                  label: '注销节点',
                  onPressed: () async {
                    await ts.logout();
                    if (mounted) {
                      setState(() => _bannerNotice = '已注销当前 Tailscale 节点');
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualCard(OxColorTokens t, OxNetworkProxyConfig cfg) {
    return OxCard(
      chamfered: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '手动代理服务器',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: t.inkPrimary,
            ),
          ),
          const SizedBox(height: 10),
          OxSegmentedControl<OxProxyScheme>(
            items: [
              for (final scheme in OxProxyScheme.values)
                OxSegmentItem(
                  value: scheme,
                  label: scheme.name.toUpperCase(),
                ),
            ],
            selectedValue: cfg.scheme,
            onChanged: (scheme) => _save(cfg.copyWith(scheme: scheme)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: OxTextField(
                  controller: _manualHostCtrl,
                  label: '主机 / IP',
                  mono: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 1,
                child: OxTextField(
                  controller: _manualPortCtrl,
                  keyboardType: TextInputType.number,
                  label: '端口',
                  mono: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _manualUserCtrl,
            label: '用户名（可选）',
          ),
          const SizedBox(height: 8),
          OxTextField(
            controller: _manualPassCtrl,
            obscureText: true,
            label: '密码（可选，加密保存）',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: '保存并应用手动代理',
              onPressed: () {
                final port = int.tryParse(_manualPortCtrl.text.trim()) ?? 7890;
                _save(
                  cfg.copyWith(
                    host: _manualHostCtrl.text.trim().isEmpty
                        ? '127.0.0.1'
                        : _manualHostCtrl.text.trim(),
                    port: port.clamp(1, 65535),
                    username: _manualUserCtrl.text.trim(),
                    password: _manualPassCtrl.text,
                  ),
                  notice: '已应用手动代理',
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final c = OxThemeScope.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: c.inkPrimary, fontSize: 14)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: c.inkSecondary, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          OxSwitch(
            value: value,
            semanticLabel: title,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
