import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/data_security/wireless_pairing_guide.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, this.providers, this.verifier});

  /// 共享状态；传入后读写真实权限开关与系统通道状态。
  final OxAppProviders? providers;
  final OxPairHandshakeVerifier? verifier;

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  bool _fsWrite = false;
  bool _netAccess = true;
  bool _execCmd = false;

  @override
  void initState() {
    super.initState();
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
      child: _WirelessPairingForm(
        initialTarget: p?.wirelessPairing.target ?? '',
        verifier: widget.verifier,
        onPaired: p?.markWirelessPaired,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final p = widget.providers;
    final pairing = p?.wirelessPairing;
    final permMode = p?.toolPermissionMode ?? OxToolPermissionMode.readOnly;

    return OxPageScaffold(
      title: '权限与系统通道',
      subtitle: 'Agent 能力授权 · 无线调试与 Shizuku',
      children: [
        const OxStatusBanner(
          title: '最小权限与安全边界',
          message:
              '默认只读：未显式开启的能力一律拦截；涉及写盘与删除的高危调用会要求确认。',
          tone: OxStatusTone.info,
        ),
        SizedBox(height: sp.md),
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
                subtitle: '允许 Agent 修改指定目录代码与文档',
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
                subtitle: '允许执行公开网页检索与模型接口调用',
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
                subtitle: '高风险：允许运行本机沙箱 Shell',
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
        SizedBox(height: sp.md),
        const OxSectionHeader(title: '系统调试与提权通道'),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.wifi_tethering_rounded,
                  size: 20,
                  color: pairing?.state == OxWirelessState.connected
                      ? c.statusSuccess
                      : c.contentSecondary,
                ),
                title: '无线调试配对',
                subtitle: pairing?.hasTarget == true
                    ? '${pairing!.target} · ${pairing.state.label}'
                    : '查看系统配对方式与本应用的配对记录',
                showChevron: true,
                onTap: _openWirelessAdbSheet,
              ),
              OxListTile(
                leading: Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: 'Shizuku 系统权限通道',
                subtitle: '用于无需 Root 的系统级能力授权，需在 Shizuku 应用中批准',
                showDivider: false,
                trailing: const OxBadge(
                  label: '按需授权',
                  tone: OxBadgeTone.neutral,
                ),
              ),
            ],
          ),
        ),
        if (pairing?.hasTarget == true) ...[
          SizedBox(height: sp.xs),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: '清除无线调试记录',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => p?.clearWirelessPairing(),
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
  final OxPairHandshakeVerifier? verifier;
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
        if (widget.verifier == null)
          const WirelessPairingGuide()
        else
          Text(
            '在系统「开发者选项 → 无线调试 → 使用配对码配对设备」中查看配对地址和六位配对码。',
            style: t.typography.bodyMuted,
          ),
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
        ),
        if (_error.isNotEmpty) ...[
          SizedBox(height: sp.xs),
          Text(_error, style: t.typography.bodyMuted.copyWith(color: t.colors.danger)),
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
