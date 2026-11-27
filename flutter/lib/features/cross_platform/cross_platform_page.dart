import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';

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
  const CrossPlatformPage({super.key, this.providers, this.discovery, this.chatRuntime, this.onOpenConversation});

  final OxChatRuntimeController? chatRuntime;
  final ValueChanged<OxChatTaskRef>? onOpenConversation;

  /// 共享状态；传入后读真实配对记录。
  final OxAppProviders? providers;

  /// 设备发现服务；测试可注入，默认走平台通道。
  final OxDeviceDiscoveryService? discovery;

  @override
  State<CrossPlatformPage> createState() => _CrossPlatformPageState();
}

class _CrossPlatformPageState extends State<CrossPlatformPage> {
  _CrossTab _tab = _CrossTab.lanDiscovery;
  bool _scanning = false;
  final TextEditingController _pinCtrl = TextEditingController(text: '482910');

  /// 真实扫描结果；null 表示还没扫描。
  List<OxDiscoveredHost>? _found;
  String _scanNote = '';
  bool get _demoMode => widget.providers == null && widget.discovery == null;

  /// 演示主机：仅在没有 discovery 服务时使用。
  List<_DiscoveredHost> get _demoDiscovered => _demoDiscoveredData;

  static final List<_DiscoveredHost> _demoDiscoveredData = <_DiscoveredHost>[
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

  /// 演示配对设备：仅在没有 providers 时使用。
  List<_PairedDevice> get _demoPairedDevices => _demoPairedDevicesData;

  static final List<_PairedDevice> _demoPairedDevicesData = <_PairedDevice>[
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

  /// 演示远程任务：仅在没有 providers 时使用。
  List<_RemoteTask> get _demoRemoteTasks => _demoRemoteTasksData;

  static final List<_RemoteTask> _demoRemoteTasksData = <_RemoteTask>[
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

  List<_DiscoveredHost> get _discovered {
    if (_demoMode) return _demoDiscovered;
    return (_found ?? const <OxDiscoveredHost>[])
        .map(
          (h) => _DiscoveredHost(
            id: h.endpoint,
            name: h.name,
            address: h.endpoint,
            platform: 'NSD',
          ),
        )
        .toList();
  }

  /// 当前展示的配对设备：有 providers 时来自真实无线配对记录。
  List<_PairedDevice> get _pairedDevices {
    final providers = widget.providers;
    if (providers == null) return _demoMode ? _demoPairedDevices : const [];
    final record = providers.wirelessPairing;
    if (!record.hasVerifiedPairing) return const <_PairedDevice>[];
    return <_PairedDevice>[
      _PairedDevice(
        id: record.target,
        name: record.target,
        address: record.target,
        capabilities: <String>[record.state.label],
        online: record.state == OxWirelessState.connected,
      ),
    ];
  }

  /// 执行一次真实扫描。
  Future<void> _scan() async {
    final service = widget.discovery ?? OxDeviceDiscoveryService();
    setState(() {
      _scanning = true;
      _scanNote = '';
    });
    final supported = await service.isSupported();
    if (!supported) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _found = const <OxDiscoveredHost>[];
          _scanNote = '当前平台不支持设备发现。';
        });
      }
      return;
    }
    final hosts = await service.discover();
    if (mounted) {
      setState(() {
        _scanning = false;
        _found = hosts;
        _scanNote = hosts.isEmpty ? '未发现可连接的主机。' : '发现 ${hosts.length} 台主机。';
      });
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  /// 扫描入口：有真实服务时走通道，否则保留演示行为。
  Future<void> _scanLan() async {
    if (!_demoMode) {
      await _scan();
      return;
    }
    setState(() => _scanning = true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    setState(() => _scanning = false);
  }

  Future<void> _pairDemoHost(_DiscoveredHost host) async {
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

  VoidCallback? _hostAction([_DiscoveredHost? host]) {
    if (_demoMode) {
      return () => _pairDemoHost(
        host ?? const _DiscoveredHost(
          id: 'manual-lan-host',
          name: '自定义主机',
          address: 'my-host.local:8080',
          platform: 'LAN',
        ),
      );
    }
    final providers = widget.providers;
    if (providers == null) return null;
    return () => HarnessConnectionPage.openRemoteDraft(
      context,
      providers,
      endpoint: host == null ? '' : 'http://${host.address}',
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
              Expanded(
                child: OxAnimatedTabBody(
                  tabKey: _tab,
                  child: _buildActiveTabBody(t),
                ),
              ),
              SizedBox(width: sp.md),
              Expanded(child: _buildDesktopShortcutsPanel(t)),
            ],
          )
        else
          OxAnimatedTabBody(
            tabKey: _tab,
            child: _buildActiveTabBody(t),
          ),
      ],
    );
  }

