import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  bool _fsWrite = false;
  bool _netAccess = true;
  bool _execCmd = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: 'Agent 权限管理',
      subtitle: '按能力粒度授权',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '写入工作区文件',
                subtitle: '允许 Agent 修改指定目录代码',
                trailing: Switch(
                  value: _fsWrite,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _fsWrite = v),
                ),
              ),
              OxListTile(
                title: '访问外部网络',
                subtitle: '允许执行网页检索与接口调用',
                trailing: Switch(
                  value: _netAccess,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _netAccess = v),
                ),
              ),
              OxListTile(
                title: '执行终端命令',
                subtitle: '高风险：允许运行容器内 Shell',
                trailing: Switch(
                  value: _execCmd,
                  activeThumbColor: t.colors.danger,
                  onChanged: (v) => setState(() => _execCmd = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
