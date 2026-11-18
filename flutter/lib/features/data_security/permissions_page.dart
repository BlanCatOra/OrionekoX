import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, this.providers});

  /// 共享状态；传入后读写真实权限开关。
  final OxAppProviders? providers;

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  /// 本地演示值；有 providers 时以全局状态为准。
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

  /// 写入工作区文件：有 providers 时读真实状态。
  bool get _fsWriteValue => widget.providers?.permFsWrite ?? _fsWrite;

  /// 访问外部网络：有 providers 时读真实状态。
  bool get _netAccessValue => widget.providers?.permNetAccess ?? _netAccess;

  /// 执行终端命令：有 providers 时读真实状态。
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
                  value: _fsWriteValue,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setFsWrite,
                ),
              ),
              OxListTile(
                title: '访问外部网络',
                subtitle: '允许执行网页检索与接口调用',
                trailing: Switch(
                  value: _netAccessValue,
                  activeThumbColor: t.colors.accent,
                  onChanged: _setNetAccess,
                ),
              ),
              OxListTile(
                title: '执行终端命令',
                subtitle: '高风险：允许运行容器内 Shell',
                trailing: Switch(
                  value: _execCmdValue,
                  activeThumbColor: t.colors.danger,
                  onChanged: _setExecCmd,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
