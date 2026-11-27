import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/data_security/wireless_pairing_guide.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:ox_glass/ox_glass.dart';

export 'package:orionekox/core/services/settings/ox_wireless_pairing.dart'
    show OxPairHandshakeVerifier, OxPairVerifyResult;

/// 本机设备、局域网 Harness 发现和无线调试配对。
class OxV4DevicesPage extends StatefulWidget {
  const OxV4DevicesPage({
    super.key,
    required this.providers,
    this.terminalController,
    this.discovery,
    this.verifier,
    this.initialPairMode = false,
    this.initialPairEndpoint,
    this.onPairModeChanged,
    this.onOpenRemoteChats,
  });

  final OxAppProviders providers;
  final OxTerminalController? terminalController;
  final OxDeviceDiscoveryService? discovery;
  final OxPairHandshakeVerifier? verifier;
  final bool initialPairMode;
  final String? initialPairEndpoint;
  final ValueChanged<bool>? onPairModeChanged;
  final VoidCallback? onOpenRemoteChats;

  @override
  State<OxV4DevicesPage> createState() => OxV4DevicesPageState();
}

class OxV4DevicesPageState extends State<OxV4DevicesPage> {
  final GlobalKey<OxOtpCapsuleInputState> _otpKey =
      GlobalKey<OxOtpCapsuleInputState>();
  late final TextEditingController _endpointCtrl;

  bool _inPairView = false;
  bool _scanning = false;
  bool _verifying = false;
  List<OxDiscoveredHost>? _discovered;
  String _scanMessage = '';
  String _otpCode = '';
  String _verifyFeedback = '';
  bool _verifyError = false;
  bool _verifySuccess = false;
  int _shakeEpoch = 0;
  int _verificationId = 0;

  bool get isInPairView => _inPairView;

  void exitPairView() {
    if (!_inPairView) return;
    setState(() {
      _inPairView = false;
      _verifying = false;
      _verificationId++;
      _otpCode = '';
    });
    widget.onPairModeChanged?.call(false);
  }

