import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

typedef _GuiShareStatus = ({
  String title,
  DateTime expiresAt,
  int recentMessageCount,
  Timer expiry,
});

/// 以原对话和项目连接为范围，保留 Host 已确认的短期共享状态。
class OxDesktopGuiSharing extends ChangeNotifier {
  final _shares = <OxDesktopTarget, _GuiShareStatus>{};
  final _changing = <OxDesktopTarget>{};
  bool _disposed = false;

  bool isChanging(OxDesktopTarget target) => _changing.contains(target);

  ({String title, DateTime expiresAt, int recentMessageCount})? statusOf(
    OxDesktopTarget target,
  ) {
    final share = _shares[target];
    if (share == null || !share.expiresAt.isAfter(DateTime.now())) return null;
    return (
      title: share.title,
      expiresAt: share.expiresAt,
      recentMessageCount: share.recentMessageCount,
    );
  }

  void _remember(OxDesktopTarget target, OxGuiShareStatus? share) {
    _shares.remove(target)?.expiry.cancel();
    if (share == null || share.expiresIn <= 0) return;
    final lifetime = Duration(seconds: share.expiresIn);
    _shares[target] = (
      title: share.title,
      recentMessageCount: share.recentMessageCount,
      expiresAt: DateTime.now().add(lifetime),
      expiry: Timer(lifetime, () {
        _shares.remove(target);
        notifyListeners();
      }),
    );
  }

  Future<void> refresh(
    OxChatRuntimeController chat,
    OxDesktopTarget target,
    OxHarnessCall call,
  ) async {
    if (_disposed || !_changing.add(target)) return;
    notifyListeners();
    try {
      final share = await chat.readLocalGuiShareStatus(target, call: call);
      if (!_disposed) _remember(target, share);
    } catch (_) {
      if (!_disposed && !call.isCancelled) _remember(target, null);
      rethrow;
    } finally {
      _changing.remove(target);
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> setShared(
    OxChatRuntimeController chat,
    OxDesktopTarget target, {
    required bool enabled,
    bool includeRecent = false,
  }) async {
    if (_disposed || !_changing.add(target)) return;
    notifyListeners();
    try {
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
        call: OxHarnessCall(),
        includeRecent: includeRecent,
      );
      if (_disposed) return;
      if (enabled && share == null) {
        throw const OxHarnessException('主机未确认共享。');
      }
      _remember(
        target,
        share == null
            ? null
            : (
                title: share.title,
                expiresIn: share.expiresIn,
                recentMessageCount: share.recentMessageCount,
              ),
      );
    } finally {
      _changing.remove(target);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final share in _shares.values) {
      share.expiry.cancel();
    }
    _shares.clear();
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
  final _statusCall = OxHarnessCall();
  String? _notice;
  bool _includeRecent = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  @override
  void dispose() {
    _reading?.cancel();
    _statusCall.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    try {
      await widget.sharing.refresh(widget.chat, widget.target, _statusCall);
    } on OxHarnessCancelledException {
      return;
    } catch (_) {
      if (mounted) setState(() => _notice = '无法读取共享状态，可以重试。');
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
    setState(() => _notice = null);
    try {
      await widget.sharing.setShared(
        widget.chat,
        widget.target,
        enabled: enabled,
        includeRecent: enabled && _includeRecent,
      );
      if (mounted) {
        setState(() {
          _includeRecent = false;
          if (!enabled) _notice = '共享已停止。';
        });
      }
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) setState(() => _notice = '无法确认共享状态，请重试。');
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
    var attachments = 0;
    try {
      while (true) {
        final handoff = await widget.chat.readDesktopContinuation(
          widget.target,
          call: call,
        );
        if (!mounted || call.isCancelled) return;
        final page = handoff.page;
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
        );
        if (!mounted || call.isCancelled) return;
        if (!page.hasMore || page.nextAfter <= page.after) {
          final received = [
            if (count > 0) '已接收 $count 轮手机问答',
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
        final share = widget.sharing.statusOf(widget.target);
        final changing = widget.sharing.isChanging(widget.target);
        final time = share == null
            ? null
            : MaterialLocalizations.of(context)
                  .formatTimeOfDay(TimeOfDay.fromDateTime(share.expiresAt));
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
              share != null
                  ? '「${share.title}」已共享，$time 到期。'
                  : '共享有效期为 15 分钟。已配对的手机可继续对话，并查看共享期间的新消息和任务进度。',
              style: t.typography.body,
            ),
            SizedBox(height: t.spacing.sm),
            if (share == null)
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
            else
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
                OxButton(
                  label: changing
                      ? '正在更新共享'
                      : share == null
                      ? '开启 15 分钟共享'
                      : '停止共享',
                  tone: share == null
                      ? OxButtonTone.primary
                      : OxButtonTone.danger,
                  onPressed: changing ? null : () => _setShared(share == null),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
