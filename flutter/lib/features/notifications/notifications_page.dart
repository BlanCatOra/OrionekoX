import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  String _fallbackLanguage = 'system';
  bool _fallbackEnabled = true;
  bool _fallbackTaskComplete = true;
  bool _fallbackToolApproval = true;
  bool _fallbackQuietHours = false;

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
    final tasks = widget.providers?.notificationSync.dispatchedNotifications ??
        const [];

    return OxPageScaffold(
      title: '通知与语言',
      children: [
        if (tasks.isNotEmpty) ...[
          Text('进行中任务', style: sectionStyle),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tasks.length; i++)
                  OxListTile(
                    title: tasks[i].summary.isEmpty
                        ? '任务 ${tasks[i].taskId}'
                        : tasks[i].summary,
                    subtitle: tasks[i].displayStatus,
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
              OxListTile(
                title: '长任务完成提醒',
                subtitle: '后台模型生成或终端命令结束时通知',
                trailing: OxSwitch(
                  value: _enabled && _taskComplete,
                  semanticLabel: '长任务完成提醒',
                  onChanged:
                      _enabled ? (v) => _updatePrefs(taskComplete: v) : null,
                ),
              ),
              OxListTile(
                title: '高危工具审批提醒',
                subtitle: 'Agent 请求写盘或执行 Shell 时优先提醒',
                trailing: OxSwitch(
                  value: _enabled && _toolApproval,
                  semanticLabel: '高危工具审批提醒',
                  onChanged:
                      _enabled ? (v) => _updatePrefs(toolApproval: v) : null,
                ),
              ),
              OxListTile(
                title: '安静时段（23:00–07:00）',
                subtitle: '夜间自动静音，仅在应用内保留状态',
                showDivider: false,
                trailing: OxSwitch(
                  value: _enabled && _quietHours,
                  semanticLabel: '安静时段',
                  onChanged:
                      _enabled ? (v) => _updatePrefs(quietHours: v) : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
