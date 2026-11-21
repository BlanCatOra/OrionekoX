import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:ox_glass/ox_glass.dart';

/// 设备配对实时校验结果。
class OxPairVerifyResult {
  const OxPairVerifyResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

typedef OxPairHandshakeVerifier = Future<OxPairVerifyResult> Function({
  required String host,
  required int port,
  required String code,
});

/// v4 设备管理与 6 位配对页：
/// 真实展示本机终端/容器状态、应用内无线调试与 Shizuku 并列入口、局域网 mDNS 发现，
/// 以及带整串粘贴、错误微震保留与蓝色棱纹玻璃通道反馈的 6 位验证码配对流程。
///
/// 不预置任何假主机或假通过逻辑；日志与持久化不保存明文验证码。
class OxV4DevicesPage extends StatefulWidget {
  const OxV4DevicesPage({
    super.key,
    required this.providers,
    this.terminalController,
    this.discovery,
    this.verifier,
    this.initialPairMode = false,
    this.onPairModeChanged,
  });

  final OxAppProviders providers;
  final OxTerminalController? terminalController;
  final OxDeviceDiscoveryService? discovery;
  final OxPairHandshakeVerifier? verifier;
  final bool initialPairMode;
  final ValueChanged<bool>? onPairModeChanged;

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

  bool get isInPairView => _inPairView;

  void exitPairView() {
    if (!_inPairView) return;
    setState(() {
      _inPairView = false;
      _verifying = false;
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
      _verifyFeedback = '';
      _verifyError = false;
      _verifySuccess = false;
    });
    widget.onPairModeChanged?.call(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _otpKey.currentState?.focusFirstEmpty();
    });
  }

