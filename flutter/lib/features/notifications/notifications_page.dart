import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _VoiceStage {
  idle,
  recording,
  recognizing,
  thinking,
  splitting,
  synthesizing,
  playing,
  paused,
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实语音链路阶段与通知记录。
  final OxAppProviders? providers;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  bool _quietHoursEnabled = true;
  bool _backgroundAllowed = true;
  bool _micGranted = true;
  final bool _audioFocusActive = true;
  bool _pauseOnCall = true;
  bool _bluetoothRoute = false;
  final bool _lockScreenControls = true;
  _VoiceStage _voiceStage = _VoiceStage.idle;

  @override
  void initState() {
    super.initState();
    widget.providers?.voiceChain.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.voiceChain.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 真实语音阶段；没有 providers 时用本地演示阶段。
  OxVoicePhase? get _livePhase => widget.providers?.voiceChain.phase;

  /// 页面阶段映射到服务阶段。
  OxVoicePhase _servicePhaseOf(_VoiceStage stage) {
    switch (stage) {
      case _VoiceStage.idle:
        return OxVoicePhase.idle;
      case _VoiceStage.recording:
        return OxVoicePhase.recording;
      case _VoiceStage.recognizing:
        return OxVoicePhase.recognizing;
      case _VoiceStage.thinking:
        return OxVoicePhase.thinking;
      case _VoiceStage.splitting:
        return OxVoicePhase.segmenting;
      case _VoiceStage.synthesizing:
        return OxVoicePhase.synthesizing;
      case _VoiceStage.playing:
        return OxVoicePhase.playing;
      case _VoiceStage.paused:
        return OxVoicePhase.paused;
    }
  }

  /// 服务阶段映射到页面阶段。
  _VoiceStage _pageStageOf(OxVoicePhase phase) {
    switch (phase) {
      case OxVoicePhase.idle:
      case OxVoicePhase.interrupted:
      case OxVoicePhase.failed:
        return _VoiceStage.idle;
      case OxVoicePhase.recording:
        return _VoiceStage.recording;
      case OxVoicePhase.recognizing:
        return _VoiceStage.recognizing;
      case OxVoicePhase.thinking:
        return _VoiceStage.thinking;
      case OxVoicePhase.segmenting:
        return _VoiceStage.splitting;
      case OxVoicePhase.synthesizing:
        return _VoiceStage.synthesizing;
      case OxVoicePhase.playing:
        return _VoiceStage.playing;
      case OxVoicePhase.paused:
        return _VoiceStage.paused;
    }
  }

  /// 当前展示的阶段：有真实服务时用服务状态。
  _VoiceStage get _displayStage {
    final phase = _livePhase;
    return phase == null ? _voiceStage : _pageStageOf(phase);
  }

  String _voiceStageLabel(_VoiceStage s) {
    switch (s) {
      case _VoiceStage.idle:
        return '待命';
      case _VoiceStage.recording:
        return '录音中';
      case _VoiceStage.recognizing:
        return '语音识别';
      case _VoiceStage.thinking:
        return '模型思考';
      case _VoiceStage.splitting:
        return '切句流式';
      case _VoiceStage.synthesizing:
        return '语音合成';
      case _VoiceStage.playing:
        return '播放中';
      case _VoiceStage.paused:
        return '已暂停';
    }
  }

  void _advanceVoiceStage() {
    final chain = widget.providers?.voiceChain;
    if (chain != null) {
      // 真实服务：按状态机推进；不允许的转换会被拒绝。
      final current = _displayStage;
      final next = _VoiceStage.values[
          (current.index + 1) % _VoiceStage.values.length];
      chain.transitionTo(_servicePhaseOf(next));
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      final next = (_voiceStage.index + 1) % _VoiceStage.values.length;
      _voiceStage = _VoiceStage.values[next];
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  sp.pageHorizontal,
                  sp.md,
                  sp.pageHorizontal,
                  sp.xxl + 24,
                ),
                children: [
                  Text('进行中任务与通知', style: sectionStyle),
                  SizedBox(height: sp.xs),
                  if (widget.providers != null) ...[
                    Builder(
                      builder: (_) {
                        final tasks = widget
                            .providers!
                            .notificationSync
                            .dispatchedNotifications;
                        if (tasks.isEmpty) {
                          return OxCard(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c.surfaceMuted,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.notifications_none_rounded,
                                    size: 18,
                                    color: c.contentSecondary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '当前无进行中任务或审批待办',
                                        style: t.typography.cardTitle,
                                      ),
                                      SizedBox(height: sp.xxs),
                                      Text(
                                        '触发后台长任务或高危工具二次确认时，进度与审批操作会实时汇总于此。',
                                        style: t.typography.bodyMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return OxCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < tasks.length; i++)
                                OxListTile(
                                  leading: Icon(
                                    Icons.sync_rounded,
                                    size: 19,
                                    color: c.accent,
                                  ),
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
                        );
                      },
                    ),
                  ] else ...[
                    const OxLoadingState(
                      title: '代码库索引同步',
                      progress: 0.72,
                      leadingIcon: Icons.sync_rounded,
                    ),
                    SizedBox(height: sp.sm),
                    OxCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.approval_outlined,
                                size: 19,
                                color: c.statusWarning,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '审批待办 · 写入工作区配置',
                                  style: t.typography.cardTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const OxBadge(
                                label: '等待确认',
                                tone: OxBadgeTone.warning,
                              ),
                            ],
                          ),
                          SizedBox(height: sp.xs),
                          Text(
                            '目标文件：workspace_config.json · 来源：Agent architect',
                            style:
                                t.typography.bodyMuted.copyWith(fontSize: 12.5),
                          ),
                          SizedBox(height: sp.sm),
                          Row(
                            children: [
                              Expanded(
                                child: OxButton(
                                  label: '批准执行',
                                  tone: OxButtonTone.primary,
                                  size: OxButtonSize.compact,
                                  expanded: true,
                                  onPressed: () {},
                                ),
                              ),
                              SizedBox(width: sp.sm),
                              Expanded(
                                child: OxButton(
                                  label: '拒绝',
                                  tone: OxButtonTone.secondary,
                                  size: OxButtonSize.compact,
                                  expanded: true,
                                  onPressed: () {},
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: sp.md),
                  Text('语音链路与系统媒体协调', style: sectionStyle),
                  SizedBox(height: sp.xs),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.graphic_eq_rounded,
                              size: 19,
                              color: c.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '语音交互链状态',
                                style: t.typography.cardTitle,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: sp.sm),
                        // 对称 4×2 线性阶段矩阵（顺序由左至右、上至下清晰可读，消除锯齿右边缘）
                        for (var row = 0; row < 2; row++) ...[
                          if (row > 0) const SizedBox(height: 6),
                          Row(
                            children: [
                              for (var col = 0; col < 4; col++) ...[
                                if (col > 0) const SizedBox(width: 6),
                                Expanded(
                                  child: Builder(
                                    builder: (_) {
                                      final idx = row * 4 + col;
                                      final st = _VoiceStage.values[idx];
                                      final active = st == _displayStage;
                                      final passed = idx < _displayStage.index;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 6,
                                        ),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? c.brandPrimary
                                              : (passed
                                                  ? c.surfaceTinted
                                                  : c.surfaceMuted),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                            color: active
                                                ? c.brandPrimary
                                                : (passed
                                                    ? c.brandPrimary
                                                        .withValues(alpha: 0.35)
                                                    : c.borderDefault),
                                            width: 0.85,
                                          ),
                                        ),
                                        child: Text(
                                          _voiceStageLabel(st),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.typography.label.copyWith(
                                            fontSize: 11.5,
                                            fontWeight: active
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: active
                                                ? c.accentOn
                                                : c.contentPrimary,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                        SizedBox(height: sp.md),
                        Row(
                          children: [
                            Expanded(
                              child: OxButton(
                                label: '推进语音阶段',
                                tone: OxButtonTone.primary,
                                size: OxButtonSize.compact,
                                expanded: true,
                                onPressed: _advanceVoiceStage,
                              ),
                            ),
                            SizedBox(width: sp.sm),
                            Expanded(
                              child: OxButton(
                                label: '打断并归零',
                                tone: OxButtonTone.secondary,
                                size: OxButtonSize.compact,
                                expanded: true,
                                onPressed: () => setState(
                                  () => _voiceStage = _VoiceStage.idle,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        OxListTile(
                          leading: Icon(
                            Icons.mic_none_rounded,
                            size: 20,
                            color: _micGranted ? c.accent : c.contentSecondary,
                          ),
                          title: '麦克风录音权限',
                          subtitle: _micGranted ? '已授权' : '未授权（点击开启）',
                          trailing: OxSwitch(
                            value: _micGranted,
                            semanticLabel: '麦克风录音权限',
                            onChanged: (v) => setState(() => _micGranted = v),
                          ),
                        ),
                        OxListTile(
                          leading: Icon(
                            Icons.phone_in_talk_outlined,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '音频焦点与来电暂停',
                          subtitle:
                              '焦点 ${_audioFocusActive ? '占用' : '释放'} · 来电自动暂停 ${_pauseOnCall ? '开启' : '关闭'}',
                          trailing: OxSwitch(
                            value: _pauseOnCall,
                            semanticLabel: '音频焦点与来电暂停',
                            onChanged: (v) => setState(() => _pauseOnCall = v),
                          ),
                        ),
                        OxListTile(
                          leading: Icon(
                            Icons.bluetooth_audio_rounded,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '蓝牙耳机路由与锁屏控制',
                          subtitle:
                              '${_bluetoothRoute ? '蓝牙设备优先' : '扬声器/有线耳机'} · 锁屏控件 ${_lockScreenControls ? '显示' : '隐藏'}',
                          showDivider: false,
                          trailing: OxSwitch(
                            value: _bluetoothRoute,
                            semanticLabel: '蓝牙耳机路由与锁屏控制',
                            onChanged: (v) =>
                                setState(() => _bluetoothRoute = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  Text('后台策略与安静时段', style: sectionStyle),
                  SizedBox(height: sp.xs),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        OxListTile(
                          leading: Icon(
                            Icons.schedule_rounded,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '允许后台运行定时任务',
                          subtitle: '频率：每 6 小时 · 预算上限 50k tok/日',
                          trailing: OxSwitch(
                            value: _backgroundAllowed,
                            semanticLabel: '允许后台运行定时任务',
                            onChanged: (v) =>
                                setState(() => _backgroundAllowed = v),
                          ),
                        ),
                        OxListTile(
                          leading: Icon(
                            Icons.bedtime_outlined,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '安静时段 23:00–07:00',
                          subtitle: _quietHoursEnabled ? '仅静默记录，不弹窗' : '正常提醒',
                          showDivider: false,
                          trailing: OxSwitch(
                            value: _quietHoursEnabled,
                            semanticLabel: '安静时段',
                            onChanged: (v) =>
                                setState(() => _quietHoursEnabled = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '通知、后台与语音媒体',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '语音状态：${_voiceStageLabel(_displayStage)} · 后台${_backgroundAllowed ? '运行' : '受限'}',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        decoration: BoxDecoration(
          color: c.actionSurface,
          border: Border(
            bottom: BorderSide(color: c.borderDefault.withValues(alpha: 0.78)),
          ),
        ),
        child: inner,
      ),
    );
  }
}
