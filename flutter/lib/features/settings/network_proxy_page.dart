import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_mihomo_controller.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/core/services/network/ox_tailscale_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

class NetworkProxyPage extends StatefulWidget {
  const NetworkProxyPage({super.key, required this.providers});

  final OxAppProviders providers;

  @override
  State<NetworkProxyPage> createState() => _NetworkProxyPageState();
}

class _NetworkProxyPageState extends State<NetworkProxyPage> {
  final _runtime = OxAppProxyRuntime.instance;

  late final TextEditingController _manualHostCtrl;
  late final TextEditingController _manualPortCtrl;
  late final TextEditingController _manualUserCtrl;
  late final TextEditingController _manualPassCtrl;

  OxProxyConnectivityResult? _connectivityResult;
  bool _testingConnectivity = false;
  bool _busyAction = false;
  bool _showManualAuth = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.providers.networkProxy;
    _manualHostCtrl = TextEditingController(text: cfg.host);
    _manualPortCtrl = TextEditingController(text: '${cfg.port}');
    _manualUserCtrl = TextEditingController(text: cfg.username);
    _manualPassCtrl = TextEditingController(text: cfg.password);
    _showManualAuth = cfg.username.isNotEmpty || cfg.password.isNotEmpty;

    widget.providers.addListener(_onStateChanged);
    _runtime.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_onStateChanged);
    _runtime.removeListener(_onStateChanged);
    _manualHostCtrl.dispose();
    _manualPortCtrl.dispose();
    _manualUserCtrl.dispose();
    _manualPassCtrl.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  OxNetworkProxyConfig get _cfg => widget.providers.networkProxy;

  Future<void> _save(OxNetworkProxyConfig next, {String? toast}) async {
    setState(() => _busyAction = true);
    try {
      await widget.providers.updateNetworkProxy(next);
      if (toast != null && mounted) {
        OxToast.show(context, toast);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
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

  Future<({String name, String value})?> _showImportSheet({
    required String title,
    required String defaultName,
    required String nameHint,
    required String valueLabel,
    required String valueHint,
    required String confirmLabel,
    int valueMaxLines = 3,
  }) async {
    final nameCtrl = TextEditingController();
    final valueCtrl = TextEditingController();
    final ok = await OxSheet.show<bool>(
      context,
      title: title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            controller: nameCtrl,
            label: '配置名称（可选）',
            hint: nameHint,
          ),
          const SizedBox(height: 12),
          OxTextField(
            controller: valueCtrl,
            label: valueLabel,
            hint: valueHint,
            minLines: valueMaxLines > 1 ? 2 : 1,
            maxLines: valueMaxLines,
            mono: true,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OxButton(
              label: '从剪贴板粘贴',
              icon: Icons.content_paste_rounded,
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text case final text? when text.trim().isNotEmpty) {
                  valueCtrl.text = text.trim();
                }
              },
            ),
          ),
          const SizedBox(height: 12),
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
    final name = nameCtrl.text.trim();
    final value = valueCtrl.text.trim();
    nameCtrl.dispose();
    valueCtrl.dispose();
    if (ok != true || value.isEmpty) return null;
    return (name: name.isEmpty ? '' : name, value: value);
  }

  Future<void> _importSubscription() async {
    final input = await _showImportSheet(
      title: '导入订阅 URL',
      defaultName: '订阅配置',
      nameHint: '留空则自动识别订阅名称',
      valueLabel: '订阅链接 (Clash YAML / Base64 / VLESS)',
      valueHint: 'https://...',
      confirmLabel: '拉取并导入',
      valueMaxLines: 2,
    );
    if (input == null) return;

    setState(() => _busyAction = true);
    try {
      final fetched = await OxMihomoController.fetchSubscription(input.value);
      final id = 'sub_${DateTime.now().millisecondsSinceEpoch}';
      final resolvedName = input.name.isNotEmpty
          ? input.name
          : (fetched.suggestedName?.isNotEmpty == true
                ? fetched.suggestedName!
                : '订阅配置');
      final profile = OxMihomoProfile(
        id: id,
        name: resolvedName,
        sourceType: fetched.sourceType,
        subscriptionUrl: input.value,
        rawYaml: fetched.rawYaml,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        uploadBytes: fetched.uploadBytes,
        downloadBytes: fetched.downloadBytes,
        totalBytes: fetched.totalBytes,
        expireMs: fetched.expireMs,
      );
      final nextMode =
          _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode;
      await _save(
        _cfg.copyWith(
          mode: nextMode,
          mihomo: _cfg.mihomo.copyWith(
            profiles: [..._cfg.mihomo.profiles, profile],
            activeProfileId: id,
          ),
        ),
        toast: '已导入「$resolvedName」',
      );
    } catch (e) {
      if (mounted) {
        OxToast.show(context, '订阅导入失败：$e', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _importShareLinks() async {
    final input = await _showImportSheet(
      title: '导入节点分享链接',
      defaultName: '节点链接导入',
      nameHint: '例如：自用节点',
      valueLabel: '分享链接 (VLESS / Trojan / SS / VMess / Hy2)',
      valueHint: 'vless://uuid@host:443?security=reality&...#Node',
      confirmLabel: '解析并启用',
      valueMaxLines: 5,
    );
    if (input == null) return;

    try {
      final proxies = OxProxyLinkParser.parseShareInput(input.value);
      final yaml = OxProxyLinkParser.buildMihomoYamlFromProxies(proxies);
      final id = 'links_${DateTime.now().millisecondsSinceEpoch}';
      final profile = OxMihomoProfile(
        id: id,
        name: input.name.isNotEmpty ? input.name : '节点链接 (${proxies.length})',
        sourceType: 'shareLinks',
        rawYaml: yaml,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      final nextMode =
          _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode;
      await _save(
        _cfg.copyWith(
          mode: nextMode,
          mihomo: _cfg.mihomo.copyWith(
            profiles: [..._cfg.mihomo.profiles, profile],
            activeProfileId: id,
          ),
        ),
        toast: '已解析 ${proxies.length} 个节点并设为当前配置',
      );
    } catch (e) {
      if (mounted) {
        OxToast.show(context, '链接解析失败：$e', tone: OxToastTone.error);
      }
    }
  }

  Future<void> _importRawYaml() async {
    final input = await _showImportSheet(
      title: '粘贴 Clash / Mihomo YAML',
      defaultName: '自定义 YAML',
      nameHint: '例如：自定义规则配置',
      valueLabel: 'YAML 内容',
      valueHint: 'proxies:\n  - name: ...',
      confirmLabel: '保存并启用',
      valueMaxLines: 6,
    );
    if (input == null) return;

    final id = 'yaml_${DateTime.now().millisecondsSinceEpoch}';
    final profile = OxMihomoProfile(
      id: id,
      name: input.name.isNotEmpty ? input.name : '自定义 YAML',
      sourceType: 'yaml',
      rawYaml: input.value,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final nextMode =
        _cfg.mode == OxProxyMode.off ? OxProxyMode.mihomo : _cfg.mode;
    await _save(
      _cfg.copyWith(
        mode: nextMode,
        mihomo: _cfg.mihomo.copyWith(
          profiles: [..._cfg.mihomo.profiles, profile],
          activeProfileId: id,
        ),
      ),
      toast: '已保存配置「${profile.name}」',
    );
  }

  Future<void> _refreshActiveSubscription(OxMihomoProfile profile) async {
    if (profile.subscriptionUrl.trim().isEmpty) return;
    setState(() => _busyAction = true);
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
        toast: '已更新订阅「${profile.name}」',
      );
    } catch (e) {
      if (mounted) {
        OxToast.show(context, '订阅更新失败：$e', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _openGroupNodesSheet(
    OxMihomoProxyGroupInfo group,
  ) async {
    await OxSheet.show<void>(
      context,
      title: group.name,
      bodyHandlesScroll: true,
      child: _MihomoGroupNodesSheet(
        groupName: group.name,
        runtime: _runtime,
        providers: widget.providers,
      ),
    );
  }

  Future<void> _openTailscaleExitNodeSheet(OxNetworkProxyConfig cfg) async {
    final tsCfg = cfg.tailscale;
    final ctrl = TextEditingController(text: tsCfg.exitNode);
    final ts = _runtime.tailscale;
    final peers = ts is OxTailscaleService ? ts.exitNodeOptions : const <OxTailscalePeer>[];

    await OxSheet.show<void>(
      context,
      title: '远端出口节点 (Exit Node)',
      bodyHandlesScroll: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            controller: ctrl,
            label: '指定 Exit Node IP 或节点名',
            hint: '留空表示不经远端出口',
            mono: true,
          ),
          if (peers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '可用节点',
              style: OxThemeScope.of(context).typography.label,
            ),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: OxCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        title: '不使用远端出口',
                        leading: Icon(
                          ctrl.text.trim().isEmpty
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 18,
                        ),
                        showDivider: peers.isNotEmpty,
                        onTap: () {
                          Navigator.of(context).pop();
                          _save(
                            cfg.copyWith(tailscale: tsCfg.copyWith(exitNode: '')),
                            toast: '已关闭远端 Exit Node',
                          );
                        },
                      ),
                      for (final (i, peer) in peers.indexed)
                        OxListTile(
                          title: peer.hostName.isNotEmpty
                              ? peer.hostName
                              : peer.displayTarget,
                          subtitle:
                              '${peer.displayTarget} · ${peer.online ? '在线' : '离线'}',
                          leading: Icon(
                            (tsCfg.exitNode.trim() == peer.displayTarget ||
                                    tsCfg.exitNode.trim() == peer.hostName)
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 18,
                          ),
                          showDivider: i + 1 < peers.length,
                          onTap: () {
                            Navigator.of(context).pop();
                            _save(
                              cfg.copyWith(
                                tailscale:
                                    tsCfg.copyWith(exitNode: peer.displayTarget),
                              ),
                              toast: '已切换到 ${peer.hostName.isNotEmpty ? peer.hostName : peer.displayTarget}',
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          OxButton(
            label: '保存 Exit Node 设置',
            expanded: true,
            tone: OxButtonTone.primary,
            onPressed: () {
              final target = ctrl.text.trim();
              Navigator.of(context).pop();
              _save(
                cfg.copyWith(tailscale: tsCfg.copyWith(exitNode: target)),
                toast: target.isEmpty ? '已关闭远端 Exit Node' : '已设置 Exit Node',
              );
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openTailscaleIdentitySheet(OxNetworkProxyConfig cfg) async {
    final tsCfg = cfg.tailscale;
    final hostCtrl = TextEditingController(text: tsCfg.hostname);
    final serverCtrl = TextEditingController(text: tsCfg.loginServer);
    final authCtrl = TextEditingController(text: tsCfg.authKey);

    final ok = await OxSheet.show<bool>(
      context,
      title: '节点与服务器设置',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            controller: hostCtrl,
            label: '节点主机名 (Hostname)',
            hint: 'orionekox',
          ),
          const SizedBox(height: 12),
          OxTextField(
            controller: serverCtrl,
            label: '控制服务器 (Tailscale / Headscale URL)',
            hint: 'https://controlplane.tailscale.com',
            mono: true,
          ),
          const SizedBox(height: 12),
          OxTextField(
            controller: authCtrl,
            obscureText: true,
            label: 'Auth Key（可选，已加密存入凭据库）',
            hint: 'tskey-auth-...',
            mono: true,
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
                  label: '保存并应用',
                  tone: OxButtonTone.primary,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final hostname = hostCtrl.text.trim();
    final server = serverCtrl.text.trim();
    final auth = authCtrl.text.trim();
    hostCtrl.dispose();
    serverCtrl.dispose();
    authCtrl.dispose();
    if (ok != true) return;

    await _save(
      cfg.copyWith(
        tailscale: tsCfg.copyWith(
          hostname: hostname.isEmpty ? 'orionekox' : hostname,
          loginServer:
              server.isEmpty ? 'https://controlplane.tailscale.com' : server,
          authKey: auth,
        ),
      ),
      toast: '已应用 Tailscale 节点设置',
    );
  }

  Future<void> _openNoProxySheet(OxNetworkProxyConfig cfg) async {
    final ctrl = TextEditingController(text: cfg.noProxy);
    final ok = await OxSheet.show<bool>(
      context,
      title: '绕过地址 (NO_PROXY)',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            controller: ctrl,
            label: '逗号分隔的域名、IP 或 CIDR',
            hint: 'localhost,127.0.0.1,::1,100.64.0.0/10,.local',
            minLines: 2,
            maxLines: 4,
            mono: true,
          ),
          const SizedBox(height: 16),
          OxButton(
            label: '保存绕过列表',
            expanded: true,
            tone: OxButtonTone.primary,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final next = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true) {
      await _save(cfg.copyWith(noProxy: next), toast: '已更新绕过地址列表');
    }
  }

  Future<void> _openAdvancedDiagnosticsSheet(OxNetworkProxyConfig cfg) async {
    final binCtrl =
        TextEditingController(text: cfg.mihomo.binaryPathOverride ?? '');
    final logs = _runtime.mihomo.recentLogs;
    final err = _runtime.lastError.isNotEmpty
        ? _runtime.lastError
        : (_runtime.mihomoSnapshot.lastError ?? '');

    await OxSheet.show<void>(
      context,
      title: '高级与内核日志',
      bodyHandlesScroll: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            controller: binCtrl,
            label: 'ox-mihomo 内核路径覆盖（留空自动探测）',
            hint: '/path/to/ox-mihomo',
            mono: true,
          ),
          const SizedBox(height: 10),
          OxButton(
            label: '保存内核路径',
            tone: OxButtonTone.secondary,
            onPressed: () {
              final path = binCtrl.text.trim();
              Navigator.of(context).pop();
              _save(
                cfg.copyWith(
                  mihomo: cfg.mihomo.copyWith(binaryPathOverride: path),
                ),
                toast: '已保存内核路径设置',
              );
            },
          ),
          if (err.isNotEmpty || logs.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '运行诊断与最近日志',
                    style: OxThemeScope.of(context).typography.sectionTitle,
                  ),
                ),
                OxButton(
                  label: '复制',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    final full = [if (err.isNotEmpty) 'ERROR: $err', ...logs]
                        .join('\n');
                    Clipboard.setData(ClipboardData(text: full));
                    OxToast.show(context, '已复制诊断日志');
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: OxCard(
                  child: SelectableText(
                    [if (err.isNotEmpty) '错误：$err', ...logs].join('\n'),
                    style: OxThemeScope.of(context).typography.mono.copyWith(
                          color: OxThemeScope.of(context).colors.contentPrimary,
                          fontSize: 12,
                        ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    binCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final cfg = _cfg;
    final showMihomo = cfg.mode == OxProxyMode.mihomo ||
        cfg.mode == OxProxyMode.tailscaleAndMihomo;
    final showTailscale = cfg.mode == OxProxyMode.tailscaleOnly ||
        cfg.mode == OxProxyMode.tailscaleAndMihomo;
    final showManual = cfg.mode == OxProxyMode.manual;

    return OxPageScaffold(
      title: '网络与代理',
      children: [
        _buildStatusCard(t, cfg),
        OxSectionHeader(title: '代理模式', topPadding: sp.lg),
        _buildModeCard(t, cfg),
        if (showMihomo) ...[
          SizedBox(height: sp.lg),
          _buildMihomoWorkspace(t, cfg),
        ],
        if (showTailscale) ...[
          SizedBox(height: sp.lg),
          _buildTailscaleWorkspace(t, cfg),
        ],
        if (showManual) ...[
          SizedBox(height: sp.lg),
          _buildManualWorkspace(t, cfg),
        ],
        OxSectionHeader(title: '生效范围与高级设置', topPadding: sp.lg),
        _buildScopesCard(t, cfg),
      ],
    );
  }

  Widget _buildStatusCard(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    final c = t.colors;
    final sp = t.spacing;
    final activeHttp = _runtime.activeHttpProxyUrl;
    final activeSocks = _runtime.activeSocksProxyUrl;
    final ts = _runtime.tailscale;
    final err = _runtime.lastError.isNotEmpty
        ? _runtime.lastError
        : (_runtime.mihomoSnapshot.lastError ?? '');

    final bool isActiveMode = cfg.mode != OxProxyMode.off;
    final bool hasProxyReady = activeHttp != null && activeHttp.isNotEmpty;
    final Color dotColor;
    final String badgeLabel;
    final OxBadgeTone badgeTone;

    if (!isActiveMode) {
      dotColor = c.contentSecondary;
      badgeLabel = '已关闭';
      badgeTone = OxBadgeTone.neutral;
    } else if (_runtime.isReconciling || _busyAction) {
      dotColor = c.warning;
      badgeLabel = '启动中';
      badgeTone = OxBadgeTone.warning;
    } else if (err.isNotEmpty) {
      dotColor = c.danger;
      badgeLabel = '异常';
      badgeTone = OxBadgeTone.danger;
    } else if (ts != null &&
        ts.isRunning &&
        ts.backendState == 'NeedsLogin' &&
        (cfg.mode == OxProxyMode.tailscaleOnly || !hasProxyReady)) {
      dotColor = c.warning;
      badgeLabel = '待登录';
      badgeTone = OxBadgeTone.warning;
    } else if (hasProxyReady) {
      dotColor = c.success;
      badgeLabel = '运行中';
      badgeTone = OxBadgeTone.success;
    } else {
      dotColor = c.warning;
      badgeLabel = '待配置';
      badgeTone = OxBadgeTone.warning;
    }

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Text(cfg.mode.label, style: t.typography.sectionTitle),
              ),
              OxBadge(label: badgeLabel, tone: badgeTone),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            '纯应用内用户态 · 不占用系统 VPN 槽位',
            style: t.typography.bodyMuted,
          ),
          if (hasProxyReady) ...[
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.xs,
              runSpacing: sp.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OxBadge(label: 'HTTP $activeHttp', tone: OxBadgeTone.accent),
                if (activeSocks != null)
                  OxBadge(label: 'SOCKS5 $activeSocks'),
                OxButton(
                  label: '复制地址',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: activeHttp));
                    OxToast.show(context, '已复制 $activeHttp');
                  },
                ),
              ],
            ),
          ],
          if (ts != null && ts.isRunning && ts.tailscaleIp.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            Text(
              'Tailscale：${ts.tailscaleIp}${ts.magicDnsName.isNotEmpty ? ' · ${ts.magicDnsName}' : ''}',
              style: t.typography.mono.copyWith(color: c.contentSecondary),
            ),
          ],
          if (err.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            Text(
              err,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: t.typography.bodyMuted.copyWith(color: c.danger),
            ),
          ],
          SizedBox(height: sp.md),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OxButton(
                label: _testingConnectivity ? '测试中…' : '测试连通性',
                icon: Icons.speed_rounded,
                size: OxButtonSize.compact,
                tone: OxButtonTone.secondary,
                onPressed: _testingConnectivity ? null : _testConnectivity,
              ),
              if (_connectivityResult != null)
                OxBadge(
                  label: _connectivityResult!.ok
                      ? '连通 HTTP ${_connectivityResult!.statusCode} · ${_connectivityResult!.elapsedMs} ms'
                      : '失败 · ${_connectivityResult!.error ?? 'HTTP ${_connectivityResult!.statusCode}'}',
                  tone: _connectivityResult!.ok
                      ? OxBadgeTone.success
                      : OxBadgeTone.danger,
                ),
              if (err.isNotEmpty || _runtime.mihomo.recentLogs.isNotEmpty)
                OxButton(
                  label: '查看日志',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => _openAdvancedDiagnosticsSheet(cfg),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeCard(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    IconData iconFor(OxProxyMode mode) => switch (mode) {
          OxProxyMode.off => Icons.power_settings_new_rounded,
          OxProxyMode.mihomo => Icons.hub_outlined,
          OxProxyMode.tailscaleOnly => Icons.lan_outlined,
          OxProxyMode.tailscaleAndMihomo => Icons.device_hub_rounded,
          OxProxyMode.manual => Icons.tune_rounded,
        };

    return OxCard(
      child: Wrap(
        spacing: t.spacing.sm,
        runSpacing: t.spacing.sm,
        children: [
          for (final mode in OxProxyMode.values)
            OxButton(
              label: mode.label,
              icon: iconFor(mode),
              size: OxButtonSize.compact,
              tone: cfg.mode == mode
                  ? OxButtonTone.primary
                  : OxButtonTone.secondary,
              onPressed: () => _save(cfg.copyWith(mode: mode)),
            ),
        ],
      ),
    );
  }

  Widget _buildMihomoWorkspace(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    final sp = t.spacing;
    final c = t.colors;
    final mihomoCfg = cfg.mihomo;
    final activeProfile = mihomoCfg.activeProfile;
    final snap = _runtime.mihomoSnapshot;
    final groups = snap.groups
        .where((g) => g.type.toLowerCase() != 'compatible')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSectionHeader(
          title: 'Mihomo 代理',
          topPadding: 0,
          trailing: snap.running
              ? OxBadge(
                  label: snap.version.isNotEmpty ? 'v${snap.version}' : '运行中',
                  tone: OxBadgeTone.success,
                )
              : null,
        ),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  OxButton(
                    label: '导入订阅 URL',
                    icon: Icons.cloud_download_outlined,
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.primary,
                    onPressed: _busyAction ? null : _importSubscription,
                  ),
                  OxButton(
                    label: '导入 vless:// 链接',
                    icon: Icons.link_rounded,
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: _busyAction ? null : _importShareLinks,
                  ),
                  OxButton(
                    label: '粘贴 YAML',
                    icon: Icons.code_rounded,
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: _busyAction ? null : _importRawYaml,
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          padding: mihomoCfg.profiles.isEmpty ? null : EdgeInsets.zero,
          child: mihomoCfg.profiles.isEmpty
              ? Row(
                  children: [
                    Icon(
                      Icons.inbox_outlined,
                      size: 20,
                      color: c.contentSecondary,
                    ),
                    SizedBox(width: sp.sm),
                    Expanded(
                      child: Text(
                        '还没有配置文件，点击上方导入订阅链接或粘贴节点后将自动启动代理。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    for (final (index, profile) in mihomoCfg.profiles.indexed)
                      OxListTile(
                        leading: Icon(
                          activeProfile?.id == profile.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 19,
                          color: activeProfile?.id == profile.id
                              ? c.brandPrimary
                              : c.contentSecondary,
                        ),
                        title: profile.name,
                        subtitle: _formatProfileSubtitle(profile),
                        showDivider: index + 1 < mihomoCfg.profiles.length,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (profile.subscriptionUrl.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.refresh, size: 19),
                                tooltip: '更新订阅',
                                onPressed: _busyAction
                                    ? null
                                    : () => _refreshActiveSubscription(profile),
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
                            mihomo: mihomoCfg.copyWith(
                              activeProfileId: profile.id,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        if (groups.isNotEmpty) ...[
          OxSectionHeader(
            title: '代理组与节点 (${groups.length})',
            topPadding: sp.md,
            trailing: OxButton(
              label: '刷新',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => _runtime.refreshMihomoSnapshot(),
            ),
          ),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, g) in groups.indexed)
                  OxListTile(
                    leading: Icon(
                      Icons.alt_route_rounded,
                      size: 19,
                      color: c.brandPrimary,
                    ),
                    title: g.name,
                    subtitle: '当前：${g.now.isEmpty ? '自动' : g.now} · ${g.all.length} 个节点',
                    trailing: _delayBadgeFor(snap.nodes[g.now]?.delayMs),
                    showChevron: true,
                    showDivider: index + 1 < groups.length,
                    onTap: () => _openGroupNodesSheet(g),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTailscaleWorkspace(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    final sp = t.spacing;
    final c = t.colors;
    final tsCfg = cfg.tailscale;
    final ts = _runtime.tailscale;
    final stateText = ts == null
        ? '未启动'
        : (ts.backendState.isEmpty
              ? (ts.isRunning ? 'Running' : 'Stopped')
              : ts.backendState);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSectionHeader(
          title: 'Tailscale 组网',
          topPadding: 0,
          trailing: OxBadge(
            label: stateText,
            tone: stateText == 'Running'
                ? OxBadgeTone.success
                : (stateText == 'NeedsLogin'
                      ? OxBadgeTone.warning
                      : OxBadgeTone.neutral),
          ),
        ),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.all(sp.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ts != null && ts.tailscaleIp.isNotEmpty) ...[
                      Wrap(
                        spacing: sp.xs,
                        runSpacing: sp.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OxBadge(
                            label: ts.tailscaleIp,
                            tone: OxBadgeTone.accent,
                          ),
                          if (ts.magicDnsName.isNotEmpty)
                            OxBadge(label: ts.magicDnsName),
                        ],
                      ),
                      SizedBox(height: sp.sm),
                    ],
                    if (ts != null && ts.authUrl.isNotEmpty) ...[
                      Text(
                        '需要浏览器完成设备授权：',
                        style: t.typography.bodyMuted,
                      ),
                      SizedBox(height: sp.xs),
                      SelectableText(
                        ts.authUrl,
                        style: t.typography.mono.copyWith(color: c.brandPrimary),
                      ),
                      SizedBox(height: sp.sm),
                      Wrap(
                        spacing: sp.sm,
                        runSpacing: sp.xs,
                        children: [
                          OxButton(
                            label: '在浏览器中打开登录',
                            icon: Icons.open_in_new_rounded,
                            size: OxButtonSize.compact,
                            tone: OxButtonTone.primary,
                            onPressed: () {
                              final uri = Uri.tryParse(ts.authUrl);
                              if (uri != null) {
                                launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                            },
                          ),
                          OxButton(
                            label: '复制登录链接',
                            tone: OxButtonTone.secondary,
                            size: OxButtonSize.compact,
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: ts.authUrl),
                              );
                              OxToast.show(context, '已复制登录链接');
                            },
                          ),
                        ],
                      ),
                    ] else if (ts != null &&
                        ts.isRunning &&
                        ts.backendState == 'NeedsLogin' &&
                        ts is OxTailscaleService) ...[
                      Wrap(
                        spacing: sp.sm,
                        runSpacing: sp.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OxButton(
                            label: '获取登录链接',
                            icon: Icons.login_rounded,
                            size: OxButtonSize.compact,
                            tone: OxButtonTone.primary,
                            onPressed: () => ts.triggerLogin(),
                          ),
                        ],
                      ),
                      SizedBox(height: sp.xs),
                      Text(
                        '若直连官方控制面受限，可切换到「Tailscale + Mihomo」或配置 Headscale / Auth Key。',
                        style: t.typography.bodyMuted,
                      ),
                    ] else if (ts == null || !ts.isRunning) ...[
                      Text(
                        '以纯用户态 tsnet 接入 Tailnet，不占用系统 VPN。',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                    if (ts != null && ts.lastError.isNotEmpty) ...[
                      SizedBox(height: sp.xs),
                      Text(
                        ts.lastError,
                        style: t.typography.bodyMuted.copyWith(color: c.danger),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: c.borderSubtle),
              OxListTile(
                title: 'Enable Exit Node',
                subtitle: '作为出口节点广播 (Advertise Exit Node，纯用户态)',
                trailing: OxSwitch(
                  value: tsCfg.enableExitNode,
                  semanticLabel: 'Enable Exit Node',
                  onChanged: (v) => _save(
                    cfg.copyWith(
                      tailscale: tsCfg.copyWith(enableExitNode: v),
                    ),
                  ),
                ),
              ),
              OxListTile(
                title: '允许局域网直连 (Allow LAN Access)',
                trailing: OxSwitch(
                  value: tsCfg.allowLanAccess,
                  semanticLabel: '允许局域网直连',
                  onChanged: (v) => _save(
                    cfg.copyWith(
                      tailscale: tsCfg.copyWith(allowLanAccess: v),
                    ),
                  ),
                ),
              ),
              OxListTile(
                title: '接受 Tailnet MagicDNS',
                trailing: OxSwitch(
                  value: tsCfg.acceptDns,
                  semanticLabel: '接受 Tailnet MagicDNS',
                  onChanged: (v) => _save(
                    cfg.copyWith(tailscale: tsCfg.copyWith(acceptDns: v)),
                  ),
                ),
              ),
              OxListTile(
                leading: const Icon(Icons.alt_route_rounded, size: 19),
                title: '远端出口节点 (Exit Node)',
                subtitle: tsCfg.exitNode.trim().isEmpty
                    ? '未指定远端出口'
                    : tsCfg.exitNode.trim(),
                showChevron: true,
                onTap: () => _openTailscaleExitNodeSheet(cfg),
              ),
              OxListTile(
                leading: const Icon(Icons.dns_outlined, size: 19),
                title: '节点与服务器设置',
                subtitle: '${tsCfg.hostname} · ${_hostOf(tsCfg.loginServer)}',
                showChevron: true,
                showDivider: ts != null && ts.isRunning,
                onTap: () => _openTailscaleIdentitySheet(cfg),
              ),
              if (ts != null && ts.isRunning)
                OxListTile(
                  leading: Icon(Icons.logout_rounded, size: 19, color: c.danger),
                  title: '注销当前节点',
                  showDivider: false,
                  onTap: () async {
                    await ts.logout();
                    if (mounted) OxToast.show(context, '已注销当前 Tailscale 节点');
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildManualWorkspace(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OxSectionHeader(title: '手动代理', topPadding: 0),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              SizedBox(height: sp.md),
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
                  SizedBox(width: sp.sm),
                  Expanded(
                    flex: 2,
                    child: OxTextField(
                      controller: _manualPortCtrl,
                      keyboardType: TextInputType.number,
                      label: '端口',
                      mono: true,
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              OxListTile(
                title: '需要用户名与密码认证',
                showDivider: false,
                trailing: OxSwitch(
                  value: _showManualAuth,
                  semanticLabel: '需要用户名与密码认证',
                  onChanged: (v) => setState(() => _showManualAuth = v),
                ),
              ),
              if (_showManualAuth) ...[
                SizedBox(height: sp.xs),
                OxTextField(
                  controller: _manualUserCtrl,
                  label: '用户名',
                ),
                SizedBox(height: sp.sm),
                OxTextField(
                  controller: _manualPassCtrl,
                  obscureText: true,
                  label: '密码（加密保存）',
                ),
              ],
              SizedBox(height: sp.md),
              OxButton(
                label: '保存并应用手动代理',
                expanded: true,
                tone: OxButtonTone.primary,
                onPressed: () {
                  final port =
                      int.tryParse(_manualPortCtrl.text.trim()) ?? 7890;
                  _save(
                    cfg.copyWith(
                      host: _manualHostCtrl.text.trim().isEmpty
                          ? '127.0.0.1'
                          : _manualHostCtrl.text.trim(),
                      port: port.clamp(1, 65535),
                      username:
                          _showManualAuth ? _manualUserCtrl.text.trim() : '',
                      password: _showManualAuth ? _manualPassCtrl.text : '',
                    ),
                    toast: '已应用手动代理',
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScopesCard(OxThemeTokens t, OxNetworkProxyConfig cfg) {
    final scopes = cfg.scopes;
    final noProxyCount = cfg.noProxy
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .length;

    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          OxListTile(
            title: 'API 请求',
            subtitle: '模型请求、Web 搜索/抓取、OCR、语音、MCP HTTP、更新检查',
            trailing: OxSwitch(
              value: scopes.apiRequests,
              semanticLabel: 'API 请求',
              onChanged: (v) => _save(
                cfg.copyWith(scopes: scopes.copyWith(apiRequests: v)),
              ),
            ),
          ),
          OxListTile(
            title: '本机 Shell',
            subtitle: 'shell_exec 与本机交互终端环境变量',
            trailing: OxSwitch(
              value: scopes.shell,
              semanticLabel: '本机 Shell',
              onChanged: (v) => _save(
                cfg.copyWith(scopes: scopes.copyWith(shell: v)),
              ),
            ),
          ),
          OxListTile(
            title: '容器 CLI',
            subtitle: 'Ubuntu proot 容器命令、终端与容器内 MCP',
            trailing: OxSwitch(
              value: scopes.containerCli,
              semanticLabel: '容器 CLI',
              onChanged: (v) => _save(
                cfg.copyWith(scopes: scopes.copyWith(containerCli: v)),
              ),
            ),
          ),
          OxListTile(
            title: '其他工具 (MCP / Host / 浏览器)',
            subtitle: '桌面 Host、本地 MCP stdio 与内嵌 Chromium',
            trailing: OxSwitch(
              value: scopes.other,
              semanticLabel: '其他工具',
              onChanged: (v) => _save(
                cfg.copyWith(scopes: scopes.copyWith(other: v)),
              ),
            ),
          ),
          OxListTile(
            leading: const Icon(Icons.filter_alt_outlined, size: 19),
            title: '绕过地址 (NO_PROXY)',
            subtitle: noProxyCount == 0
                ? '使用默认本地/Tailnet 绕过规则'
                : '已配置 $noProxyCount 条规则',
            showChevron: true,
            onTap: () => _openNoProxySheet(cfg),
          ),
          OxListTile(
            leading: const Icon(Icons.terminal_rounded, size: 19),
            title: '高级与内核日志',
            subtitle: (cfg.mihomo.binaryPathOverride ?? '').isNotEmpty
                ? '已自定义内核路径'
                : '查看运行日志或自定义内核路径',
            showChevron: true,
            showDivider: false,
            onTap: () => _openAdvancedDiagnosticsSheet(cfg),
          ),
        ],
      ),
    );
  }

  static String _hostOf(String url) {
    final uri = Uri.tryParse(url);
    return (uri != null && uri.host.isNotEmpty) ? uri.host : url;
  }

  static String _formatProfileSubtitle(OxMihomoProfile profile) {
    final parts = <String>[];
    if (profile.totalBytes != null && profile.totalBytes! > 0) {
      final used = (profile.uploadBytes ?? 0) + (profile.downloadBytes ?? 0);
      parts.add('${_fmtBytes(used)} / ${_fmtBytes(profile.totalBytes!)}');
    } else if (profile.subscriptionUrl.isNotEmpty) {
      parts.add(_hostOf(profile.subscriptionUrl));
    } else {
      parts.add(profile.sourceType);
    }
    if (profile.expireMs != null && profile.expireMs! > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(profile.expireMs!);
      parts.add(
        '到期 ${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}',
      );
    }
    return parts.join(' · ');
  }

  static String _fmtBytes(int bytes) {
    const gb = 1024 * 1024 * 1024;
    const mb = 1024 * 1024;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
    return '${(bytes / mb).toStringAsFixed(0)} MB';
  }

  Widget? _delayBadgeFor(int? delayMs) {
    if (delayMs == null) return null;
    final tone = delayMs < 200
        ? OxBadgeTone.success
        : (delayMs < 500 ? OxBadgeTone.warning : OxBadgeTone.neutral);
    return OxBadge(label: '$delayMs ms', tone: tone);
  }
}

class _MihomoGroupNodesSheet extends StatefulWidget {
  const _MihomoGroupNodesSheet({
    required this.groupName,
    required this.runtime,
    required this.providers,
  });

  final String groupName;
  final OxAppProxyRuntime runtime;
  final OxAppProviders providers;

  @override
  State<_MihomoGroupNodesSheet> createState() => _MihomoGroupNodesSheetState();
}

class _MihomoGroupNodesSheetState extends State<_MihomoGroupNodesSheet> {
  final _searchCtrl = TextEditingController();
  bool _testingAll = false;

  @override
  void initState() {
    super.initState();
    widget.runtime.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.runtime.removeListener(_onChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    final snap = widget.runtime.mihomoSnapshot;
    final group = snap.groups
        .where((g) => g.name == widget.groupName)
        .firstOrNull;
    if (group == null) {
      return Text('未找到代理组', style: t.typography.bodyMuted);
    }
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = group.all
        .where((n) => q.isEmpty || n.toLowerCase().contains(q))
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OxTextField(
                controller: _searchCtrl,
                hint: '筛选节点',
                onChanged: (_) => setState(() {}),
              ),
            ),
            SizedBox(width: sp.sm),
            OxButton(
              label: _testingAll ? '测速中…' : '一键测速',
              icon: Icons.speed_rounded,
              size: OxButtonSize.compact,
              tone: OxButtonTone.secondary,
              onPressed: _testingAll
                  ? null
                  : () async {
                      setState(() => _testingAll = true);
                      try {
                        await widget.runtime.testMihomoGroupDelays(group.all);
                      } finally {
                        if (mounted) setState(() => _testingAll = false);
                      }
                    },
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        Expanded(
          child: OxCard(
            padding: EdgeInsets.zero,
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final nodeName = filtered[index];
                final selected = group.now == nodeName;
                final info = snap.nodes[nodeName];
                final delay = info?.delayMs;
                final delayTone = delay == null
                    ? OxBadgeTone.neutral
                    : (delay < 200
                          ? OxBadgeTone.success
                          : (delay < 500
                                ? OxBadgeTone.warning
                                : OxBadgeTone.neutral));

                return OxListTile(
                  leading: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    size: 18,
                    color: selected ? c.brandPrimary : c.contentSecondary,
                  ),
                  title: nodeName,
                  subtitle: info?.type ?? '',
                  showDivider: index + 1 < filtered.length,
                  trailing: delay != null
                      ? GestureDetector(
                          onTap: () =>
                              widget.runtime.testMihomoNodeDelay(nodeName),
                          child: OxBadge(label: '$delay ms', tone: delayTone),
                        )
                      : OxButton(
                          label: '测速',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: () =>
                              widget.runtime.testMihomoNodeDelay(nodeName),
                        ),
                  onTap: () async {
                    await widget.runtime.selectMihomoNode(group.name, nodeName);
                    final cfg = widget.providers.networkProxy;
                    final updatedNodes =
                        Map<String, String>.from(cfg.mihomo.selectedNodes)
                          ..[group.name] = nodeName;
                    await widget.providers.updateNetworkProxy(
                      cfg.copyWith(
                        mihomo: cfg.mihomo.copyWith(selectedNodes: updatedNodes),
                      ),
                    );
                    if (context.mounted) {
                      OxToast.show(context, '已切换至 $nodeName');
                    }
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
