import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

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

class _DesktopProjectSharingState extends State<_DesktopProjectSharing> {
  final _port = TextEditingController();
  List<OxDesktopShareAddress> _addresses = const [];
  List<OxDesktopPairedDevice> _devices = const [];
  String? _agent;
  String? _address;
  String? _directory;
  Uri? _endpoint;
  Uri? _lastEndpoint;
  String? _code;
  Timer? _expiry;
  String? _error;
  bool _busy = false;
  bool _customPort = false;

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
    if (_agent != null) unawaited(_run(_read));
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _port.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = '暂时无法读取项目共享，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _projectDirectory() {
    final agent = _projects.where((agent) => agent.id == _agent).firstOrNull;
    if (agent == null) throw OxHarnessException('此 Agent 的本机项目已改变，请重新选择。');
    return widget.providers.desktopHarnessProject(agent);
  }

  Future<void> _read() async {
    final directory = await _projectDirectory();
    final addresses = await oxDesktopShareAddresses();
    final status = await widget.host.shareStatus(directory);
    final devices = await widget.host.pairedDevices(directory);
    if (!mounted) return;
    setState(() {
      if (_directory != directory ||
          _endpoint != status.endpoint ||
          devices.any(
            (device) => !_devices.any((prior) => prior.id == device.id),
          )) {
        _clearCode();
      }
      _directory = directory;
      _endpoint = status.endpoint;
      _lastEndpoint = status.lastEndpoint;
      _devices = devices;
      _addresses = addresses;
      final available = addresses.map((item) => item.address).toSet();
      _address =
          [
            status.endpoint?.host,
            _address,
            status.lastEndpoint?.host,
          ].where(available.contains).firstOrNull ??
          addresses.firstOrNull?.address;
    });
  }

  void _clearCode() {
    _expiry?.cancel();
    _expiry = null;
    _code = null;
  }

  void _chooseProject(String? id) {
    if (_busy || id == _agent || id == null) return;
    setState(() {
      _agent = id;
      _directory = null;
      _address = null;
      _endpoint = null;
      _lastEndpoint = null;
      _devices = const [];
      _customPort = false;
      _port.clear();
      _clearCode();
    });
    unawaited(_run(_read));
  }

  Future<void> _start() async {
    final address = _address;
    if (address == null) return;
    final text = _customPort ? _port.text.trim() : '';
    final port = text.isEmpty ? 0 : int.tryParse(text);
    if (port == null || (text.isNotEmpty && port < 1) || port > 65535) {
      throw OxHarnessException('请输入 1 到 65535 之间的端口。');
    }
    final directory = await _projectDirectory();
    final endpoint = await widget.host.startSharing(
      directory,
      address,
      port: port,
    );
    if (!mounted) return;
    setState(() {
      _directory = directory;
      _endpoint = endpoint;
      _lastEndpoint = endpoint;
      _customPort = false;
    });
    await _read();
  }

  Future<void> _stop() async {
    // 使用实际开启的目录停止，避免 Agent 改绑后操作另一个 Host。
    final directory = _directory;
    if (directory == null) return;
    await widget.host.stopSharing(directory);
    if (!mounted) return;
    setState(() {
      _endpoint = null;
      _clearCode();
    });
    await _read();
  }

  Future<void> _issue() async {
    final directory = _directory;
    if (directory == null) return;
    final pairing = await widget.host.issuePairingCode(directory);
    if (!mounted) return;
    setState(() {
      _clearCode();
      _code = pairing.code;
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
    if (!mounted || !confirmed || directory != _directory) return;
    await _run(() async {
      await widget.host.revokePairedDevice(directory, device.id);
      await _read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final projects = _projects.toList(growable: false);
    final endpoint = _endpoint;
    final directory = _directory;
    final address = _addresses
        .where((item) => item.address == _address)
        .firstOrNull;
    final last = _lastEndpoint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (projects.isEmpty && endpoint == null)
          Text(
            '在 Agent 的 Harness 设置里选择「本机 Linux」。',
            style: theme.typography.body,
          )
        else ...[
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
          if (endpoint == null) ...[
            Text('网络地址', style: theme.typography.label),
            DropdownButton<String>(
              value: address?.address,
              isExpanded: true,
              hint: Text(_busy ? '正在读取网络地址' : '未找到本机的私有 IPv4 地址'),
              items: [
                for (final item in _addresses)
                  DropdownMenuItem(
                    value: item.address,
                    child: Text('${item.network} · ${item.address}'),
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
            Wrap(
              spacing: theme.spacing.sm,
              runSpacing: theme.spacing.sm,
              children: [
                OxButton(
                  label: '开始共享',
                  onPressed: _busy || address == null
                      ? null
                      : () => _run(_start),
                ),
                if (!_customPort &&
                    last?.host == address?.address &&
                    last != null)
                  OxButton(
                    label: '指定端口',
                    tone: OxButtonTone.ghost,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _customPort = true),
                  ),
                OxButton(
                  label: '刷新',
                  tone: OxButtonTone.ghost,
                  onPressed: _busy ? null : () => _run(_read),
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
            if (_code case final code?) ...[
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
                  label: _code == null ? '生成配对码' : '重新生成',
                  onPressed: _busy ? null : () => _run(_issue),
                ),
                if (_code case final code?)
                  OxButton(
                    label: '复制配对邀请',
                    tone: OxButtonTone.ghost,
                    onPressed: _busy
                        ? null
                        : () async {
                            final invite = encodeOxHarnessPairingInvite((
                              endpoint: endpoint.toString(),
                              code: code,
                            ));
                            await Clipboard.setData(
                              ClipboardData(text: invite),
                            );
                          if (context.mounted) {
                              OxToast.show(context, '已复制配对邀请');
                          }
                          },
                  ),
                OxButton(
                  label: '复制地址',
                  tone: OxButtonTone.ghost,
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: endpoint.toString()),
                    );
                    if (context.mounted) OxToast.show(context, '已复制共享地址');
                  },
                ),
                OxButton(
                  label: '停止共享',
                  tone: OxButtonTone.secondary,
                  onPressed: _busy ? null : () => _run(_stop),
                ),
              ],
            ),
          ],
          if (directory != null &&
              (endpoint != null || _devices.isNotEmpty)) ...[
            SizedBox(height: theme.spacing.lg),
            OxListTile(
              title: '已配对设备',
              subtitle: '${_devices.length} 台',
              trailing: OxButton(
                label: '刷新',
                size: OxButtonSize.compact,
                tone: OxButtonTone.ghost,
                onPressed: _busy ? null : () => _run(_read),
              ),
            ),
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
        ],
      ],
    );
  }
}
