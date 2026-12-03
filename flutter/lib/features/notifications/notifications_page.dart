import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    super.key,
    this.providers,
    this.onOpenTask,
    this.canOpenTask,
  });

  final OxAppProviders? providers;
  final void Function(OxChatTaskRef)? onOpenTask;
  final bool Function(OxChatTaskRef)? canOpenTask;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage>
    with WidgetsBindingObserver {
  String _permission = 'unavailable';
  bool _taskChannelBlocked = false;
  String? _liveUpdate;
  int _permissionQuery = 0;
  String _fallbackLanguage = 'system';
  bool _fallbackEnabled = true;
  bool _fallbackTaskComplete = true;
  bool _fallbackToolApproval = true;
  bool _fallbackQuietHours = false;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.providers?.notificationSync.addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkPermission());
  }

  Future<void> _checkPermission({bool request = false}) async {
    final query = ++_permissionQuery;
    final value = await OxChatTaskNotifications.permission(request: request);
    final live = value == 'allowed' ? await OxChatTaskNotifications.liveUpdateStatus() : null;
    final taskChannelBlocked = value == 'settings' && await OxChatTaskNotifications.taskChannelBlocked();
    if (mounted && query == _permissionQuery &&
        (value != _permission || live != _liveUpdate || taskChannelBlocked != _taskChannelBlocked)) {
      setState(() {
        _permission = value;
        _liveUpdate = live;
        _taskChannelBlocked = taskChannelBlocked;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkPermission());
  }

  @override
  void didUpdateWidget(covariant NotificationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers == widget.providers) return;
    oldWidget.providers?.removeListener(_onChanged);
    oldWidget.providers?.notificationSync.removeListener(_onChanged);
    widget.providers?.addListener(_onChanged);
    widget.providers?.notificationSync.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.providers?.notificationSync.removeListener(_onChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  String get _language => widget.providers?.appLanguage ?? _fallbackLanguage;
  bool get _enabled =>
      widget.providers?.notificationsEnabled ?? _fallbackEnabled;
  bool get _taskComplete =>
      widget.providers?.notifyTaskComplete ?? _fallbackTaskComplete;
  bool get _toolApproval =>
      widget.providers?.notifyToolApproval ?? _fallbackToolApproval;
  bool get _quietHours =>
      widget.providers?.notifyQuietHours ?? _fallbackQuietHours;

  void _setLanguage(String lang) {
    final pv = widget.providers;
    if (pv != null) {
      pv.updateAppLanguage(lang);
    } else {
      setState(() => _fallbackLanguage = lang);
    }
  }

  void _updatePrefs({
    bool? enabled,
    bool? taskComplete,
    bool? toolApproval,
    bool? quietHours,
  }) {
    final pv = widget.providers;
    if (pv != null) {
      pv.updateNotificationPrefs(
        enabled: enabled,
        taskComplete: taskComplete,
        toolApproval: toolApproval,
        quietHours: quietHours,
      );
      return;
    }
    setState(() {
      if (enabled != null) _fallbackEnabled = enabled;
      if (taskComplete != null) _fallbackTaskComplete = taskComplete;
      if (toolApproval != null) _fallbackToolApproval = toolApproval;
      if (quietHours != null) _fallbackQuietHours = quietHours;
    });
  }

  String _taskTitle(OxTaskNotificationPayload record) {
    final task = record.chatTask;
    if (task == null) {
      return record.summary.isEmpty ? '任务 ${record.taskId}' : record.summary;
    }
    final agent = widget.providers?.activeAgentById(task.agent);
    return agent == null ? '对话回复' : '${agent.name}的回复';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );
    final tasks = widget.providers?.notificationSync.inAppTasks ?? const [];

    return OxPageScaffold(
      title: '通知与语言',
      children: [
        if (tasks.isNotEmpty) ...[
          Text('最近任务', style: sectionStyle),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tasks.length; i++)
                  OxListTile(
                    title: _taskTitle(tasks[i]),
                    wrapTitle: true,
                    subtitle: tasks[i].displayStatus != tasks[i].lastKnownStatus
                        ? tasks[i].displayStatus
                        : null,
                    onTap:
                        tasks[i].chatTask == null ||
                            widget.onOpenTask == null ||
                            widget.canOpenTask?.call(tasks[i].chatTask!) ==
                                false
                        ? null
                        : () => widget.onOpenTask!(tasks[i].chatTask!),
                    showDivider: i < tasks.length - 1,
                    trailing: OxBadge(
                      label: tasks[i].lastKnownStatus.isEmpty
                          ? '进行中'
                          : tasks[i].lastKnownStatus,
                      tone: OxBadgeTone.accent,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: sp.lg),
        ],
        Text('界面语言', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.all(sp.md),
          child: OxSegmentedControl<String>(
            items: const <OxSegmentItem<String>>[
              OxSegmentItem(value: 'system', label: '跟随系统'),
              OxSegmentItem(value: 'zh_CN', label: '简体中文'),
              OxSegmentItem(value: 'en', label: 'English'),
            ],
            selectedValue: _language,
            onChanged: _setLanguage,
          ),
        ),
        SizedBox(height: sp.lg),
        Text('通知策略', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '应用通知',
                trailing: OxSwitch(
                  value: _enabled,
                  semanticLabel: '应用通知',
                  onChanged: (v) => _updatePrefs(enabled: v),
                ),
              ),
              if (_enabled &&
                  _permission != 'unavailable' &&
                  _permission != 'allowed')
                OxListTile(
                  title: _taskChannelBlocked ? '对话任务通知' : '系统通知权限',
                  trailing: OxButton(
                    label: _permission == 'ask' ? '允许通知' : '打开系统设置',
                    size: OxButtonSize.compact,
                    onPressed: () => _checkPermission(request: true),
                  ),
                ),
              OxListTile(
                title: '长任务完成通知',
                trailing: OxSwitch(
                  value: _enabled && _taskComplete,
                  semanticLabel: '长任务完成通知',
                  onChanged: _enabled
                      ? (v) => _updatePrefs(taskComplete: v)
                      : null,
                ),
              ),
              if (_liveUpdate case final String status when _enabled)
                OxListTile(
                  title: '任务实时状态',
                  trailing: Text(switch (status) {
                    'hyperos' => '超级岛',
                    'enabled' => '已开启',
                    _ => '待开启',
                  }, style: sectionStyle),
                  showChevron: true,
                  onTap: () async {
                    final opened = await OxChatTaskNotifications.openLiveUpdateSettings();
                    if (!opened && context.mounted) OxToast.show(context, '系统设置无法打开');
                  },
                ),
              OxListTile(
                title: '高危工具审批通知',
                trailing: OxSwitch(
                  value: _enabled && _toolApproval,
                  semanticLabel: '高危工具审批通知',
                  onChanged: _enabled
                      ? (v) => _updatePrefs(toolApproval: v)
                      : null,
                ),
              ),
              OxListTile(
                title: '安静时段',
                subtitle: '23:00–07:00',
                showDivider: false,
                onTap: _enabled
                    ? () => _updatePrefs(quietHours: !_quietHours)
                    : null,
                trailing: OxSwitch(
                  value: _enabled && _quietHours,
                  semanticLabel: '安静时段',
                  onChanged: _enabled
                      ? (v) => _updatePrefs(quietHours: v)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
