import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'failed_continuation_activity.dart';
import 'remote_watch_reader.dart';
import 'remote_watch_reading.dart';
import 'remote_watch_sheet.dart';

Future<void> showDesktopContinuation(
  BuildContext context,
  OxChatRuntimeController chat,
  OxDesktopTarget target,
) => OxSheet.show<void>(
  context,
  title: '在电脑上继续',
  child: _DesktopSheet(chat: chat, target: target),
);

class _DesktopSheet extends StatefulWidget {
  const _DesktopSheet({required this.chat, required this.target});
  final OxChatRuntimeController chat;
  final OxDesktopTarget target;

  @override
  State<_DesktopSheet> createState() => _DesktopSheetState();
}

class _DesktopSheetState extends State<_DesktopSheet> {
  OxHarnessCall? _call;
  OxDesktopHandoff? _handoff;
  int? _historyAfter;
  String _notice = '';
  bool _busy = true;
  bool _liveCommand = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _call?.cancel();
    super.dispose();
  }

  Future<void> _load({String notice = '', int? historyAfter}) async {
    _call?.cancel();
    final call = _call = OxHarnessCall();
    setState(() {
      _handoff = null;
      _historyAfter = historyAfter;
      _busy = true;
      _notice = notice;
    });
    try {
      final result = await widget.chat.readDesktopContinuation(
        widget.target,
        call: call,
        historyAfter: historyAfter,
      );
      if (mounted && !call.isCancelled) setState(() => _handoff = result);
    } catch (error) {
      if (mounted && !call.isCancelled) {
        setState(() => _notice = _errorLabel(error));
      }
    } finally {
      if (mounted && !call.isCancelled) setState(() => _busy = false);
    }
  }

  String _errorLabel(Object error) =>
      error is OxHarnessException ? error.message : '无法同步此对话，请检查主机连接。';

  Future<void> _import(OxDesktopHandoff handoff) async {
    setState(() => _busy = true);
    try {
      final count = await widget.chat.importDesktopContinuation(
        handoff,
        acceptGap: handoff.page.hasGap,
      );
      if (mounted) {
        await _load(notice: count > 0 ? '已接收 $count 轮电脑对话' : '接收进度已保存');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _notice = _errorLabel(error);
          _busy = false;
        });
      }
    }
  }

  void _toggle(OxDesktopHandoff? handoff, bool value) {
    try {
      widget.chat.setDesktopSync(widget.target, enable: value ? handoff : null);
    } catch (error) {
      setState(() => _notice = _errorLabel(error));
    }
  }

  Future<void> _copy(OxDesktopHandoff handoff) async {
    if (widget.chat.desktopTarget != widget.target) return;
    try {
      await Clipboard.setData(ClipboardData(text: handoff.terminalCommand(live: _liveCommand)));
      if (mounted) setState(() => _notice = '终端命令已复制');
    } catch (_) {
      if (mounted) setState(() => _notice = '请长按命令复制。');
    }
  }

  Future<void> _watch(OxDesktopWatchTurn watch) async {
    final result = await OxRemoteWatchSheet.showDesktopTurn(context, widget.chat, watch);
    if (!mounted || widget.chat.desktopTarget != watch.target) return;
    if (result == null) {
      await _load();
      return;
    }
    Navigator.pop(context);
    if (result.message case final message?) widget.chat.revealMessage(message);
  }

  Widget _failureHistory(BuildContext context) {
    final t = OxThemeScope.of(context);
    final page = _handoff?.page;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) Text('正在读取失败轮次', style: t.typography.bodyMuted),
        if (_notice.isNotEmpty) Text(_notice, style: t.typography.body),
        if (page != null) ...[
          if (page.turns.any((turn) => turn.status == 'failed' && turn.activity.isNotEmpty))
            OxFailedContinuationActivity(turns: page.turns)
          else
            Text('本页暂无可核对的失败工具结果。', style: t.typography.bodyMuted),
          if (page.hasMore && page.nextAfter > page.after)
            OxButton(label: '下一页', onPressed: () => _load(historyAfter: page.nextAfter)),
        ],
        OxButton(label: '返回接续', tone: OxButtonTone.secondary, onPressed: _load),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: widget.chat,
      builder: (context, _) {
        if (widget.chat.desktopTarget != widget.target) {
          return Text('当前对话已切换', style: t.typography.body);
        }
        if (_historyAfter != null) return _failureHistory(context);
        final handoff = _handoff;
        final page = handoff?.page;
        final enabled = widget.chat.desktopSyncEnabled(widget.target);
        final count =
            page?.turns.where((turn) => turn.status == 'completed').length ?? 0;
        final omitted =
            page?.turns
                .where((turn) => turn.isTerminal && turn.status != 'completed')
                .length ??
            0;
        final running = page?.turns.any((turn) => !turn.isTerminal) ?? false;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.target.harness} · ${Uri.parse(widget.target.endpoint).host}',
              style: t.typography.bodyMuted,
            ),
            if (handoff != null) ...[
              SizedBox(height: t.spacing.md),
              SelectableText(handoff.terminalCommand(live: _liveCommand), style: t.typography.mono),
              SizedBox(height: t.spacing.sm),
              if (page!.supportsLiveView)
                OxListTile(
                  title: '在命令中启用实时观看',
                  trailing: OxSwitch(
                    value: _liveCommand,
                    semanticLabel: '在命令中启用实时观看',
                    onChanged: (value) => setState(() => _liveCommand = value),
                  ),
                  onTap: () => setState(() => _liveCommand = !_liveCommand),
                )
              else
                Text('在已配置主机令牌的电脑终端执行。', style: t.typography.bodyMuted),
              SizedBox(height: t.spacing.md),
              OxButton(
                label: '复制终端命令',
                icon: Icons.copy_rounded,
                onPressed: () => _copy(handoff),
              ),
              SizedBox(height: t.spacing.md),
              if (page.supportsSync) ...[
                if (handoff.liveWatch case final watch?)
                  OxButton(
                    label: '观看电脑回复',
                    icon: Icons.live_tv_outlined,
                    onPressed: () => _watch(watch),
                  )
                else if (running) Text('电脑正在回复', style: t.typography.body),
                if (omitted > 0)
                  Text('$omitted 轮未取得完整回复', style: t.typography.bodyMuted),
                OxFailedContinuationActivity(turns: page.turns),
                if (handoff.paired && (page.after > 0 || page.hasMore))
                  OxButton(
                    label: '查看保留的失败轮次',
                    tone: OxButtonTone.secondary,
                    onPressed: _busy ? null : () => _load(historyAfter: 0),
                  ),
                if (page.hasGap) ...[
                  Text(
                    '第 ${page.after + 1} 至 ${page.retainedAfter} 轮已过期。本页有 $count 轮完整对话。',
                    style: t.typography.body,
                  ),
                  for (final turn in page.turns.where(
                    (turn) => turn.status == 'completed',
                  ))
                    Padding(
                      padding: EdgeInsets.only(top: t.spacing.xs),
                      child: Text(
                        '${turn.seq} · ${String.fromCharCodes(turn.userText.runes.take(96)).trim()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.bodyMuted,
                      ),
                    ),
                  SizedBox(height: t.spacing.sm),
                ],
                if (page.nextAfter > page.after)
                  OxButton(
                    label: page.hasGap
                        ? '接收仍保留的记录'
                        : count > 0
                        ? '接收 $count 轮对话'
                        : '确认已结束的轮次',
                    busy: _busy,
                    onPressed: _busy ? null : () => _import(handoff),
                  )
                else if (!running)
                  Text('已同步至最新', style: t.typography.bodyMuted),
              ] else
                Text(
                  '此主机支持终端续聊。升级 Host 后可接收电脑消息。',
                  style: t.typography.bodyMuted,
                ),
            ],
            if (enabled || page?.supportsSync == true)
              OxListTile(
                title: '打开此对话时自动接收',
                onTap: _busy ? null : () => _toggle(handoff, !enabled),
                trailing: OxSwitch(
                  value: enabled,
                  semanticLabel: '打开此对话时自动接收',
                  onChanged: _busy ? null : (value) => _toggle(handoff, value),
                ),
              ),
            SizedBox(height: t.spacing.sm),
            OxButton(
              label: _busy ? '正在读取主机' : '刷新',
              tone: OxButtonTone.secondary,
              busy: _busy,
              onPressed: _busy ? null : _load,
            ),
            if (_notice.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Text(_notice, style: t.typography.body),
              ),
          ],
        );
      },
    );
  }
}

