import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PrivacySettingsPage extends StatefulWidget {
  const PrivacySettingsPage({super.key});

  @override
  State<PrivacySettingsPage> createState() => _PrivacySettingsPageState();
}

class _PrivacySettingsPageState extends State<PrivacySettingsPage> {
  bool _telemetry = false;
  bool _redactLogs = true;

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
                subtitle: _telemetry ? '已开启' : '已关闭（不上传任何数据）',
                trailing: Switch(
                  value: _telemetry,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _telemetry = v),
                ),
              ),
              OxListTile(
                title: '日志自动脱敏',
                subtitle: '导出前自动替换 API Key 与路径',
                trailing: Switch(
                  value: _redactLogs,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _redactLogs = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
