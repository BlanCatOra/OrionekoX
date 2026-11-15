import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _CrossTab { lanDiscovery, pairedDevices, remoteSessions, desktopLayout }

class _DiscoveredHost {
  const _DiscoveredHost({
    required this.id,
    required this.name,
    required this.address,
    required this.platform,
  });

  final String id;
  final String name;
  final String address;
  final String platform;
}

class _PairedDevice {
  _PairedDevice({
    required this.id,
    required this.name,
    required this.address,
    required this.capabilities,
    this.online = true,
  });

  final String id;
  final String name;
  final String address;
  final List<String> capabilities;
  bool online;
}

class _RemoteTask {
  _RemoteTask({
    required this.id,
    required this.title,
    required this.hostName,
    required this.outputTail,
    this.running = true,
  });

  final String id;
  final String title;
  final String hostName;
  final String outputTail;
  bool running;
}

class CrossPlatformPage extends StatefulWidget {
  const CrossPlatformPage({super.key});

  @override
  State<CrossPlatformPage> createState() => _CrossPlatformPageState();
}

class _CrossPlatformPageState extends State<CrossPlatformPage> {
  _CrossTab _tab = _CrossTab.lanDiscovery;
  bool _scanning = false;
  final TextEditingController _pinCtrl = TextEditingController(text: '482910');

  final List<_DiscoveredHost> _discovered = <_DiscoveredHost>[
    const _DiscoveredHost(
      id: 'h1',
      name: 'Orion-Workstation',
      address: '10.0.2.2:8080',
      platform: 'Linux · Docker',
    ),
    const _DiscoveredHost(
      id: 'h2',
      name: 'MacBook-Pro-M4',
      address: '10.0.2.2:8080',
      platform: 'macOS · Local',
    ),
  ];

  final List<_PairedDevice> _pairedDevices = <_PairedDevice>[
    _PairedDevice(
      id: 'd1',
      name: 'Orion-Workstation',
      address: '10.0.2.2:8080',
      capabilities: <String>['远程会话', '文件同步', '容器执行'],
      online: true,
    ),
    _PairedDevice(
      id: 'd2',
      name: 'Office-Desktop',
      address: '10.0.2.2:8080',
      capabilities: <String>['远程会话'],
      online: false,
    ),
  ];

  final List<_RemoteTask> _remoteTasks = <_RemoteTask>[
    _RemoteTask(
      id: 'rt1',
      title: 'flutter analyze && flutter test',
      hostName: 'Orion-Workstation',
      outputTail: '[19:28:11] Running 44 widget tests...\n[19:28:14] 44/44 passed.',
      running: true,
    ),
    _RemoteTask(
      id: 'rt2',
      title: 'SQLite FTS5 索引重建',
      hostName: 'Orion-Workstation',
      outputTail: '[19:25:00] Indexed 64 markdown records in 520ms.',
      running: false,
    ),
  ];

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanLan() async {
    setState(() => _scanning = true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    setState(() => _scanning = false);
  }

  Future<void> _pairHost(_DiscoveredHost host) async {
    await OxSheet.show<void>(
      context,
      title: '配对设备 · ${host.name}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxTextField(
            label: '输入桌面端显示的 6 位配对码',
            controller: _pinCtrl,
            mono: true,
          ),
          const SizedBox(height: 12),
          OxButton(
            label: '验证并建立加密连接',
            expanded: true,
            onPressed: () {
              setState(() {
                final exists = _pairedDevices.any((d) => d.name == host.name);
                if (!exists) {
                  _pairedDevices.insert(
                    0,
                    _PairedDevice(
                      id: 'd_${DateTime.now().millisecondsSinceEpoch}',
                      name: host.name,
                      address: host.address,
                      capabilities: <String>['远程会话', '文件同步'],
                      online: true,
                    ),
                  );
                }
                _tab = _CrossTab.pairedDevices;
              });
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final isWideDesktop = MediaQuery.of(context).size.width >= 900;

    return OxPageScaffold(
      title: '跨端与局域网协同',
      subtitle: isWideDesktop ? '宽屏双栏桌面模式已激活' : '移动端协同视图',
      children: [
        _buildTabBar(t),
        SizedBox(height: sp.md),
        if (isWideDesktop)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildActiveTabBody(t)),
              SizedBox(width: sp.md),
              Expanded(child: _buildDesktopShortcutsPanel(t)),
            ],
          )
        else
          _buildActiveTabBody(t),
      ],
    );
  }

  Widget _buildTabBar(OxThemeTokens t) {
    final sp = t.spacing;
    return Wrap(
      spacing: sp.xs + 2,
      runSpacing: sp.xs + 2,
      children: [
        OxButton(
          label: '局域网发现',
          tone: _tab == _CrossTab.lanDiscovery
              ? OxButtonTone.primary
              : OxButtonTone.secondary,
          onPressed: () => setState(() => _tab = _CrossTab.lanDiscovery),
        ),
        OxButton(
          label: '已配对设备',
          tone: _tab == _CrossTab.pairedDevices
              ? OxButtonTone.primary
              : OxButtonTone.secondary,
          onPressed: () => setState(() => _tab = _CrossTab.pairedDevices),
        ),
        OxButton(
          label: '远程会话',
          tone: _tab == _CrossTab.remoteSessions
              ? OxButtonTone.primary
              : OxButtonTone.secondary,
          onPressed: () => setState(() => _tab = _CrossTab.remoteSessions),
        ),
        OxButton(
          label: '桌面键鼠适配',
          tone: _tab == _CrossTab.desktopLayout
              ? OxButtonTone.primary
              : OxButtonTone.secondary,
          onPressed: () => setState(() => _tab = _CrossTab.desktopLayout),
        ),
      ],
    );
  }

