import 'package:orionekox/features/tools/agent_auto_approval.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/data_security/wireless_pairing_guide.dart';
import 'package:orionekox/features/data_security/android_permission_panel.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({
    super.key,
    this.providers,
    this.verifier,
    this.onOpenPhoneDisplay,
  });

  /// 共享状态；传入后读写真实权限开关与系统通道状态。
  final OxAppProviders? providers;
  final OxPairHandshakeVerifier? verifier;
  final VoidCallback? onOpenPhoneDisplay;

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage>
    with WidgetsBindingObserver {
  static const _phoneDisplay = OxPhoneDisplayService();
  StreamSubscription<void>? _shizukuEvents;
  OxPhoneDisplayStatus? _shizuku;
  OxNativeWirelessPairing? _wireless;
  bool _requestingShizuku = false;
  int _shizukuRead = 0;
  bool _fsWrite = false;
  bool _netAccess = true;
  bool _execCmd = false;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    if (OxAndroidPermissionPanel.supported) {
      WidgetsBinding.instance.addObserver(this);
      _shizukuEvents = _phoneDisplay.shizukuStateChanges.listen(
        (_) => unawaited(_refreshShizuku()),
      );
      unawaited(_refreshShizuku());
      unawaited(_refreshWireless());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshShizuku());
      unawaited(_refreshWireless());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_shizukuEvents?.cancel());
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshShizuku() async {
    final read = ++_shizukuRead;
    try {
      final status = await _phoneDisplay.status();
      if (mounted && read == _shizukuRead) setState(() => _shizuku = status);
    } on PlatformException {
      if (mounted && read == _shizukuRead) setState(() => _shizuku = null);
    } on FormatException {
      if (mounted && read == _shizukuRead) setState(() => _shizuku = null);
    }
  }

  Future<void> _requestShizuku() async {
    if (_requestingShizuku) return;
    setState(() => _requestingShizuku = true);
    try {
      await _phoneDisplay.requestPermission();
      await _refreshShizuku();
    } on PlatformException catch (error) {
      if (mounted) OxToast.show(context, error.message ?? '无法连接 Shizuku。');
    } on MissingPluginException {
      if (mounted) OxToast.show(context, '此设备未提供 Shizuku 通道。');
    } finally {
      if (mounted) setState(() => _requestingShizuku = false);
    }
  }

  bool get _fsWriteValue => widget.providers?.permFsWrite ?? _fsWrite;
  bool get _netAccessValue => widget.providers?.permNetAccess ?? _netAccess;
  bool get _execCmdValue => widget.providers?.permExecCmd ?? _execCmd;

  void _setFsWrite(bool v) {
    final p = widget.providers;
    if (p != null) {
      p.updatePermFsWrite(v);
      return;
    }
    setState(() => _fsWrite = v);
  }

  void _setNetAccess(bool v) {
    final p = widget.providers;
    if (p != null) {
      p.updatePermNetAccess(v);
      return;
    }
    setState(() => _netAccess = v);
  }

  void _setExecCmd(bool v) {
    final p = widget.providers;
    if (p != null) {
      p.updatePermExecCmd(v);
      return;
    }
    setState(() => _execCmd = v);
  }

  Future<void> _openWirelessAdbSheet() async {
    final p = widget.providers;
    await OxSheet.show<void>(
      context,
      title: '无线调试配对',
      child: widget.verifier == null
          ? OxWirelessPairingPanel(
              initial: _wireless,
              onPaired: (_) => unawaited(_refreshWireless()),
            )
          : _WirelessPairingForm(
              initialTarget: p?.wirelessPairing.target ?? '',
              verifier: widget.verifier!,
              onPaired: p?.markWirelessPaired,
            ),
    );
    await _refreshWireless();
  }

  Future<void> _refreshWireless() async {
    if (widget.verifier != null) return;
    final state = await OxNativeWirelessPairing.status();
    if (!mounted || state == null) return;
    setState(() => _wireless = state);
  }

  Future<void> _clearWirelessRecord() async {
    final providers = widget.providers;
    final confirmed = await OxDialog.confirm(
      context,
      title: '清除无线调试记录',
      message: '下次连接需要重新配对。',
      destructive: true,
      confirmLabel: '清除',
    );
    if (!mounted || !confirmed) return;
    if (_wireless?.paired == true) {
      if (!await OxNativeWirelessPairing.clear()) {
        if (mounted) OxToast.show(context, '暂时无法清除配对记录');
        return;
      }
    } else if (_wireless == null) {
      providers?.clearWirelessPairing();
    }
    await _refreshWireless();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final p = widget.providers;
    final pairing = p?.wirelessPairing;
    final permMode = p?.toolPermissionMode ?? OxToolPermissionMode.readOnly;
    final shizukuConnection = _shizuku?.connection;
    final shizukuReady = shizukuConnection == OxPhoneDisplayConnection.ready;

    return OxPageScaffold(
      title: '权限',
      children: [
        if (p != null) ...[
          const OxSectionHeader(title: '工具权限等级'),
          OxCard(
            padding: EdgeInsets.all(sp.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxChoiceChipGroup<OxToolPermissionMode>(
                  scrollable: false,
                  compact: true,
                  items: const [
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
                  selectedValue: permMode,
                  onChanged: (mode) {
                    p.setToolPermissionMode(mode);
                  },
                ),
                AgentAutoApproval(p, p.currentAgentId),
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
        const OxSectionHeader(title: '全局能力开关'),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.edit_note_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '写入工作区文件',
                trailing: OxSwitch(
                  value: _fsWriteValue,
                  semanticLabel: '写入工作区文件',
                  onChanged: _setFsWrite,
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.public_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '访问外部网络',
                trailing: OxSwitch(
                  value: _netAccessValue,
                  semanticLabel: '访问外部网络',
                  onChanged: _setNetAccess,
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.terminal_rounded,
                  size: 20,
                  color: _execCmdValue ? c.statusWarning : c.contentSecondary,
                ),
                title: '执行终端命令',
                showDivider: false,
                trailing: OxSwitch(
                  value: _execCmdValue,
                  semanticLabel: '执行终端命令',
                  onChanged: _setExecCmd,
                ),
              ),
            ],
          ),
        ),
        if (OxAndroidPermissionPanel.supported) ...[
          SizedBox(height: sp.md),
          const OxSectionHeader(title: '无线调试与 Shizuku'),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  leading: Icon(
                    Icons.wifi_tethering_rounded,
                    size: 20,
                    color:
                        _wireless?.paired == true ||
                            pairing?.state == OxWirelessState.connected
                        ? c.statusSuccess
                        : c.contentSecondary,
                  ),
                  title: '无线调试配对',
                  subtitle:
                      _wireless?.label ??
                      (pairing?.hasTarget == true
                          ? pairing!.state.label
                          : '未配对'),
                  showChevron: true,
                  onTap: _openWirelessAdbSheet,
                ),
                OxListTile(
                  leading: Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 20,
                    color: c.contentSecondary,
                  ),
                  title: 'Shizuku',
                  subtitle: switch (shizukuConnection) {
                    OxPhoneDisplayConnection.ready => '已连接',
                    OxPhoneDisplayConnection.permission => '待授权',
                    OxPhoneDisplayConnection.connecting => '连接中',
                    _ => '未连接',
                  },
                  showDivider: false,
                  showChevron: shizukuReady
                      ? widget.onOpenPhoneDisplay != null
                      : _shizuku?.supported != false,
                  onTap: _requestingShizuku || _shizuku?.supported == false
                      ? null
                      : shizukuReady
                      ? widget.onOpenPhoneDisplay
                      : _requestShizuku,
                ),
              ],
            ),
          ),
          if (_wireless?.paired ?? (pairing?.hasTarget == true)) ...[
            SizedBox(height: sp.xs),
            Align(
              alignment: Alignment.centerRight,
              child: OxButton(
                label: '清除无线调试记录',
                tone: OxButtonTone.danger,
                size: OxButtonSize.compact,
                onPressed: _clearWirelessRecord,
              ),
            ),
          ],
          SizedBox(height: sp.lg),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '应用权限',
              leading: const Icon(Icons.security_rounded, size: 20),
              showChevron: true,
              showDivider: false,
              onTap: () => oxPushPage<void>(
                context,
                const OxPageScaffold(
                  title: '应用权限',
                  children: [OxAndroidPermissionPanel()],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WirelessPairingForm extends StatefulWidget {
  const _WirelessPairingForm({
    required this.initialTarget,
    required this.verifier,
    required this.onPaired,
  });

  final String initialTarget;
  final OxPairHandshakeVerifier verifier;
  final void Function(String, int)? onPaired;

  @override
  State<_WirelessPairingForm> createState() => _WirelessPairingFormState();
}

class _WirelessPairingFormState extends State<_WirelessPairingForm> {
  late final _endpoint = TextEditingController(text: widget.initialTarget);
  final _code = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _endpoint.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy) return;
    final endpoint = parseWirelessPairingTarget(_endpoint.text);
    if (endpoint == null) {
      setState(() => _error = '请按 IP:端口 格式输入有效地址');
      return;
    }
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = '请输入完整的 6 位数字配对码');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    final result = await verifyWirelessPairing(
      widget.verifier,
      host: endpoint.host,
      port: endpoint.port,
      code: code,
    );
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (result.ok) {
      widget.onPaired?.call(endpoint.host, endpoint.port);
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('在系统「无线调试」查看配对地址和六位配对码。', style: t.typography.bodyMuted),
        SizedBox(height: sp.sm),
        OxTextField(
          label: 'IP 地址与端口',
          hint: '例如 192.0.2.10:37123',
          controller: _endpoint,
          enabled: !_busy,
          mono: true,
        ),
        SizedBox(height: sp.sm),
        OxTextField(
          label: '6 位无线调试配对码',
          hint: '6 位数字',
          controller: _code,
          enabled: !_busy,
          mono: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          onSubmitted: (_) => _verify(),
        ),
        if (_error.isNotEmpty) ...[
          SizedBox(height: sp.xs),
          Text(
            _error,
            style: t.typography.bodyMuted.copyWith(color: t.colors.danger),
          ),
        ],
        SizedBox(height: sp.md),
        OxButton(
          label: _busy ? '正在校验…' : '验证配对码',
          expanded: true,
          busy: _busy,
          onPressed: _busy ? null : _verify,
        ),
      ],
    );
  }
}
