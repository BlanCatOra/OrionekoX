import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/assistant_wake_phrase_editor.dart';
import 'package:orionekox/features/settings/searchable_settings.dart';

class OxAssistantWakeControls extends StatefulWidget {
  const OxAssistantWakeControls({super.key, this.searchAnchor});

  final Key? searchAnchor;

  @override
  State<OxAssistantWakeControls> createState() =>
      _OxAssistantWakeControlsState();
}

class _OxAssistantWakeControlsState extends State<OxAssistantWakeControls>
    with WidgetsBindingObserver {
  OxWakeStatus? _status;
  bool _loaded = false;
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
    if (_loaded && status == _status && needsRestart == _needsRestart) return;
    setState(() {
      _loaded = true;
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

  Widget _notificationWarning(
    OxWakeNotificationTarget target,
    TextStyle style,
  ) {
    final (message, label) = switch (target) {
      OxWakeNotificationTarget.app => ('应用通知已关闭。', '打开应用通知设置'),
      OxWakeNotificationTarget.listening => (
        '「正在监听唤醒词」通知已关闭。',
        '打开监听通知设置',
      ),
      OxWakeNotificationTarget.detected => (
        '「检测到唤醒词」通知已关闭。',
        '打开检测结果通知设置',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: OxThemeScope.of(context).spacing.sm,
        children: [
          Text(message, style: style),
          OxButton(
            label: label,
            size: OxButtonSize.compact,
            tone: OxButtonTone.secondary,
            onPressed: () async {
              final opened = await OxSystemAssistant.openWakeNotificationSettings(target);
              if (mounted && !opened) OxToast.show(context, '无法打开系统通知设置。');
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final showUnavailable =
        defaultTargetPlatform == TargetPlatform.android && _loaded;
    if (status == null && widget.searchAnchor == null && !showUnavailable) {
      return const SizedBox.shrink();
    }
    final theme = OxThemeScope.of(context);
    Widget card(List<Widget> content) => Padding(
      padding: EdgeInsets.only(top: theme.spacing.lg),
      child: OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              OxSearchSetting.assistantWake.title,
              key: widget.searchAnchor,
              style: theme.typography.cardTitle,
            ),
            SizedBox(height: theme.spacing.xs),
            ...content,
          ],
        ),
      ),
    );

    if (status == null) {
      return card([
        Text(
          _loaded ? '当前不可用' : '正在读取',
          style: theme.typography.bodyMuted,
        ),
        if (_loaded && defaultTargetPlatform == TargetPlatform.android) ...[
          SizedBox(height: theme.spacing.xs),
          Text(
            '当前构建未包含本机唤醒实验组件，需安装包含唤醒模型与原生引擎的构建。',
            style: theme.typography.bodyMuted,
          ),
        ],
      ]);
    }
    final label = switch (status.state) {
      OxWakeState.stopped => '已关闭',
      OxWakeState.requestingPermission => '等待授权',
      OxWakeState.starting => '正在打开麦克风',
      OxWakeState.listening => '正在等待唤醒',
      OxWakeState.paused => '已暂停',
      OxWakeState.detected => '已听到唤醒词',
      OxWakeState.error => '监听已停止',
    };
    final access = status.notificationAccess;
    final detail = switch (status.reason) {
      'microphoneDenied' => '请允许使用麦克风',
      'notificationsDenied' when access == null => '请允许显示应用通知',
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
    return card([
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
      if (access != null)
        if (!access.app)
          _notificationWarning(OxWakeNotificationTarget.app, theme.typography.bodyMuted)
        else ...[
          if (!access.listening)
            _notificationWarning(OxWakeNotificationTarget.listening, theme.typography.bodyMuted),
          if (!access.detected)
            _notificationWarning(OxWakeNotificationTarget.detected, theme.typography.bodyMuted),
        ],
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
    ]);
  }
}
