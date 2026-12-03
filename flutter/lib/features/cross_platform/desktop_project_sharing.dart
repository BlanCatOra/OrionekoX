import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

Future<void> showOxDesktopProjectSharing(
  BuildContext context,
  OxAppProviders providers,
  OxDesktopHarnessHost host,
) => OxSheet.show<void>(
  context,
  title: '从手机连接',
  child: _DesktopProjectSharing(providers: providers, host: host),
);

class _DesktopProjectSharing extends StatefulWidget {
  const _DesktopProjectSharing({required this.providers, required this.host});

  final OxAppProviders providers;
  final OxDesktopHarnessHost host;

  @override
  State<_DesktopProjectSharing> createState() => _DesktopProjectSharingState();
}

enum _ShareOperation { read, start, stop, pair, revoke }

class _DesktopProjectSharingState extends State<_DesktopProjectSharing> {
  final _port = TextEditingController();
  List<OxDesktopShareAddress> _addresses = const [];
  List<OxDesktopPairedDevice> _devices = const [];
  bool _devicesKnown = false;
  String? _agent;
  String? _address;
  String? _directory;
  Uri? _lanEndpoint;
  Uri? _tailscaleEndpoint;
  Uri? _lastEndpoint;
  Uri? _lastTailscaleEndpoint;
  String? _code;
  OxDesktopShareRoute? _codeRoute;
  Timer? _expiry;
  String? _error;
  OxDesktopShareRoute _route = OxDesktopShareRoute.lan;
  _ShareOperation? _pending;
  bool _customPort = false;

  bool get _busy => _pending != null;

  Iterable<OxAgentSummary> get _projects => widget.providers.agents.where(
    (agent) =>
        widget.providers.agentUsesHarness(agent) &&
        agent.harnessEndpoint == oxDesktopHarnessEndpoint,
  );

  @override
  void initState() {
    super.initState();
    final current = widget.providers.currentAgentId;
    _agent =
        _projects.where((agent) => agent.id == current).firstOrNull?.id ??
        _projects.firstOrNull?.id;
    if (_agent != null) unawaited(_run(_ShareOperation.read, _read));
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _port.dispose();
    super.dispose();
  }