  Widget _buildTabBar(OxThemeTokens t) {
    return OxChoiceChipGroup<_CrossTab>(
      scrollable: true,
      compact: true,
      fadeRightEdge: true,
      items: const <OxSegmentItem<_CrossTab>>[
        OxSegmentItem(value: _CrossTab.lanDiscovery, label: '局域网发现'),
        OxSegmentItem(value: _CrossTab.pairedDevices, label: '已配对设备'),
        OxSegmentItem(value: _CrossTab.remoteSessions, label: '远程会话'),
        OxSegmentItem(value: _CrossTab.desktopLayout, label: '桌面键鼠适配'),
      ],
      selectedValue: _tab,
      onChanged: (next) => setState(() => _tab = next),
    );
  }

  Widget _buildActiveTabBody(OxThemeTokens t) {
    switch (_tab) {
      case _CrossTab.lanDiscovery:
        return _buildLanTab(t);
      case _CrossTab.pairedDevices:
        final providers = widget.providers;
        if (providers == null) return _buildPairedTab(t);
        return ListenableBuilder(
          listenable: providers,
          builder: (context, child) => _buildPairedTab(t),
        );
      case _CrossTab.remoteSessions:
        if (_demoMode) return _buildRemoteTab(t);
        return OxRemoteConversations(runtime: widget.chatRuntime, providers: widget.providers, onOpen: widget.onOpenConversation);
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
            stage: '正在查找同一网络中的 Ox Host',
          ),
          SizedBox(height: sp.sm),
        ],
        if (_scanNote.isNotEmpty) ...[
          Text(_scanNote, style: t.typography.bodyMuted),
          SizedBox(height: sp.sm),
        ],
        if (!_demoMode && _discovered.isEmpty && !_scanning)
          OxCard(
            child: Text(
              _found == null
                  ? '扫描同一局域网中的 Harness 主机。'
                  : '未发现可连接的桌面端。请确认桌面端已启动并开启局域网发现。',
              style: t.typography.bodyMuted,
            ),
          ),
        ..._discovered.map((host) {
          final isMac = host.platform.toLowerCase().contains('mac');
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: t.colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isMac
                          ? Icons.laptop_mac_rounded
                          : Icons.computer_rounded,
                      size: 19,
                      color: t.colors.contentPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(host.name, style: t.typography.cardTitle),
                        const SizedBox(height: 2),
                        Text(
                          '${host.address} · ${host.platform}',
                          style: t.typography.mono.copyWith(
                            fontSize: t.typography.sp(12.0, max: 16.6),
                            color: t.colors.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OxButton(
                    label: _demoMode ? '配对' : '配置连接',
                    tone: OxButtonTone.tintedCapsule,
                    size: OxButtonSize.compact,
                    onPressed: _hostAction(host),
                  ),
                ],
              ),
            ),
          );
        }),
        SizedBox(height: sp.xs),
        OxCard(
          onTap: _hostAction(),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: t.colors.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.add_link_rounded,
                  size: 19,
                  color: t.colors.contentPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _demoMode ? '手动输入主机地址配对' : '手动输入主机地址',
                      style: t.typography.cardTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '跨子网或无 mDNS 广播时填写 IP 与端口',
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: t.typography.sp(12.5, max: 17.2),
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: t.colors.contentSecondary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.shield_outlined,
                size: 15,
                color: t.colors.contentSecondary,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                _demoMode
                    ? '演示主机可用于体验配对流程。'
                    : '选择主机后可为当前 Agent 配置 Harness 连接。',
                style: t.typography.bodyMuted.copyWith(
                  fontSize: t.typography.sp(12.5, max: 17.2),
                  height: 1.55,
                  color: t.colors.contentSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPairedTab(OxThemeTokens t) {
    final sp = t.spacing;
    if (_pairedDevices.isEmpty) {
      return OxEmptyState(
        title: '暂无已配对设备',
        actionHint: _demoMode
            ? '前往“局域网发现”扫描同一网络下的桌面端主机。'
            : '本应用收到配对回执后，设备会显示在这里。',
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
                      label: dev.online ? '在线' : '未连接',
                      tone: dev.online ? OxBadgeTone.success : OxBadgeTone.neutral,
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
                    if (_demoMode)
                      OxButton(
                        label: dev.online ? '模拟断线' : '断线重连',
                        tone: OxButtonTone.secondary,
                        onPressed: () => setState(() => dev.online = !dev.online),
                      ),
                    OxButton(
                      label: _demoMode ? '撤销配对' : '清除本地记录',
                      tone: OxButtonTone.danger,
                      onPressed: () async {
                        final ok = await OxDialog.confirm(
                          context,
                          title: _demoMode ? '撤销设备配对' : '清除本地记录',
                          message: _demoMode
                              ? '撤销后「${dev.name}」将无法访问本地会话与文件。'
                              : '清除本应用保存的「${dev.name}」配对记录。要撤销设备授权，请前往系统的无线调试设置。',
                          destructive: true,
                        );
                        if (!mounted || !ok) return;
                        if (_demoMode) {
                          setState(() => _demoPairedDevices.removeWhere((d) => d.id == dev.id));
                        } else if (widget.providers?.wirelessPairing.target == dev.id) {
                          widget.providers?.clearWirelessPairing();
                        }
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
      children: _demoRemoteTasks.map((task) {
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