  void enterPairView({String? presetEndpoint}) {
    if (presetEndpoint != null && presetEndpoint.trim().isNotEmpty) {
      _endpointCtrl.text = presetEndpoint.trim();
    } else if (_endpointCtrl.text.trim().isEmpty &&
        widget.providers.wirelessPairing.hasTarget) {
      _endpointCtrl.text = widget.providers.wirelessPairing.target;
    }
    setState(() {
      _inPairView = true;
      _verificationId++;
      _verifying = false;
      _verifyFeedback = '';
      _verifyError = false;
      _verifySuccess = false;
    });
    widget.onPairModeChanged?.call(true);
    if (widget.verifier != null && _endpointCtrl.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _otpKey.currentState?.focusFirstEmpty();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _inPairView = widget.initialPairMode;
    _endpointCtrl = TextEditingController(
      text: widget.initialPairEndpoint ?? widget.providers.wirelessPairing.target,
    );
    widget.providers.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_onChanged);
    _endpointCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _scanLanHosts() async {
    final service = widget.discovery ?? OxDeviceDiscoveryService();
    setState(() {
      _scanning = true;
      _scanMessage = '';
    });
    try {
      final supported = await service.isSupported();
      if (!supported) {
        if (!mounted) return;
        setState(() {
          _scanning = false;
          _discovered = const <OxDiscoveredHost>[];
          _scanMessage = '当前运行环境不支持局域网 mDNS 扫描。';
        });
        return;
      }
      final hosts = await service.discover();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _discovered = hosts;
        _scanMessage = hosts.isEmpty
            ? '未发现 Harness 主机。请确认电脑端已启动桥接服务并开启局域网发现。'
            : '发现 ${hosts.length} 台 Harness 主机';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _discovered = const <OxDiscoveredHost>[];
        _scanMessage = '扫描失败：$e';
      });
    }
  }

  void _clearVerificationFeedback() {
    if (_verifyFeedback.isEmpty && !_verifying) return;
    setState(() {
      _verificationId++;
      _verifying = false;
      _verifyError = false;
      _verifySuccess = false;
      _verifyFeedback = '';
    });
  }

  Future<void> _submitVerification() async {
    if (_verifying) return;
    final parsed = parseWirelessPairingTarget(_endpointCtrl.text);
    if (parsed == null) {
      setState(() {
        _verifyError = true;
        _verifySuccess = false;
        _verifyFeedback = '请先按 主机地址:端口 格式填写目标节点（例如 192.0.2.10:37000）';
        _shakeEpoch += 1;
      });
      return;
    }

    final code = (_otpKey.currentState?.currentCode ?? _otpCode).trim();
    if (code.length != 6 || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _verifyError = true;
        _verifySuccess = false;
        _verifyFeedback = '请输入完整的 6 位数字验证码';
        _shakeEpoch += 1;
      });
      return;
    }

    final verificationId = ++_verificationId;
    setState(() {
      _verifying = true;
      _verifyError = false;
      _verifySuccess = false;
      _verifyFeedback = '正在校验 ${parsed.authority} 的配对码…';
    });

    final res = await verifyWirelessPairing(
      widget.verifier,
      host: parsed.host,
      port: parsed.port,
      code: code,
    );
    if (!mounted || !_inPairView || verificationId != _verificationId) return;

    if (res.ok) widget.providers.markWirelessPaired(parsed.host, parsed.port);
    setState(() {
      _verifying = false;
      _verifyError = !res.ok;
      _verifySuccess = res.ok;
      _verifyFeedback = res.message;
      if (!res.ok) _shakeEpoch++;
    });
  }

  Future<void> _pasteFromClipboard() async {
    final input = _otpKey.currentState;
    if (input == null) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || !_inPairView || !identical(input, _otpKey.currentState)) return;
    final raw = data?.text ?? '';
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      setState(() {
        _verifyError = true;
        _verifyFeedback = '剪贴板中未找到数字验证码';
      });
      return;
    }
    input.setCode(digits);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 28.0;

    return PopScope(
      canPop: !_inPairView,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _inPairView) {
          exitPairView();
        }
      },
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              t.spacing.pageHorizontal,
              14,
              t.spacing.pageHorizontal,
              bottomPad,
            ),
            children: _inPairView
                ? _buildPairViewChildren(context, t)
                : _buildDevicesOverviewChildren(context, t),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDevicesOverviewChildren(
    BuildContext context,
    OxThemeTokens t,
  ) {
    final c = t.colors;
    final pairing = widget.providers.wirelessPairing;

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              '设备',
              style: t.typography.resolvedPageTitle.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          OxButton(
            label: '配对设备',
            icon: Icons.add_link_rounded,
            size: OxButtonSize.compact,
            onPressed: () => enterPairView(),
          ),
        ],
      ),
      const SizedBox(height: 18),
      // 1. 本机卡片（极简：仅「本机」+「在线」）
      _DeviceSurfaceCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.smartphone_rounded,
                size: 19,
                color: c.contentPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '本机',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.typography.cardTitle.copyWith(
                  color: c.contentPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: c.statusSuccess.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.statusSuccess,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '在线',
                    style: t.typography.label.copyWith(
                      color: c.statusSuccess,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (pairing.hasTarget) ...[
        const SizedBox(height: 12),
        OxCard(
          onTap: () => enterPairView(presetEndpoint: pairing.target),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.devices_other_rounded,
                  size: 19,
                  color: c.contentPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pairing.target,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pairing.state.label,
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
              OxButton(
                label: '移除',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: widget.providers.clearWirelessPairing,
              ),
            ],
          ),
        ),
      ],
      if (widget.onOpenRemoteChats != null) ...[
        const SizedBox(height: 10),
        _DeviceSurfaceCard(
          child: OxListTile(
            title: '远程会话',
            showChevron: true,
            showDivider: false,
            onTap: widget.onOpenRemoteChats,
          ),
        ),
      ],
      const SizedBox(height: 24),
      // 2. 局域网主机发现
      OxSectionHeader(
        title: '局域网发现',
        trailing: OxButton(
          label: '输入地址',
          tone: OxButtonTone.ghost,
          size: OxButtonSize.compact,
          onPressed: () => HarnessConnectionPage.openRemoteDraft(
            context,
            widget.providers,
          ),
        ),
      ),
      if (_scanning) ...[
        const OxBlueFlutedGlassBanner(label: '正在扫描局域网 mDNS 服务…'),
        const SizedBox(height: 10),
      ],
      if (_scanMessage.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            _scanMessage,
            style: t.typography.bodyMuted.copyWith(
              color: c.contentSecondary,
            ),
          ),
        ),
      ],
      if (_discovered == null && !_scanning)
        OxDashedBorderBox(
          padding: const EdgeInsets.all(16),
          backgroundColor: c.surfaceSubtle,
          borderColor: c.borderStrong.withValues(alpha: 0.48),
          borderRadius: t.radius.cardBorderRadius,
          dashLength: 5.5,
          dashGap: 4.5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: c.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.radar_rounded,
                      size: 19,
                      color: c.contentSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '尚未发现局域网设备',
                          style: t.typography.cardTitle.copyWith(
                            color: c.contentPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '查找同一局域网内的 Harness 主机',
                          style: t.typography.bodyMuted.copyWith(
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: OxButton(
                  label: '扫描局域网',
                  icon: Icons.radar_rounded,
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _scanLanHosts,
                ),
              ),
            ],
          ),
        )
      else if (_discovered != null && _discovered!.isNotEmpty)
        for (final host in _discovered!) ...[
          _DeviceSurfaceCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        host.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        host.endpoint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.bodyMuted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OxButton(
                  label: '配置连接',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => HarnessConnectionPage.openRemoteDraft(
                    context,
                    widget.providers,
                    endpoint: 'http://${host.endpoint}',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      if (_discovered != null && !_scanning)
        Align(
          alignment: Alignment.centerRight,
          child: OxButton(
            label: '重新扫描',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _scanLanHosts,
          ),
        ),
    ];
  }

  List<Widget> _buildPairViewChildren(
    BuildContext context,
    OxThemeTokens t,
  ) {
    final c = t.colors;

    return [
      if (widget.onPairModeChanged == null) ...[
        Row(
          children: [
            Semantics(
              button: true,
              label: '返回设备列表',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: exitPairView,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: Text(
                      '‹ 返回设备',
                      style: t.typography.body.copyWith(
                        fontWeight: FontWeight.w500,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
      ],
      Text(
        '设备配对',
        style: t.typography.resolvedPageTitle.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      _DeviceSurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '目标节点（地址:配对端口）',
              style: t.typography.label.copyWith(color: c.inkMuted),
            ),
            const SizedBox(height: 6),
            OxTextField(
              controller: _endpointCtrl,
              hint: '例如 192.0.2.10:37000',
              onChanged: (_) => _clearVerificationFeedback(),
              mono: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (widget.verifier == null) ...[
        const WirelessPairingGuide(),
        const SizedBox(height: 14),
      ],
      if (_verifying) ...[
        const OxBlueFlutedGlassBanner(label: '正在校验配对码…'),
        const SizedBox(height: 14),
      ],
      Text(
        '输入设备端显示的 6 位验证码',
        textAlign: TextAlign.center,
        style: t.typography.bodyMuted,
      ),
      const SizedBox(height: 10),
      OxOtpCapsuleInput(
        key: _otpKey,
        shakeEpoch: _shakeEpoch,
        hasError: _verifyError,
        onChanged: (val) {
          _otpCode = val;
          _clearVerificationFeedback();
        },
        onSubmitted: (_) => _submitVerification(),
      ),
      const SizedBox(height: 10),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 22),
        child: _verifyFeedback.isEmpty
            ? const SizedBox.shrink()
            : Text(
                _verifyFeedback,
                textAlign: TextAlign.center,
                style: t.typography.bodyMuted.copyWith(
                  color: _verifyError
                      ? c.danger
                      : (_verifySuccess ? c.success : c.inkSecondary),
                ),
              ),
      ),
      const SizedBox(height: 12),
      OxButton(
        label: '验证',
        tone: OxButtonTone.primary,
        expanded: true,
        onPressed: _verifying ? null : _submitVerification,
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          OxButton(
            label: '从剪贴板粘贴',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _verifying ? null : _pasteFromClipboard,
          ),
          const SizedBox(width: 10),
          OxButton(
            label: '清空重填',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _verifying
                ? null
                : () {
                    _otpKey.currentState?.setCode('');
                    setState(() {
                      _verifyFeedback = '';
                      _verifyError = false;
                      _verifySuccess = false;
                    });
                  },
          ),
        ],
      ),
    ];
  }
}

class _DeviceSurfaceCard extends StatelessWidget {
  const _DeviceSurfaceCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return OxCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: child,
    );
  }
}
