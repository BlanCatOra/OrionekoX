import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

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
  const NotificationsPage({super.key});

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

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  Text('进行中任务与通知', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  const OxLoadingState(
                    title: '代码库索引同步',
                    progress: 0.72,
                  ),
                  SizedBox(height: sp.sm),
                  OxCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Expanded(child: Text('审批待办：写入 workspace_config.json')),
                            OxBadge(label: '等待确认', tone: OxBadgeTone.warning),
                          ],
                        ),
                        SizedBox(height: sp.xs),
                        Text('来源：Agent architect · 目标：本地工作区',
                            style: t.typography.topBarSubtitle),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          children: [
                            OxButton(
                              label: '批准执行',
                              tone: OxButtonTone.tintedCapsule,
                              onPressed: () {},
                            ),
                            OxButton(
                              label: '拒绝',
                              tone: OxButtonTone.secondary,
                              onPressed: () {},
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  Text('语音链路与系统媒体协调', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('语音交互链状态',
                                  style: t.typography.cardTitle),
                            ),
                            OxBadge(
                              label: _voiceStageLabel(_voiceStage),
                              tone: _voiceStage == _VoiceStage.idle
                                  ? OxBadgeTone.neutral
                                  : OxBadgeTone.accent,
                            ),
                          ],
                        ),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _VoiceStage.values.map((st) {
                            final active = st == _voiceStage;
                            return OxBadge(
                              label: _voiceStageLabel(st),
                              tone: active
                                  ? OxBadgeTone.accent
                                  : OxBadgeTone.neutral,
                            );
                          }).toList(),
                        ),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: [
                            OxButton(
                              label: '推进语音阶段',
                              tone: OxButtonTone.tintedCapsule,
                              onPressed: _advanceVoiceStage,
                            ),
                            OxButton(
                              label: '打断并归零',
                              tone: OxButtonTone.danger,
                              onPressed: () =>
                                  setState(() => _voiceStage = _VoiceStage.idle),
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
                          title: '麦克风录音权限',
                          subtitle: _micGranted ? '已授权' : '未授权（点击开启）',
                          trailing: Switch(
                            value: _micGranted,
                            activeThumbColor: c.accent,
                            onChanged: (v) => setState(() => _micGranted = v),
                          ),
                        ),
                        OxListTile(
                          title: '音频焦点与来电暂停',
                          subtitle:
                              '焦点 ${_audioFocusActive ? '占用' : '释放'} · 来电自动暂停 ${_pauseOnCall ? '开启' : '关闭'}',
                          trailing: Switch(
                            value: _pauseOnCall,
                            activeThumbColor: c.accent,
                            onChanged: (v) => setState(() => _pauseOnCall = v),
                          ),
                        ),
                        OxListTile(
                          title: '蓝牙耳机路由与锁屏控制',
                          subtitle:
                              '${_bluetoothRoute ? '蓝牙设备优先' : '扬声器/有线耳机'} · 锁屏控件 ${_lockScreenControls ? '显示' : '隐藏'}',
                          trailing: Switch(
                            value: _bluetoothRoute,
                            activeThumbColor: c.accent,
                            onChanged: (v) => setState(() => _bluetoothRoute = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  Text('后台策略与安静时段', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        OxListTile(
                          title: '允许后台运行定时任务',
                          subtitle: '频率：每 6 小时 · 预算上限 50k tok/日',
                          trailing: Switch(
                            value: _backgroundAllowed,
                            activeThumbColor: c.accent,
                            onChanged: (v) =>
                                setState(() => _backgroundAllowed = v),
                          ),
                        ),
                        OxListTile(
                          title: '安静时段 23:00–07:00',
                          subtitle: _quietHoursEnabled ? '仅静默记录，不弹窗' : '正常提醒',
                          trailing: Switch(
                            value: _quietHoursEnabled,
                            activeThumbColor: c.accent,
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
                  '语音状态：${_voiceStageLabel(_voiceStage)} · 后台${_backgroundAllowed ? '运行' : '受限'}',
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

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }
}
