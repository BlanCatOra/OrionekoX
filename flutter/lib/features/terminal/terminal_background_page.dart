import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef _Status = ({
  int count,
  String service,
  String permission,
  String revision,
});

/// 通知和设置共用一个入口，查看会话时不会创建新终端。
class TerminalBackgroundPage extends StatefulWidget {
  const TerminalBackgroundPage({super.key});

  static const channel = MethodChannel('orionekox/terminal_background');
  static final _changes = ValueNotifier(0);
  static Route<void>? _route;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void attach(VoidCallback open) {
    if (!supported) return;
    Future<void> consumeOpen() async {
      try {
        if (await channel.invokeMethod<bool>('takeOpen') == true) open();
      } on MissingPluginException {
        return;
      } on PlatformException {
        return;
      }
    }

    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _changes.value++;
      if (call.method == 'open') await consumeOpen();
    });
    unawaited(consumeOpen());
  }

  static void detach() {
    if (supported) channel.setMethodCallHandler(null);
  }

  static Future<void> show(BuildContext context) async {
    if (_route?.isActive == true) return;
    final route = OxPageRoute<void>(
      builder: (_) => const TerminalBackgroundPage(),
    );
    _route = route;
    try {
      await Navigator.of(context).push<void>(route);
    } finally {
      if (identical(_route, route)) _route = null;
    }
  }

  @override
  State<TerminalBackgroundPage> createState() => _TerminalBackgroundPageState();
}

class _TerminalBackgroundPageState extends State<TerminalBackgroundPage>
    with WidgetsBindingObserver {
  _Status? _status;
  bool _busy = false;
  bool _loaded = false;
  String? _feedback;
  int _read = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TerminalBackgroundPage._changes.addListener(_refresh);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    TerminalBackgroundPage._changes.removeListener(_refresh);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final read = ++_read;
    _Status? next;
    try {
      final map = await TerminalBackgroundPage.channel
          .invokeMapMethod<String, Object?>('status');
      if (map case {
        'count': int count,
        'service': String service,
        'permission': String permission,
        'revision': String revision,
      }) {
        next = (
          count: count,
          service: service,
          permission: permission,
          revision: revision,
        );
      }
    } on MissingPluginException {
      next = null;
    } on PlatformException {
      next = null;
    }
    if (!mounted || read != _read) return;
    setState(() {
      _status = next;
      _loaded = true;
    });
  }

  Future<void> _act(String method) async {
    if (_busy) return;
    final snapshot = _status;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    String? feedback;
    try {
      if (method == 'stop') {
        if (await TerminalBackgroundPage.channel.invokeMethod<bool>(
              method,
              snapshot?.revision,
            ) !=
            true) {
          feedback = '未能停止显示的全部终端，请核对当前会话后重试。';
        }
      } else {
        await TerminalBackgroundPage.channel.invokeMethod<void>(method);
      }
    } on PlatformException {
      feedback = '操作未完成，请重试。';
    } on MissingPluginException {
      feedback = '无法连接终端服务';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = feedback;
    });
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final status = _status;
    final problem = _feedback;
    return OxPageScaffold(
      title: '终端后台运行',
      children: [
        if (status != null)
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.count == 0 ? '没有运行的终端' : '${status.count} 个终端正在运行',
                  style: theme.typography.body,
                ),
                SizedBox(height: theme.spacing.xs),
                Text(switch (status.service) {
                  'running' => 'Android 前台服务运行中',
                  'starting' => '正在启动 Android 前台服务',
                  'idle' => '打开终端时启动，最后一个终端结束时停止。',
                  _ => 'Android 前台服务未启动',
                }, style: theme.typography.bodyMuted),
                Divider(color: theme.colors.borderSubtle),
                Text(switch (status.permission) {
                  'allowed' => '终端通知已允许',
                  'channel' => '终端通知渠道已关闭',
                  _ => '终端通知未获允许',
                }, style: theme.typography.body),
                if (status.permission != 'allowed')
                  Text('可在此查看和停止正在运行的终端。', style: theme.typography.bodyMuted),
              ],
            ),
          ),
        if (status == null) Text(_loaded ? '无法读取终端状态' : '正在读取终端状态…'),
        if (status?.count != 0 ||
            status?.permission != 'allowed' ||
            problem != null)
          SizedBox(height: theme.spacing.md),
        if (problem != null) Text(problem),
        if (status == null && _loaded)
          OxButton(label: '重新读取', expanded: true, onPressed: _refresh),
        if (status != null && status.permission != 'allowed')
          OxButton(
            label: status.permission == 'request' ? '允许通知' : '打开系统通知设置',
            tone: OxButtonTone.secondary,
            expanded: true,
            onPressed: _busy
                ? null
                : () => _act(
                    status.permission == 'request' ? 'permission' : 'settings',
                  ),
          ),
        if (status != null &&
            status.permission != 'allowed' &&
            status.count > 0)
          SizedBox(height: theme.spacing.sm),
        if (status != null && status.count > 0)
          OxButton(
            label: '停止全部终端',
            tone: OxButtonTone.danger,
            expanded: true,
            onPressed: _busy ? null : () => _act('stop'),
          ),
      ],
    );
  }
}
