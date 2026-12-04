import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 面板关闭后，共享变更仍按原对话和项目连接串行完成。
class OxDesktopGuiSharing extends ChangeNotifier {
  final _changing = <OxDesktopTarget>{};
  bool _disposed = false;

  bool isChanging(OxDesktopTarget target) => _changing.contains(target);

  Future<OxGuiShareStatus?> setShared(
    OxChatRuntimeController chat,
    OxDesktopTarget target, {
    required bool enabled,
    bool includeRecent = false,
  }) async {
    if (_disposed || !_changing.add(target)) {
      throw const OxHarnessException('共享状态正在更新。');
    }
    notifyListeners();
    try {
      final call = OxHarnessCall();
      if (enabled) {
        // 另一窗口可能已开启共享，旧版 Host 重复发布会换发回执。
        final active = await chat.readLocalGuiShareStatus(target, call: call);
        if (_disposed) return null;
        if (active != null) return active;
      }
      final title = enabled
          ? String.fromCharCodes(
              chat.activeSession.title
                  .replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]'), ' ')
                  .trim()
                  .runes
                  .take(120),
            )
          : null;
      final share = await chat.shareLocalDesktopConversation(
        target,
        title: title,
        call: call,
        includeRecent: includeRecent,
      );
      if (enabled && share == null) {
        throw const OxHarnessException('主机未确认共享。');
      }
      return share == null
          ? null
          : (
              title: share.title,
              expiresIn: share.expiresIn,
              recentMessageCount: share.recentMessageCount,
            );
    } finally {
      _changing.remove(target);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Future<void> showDesktopGuiHandoff(
  BuildContext context,
  OxChatRuntimeController chat,
  OxDesktopTarget target,
  OxDesktopGuiSharing sharing,
) => OxSheet.show<void>(
  context,
  title: '在手机上继续',
  child: _DesktopGuiHandoff(chat: chat, target: target, sharing: sharing),
);

class _DesktopGuiHandoff extends StatefulWidget {
  const _DesktopGuiHandoff({
    required this.chat,
    required this.target,
    required this.sharing,
  });

  final OxChatRuntimeController chat;
  final OxDesktopTarget target;
  final OxDesktopGuiSharing sharing;

  @override
  State<_DesktopGuiHandoff> createState() => _DesktopGuiHandoffState();
}

class _DesktopGuiHandoffState extends State<_DesktopGuiHandoff> {
  OxHarnessCall? _reading;
  OxHarnessCall? _statusCall;
  Timer? _nextCheck;
  OxGuiShareStatus? _share;
  DateTime? _expiresAt;
  bool _known = false;
  String? _notice;
  bool _includeRecent = false;
  String? _bridgeSessionId;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  @override
  void dispose() {
    _reading?.cancel();
    _statusCall?.cancel();
    _nextCheck?.cancel();
    super.dispose();
  }

  void _updateStatus(OxGuiShareStatus? share, {bool known = true}) {
    final lifetime = share == null ? null : Duration(seconds: share.expiresIn);
    setState(() {
      _known = known;
      _share = share;
      _expiresAt = lifetime == null ? null : DateTime.now().add(lifetime);
      if (share != null) _includeRecent = false;
      if ((!known || share != null) && _notice == '共享已停止。') _notice = null;
    });
    const interval = Duration(seconds: 15);
    final expires = lifetime != null && lifetime <= interval;
    _nextCheck?.cancel();
    _nextCheck = Timer(expires ? lifetime : interval, () {
      if (expires) setState(() => _known = false);
      unawaited(_refreshStatus());
    });
  }

  Future<void> _refreshStatus() async {
    if (_statusCall != null) return;
    _nextCheck?.cancel();
    if (widget.chat.localDesktopTarget != widget.target) {
      _updateStatus(null, known: false);
      return;
    }
    if (widget.sharing.isChanging(widget.target)) {
      _nextCheck = Timer(const Duration(seconds: 1), _refreshStatus);
      return;
    }
    final call = OxHarnessCall();
    setState(() => _statusCall = call);
    try {
      final status = await widget.chat.readLocalGuiShareStatus(
        widget.target,
        call: call,
      );
      if (mounted && !call.isCancelled) _updateStatus(status);
      if (_bridgeSessionId == null && mounted && !call.isCancelled) {
        try {
          final handoff = await widget.chat.readDesktopContinuation(
            widget.target,
            call: call,
          );
          if (mounted && !call.isCancelled) {
            setState(() => _bridgeSessionId = handoff.page.bridge);
          }
        } catch (_) {
          // 仅用于展示终端续聊命令，失败时不阻塞共享状态刷新。
        }
      }
    } catch (_) {
      if (mounted && !call.isCancelled) _updateStatus(null, known: false);
    } finally {
      if (mounted && identical(_statusCall, call)) {
        setState(() => _statusCall = null);
      }
    }
  }

  Future<void> _setAutomatic(bool enabled) async {
    if (_reading != null) return;
    final call = OxHarnessCall();
    setState(() {
      _reading = call;
      _notice = null;
    });
    try {
      final handoff = enabled
          ? await widget.chat.readDesktopContinuation(widget.target, call: call)
          : null;
      if (!mounted || call.isCancelled) return;
      widget.chat.setDesktopSync(widget.target, enable: handoff);
    } on OxHarnessCancelledException {
      return;
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) setState(() => _notice = '无法确认自动接收设置，请重试。');
    } finally {
      if (mounted) setState(() => _reading = null);
    }
  }

  Future<void> _setShared(bool enabled) async {
    _nextCheck?.cancel();
    _statusCall?.cancel();
    _statusCall = null;
    setState(() => _notice = null);
    try {
      final status = await widget.sharing.setShared(
        widget.chat,
        widget.target,
        enabled: enabled,
        includeRecent: enabled && _includeRecent,
      );
      if (mounted) {
        _updateStatus(status);
        setState(() {
          _includeRecent = false;
          if (!enabled) _notice = '共享已停止。';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _known = false;
        _notice = error is OxHarnessException ? error.message : '无法确认共享变更。';
      });
      await _refreshStatus();
    }
  }

  Future<void> _receive() async {
    if (_reading != null) return;
    final call = OxHarnessCall();
    setState(() {
      _reading = call;
      _notice = null;
    });
    var count = 0;
    var cliCount = 0;
    var phoneCount = 0;
    var attachments = 0;
    try {
      while (true) {
        final handoff = await widget.chat.readDesktopContinuation(
          widget.target,
          call: call,
        );
        if (!mounted || call.isCancelled) return;
        final page = handoff.page;
        if (_bridgeSessionId != page.bridge && mounted) {
          setState(() => _bridgeSessionId = page.bridge);
        }
        if (!page.supportsSync) {
          throw const OxHarnessException('当前主机尚未提供手机接续记录。');
        }
        if (page.hasGap) {
          final confirmed = await OxDialog.confirm(
            context,
            title: '接收仍保留的问答',
            message: '主机已清理部分较早的记录。接收当前保留的手机问答？',
            confirmLabel: '接收',
          );
          if (!confirmed || !mounted || call.isCancelled) return;
        }
        count += await widget.chat.importDesktopContinuation(
          handoff,
          acceptGap: page.hasGap,
          call: call,
          onAttachmentsRestored: (value) => attachments += value,
          onSourceCounts: (cli, phone) {
            cliCount += cli;
            phoneCount += phone;
          },
        );
        if (!mounted || call.isCancelled) return;
        if (!page.hasMore || page.nextAfter <= page.after) {
          final received = [
            if (phoneCount > 0 && cliCount > 0)
              '已接收 $phoneCount 轮手机问答、$cliCount 轮电脑终端问答'
            else if (cliCount > 0)
              '已接收 $cliCount 轮电脑终端问答'
            else if (count > 0)
              '已接收 $count 轮手机问答',
            if (attachments > 0) '已补齐 $attachments 个历史附件',
          ];
          setState(
            () => _notice = received.isNotEmpty
                ? '${received.join('，')}。'
                : page.turns.any((turn) => !turn.isTerminal)
                ? '手机正在生成回复，完成后可再次接收。'
                : '暂无新的已完成手机问答。',
          );
          return;
        }
      }
    } on OxHarnessCancelledException {
      return;
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) setState(() => _notice = '无法接收手机问答，请重试。');
    } finally {
      if (mounted) setState(() => _reading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.chat,
        widget.chat.appProviders,
        widget.sharing,
      ]),
      builder: (context, _) {
        if (widget.chat.localDesktopTarget != widget.target) {
          return Text('当前对话或项目已切换。', style: t.typography.body);
        }
        final known = _known && (_expiresAt?.isAfter(DateTime.now()) ?? true);
        final share = known ? _share : null;
        final changing = widget.sharing.isChanging(widget.target);
        final checking = _statusCall != null;
        final canStart = known && share == null;
        final time = share == null
            ? null
            : MaterialLocalizations.of(context)
                  .formatTimeOfDay(TimeOfDay.fromDateTime(_expiresAt!));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '先在电脑「设备 → 从手机连接」开启项目共享。手机在「设备 → 远程会话」选择已配对的同一项目。',
              style: t.typography.bodyMuted,
            ),
            SizedBox(height: t.spacing.sm),
            Text(
              !known
                  ? (checking ? '正在更新共享' : '共享状态待确认，可刷新或停止共享。')
                  : share != null
                  ? '「${share.title}」已共享，$time 到期。'
                  : '共享有效期为 15 分钟。已配对的手机可继续对话，并查看共享期间的新消息和任务进度。',
              style: t.typography.body,
            ),
            SizedBox(height: t.spacing.sm),
            if (canStart)
              OxListTile(
                title: '随分享附上最近消息',
                subtitle: '最多 12 条已完成问答消息，随本次共享到期。',
                showDivider: false,
                trailing: OxSwitch(
                  value: _includeRecent,
                  semanticLabel: '随分享附上最近消息',
                  onChanged: changing
                      ? null
                      : (value) => setState(() => _includeRecent = value),
                ),
              )
            else if (share != null)
              Text(
                '本次已附带 ${share.recentMessageCount} 条最近消息。',
                style: t.typography.bodyMuted,
              ),
            if (_notice case final notice?) ...[
              SizedBox(height: t.spacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(notice, style: t.typography.bodyMuted),
              ),
            ],
            SizedBox(height: t.spacing.sm),
            OxListTile(
              title: '自动接收手机问答',
              showDivider: false,
              trailing: OxSwitch(
                value: widget.chat.desktopSyncEnabled(widget.target),
                onChanged: _reading == null && !changing ? _setAutomatic : null,
                semanticLabel: '自动接收手机问答',
              ),
            ),
            if ((widget.chat.harnessConfigForSession(widget.chat.activeSession)?.cwd.trim() ?? '').isNotEmpty ||
                _bridgeSessionId != null) ...[
              SizedBox(height: t.spacing.sm),
              Builder(
                builder: (context) {
                  final cwd = widget.chat
                          .harnessConfigForSession(widget.chat.activeSession)
                          ?.cwd
                          .trim() ??
                      '';
                  final bridgeId = _bridgeSessionId;
                  final cmd = bridgeId == null ? '' : 'ox chat --resume $bridgeId';
                  return OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('在电脑终端继续', style: t.typography.cardTitle),
                        if (cwd.isNotEmpty) ...[
                          SizedBox(height: t.spacing.xs),
                          Text(cwd, style: t.typography.mono),
                        ],
                        if (cmd.isNotEmpty) ...[
                          SizedBox(height: t.spacing.xs),
                          SelectableText(cmd, style: t.typography.mono),
                        ],
                        SizedBox(height: t.spacing.sm),
                        Wrap(
                          spacing: t.spacing.sm,
                          runSpacing: t.spacing.xs,
                          children: [
                            if (cwd.isNotEmpty)
                              OxButton(
                                label: '复制项目目录',
                                size: OxButtonSize.compact,
                                tone: OxButtonTone.secondary,
                                onPressed: () {
                                  unawaited(Clipboard.setData(ClipboardData(text: cwd)));
                                  OxToast.show(context, '已复制项目目录');
                                },
                              ),
                            if (cmd.isNotEmpty)
                              OxButton(
                                label: '复制续聊命令',
                                size: OxButtonSize.compact,
                                tone: OxButtonTone.secondary,
                                onPressed: () {
                                  unawaited(Clipboard.setData(ClipboardData(text: cmd)));
                                  OxToast.show(context, '已复制续聊命令');
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            SizedBox(height: t.spacing.md),
            Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.sm,
              alignment: WrapAlignment.end,
              children: [
                OxButton(
                  label: _reading == null ? '接收手机问答' : '正在接收',
                  tone: OxButtonTone.secondary,
                  onPressed: _reading == null && !changing ? _receive : null,
                ),
                if (!known)
                  OxButton(
                    label: '刷新状态',
                    tone: OxButtonTone.ghost,
                    onPressed: changing || checking ? null : _refreshStatus,
                  ),
                OxButton(
                  key: ValueKey(canStart),
                  label: changing
                      ? '正在更新共享'
                      : canStart
                      ? '开启 15 分钟共享'
                      : '停止共享',
                  tone: canStart ? OxButtonTone.primary : OxButtonTone.danger,
                  onPressed: changing ? null : () => _setShared(canStart),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