/// 保留各接收会话当前一轮的阅读位置，生命周期与桌面聊天界面一致。
class OxDesktopReplyReadingState {
  final _replies = <OxDesktopTarget, _LocalReplyReading>{};

  _LocalReplyReading _forReply(OxDesktopHandoff handoff) {
    final identity = (
      bridge: handoff.page.bridge,
      turn: handoff.page.turns.last.turnId,
    );
    final previous = _replies[handoff.target];
    if (previous != null && previous.identity == identity) return previous;
    return _replies[handoff.target] = _LocalReplyReading(identity);
  }
}

class _LocalReplyReading {
  _LocalReplyReading(this.identity);

  final ({String bridge, String turn}) identity;
  final position = OxRemoteWatchReadingPosition();
  bool expanded = false;
}

/// 仅在聊天位于前台且用户已为这个连接启用同步时读取主机。
class OxDesktopContinuationReceiver extends StatefulWidget {
  const OxDesktopContinuationReceiver({
    super.key,
    required this.chat,
    required this.providers,
    required this.review,
    required this.desktopFocus,
    required this.reading,
  });
  final OxChatRuntimeController chat;
  final OxAppProviders providers;
  final ValueChanged<OxDesktopTarget> review;
  final ValueListenable<bool?> desktopFocus;
  final OxDesktopReplyReadingState reading;
  @override
  State<OxDesktopContinuationReceiver> createState() => _ReceiverState();
}

