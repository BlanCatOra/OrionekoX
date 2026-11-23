import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, this.providers});

  /// 共享状态；传入后读写真实权限开关与系统通道状态。
  final OxAppProviders? providers;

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
    final initial = p?.wirelessPairing.hasTarget == true
        ? p!.wirelessPairing.target
        : '';
    await OxSheet.show<void>(
      context,
      title: '无线调试配对',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: initial),
          TextEditingController(),
        ],
        builder: (ctx, ctrls) {
          final endpointCtrl = ctrls[0];
          final codeCtrl = ctrls[1];
          var busy = false;
          String feedback = '';
          bool isErr = false;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '在系统「开发者选项 → 无线调试 → 使用配对码配对设备」中查看本机 IP:端口 与 6 位配对码。',
                    style: t.typography.bodyMuted,
                  ),
                  SizedBox(height: sp.sm),
                  OxTextField(
                    label: 'IP 地址与端口',
                    hint: '例如 127.0.0.1:37123 或本机局域网 IP:端口',
                    controller: endpointCtrl,
                    mono: true,
                  ),
                  SizedBox(height: sp.sm),
                  OxTextField(
                    label: '6 位无线调试配对码',
                    hint: '6 位数字',
                    controller: codeCtrl,
                    mono: true,
                    keyboardType: TextInputType.number,
                  ),
                  if (feedback.isNotEmpty) ...[
                    SizedBox(height: sp.xs),
                    Text(
                      feedback,
                      style: t.typography.bodyMuted.copyWith(
                        color: isErr ? t.colors.danger : t.colors.success,
                      ),
                    ),
                  ],
                  SizedBox(height: sp.md),
                  OxButton(
                    label: busy ? '正在校验…' : '验证并保存配对',
                    expanded: true,
                    busy: busy,
                    onPressed: busy
                        ? null
                        : () async {
                            final raw = endpointCtrl.text.trim();
                            final colon = raw.lastIndexOf(':');
                            final host = colon > 0 ? raw.substring(0, colon).trim() : '';
                            final port = colon > 0
                                ? int.tryParse(raw.substring(colon + 1).trim())
                                : null;
                            final code = codeCtrl.text.trim();
                            if (host.isEmpty ||
                                port == null ||
                                port <= 0 ||
                                port > 65535) {
                              setSheetState(() {
                                isErr = true;
                                feedback = '请按 IP:端口 格式输入有效地址';
                              });
                              return;
                            }
                            if (!RegExp(r'^\d{6}$').hasMatch(code)) {
                              setSheetState(() {
                                isErr = true;
                                feedback = '请输入完整的 6 位数字配对码';
                              });
                              return;
                            }
                            setSheetState(() {
                              busy = true;
                              isErr = false;
                              feedback = '正在连接 $host:$port…';
                            });
                            Socket? sock;
                            try {
                              sock = await Socket.connect(
                                host,
                                port,
                                timeout: const Duration(seconds: 3),
                              );
                              await sock.close();
                              p?.markWirelessPaired(host, port);
                              p?.markWirelessConnected();
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                              }
                            } catch (e) {
                              setSheetState(() {
                                busy = false;
                                isErr = true;
                                feedback = '无法连通 $host:$port，请确认无线调试窗口处于打开状态。';
                              });
                            } finally {
                              sock?.destroy();
                            }
                          },
                  ),
                ],
              );
            },
          );
        },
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
                    : '通过系统无线调试配对码建立本机调试通道',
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
