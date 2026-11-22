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
    final c = t.colors;
    final sp = t.spacing;
    return OxPageScaffold(
      title: 'Agent 权限管理',
      subtitle: '按能力粒度授权 · 最小权限隔离',
      children: [
        const OxStatusBanner(
          title: '能力隔离与审批边界',
          message:
              '默认只读：未显式开启的能力一律拦截，改动即时持久化至本机。\n'
              '高危防护：即使开启终端命令，涉及写盘与删除的高危调用仍会要求二次确认。',
          tone: OxStatusTone.info,
        ),
        SizedBox(height: sp.md),
        Text(
          '全局能力开关',
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(13.0, max: 17.9),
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
                '系统级 Shizuku 授权需在 Android 开发者选项内单独完成；权限变更立即对全部活跃会话生效。',
                style: t.typography.bodyMuted.copyWith(
                  fontSize: t.typography.sp(12.5, max: 17.2),
                  height: 1.55,
                  color: c.contentSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