class _ReceiverState extends State<OxDesktopContinuationReceiver>
    with WidgetsBindingObserver {
  Timer? _timer;
  OxHarnessCall? _call;
  OxDesktopTarget? _target;
  AppLifecycleState? _lifecycle;
  ({OxDesktopTarget target, bool gap, OxDesktopWatchTurn? watch})? _notice;
  ({OxRemoteWatchReader reader, _LocalReplyReading reading})? _localReply;

  void _setNotice(({OxDesktopTarget target, bool gap, OxDesktopWatchTurn? watch})? next) {
    if (mounted && next != _notice) setState(() => _notice = next);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    widget.desktopFocus.addListener(_update);
    widget.chat.addListener(_update);
    widget.providers.addListener(_update);
    _update();
  }

  void _update() {
    final chat = widget.chat;
    final visible = switch (_lifecycle) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => false,
      _ =>
        widget.desktopFocus.value ??
            (_lifecycle == null || _lifecycle == AppLifecycleState.resumed),
    };
    final next = visible ? chat.autoReceiveDesktopTarget : null;
    if (next == _target) return;
    _timer?.cancel();
    _call?.cancel();
    _target = next;
    _clearLocalReply();
    _setNotice(null);
    if (next != null) _timer = Timer(Duration.zero, () => _poll(next));
  }

  Future<void> _poll(OxDesktopTarget target) async {
    if (!mounted || _target != target) return;
    final local = target.endpoint == oxDesktopHarnessEndpoint;
    var delay = local
        ? const Duration(milliseconds: 1200)
        : const Duration(seconds: 5);
    var pollAgain = true;
    final call = _call = OxHarnessCall();
    try {
      if (widget.chat.activeOperationToken != null ||
          widget.chat.isCompacting) {
        return;
      }
      final handoff = await widget.chat.readDesktopContinuation(
        target,
        call: call,
      );
      if (!mounted || call.isCancelled || _target != target) return;
      if (!handoff.page.supportsSync ||
          !widget.chat.desktopSyncMatches(handoff)) {
        widget.reading._replies.remove(target);
        _clearLocalReply();
        _setNotice(null);
        pollAgain = false;
        return;
      }
      if (handoff.page.hasGap) {
        _clearLocalReply();
        _setNotice((target: target, gap: true, watch: null));
        pollAgain = false;
        return;
      }
      final running = handoff.page.turns.any((turn) => !turn.isTerminal);
      if (handoff.page.nextAfter > handoff.page.after ||
          (local && handoff.page.receivedAttachments.isNotEmpty)) {
        await widget.chat.importDesktopContinuation(
          handoff,
          automatic: true,
          call: call,
        );
        if (handoff.page.hasMore) delay = const Duration(milliseconds: 250);
      }
      if (!mounted || call.isCancelled || _target != target) return;
      if (running && !local && !handoff.page.hasMore) {
        delay = const Duration(seconds: 2);
      }
      if (local) {
        if (running) {
          _watchLocalReply(handoff);
        } else {
          widget.reading._replies.remove(target);
          _clearLocalReply();
        }
      }
      _setNotice(running ? (target: target, gap: false, watch: handoff.liveWatch) : null);
    } catch (_) {
      if (mounted && !call.isCancelled && _target == target && _localReply == null) {
        _setNotice(null);
      }
      delay = const Duration(seconds: 30);
    } finally {
      if (pollAgain && mounted && !call.isCancelled && _target == target) {
        _timer = Timer(delay, () => _poll(target));
      }
    }
  }

  void _watchLocalReply(OxDesktopHandoff handoff) {
    final reading = widget.reading._forReply(handoff);
    if (_localReply?.reading == reading) return;
    _clearLocalReply();
    final reader = OxRemoteWatchReader.fromStream(
      ({required after, required call, required onConnected, required onEvent}) =>
          widget.chat.readLocalHandoffReply(
            handoff, after: after, call: call, onConnected: onConnected, onEvent: onEvent,
          ),
    );
    setState(() => _localReply = (reader: reader, reading: reading));
    reader.start();
  }

  void _clearLocalReply() {
    final reader = _localReply?.reader;
    _localReply = null;
    reader?.dispose();
  }

  Future<void> _watch(OxDesktopWatchTurn watch) async {
    final result = await OxRemoteWatchSheet.showDesktopTurn(context, widget.chat, watch);
    final message = result?.message;
    if (mounted && message != null && widget.chat.desktopTarget == watch.target) {
      widget.chat.revealMessage(message);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _update();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _call?.cancel();
    _clearLocalReply();
    widget.desktopFocus.removeListener(_update);
    widget.chat.removeListener(_update);
    widget.providers.removeListener(_update);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    if (notice == null || notice.target != _target) {
      return const SizedBox.shrink();
    }
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final local = notice.target.endpoint == oxDesktopHarnessEndpoint;
    if (_localReply case (:final reader, :final reading) when local && !notice.gap) {
      return _liveLocalReply(reader, reading);
    }
    return Padding(
      padding: EdgeInsets.only(bottom: t.spacing.sm),
      child: Align(
        alignment: Alignment.centerLeft,
        child: notice.gap
            ? OxButton(
                label: local ? '部分手机记录已过期 · 查看' : '部分电脑记录已过期 · 查看',
                icon: Icons.history_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: () => widget.review(notice.target),
              )
            : notice.watch != null
            ? OxButton(
                label: '观看电脑回复',
                icon: Icons.live_tv_outlined,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: () => _watch(notice.watch!),
              )
            : Semantics(
                liveRegion: true,
                child: OxStreamingStatusPill(
                  statusLabel: local ? '手机正在回复' : '电脑正在回复',
                  backgroundColor: c.surfaceSubtle,
                  borderColor: c.borderSubtle,
                  accentColor: c.brandPrimary,
                  textColor: c.contentSecondary,
                  labelStyle: t.typography.label,
                ),
              ),
      ),
    );
  }

  Widget _liveLocalReply(OxRemoteWatchReader reader, _LocalReplyReading reading) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: t.spacing.sm),
      child: OxCard(
        padding: EdgeInsets.symmetric(horizontal: t.spacing.md),
        child: OxAnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: reading.expanded
              ? SizedBox(
                  height: (MediaQuery.sizeOf(context).height * 0.36).clamp(0, 240).toDouble(),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
                    child: OxRemoteWatchReading(
                      key: ObjectKey(reader),
                      reader: reader,
                      owner: '手机续聊',
                      exitLabel: '收起',
                      position: reading.position,
                      onExit: () => setState(() => reading.expanded = false),
                    ),
                  ),
                )
              : Row(
                  children: [
                    Icon(Icons.phone_android_rounded, color: t.colors.contentSecondary, size: 18),
                    SizedBox(width: t.spacing.sm),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: reader,
                        builder: (context, _) => Text(
                          reader.answer.isEmpty
                              ? (reader.finished ? reader.status : '手机正在回复')
                              : reader.answer,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.body,
                        ),
                      ),
                    ),
                    OxIconButton(
                      icon: Icons.expand_more_rounded,
                      semanticLabel: '展开手机回复',
                      onPressed: () => setState(() => reading.expanded = true),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
