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
    if (mounted && query == _permissionQuery && value != _permission) {
      setState(() => _permission = value);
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
    final label = switch (lang) {
      'zh_CN' => '简体中文',
      'en' => 'English',
      _ => '跟随系统',
    };
    OxToast.show(context, '界面语言已切换为 $label', tone: OxToastTone.success);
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'system', label: '跟随系统'),
                  OxSegmentItem(value: 'zh_CN', label: '简体中文'),
                  OxSegmentItem(value: 'en', label: 'English'),
                ],
                selectedValue: _language,
                onChanged: _setLanguage,
              ),
              SizedBox(height: sp.xs),
              Text(
                '语言偏好已持久化至本机配置，切换后立即同步给全局界面与系统提示变量。',
                style: t.typography.bodyMuted,
              ),
            ],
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
                title: '启用通知提醒',
                subtitle: '关闭后不再发出任务与工具审批提醒',
                trailing: OxSwitch(
                  value: _enabled,
                  semanticLabel: '启用通知提醒',
                  onChanged: (v) => _updatePrefs(enabled: v),
                ),
              ),
              if (_enabled &&
                  _permission != 'unavailable' &&
                  _permission != 'allowed')
                OxListTile(
                  title: '系统通知权限',
                  subtitle: '允许后，可从通知打开或停止后台回复',
                  trailing: OxButton(
                    label: _permission == 'ask' ? '允许通知' : '打开系统设置',
                    size: OxButtonSize.compact,
                    onPressed: () => _checkPermission(request: true),
                  ),
                ),
              OxListTile(
                title: '长任务完成提醒',
                subtitle: '后台模型生成或终端命令结束时通知',
                trailing: OxSwitch(
                  value: _enabled && _taskComplete,
                  semanticLabel: '长任务完成提醒',
                  onChanged: _enabled
                      ? (v) => _updatePrefs(taskComplete: v)
                      : null,
                ),
              ),
              OxListTile(
                title: '高危工具审批提醒',
                subtitle: 'Agent 请求写盘或执行 Shell 时优先提醒',
                trailing: OxSwitch(
                  value: _enabled && _toolApproval,
                  semanticLabel: '高危工具审批提醒',
                  onChanged: _enabled
                      ? (v) => _updatePrefs(toolApproval: v)
                      : null,
                ),
              ),
              OxListTile(
                title: '安静时段（23:00–07:00）',
                subtitle: '夜间自动静音，仅在应用内保留状态',
                showDivider: false,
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
