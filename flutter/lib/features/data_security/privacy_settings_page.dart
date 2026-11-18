import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';

class PrivacySettingsPage extends StatefulWidget {
  const PrivacySettingsPage({super.key, this.providers});

  /// 共享状态；传入后读写真实隐私开关。
  final OxAppProviders? providers;

  @override
  State<PrivacySettingsPage> createState() => _PrivacySettingsPageState();
}

class _PrivacySettingsPageState extends State<PrivacySettingsPage> {
  /// 本地演示值；有 providers 时以全局状态为准。
  bool _telemetry = false;
  bool _redactLogs = true;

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

  /// 遥测开关：有 providers 时读真实状态。
  bool get _telemetryValue => widget.providers?.telemetry ?? _telemetry;

  /// 日志脱敏：有 providers 时读真实状态。
  bool get _redactLogsValue => widget.providers?.redactLogs ?? _redactLogs;

  void _setTelemetry(bool v) {
    final p = widget.providers;
    if (p != null) {
      p.updateTelemetry(v);
      return;
    }
    setState(() => _telemetry = v);
  }

  void _setRedactLogs(bool v) {
    final p = widget.providers;
    if (p != null) {
      p.updateRedactLogs(v);
      return;
    }
    setState(() => _redactLogs = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '隐私设置',
      subtitle: '本地优先 · 默认关闭遥测',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '匿名诊断遥测',
                subtitle: _telemetryValue ? '已开启' : '已关闭（不上传任何数据）',
                trailing: Switch(
                  value: _telemetryValue,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setTelemetry,
                ),
              ),
              OxListTile(
                title: '日志自动脱敏',
                subtitle: '导出前自动替换 API Key 与路径',
                trailing: Switch(
                  value: _redactLogsValue,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setRedactLogs,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