  Widget _buildActiveTabBody(OxThemeTokens t) {
    switch (_tab) {
      case _CrossTab.lanDiscovery:
        return _buildLanTab(t);
      case _CrossTab.pairedDevices:
        return _buildPairedTab(t);
      case _CrossTab.remoteSessions:
        return _buildRemoteTab(t);
      case _CrossTab.desktopLayout:
        return _buildDesktopShortcutsPanel(t);
    }
  }

  Widget _buildLanTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('局域网 mDNS 发现', style: t.typography.sectionTitle)),
            OxButton(
              label: _scanning ? '扫描中…' : '重新扫描',
              tone: OxButtonTone.secondary,
              onPressed: _scanning ? null : _scanLan,
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        if (_scanning) ...[
          const OxLoadingState(
            title: '正在扫描局域网服务',
            stage: '广播 _orionekox._tcp.local',
          ),
          SizedBox(height: sp.sm),
        ],
        ..._discovered.map((host) {
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(host.name, style: t.typography.cardTitle),
                        Text('${host.address} · ${host.platform}',
                            style: t.typography.topBarSubtitle),
                      ],
                    ),
                  ),
                  OxButton(
                    label: '配对',
                    onPressed: () => _pairHost(host),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPairedTab(OxThemeTokens t) {
    final sp = t.spacing;
    if (_pairedDevices.isEmpty) {
      return OxEmptyState(
        title: '暂无已配对设备',
        actionHint: '前往“局域网发现”扫描同一网络下的桌面端主机。',
        actionLabel: '去扫描',
        onAction: () => setState(() => _tab = _CrossTab.lanDiscovery),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _pairedDevices.map((dev) {
        return Padding(
          padding: EdgeInsets.only(bottom: sp.sm),
          child: OxCard(
            highlighted: dev.online,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(dev.name, style: t.typography.cardTitle)),
                    OxBadge(
                      label: dev.online ? '在线' : '已断开',
                      tone: dev.online ? OxBadgeTone.success : OxBadgeTone.warning,
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Text(dev.address, style: t.typography.topBarSubtitle),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: sp.xs + 2,
                  runSpacing: sp.xs,
                  children: dev.capabilities
                      .map((cap) => OxBadge(label: cap, tone: OxBadgeTone.accent))
                      .toList(),
                ),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: sp.sm,
                  children: [
                    OxButton(
                      label: dev.online ? '模拟断线' : '断线重连',
                      tone: OxButtonTone.secondary,
                      onPressed: () => setState(() => dev.online = !dev.online),
                    ),
                    OxButton(
                      label: '撤销配对',
                      tone: OxButtonTone.danger,
                      onPressed: () async {
                        final ok = await OxDialog.confirm(
                          context,
                          title: '撤销设备配对',
                          message: '撤销后「${dev.name}」将无法访问本地会话与文件。',
                          destructive: true,
                        );
                        if (!ok) return;
                        setState(
                          () => _pairedDevices.removeWhere((d) => d.id == dev.id),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildRemoteTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _remoteTasks.map((task) {
        return Padding(
          padding: EdgeInsets.only(bottom: sp.sm),
          child: OxCard(
            highlighted: task.running,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(task.title, style: t.typography.cardTitle),
                    ),
                    OxBadge(
                      label: task.running ? '执行中' : '已完成',
                      tone: task.running ? OxBadgeTone.accent : OxBadgeTone.success,
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Text('宿主机：${task.hostName}', style: t.typography.topBarSubtitle),
                SizedBox(height: sp.sm),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(sp.sm),
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                  ),
                  child: Text(task.outputTail, style: t.typography.mono),
                ),
                if (task.running) ...[
                  SizedBox(height: sp.sm),
                  OxButton(
                    label: '远程停止任务',
                    tone: OxButtonTone.danger,
                    onPressed: () => setState(() => task.running = false),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildDesktopShortcutsPanel(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('桌面宽屏与键鼠交互', style: t.typography.sectionTitle),
          SizedBox(height: sp.xs),
          Text(
            '窗口宽度 >= 900dp 自动展开双栏视图，支持外接键盘快捷键导航。',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: sp.sm),
          const OxListTile(
            title: '全局搜索 / 命令面板',
            trailing: OxBadge(label: '⌘K'),
          ),
          const OxListTile(
            title: '新建对话 / 切换 Agent',
            trailing: OxBadge(label: '⌘N'),
          ),
          const OxListTile(
            title: '切换三套主题',
            trailing: OxBadge(label: '⌘⇧T'),
          ),
          const OxListTile(
            title: '返回上一级 / 关闭弹层',
            trailing: OxBadge(label: 'Esc'),
          ),
        ],
      ),
    );
  }
}
