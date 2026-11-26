import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';

/// 打开 Android 开发者选项，或显示在设备上手动进入的路径。
class WirelessPairingGuide extends StatefulWidget {
  const WirelessPairingGuide({super.key});

  @override
  State<WirelessPairingGuide> createState() => _WirelessPairingGuideState();
}

class _WirelessPairingGuideState extends State<WirelessPairingGuide> {
  static const _channel = MethodChannel('orionekox/lifecycle');
  bool _showManualPath = false;

  Future<void> _openDeveloperOptions() async {
    bool opened;
    try {
      opened =
          await _channel.invokeMethod<bool>('openDeveloperOptions') ?? false;
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
    if (mounted) setState(() => _showManualPath = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '应用内校验暂不可用。要与电脑配对，请在 Android 11 或更高版本的「开发者选项 → 无线调试」中选择「使用配对码配对设备」。在同一网络的电脑上运行 adb pair IP:配对端口，按提示输入配对码。',
          style: t.typography.bodyMuted,
        ),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
          SizedBox(height: t.spacing.xs),
          OxButton(
            label: '打开开发者选项',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _openDeveloperOptions,
          ),
        ],
        if (_showManualPath)
          Text('未能打开开发者选项，请在系统设置中手动进入。', style: t.typography.bodyMuted),
      ],
    );
  }
}