  Future<void> _run(
    _ShareOperation operation,
    Future<void> Function() work,
  ) async {
    if (_busy) return;
    setState(() {
      _pending = operation;
      _error = null;
    });
    try {
      await work();
    } on OxHarnessException catch (error) {
      if (mounted) {
        setState(() {
          if (operation == _ShareOperation.pair) _clearCode();
          _error = error.message;
        });
      }
    } on Exception {
      if (mounted) setState(() => _error = '暂时无法读取项目共享，请重试。');
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  Future<String> _projectDirectory() {
    final agent = _projects.where((agent) => agent.id == _agent).firstOrNull;
    if (agent == null) throw OxHarnessException('此 Agent 的本机项目已改变，请重新选择。');
    return widget.providers.desktopHarnessProject(agent);
  }

  Future<void> _read() async {
    _devicesKnown = false;
    final directory = await _projectDirectory();
    final addresses = await oxDesktopShareAddresses();
    final status = await widget.host.shareStatus(directory);
    if (!mounted) return;
    setState(() {
      final codeEndpointChanged = switch (_codeRoute) {
        OxDesktopShareRoute.lan => _lanEndpoint != status.lanEndpoint,
        OxDesktopShareRoute.tailscale =>
          _tailscaleEndpoint != status.tailscaleEndpoint,
        null => false,
      };
      if (_directory != directory || codeEndpointChanged) {
        _clearCode();
      }
      if (_directory != directory) {
        _devices = const [];
        _route = status.lanEndpoint == null && status.tailscaleEndpoint != null
            ? OxDesktopShareRoute.tailscale
            : OxDesktopShareRoute.lan;
      }
      _directory = directory;
      _lanEndpoint = status.lanEndpoint;
      _tailscaleEndpoint = status.tailscaleEndpoint;
      _lastEndpoint = status.lastEndpoint;
      _lastTailscaleEndpoint = status.lastTailscaleEndpoint;
      _addresses = addresses;
      final available = addresses.map((item) => item.address).toSet();
      _address =
          [
            status.lanEndpoint?.host,
            _address,
            status.lastEndpoint?.host,
          ].where(available.contains).firstOrNull ??
          addresses.firstOrNull?.address;
    });
    final devices = await widget.host.pairedDevices(directory);
    if (!mounted) return;
    setState(() {
      if (devices.any((device) => !_devices.any((d) => d.id == device.id))) {
        _clearCode();
      }
      _devices = devices;
      _devicesKnown = true;
    });
  }

  void _clearCode() {
    _expiry?.cancel();
    _expiry = null;
    _code = null;
    _codeRoute = null;
  }

  void _chooseProject(String? id) {
    if (_busy || id == _agent || id == null) return;
    setState(() {
      _agent = id;
      _directory = null;
      _address = null;
      _lanEndpoint = null;
      _tailscaleEndpoint = null;
      _lastEndpoint = null;
      _lastTailscaleEndpoint = null;
      _devices = const [];
      _devicesKnown = false;
      _customPort = false;
      _port.clear();
      _clearCode();
    });
    unawaited(_run(_ShareOperation.read, _read));
  }

  Future<void> _openConnectionSettings() async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final providers = widget.providers;
    final agentId = providers.currentAgentId;
    final saved = await oxPushPage<bool>(
      context,
      HarnessConnectionPage(providers: providers, agentId: agentId),
    );
    if (mounted &&
        saved == true &&
        _projects.any((project) => project.id == agentId)) {
      _chooseProject(agentId);
    }
  }

  Future<void> _start() async {
    final directory = await _projectDirectory();
    final route = _route;
    final Uri endpoint;
    switch (route) {
      case OxDesktopShareRoute.lan:
        final address = _address;
        if (address == null) return;
        final text = _customPort ? _port.text.trim() : '';
        final port = text.isEmpty ? 0 : int.tryParse(text);
        if (port == null || (text.isNotEmpty && port < 1) || port > 65535) {
          throw OxHarnessException('请输入 1 到 65535 之间的端口。');
        }
        endpoint = await widget.host.startSharing(
          directory,
          address,
          port: port,
        );
      case OxDesktopShareRoute.tailscale:
        endpoint = await widget.host.startTailscaleSharing(directory);
    }
    if (!mounted) return;
    setState(() {
      _directory = directory;
      if (route == OxDesktopShareRoute.tailscale) {
        _tailscaleEndpoint = endpoint;
        _lastTailscaleEndpoint = endpoint;
      } else {
        _lanEndpoint = endpoint;
        _lastEndpoint = endpoint;
      }
      _customPort = false;
    });
    await _read();
  }

  Future<void> _stop() async {
    // 使用实际开启的目录停止，避免 Agent 改绑后操作另一个 Host。
    final directory = _directory;
    if (directory == null) return;
    final route = _route;
    await widget.host.stopSharing(directory, route: route);
    if (!mounted) return;
    setState(() {
      if (route == OxDesktopShareRoute.lan) {
        _lanEndpoint = null;
      } else {
        _tailscaleEndpoint = null;
      }
      if (_codeRoute == route) _clearCode();
    });
    await _read();
  }

  Future<void> _issue() async {
    final directory = _directory;
    if (directory == null) return;
    final route = _route;
    final pairing = await widget.host.issuePairingCode(directory, route: route);
    if (!mounted) return;
    setState(() {
      _clearCode();
      _code = pairing.code;
      _codeRoute = route;
      _expiry = Timer(pairing.lifetime, () {
        if (mounted) setState(_clearCode);
      });
    });
  }

  Future<void> _revoke(OxDesktopPairedDevice device) async {
    final directory = _directory;
    if (directory == null) return;
    final confirmed = await OxDialog.confirm(
      context,
      title: '移除「${device.name}」？',
      message: '此设备需要重新配对才能连接这个项目。',
      confirmLabel: '移除设备',
      destructive: true,
    );
    if (!mounted ||
        !confirmed ||
        directory != _directory ||
        !_devicesKnown ||
        !_devices.contains(device)) {
      return;
    }
    await _run(_ShareOperation.revoke, () async {
      _devicesKnown = false;
      if (await _projectDirectory() != directory) {
        throw const OxHarnessException('项目已切换，请刷新设备清单。');
      }
      if (!mounted) return;
      await widget.host.revokePairedDevice(directory, device.id);
      if (!mounted) return;
      setState(() {
        _devices = _devices.where((d) => d.id != device.id).toList();
      });
      OxToast.show(context, '已移除「${device.name}」。');
      await _read();
    });
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) OxToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final projects = _projects.toList(growable: false);
    final directory = _directory;
    final address = _addresses
        .where((item) => item.address == _address)
        .firstOrNull;
    final last = _lastEndpoint;
    final tailscale = _route == OxDesktopShareRoute.tailscale;
    final endpoint = tailscale ? _tailscaleEndpoint : _lanEndpoint;
    final code = _codeRoute == _route ? _code : null;
    final sharing = _lanEndpoint != null || _tailscaleEndpoint != null;
    final showDevices =
        directory != null && (sharing || !_devicesKnown || _devices.isNotEmpty);
    final localHarness = oxLocalHarnessLabel(oxDesktopHarnessEndpoint);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (projects.isEmpty && !sharing) ...[
          Text(
            '先为当前 Agent 配置「$localHarness」连接，再开启项目共享。',
            style: theme.typography.body,
          ),
          SizedBox(height: theme.spacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OxButton(
              label: '打开 Harness 设置',
              onPressed: _busy ? null : _openConnectionSettings,
            ),
          ),
        ] else ...[
          Text('Agent', style: theme.typography.label),
          DropdownButton<String>(
            value: projects.any((project) => project.id == _agent)
                ? _agent
                : null,
            isExpanded: true,
            items: [
              for (final project in projects)
                DropdownMenuItem(
                  value: project.id,
                  child: Text(project.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy ? null : _chooseProject,
          ),
          if (directory != null)
            SelectableText(directory, style: theme.typography.mono),
          SizedBox(height: theme.spacing.md),
          ExcludeFocus(
            excluding: _busy,
            child: IgnorePointer(
              ignoring: _busy,
              child: OxSegmentedControl<OxDesktopShareRoute>(
                items: [
                  OxSegmentItem(
                    value: OxDesktopShareRoute.lan,
                    label: '局域网',
                    icon: _lanEndpoint == null
                        ? null
                        : Icons.check_circle_outline,
                  ),
                  OxSegmentItem(
                    value: OxDesktopShareRoute.tailscale,
                    label: 'Tailscale HTTPS',
                    icon: _tailscaleEndpoint == null
                        ? null
                        : Icons.check_circle_outline,
                  ),
                ],
                selectedValue: _route,
                onChanged: (route) {
                  if (_busy) return;
                  setState(() {
                    _route = route;
                    _error = null;
                  });
                },
              ),
            ),
          ),
          SizedBox(height: theme.spacing.sm),
          if (endpoint == null) ...[
            if (tailscale) ...[
              if (_lastTailscaleEndpoint case final previous?) ...[
                Text('上次共享地址', style: theme.typography.label),
                SelectableText(
                  previous.toString(),
                  style: theme.typography.mono,
                ),
              ],
            ] else ...[
              Text('网络地址', style: theme.typography.label),
              DropdownButton<String>(
                value: address?.address,
                isExpanded: true,
                hint: Text(_busy ? '正在读取网络地址' : '未找到本机的私有网络地址'),
                items: [
                  for (final item in _addresses)
                    DropdownMenuItem(
                      value: item.address,
                      child: Text(
                        '${item.network} · ${item.address}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: !_busy
                    ? (value) => setState(() => _address = value)
                    : null,
              ),
              if (_customPort)
                OxTextField(
                  label: '端口',
                  controller: _port,
                  keyboardType: TextInputType.number,
                  enabled: !_busy,
                ),
            ],
            Wrap(
              spacing: theme.spacing.sm,
              runSpacing: theme.spacing.sm,
              children: [
                OxButton(
                  label: '开始共享',
                  busy: _pending == _ShareOperation.start,
                  onPressed: _busy || (!tailscale && address == null)
                      ? null
                      : () => _run(_ShareOperation.start, _start),
                ),
                if (!tailscale &&
                    !_customPort &&
                    last?.host == address?.address &&
                    last != null)
                  OxButton(
                    label: '指定端口',
                    tone: OxButtonTone.ghost,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _customPort = true),
                  ),
                if (!showDevices)
                  OxButton(
                    label: '刷新',
                    busy: _pending == _ShareOperation.read,
                    tone: OxButtonTone.ghost,
                    onPressed: _busy
                        ? null
                        : () => _run(_ShareOperation.read, _read),
                  ),
              ],
            ),
          ] else ...[
            Text('共享地址', style: theme.typography.label),
            SelectableText(endpoint.toString(), style: theme.typography.mono),
            SizedBox(height: theme.spacing.xs),
            Text(
              '在手机的 Harness 设置里选择「远端主机」，填入此地址与配对码。',
              style: theme.typography.bodyMuted,
            ),
            if (code != null) ...[
              SizedBox(height: theme.spacing.md),
              SelectableText(
                code,
                semanticsLabel: '配对码 ${code.split('').join(' ')}',
                style: theme.typography.mono.copyWith(
                  fontSize: 32,
                  letterSpacing: 4,
                ),
              ),
            ],
            SizedBox(height: theme.spacing.sm),
            Wrap(
              spacing: theme.spacing.sm,
              runSpacing: theme.spacing.sm,
              children: [
                OxButton(
                  label: code == null ? '生成配对码' : '重新生成',
                  busy: _pending == _ShareOperation.pair,
                  onPressed: _busy
                      ? null
                      : () => _run(_ShareOperation.pair, _issue),
                ),
                if (code != null)
                  OxButton(
                    label: '复制配对邀请',
                    tone: OxButtonTone.ghost,
                    onPressed: _busy
                        ? null
                        : () => _copy(
                            encodeOxHarnessPairingInvite((
                              endpoint: endpoint.toString(),
                              code: code,
                            )),
                            '已复制配对邀请',
                          ),
                  ),
                OxButton(
                  label: '复制地址',
                  tone: OxButtonTone.ghost,
                  onPressed: _busy
                      ? null
                      : () => _copy(endpoint.toString(), '已复制共享地址'),
                ),
                OxButton(
                  label: '停止共享',
                  busy: _pending == _ShareOperation.stop,
                  tone: OxButtonTone.secondary,
                  onPressed: _busy
                      ? null
                      : () => _run(_ShareOperation.stop, _stop),
                ),
              ],
            ),
          ],
          if (_error case final error?) ...[
            SizedBox(height: theme.spacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: theme.typography.body.copyWith(
                  color: theme.colors.statusError,
                ),
              ),
            ),
          ],
          if (showDevices) ...[
            SizedBox(height: theme.spacing.lg),
            OxListTile(
              title: '已配对设备',
              subtitle: _devicesKnown ? '${_devices.length} 台' : '清单待确认',
              trailing: OxButton(
                label: '刷新',
                busy: _pending == _ShareOperation.read,
                size: OxButtonSize.compact,
                tone: OxButtonTone.ghost,
                onPressed: _busy
                    ? null
                    : () => _run(_ShareOperation.read, _read),
              ),
            ),
            if (_devicesKnown)
              for (final device in _devices)
                OxListTile(
                  title: device.name,
                  leading: const Icon(Icons.devices_rounded),
                  trailing: OxButton(
                    label: '移除',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.ghost,
                    semanticLabel: '移除 ${device.name}',
                    onPressed: _busy ? null : () => _revoke(device),
                  ),
                ),
          ],
        ],
      ],
    );
  }
}
