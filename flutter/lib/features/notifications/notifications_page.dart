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
  bool _quietHoursEnabled = true;
  bool _backgroundAllowed = true;
  bool _micGranted = false;
  bool _pauseOnCall = true;
  bool _bluetoothRoute = false;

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
      title: '通知与语音',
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
        Text('语音与音频', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '麦克风权限',
                trailing: OxSwitch(
                  value: _micGranted,
                  semanticLabel: '麦克风权限',
                  onChanged: (v) => setState(() => _micGranted = v),
                ),
              ),
              OxListTile(
                title: '来电时自动暂停语音',
                trailing: OxSwitch(
                  value: _pauseOnCall,
                  semanticLabel: '来电时自动暂停语音',
                  onChanged: (v) => setState(() => _pauseOnCall = v),
                ),
              ),
              OxListTile(
                title: '蓝牙耳机优先',
                showDivider: false,
                trailing: OxSwitch(
                  value: _bluetoothRoute,
                  semanticLabel: '蓝牙耳机优先',
                  onChanged: (v) => setState(() => _bluetoothRoute = v),
                ),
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
                title: '允许后台任务',
                trailing: OxSwitch(
                  value: _backgroundAllowed,
                  semanticLabel: '允许后台任务',
                  onChanged: (v) => setState(() => _backgroundAllowed = v),
                ),
              ),
              OxListTile(
                title: '安静时段（23:00–07:00）',
                showDivider: false,
                trailing: OxSwitch(
                  value: _quietHoursEnabled,
                  semanticLabel: '安静时段',
                  onChanged: (v) => setState(() => _quietHoursEnabled = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
