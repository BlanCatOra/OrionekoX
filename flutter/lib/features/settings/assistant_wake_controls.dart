import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/assistant_wake_phrase_editor.dart';

class OxAssistantWakeControls extends StatefulWidget {
  const OxAssistantWakeControls({super.key});

  @override
  State<OxAssistantWakeControls> createState() =>
      _OxAssistantWakeControlsState();
}

class _OxAssistantWakeControlsState extends State<OxAssistantWakeControls>
    with WidgetsBindingObserver {
  OxWakeStatus? _status;
  bool _pending = false;
  bool _needsRestart = false;
  int _refreshId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    OxSystemAssistant.wakeStatusChanges.addListener(_notice);
    _notice();
  }

  void _notice() => unawaited(_refresh());

  Future<void> _refresh() async {
    final id = ++_refreshId;
    final status = await OxSystemAssistant.getWakeStatus();
    if (!mounted || id != _refreshId) return;
    final needsRestart =
        _needsRestart &&
        status?.state != OxWakeState.starting &&
        status?.state != OxWakeState.listening;
    if (status == _status && needsRestart == _needsRestart) return;
    setState(() {
      _status = status;
      _needsRestart = needsRestart;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _notice();
  }

  @override
  void dispose() {
    OxSystemAssistant.wakeStatusChanges.removeListener(_notice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _action(Future<bool> Function() act) async {
    if (_pending) return;
    setState(() => _pending = true);
    final accepted = await act();
    if (!mounted) return;
    await _refresh();
    if (!mounted) return;
    setState(() => _pending = false);
    if (!accepted && _status?.reason == null) {
      OxToast.show(context, '请回到此页面后重试。');
    }
  }

  Future<void> _editPhrase(OxWakeStatus status) async {
    final saved = await showOxWakePhraseEditor(context, status);
    if (!mounted || saved == null) return;
    setState(() => _needsRestart = true);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) return const SizedBox.shrink();
    final theme = OxThemeScope.of(context);
    final label = switch (status.state) {
      OxWakeState.stopped => '已关闭',
      OxWakeState.requestingPermission => '等待授权',
      OxWakeState.starting => '正在打开麦克风',
      OxWakeState.listening => '正在等待唤醒',
      OxWakeState.paused => '已暂停',
      OxWakeState.detected => '已听到唤醒词',
      OxWakeState.error => '监听已停止',
    };
    final detail = switch (status.reason) {
      'microphoneDenied' => '请允许使用麦克风',
      'notificationsDenied' => '请允许显示监听通知',
      'locked' => '手机已锁屏',
      'microphoneMuted' => '系统麦克风已关闭',
      'microphoneBusy' || 'audioModeChanged' || 'chatAudio' => '麦克风正在使用',
      'engineUnavailable' => '唤醒模型加载失败',
      'audioUnavailable' => '无法打开麦克风',
      'serviceUnavailable' => '请在应用内重新开启监听',
      _ => null,
    };
    final active = status.state == OxWakeState.listening;
    final starting =
        status.state == OxWakeState.starting ||
        status.state == OxWakeState.requestingPermission;
    return Padding(
      padding: EdgeInsets.only(top: theme.spacing.lg),
      child: OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('呼名唤醒', style: theme.typography.cardTitle),
            SizedBox(height: theme.spacing.xs),
            Semantics(
              liveRegion: true,
              child: Text(
                [
                  if (status.wakePhrase case final phrase?) '「$phrase」',
                  label,
                  ?detail,
                ].join(' · '),
                style: theme.typography.bodyMuted,
              ),
            ),
            if (_needsRestart)
              Semantics(
                liveRegion: true,
                child: Text(
                  '唤醒词已保存，请重新开启监听。',
                  style: theme.typography.bodyMuted,
                ),
              ),
            SizedBox(height: theme.spacing.sm),
            Wrap(
              spacing: theme.spacing.sm,
              runSpacing: theme.spacing.sm,
              children: [
                OxButton(
                  label: active
                      ? '暂停监听'
                      : status.state == OxWakeState.paused
                      ? '继续监听'
                      : '开启监听',
                  size: OxButtonSize.compact,
                  onPressed: _pending || starting
                      ? null
                      : () => _action(
                          active
                              ? OxSystemAssistant.pauseWakeListening
                              : OxSystemAssistant.startWakeListening,
                        ),
                ),
                if (active || starting || status.state == OxWakeState.paused)
                  OxButton(
                    label: '关闭',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: _pending
                        ? null
                        : () => _action(OxSystemAssistant.stopWakeListening),
                  ),
                OxButton(
                  label: '编辑称呼',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: _pending || starting
                      ? null
                      : () => _editPhrase(status),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
