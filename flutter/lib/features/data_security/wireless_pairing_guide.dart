import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';

/// 打开 Android 开发者选项，或显示在设备上手动进入的路径。
class WirelessPairingGuide extends StatefulWidget {
  const WirelessPairingGuide({super.key});

  @override
  State<WirelessPairingGuide> createState() => _WirelessPairingGuideState();
}

class _WirelessPairingGuideState extends State<WirelessPairingGuide> {
  static const _channel = MethodChannel('orionekox/lifecycle');
  bool _showManualPath = false;
  bool _attemptedOpen = false;

  Future<void> _openSettings(String method) async {
    bool opened;
    try {
      opened = await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
    if (mounted) {
      setState(() {
        _attemptedOpen = true;
        _showManualPath = !opened;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '在 Android 的「无线调试」打开配对码，然后在同一网络的电脑上运行 adb pair IP:端口。',
          style: t.typography.bodyMuted,
        ),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
          SizedBox(height: t.spacing.xs),
          OxButton(
            label: '打开无线调试',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: () => _openSettings('openDeveloperOptions'),
          ),
        ],
        if (_attemptedOpen) ...[
          SizedBox(height: t.spacing.xs),
          Text('首次开启时，在「关于手机」连续点按 7 次版本号。', style: t.typography.bodyMuted),
          OxButton(
            label: '关于手机',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: () => _openSettings('openDeviceInfo'),
          ),
        ],
        if (_showManualPath)
          Text('未能打开开发者选项，请在系统设置中手动进入。', style: t.typography.bodyMuted),
      ],
    );
  }
}

class OxWirelessPairingPanel extends StatefulWidget {
  const OxWirelessPairingPanel({super.key, this.initial, this.onPaired});

  final OxNativeWirelessPairing? initial;
  final ValueChanged<OxNativeWirelessPairing>? onPaired;

  @override
  State<OxWirelessPairingPanel> createState() => _OxWirelessPairingPanelState();
}

class _OxWirelessPairingPanelState extends State<OxWirelessPairingPanel>
    with WidgetsBindingObserver {
  late OxNativeWirelessPairing? _status = widget.initial;
  bool _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final next = await OxNativeWirelessPairing.status();
    if (!mounted) return;
    setState(() => _status = next);
    if (next?.paired == true) widget.onPaired?.call(next!);
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    var status = await OxNativeWirelessPairing.start();
    if (!mounted) return;
    if (status == 'permission') {
      final permission = await OxChatTaskNotifications.permission();
      if (!mounted) return;
      if (permission == 'ask') {
        final requested = await OxChatTaskNotifications.permission(
          request: true,
        );
        if (!mounted) return;
        if (requested == 'allowed') {
          status = await OxNativeWirelessPairing.start();
        }
      } else {
        await OxNativeWirelessPairing.openNotificationSettings();
      }
    }
    if (!mounted) return;
    setState(() {
      _starting = false;
      if (status != 'started') {
        _error = status == 'permission' ? '请开启配对通知' : '配对服务未启动，请重试';
      }
    });
    if (status == 'started') await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) return const WirelessPairingGuide();
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OxBadge(
            label: status.label,
            tone: status.paired ? OxBadgeTone.success : OxBadgeTone.neutral,
          ),
        ),
        SizedBox(height: t.spacing.sm),
        Text(
          '点「使用配对码配对设备」，然后在 OrionekoX 的配对通知中输入并发送六位数字。',
          style: t.typography.body,
        ),
        if (_error case final error?) ...[
          SizedBox(height: t.spacing.xs),
          Text(
            error,
            style: t.typography.label.copyWith(color: t.colors.danger),
          ),
        ],
        SizedBox(height: t.spacing.md),
        OxButton(
          label: status.paired ? '重新配对' : '打开无线调试',
          busy: _starting,
          onPressed: _starting ? null : _start,
        ),
      ],
    );
  }
}
