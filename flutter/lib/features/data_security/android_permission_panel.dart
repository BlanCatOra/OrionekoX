import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';

class OxAndroidPermissionPanel extends StatefulWidget {
  const OxAndroidPermissionPanel({super.key});

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  State<OxAndroidPermissionPanel> createState() =>
      _OxAndroidPermissionPanelState();
}

class _OxAndroidPermissionPanelState extends State<OxAndroidPermissionPanel>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('orionekox/lifecycle');
  Map<String, bool> _status = const {};
  String? _notifications;
  String? _busy;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final revision = ++_revision;
    final notifications = OxChatTaskNotifications.permission();
    Map<String, bool>? status;
    try {
      final response = await _channel.invokeMethod<Object?>('permissionState');
      if (response is Map) {
        status = {
          for (final entry in response.entries)
            if (entry.key is String && entry.value is bool)
              entry.key as String: entry.value as bool,
        };
      }
    } on PlatformException {
      status = null;
    } on MissingPluginException {
      status = null;
    }
    final permission = await notifications;
    if (!mounted || revision != _revision) return;
    setState(() {
      _status = status ?? const {};
      if (permission != 'unavailable') _notifications = permission;
    });
  }

  Future<void> _change(String permission, {bool request = false}) async {
    if (_busy != null) return;
    setState(() => _busy = permission);
    var opened = false;
    try {
      if (permission == 'notifications' && _notifications != 'allowed') {
        final state = await OxChatTaskNotifications.permission(request: true);
        opened = state != 'unavailable';
        if (mounted && opened) {
          _revision++;
          setState(() => _notifications = state);
        }
      } else {
        opened =
            await _channel.invokeMethod<bool>(
              request ? 'requestDevicePermission' : 'openPermissionSetting',
              permission,
            ) ??
            false;
      }
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
    if (!mounted) return;
    if (!opened) OxToast.show(context, '请从系统设置打开 OrionekoX 的应用权限。');
    await _refresh();
  }

  String? _label(String key) {
    return switch (_status[key]) {
      true => '已授权',
      false => '未授权',
      null => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final xiaomi = _status['xiaomi'] == true;
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          OxListTile(
            title: '通知',
            leading: const Icon(Icons.notifications_none_rounded, size: 20),
            subtitle: switch (_notifications) {
              'allowed' => '已授权',
              'ask' || 'settings' => '未授权',
              _ => null,
            },
            showChevron: true,
            onTap: _busy == null ? () => _change('notifications') : null,
          ),
          OxListTile(
            title: '麦克风',
            leading: const Icon(Icons.mic_none_rounded, size: 20),
            subtitle: _label('microphone'),
            showChevron: true,
            onTap: _busy == null
                ? () {
                    if (_status['microphone'] == true) {
                      _change('app');
                    } else {
                      _change('microphone', request: true);
                    }
                  }
                : null,
          ),
          OxListTile(
            title: '照片',
            leading: const Icon(Icons.photo_library_outlined, size: 20),
            subtitle: _status['photos'] == true
                ? '已授权'
                : _status['selectedPhotos'] == true
                ? '部分照片'
                : _label('photos'),
            showChevron: true,
            onTap: _busy == null
                ? () {
                    if (_status['photos'] == true) {
                      _change('app');
                    } else {
                      _change('photos', request: true);
                    }
                  }
                : null,
          ),
          OxListTile(
            title: '共享存储',
            leading: const Icon(Icons.folder_outlined, size: 20),
            subtitle: _label('sharedStorage'),
            showChevron: true,
            onTap: _busy == null
                ? () => _change('sharedStorage', request: true)
                : null,
          ),
          OxListTile(
            title: '无障碍',
            leading: const Icon(Icons.accessibility_new_rounded, size: 20),
            showChevron: true,
            onTap: _busy == null ? () => _change('accessibility') : null,
          ),
          OxListTile(
            title: '后台运行',
            leading: const Icon(Icons.battery_charging_full_rounded, size: 20),
            subtitle: xiaomi
                ? '省电策略'
                : _status['unrestricted'] == true
                ? '不受电池优化限制'
                : null,
            showChevron: true,
            showDivider: xiaomi,
            onTap: _busy == null ? () => _change('battery') : null,
          ),
          if (xiaomi) ...[
            OxListTile(
              title: '自启动与小窗',
              leading: const Icon(
                Icons.picture_in_picture_alt_outlined,
                size: 20,
              ),
              showChevron: true,
              onTap: _busy == null ? () => _change('xiaomiPermissions') : null,
            ),
            OxListTile(
              title: '锁定最近任务',
              leading: const Icon(Icons.lock_outline_rounded, size: 20),
              showChevron: true,
              showDivider: false,
              onTap: () => OxDialog.alert(
                context,
                title: '锁定最近任务',
                message: '打开最近任务，长按 OrionekoX 的卡片，选择锁定。',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