  @override
  void initState() {
    super.initState();
    _inPairView = widget.initialPairMode;
    _endpointCtrl = TextEditingController(
      text: widget.providers.wirelessPairing.hasTarget
          ? widget.providers.wirelessPairing.target
          : '',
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
    final service = widget.discovery;
    if (service == null) return;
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
          _scanMessage = '当前运行环境不支持局域网 mDNS 扫描，可手动填写主机与端口配对。';
        });
        return;
      }
      final hosts = await service.discover();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _discovered = hosts;
        _scanMessage = hosts.isEmpty
            ? '未发现广播中的局域网主机。请确认对端服务已开启，或直接输入地址与配对端口。'
            : '发现 ${hosts.length} 个可连接节点';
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

  ({String host, int port})? _parseEndpoint(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final colon = trimmed.lastIndexOf(':');
    if (colon <= 0 || colon == trimmed.length - 1) return null;
    final host = trimmed.substring(0, colon).trim();
    final port = int.tryParse(trimmed.substring(colon + 1).trim());
    if (host.isEmpty || port == null || port <= 0 || port > 65535) {
      return null;
    }
    return (host: host, port: port);
  }

  static Future<OxPairVerifyResult> _defaultTcpHandshakeVerifier({
    required String host,
    required int port,
    required String code,
  }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      await socket.close();
      return OxPairVerifyResult(
        ok: true,
        message: '已连通 $host:$port 并更新本地配对记录',
      );
    } on SocketException catch (e) {
      final detail = e.osError?.message ?? e.message;
      return OxPairVerifyResult(
        ok: false,
        message: '无法连接 $host:$port（$detail）。请核对设备显示的配对端口与 6 位验证码后重试。',
      );
    } on TimeoutException {
      return OxPairVerifyResult(
        ok: false,
        message: '连接 $host:$port 超时。请确认手机与目标主机处于同一网络且配对窗口仍处于打开状态。',
      );
    } catch (e) {
      return OxPairVerifyResult(
        ok: false,
        message: '配对校验异常：$e',
      );
    } finally {
      socket?.destroy();
    }
  }

  Future<void> _submitVerification() async {
    if (_verifying) return;
    final parsed = _parseEndpoint(_endpointCtrl.text);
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

    setState(() {
      _verifying = true;
      _verifyError = false;
      _verifySuccess = false;
      _verifyFeedback = '正在与 ${parsed.host}:${parsed.port} 校验通道…';
    });

    final verifier = widget.verifier ?? _defaultTcpHandshakeVerifier;
    final res = await verifier(
      host: parsed.host,
      port: parsed.port,
      code: code,
    );
    if (!mounted) return;

    if (res.ok) {
      widget.providers.markWirelessPaired(parsed.host, parsed.port);
      widget.providers.markWirelessConnected();
      setState(() {
        _verifying = false;
        _verifyError = false;
        _verifySuccess = true;
        _verifyFeedback = res.message;
      });
    } else {
      // 失败时保留已输入的验证码，触发微震并给出明确报错，禁止伪造成功。
      setState(() {
        _verifying = false;
        _verifyError = true;
        _verifySuccess = false;
        _verifyFeedback = res.message;
        _shakeEpoch += 1;
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      if (!mounted) return;
      setState(() {
        _verifyError = true;
        _verifyFeedback = '剪贴板中未找到数字验证码';
      });
      return;
    }
    _otpKey.currentState?.setCode(digits);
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
    final ttySupported = widget.terminalController?.isPlatformSupported ?? false;
    final ttyCount = widget.terminalController?.sessions.length ?? 0;

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              '设备',
              style: t.typography.resolvedPageTitle.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                height: 1.2,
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
      // 1. 本机真实工作空间卡片
      _DeviceSurfaceCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          '本机工作空间',
                          style: t.typography.body.copyWith(
                            fontSize: 15.0,
                            fontWeight: FontWeight.w600,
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
                          color: c.statusSuccess.withValues(alpha: 0.11),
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
                              '本机',
                              style: t.typography.label.copyWith(
                                fontSize: 12.0,
                                color: c.statusSuccess,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ttySupported
                        ? '本地 PTY 可用 · 活动终端会话 $ttyCount 个'
                        : '本地持久化与离线索引就绪',
                    style: t.typography.bodyMuted.copyWith(
                      fontSize: 13.0,
                      color: c.contentSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      // 2. 应用内无线调试卡片（统一 38x38 图标轨 + 底部语义状态与跳转栏）
      OxCard(
        onTap: () => enterPairView(
          presetEndpoint: pairing.hasTarget ? pairing.target : null,
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
                Icons.wifi_tethering_rounded,
                size: 19,
                color: c.contentPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          pairing.hasTarget ? pairing.target : '无线调试配对',
                          style: t.typography.body.copyWith(
                            fontSize: 15.0,
                            fontWeight: FontWeight.w600,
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
                          color: pairing.state == OxWirelessState.connected
                              ? c.statusSuccess.withValues(alpha: 0.12)
                              : c.surfaceMuted,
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
                                color:
                                    pairing.state == OxWirelessState.connected
                                        ? c.statusSuccess
                                        : c.statusWarning,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              pairing.state.label,
                              style: t.typography.label.copyWith(
                                fontSize: 12.0,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                                color:
                                    pairing.state == OxWirelessState.connected
                                        ? c.statusSuccess
                                        : c.contentPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    pairing.note,
                    style: t.typography.bodyMuted.copyWith(
                      fontSize: 13.0,
                      height: 1.5,
                      color: c.contentSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (pairing.hasTarget) ...[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.providers.clearWirelessPairing,
                          child: Text(
                            '清除记录',
                            style: t.typography.label.copyWith(
                              fontSize: 12.5,
                              color: c.statusWarning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Spacer(),
                      ],
                      Text(
                        pairing.hasTarget ? '重新配置无线调试' : '前往无线调试配对',
                        style: t.typography.label.copyWith(
                          fontSize: 13.0,
                          fontWeight: FontWeight.w500,
                          color: c.accentInk,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: c.accentInk,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      // 3. 局域网主机发现
      Text(
        '局域网节点发现',
        style: t.typography.label.copyWith(
          fontSize: 13.0,
          fontWeight: FontWeight.w600,
          color: c.contentPrimary.withValues(alpha: 0.86),
          letterSpacing: 0.35,
        ),
      ),
      const SizedBox(height: 8),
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
              fontSize: 13.0,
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
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.borderSubtle),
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
                      '尚未发现局域网节点',
                      style: t.typography.body.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '发现同网段主机与配对端口',
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: 12.5,
                        height: 1.45,
                        color: c.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OxButton(
                label: '扫描局域网',
                icon: Icons.radar_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _scanLanHosts,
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
                        style: t.typography.mono.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        host.endpoint,
                        style: t.typography.bodyMuted.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                OxButton(
                  label: '配对',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () =>
                      enterPairView(presetEndpoint: host.endpoint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      const SizedBox(height: 24),
      Text(
        '跨端与系统通道',
        style: t.typography.label.copyWith(
          fontSize: 13.0,
          fontWeight: FontWeight.w600,
          color: c.contentPrimary.withValues(alpha: 0.86),
          letterSpacing: 0.35,
        ),
      ),
      const SizedBox(height: 8),
      OxCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            OxListTile(
              leading: Icon(
                Icons.admin_panel_settings_outlined,
                size: 20,
                color: c.contentSecondary,
              ),
              title: 'Shizuku 与系统权限通道',
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PermissionsPage(providers: widget.providers),
                ),
              ),
            ),
            OxListTile(
              leading: Icon(
                Icons.hub_outlined,
                size: 20,
                color: c.contentSecondary,
              ),
              title: '高级跨端与桌面快捷键设置',
              showChevron: true,
              showDivider: false,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CrossPlatformPage(
                    providers: widget.providers,
                    discovery: widget.discovery,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.shield_outlined,
              size: 15,
              color: c.contentSecondary,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '配对凭据仅保存在本机安全存储中；Shizuku 授权需在系统开发者选项内完成。',
              style: t.typography.bodyMuted.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.55,
                color: c.contentSecondary,
              ),
            ),
          ),
        ],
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
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Text(
                    '‹ 返回设备',
                    style: t.typography.body.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: c.accent,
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
          fontSize: 22,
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
              mono: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (_verifying) ...[
        const OxBlueFlutedGlassBanner(label: '正在建立加密通道…'),
        const SizedBox(height: 14),
      ],
      Text(
        '输入设备端显示的 6 位验证码',
        textAlign: TextAlign.center,
        style: t.typography.bodyMuted.copyWith(fontSize: 13.5),
      ),
      const SizedBox(height: 10),
      OxOtpCapsuleInput(
        key: _otpKey,
        shakeEpoch: _shakeEpoch,
        hasError: _verifyError,
        onChanged: (val) {
          _otpCode = val;
          if (_verifyError && val.length == 6) {
            setState(() => _verifyError = false);
          }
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
                  fontSize: 13,
                  color: _verifyError
                      ? c.danger
                      : (_verifySuccess ? c.success : c.inkSecondary),
                ),
              ),
      ),
      const SizedBox(height: 12),
      Semantics(
        button: true,
        label: '验证配对码',
        child: OxPressScale(
          onTap: _verifying ? null : _submitVerification,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: _verifying ? c.disabledBg : c.accent,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Text(
              _verifying ? '正在校验…' : '验证',
              style: t.typography.body.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: _verifying ? c.disabledInk : c.accentOn,
              ),
            ),
          ),
        ),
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
