import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/settings/harness_pairing_sheet.dart';

Future<bool?> showTerminalReconnect(
  BuildContext context,
  OxAppProviders providers,
  OxChatRuntimeController chat,
  OxChatSessionMeta session, {
  OxParkedTerminalReply? pending,
}) => OxSheet.show<bool>(
  context,
  title: pending == null ? '更换电脑连接' : '继续接收电脑回复',
  child: _TerminalReconnectSheet(
    providers: providers,
    chat: chat,
    session: session,
    pending: pending,
  ),
);

class _TerminalReconnectSheet extends StatefulWidget {
  const _TerminalReconnectSheet({
    required this.providers,
    required this.chat,
    required this.session,
    required this.pending,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController chat;
  final OxChatSessionMeta session;
  final OxParkedTerminalReply? pending;

  @override
  State<_TerminalReconnectSheet> createState() => _TerminalReconnectState();
}

class _TerminalReconnectState extends State<_TerminalReconnectSheet> {
  OxHarnessCall? _call;
  String _notice = '';
  OxTerminalReconnectTarget? _backupSource;
  Future<String?>? _backupEndpoint;

  bool get _pendingCurrent {
    final pending = widget.pending;
    return pending == null || widget.chat.isParkedTerminalReplyCurrent(pending);
  }

  @override
  void dispose() {
    _call?.cancel();
    super.dispose();
  }

  Future<void> _configure({OxTerminalReconnectTarget? source}) async {
    if (!_pendingCurrent) return;
    await Navigator.of(context).push<bool>(
      OxPageRoute<bool>(
        builder: (_) => HarnessConnectionPage(
          providers: widget.providers,
          agentId: widget.session.agentId,
          verifyReconnection: source == null
              ? null
              : (candidate, call) async {
                  if (!_pendingCurrent) {
                    throw const OxHarnessException('这条回复的等待状态已改变。');
                  }
                  await widget.chat.verifyTerminalEndpoint(
                    source, candidate, call: call,
                  );
                  if (!_pendingCurrent) {
                    throw const OxHarnessException('这条回复的等待状态已改变。');
                  }
                },
        ),
      ),
    );
  }

  Future<void> _perform(
    Future<void> Function(OxHarnessCall) action, {
    required String failure,
  }) async {
    if (_call != null) return;
    final call = OxHarnessCall();
    setState(() {
      _call = call;
      _notice = '';
    });
    try {
      await action(call);
    } on OxHarnessException catch (error) {
      if (mounted && !call.isCancelled) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted && !call.isCancelled) {
        setState(() => _notice = failure);
      }
    } finally {
      if (mounted) setState(() => _call = null);
    }
  }

  Future<void> _confirm(
    OxTerminalReconnectTarget target, {
    bool openSettings = false,
  }) => _perform((call) async {
    final pending = widget.pending;
    final resume = pending != null && !openSettings;
    if (resume) {
      await widget.chat.resumeParkedTerminalReply(pending, target, call: call);
    } else {
      await widget.chat.confirmTerminalConnection(target, call: call, pending: pending);
    }
    if (!mounted || call.isCancelled || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (resume || target.connectionChanged) {
      Navigator.of(context).pop(true);
    } else {
      await _configure(source: target);
    }
  }, failure: '无法核验电脑连接，请检查地址和网络。');

  Future<void> _endWaiting(OxParkedTerminalReply pending) async {
    final route = ModalRoute.of(context);
    final confirmed = await OxDialog.confirm(
      context,
      title: '结束这条回复的本机等待？',
      message: '已收到的正文、工具记录和草稿会保留。若需停止电脑上的任务，请在电脑上操作。',
      confirmLabel: '结束等待',
      destructive: true,
    );
    if (!confirmed || !mounted || route?.isCurrent != true) return;
    await _perform((call) async {
      await widget.chat.endParkedTerminalReply(pending, call: call);
      if (mounted && !call.isCancelled && route?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    }, failure: '无法保存这条回复的等待状态，请重试。');
  }

  Future<String?> _savedBackup(OxTerminalReconnectTarget target) {
    if (_backupSource != target) {
      _backupSource = target;
      _backupEndpoint = null;
    }
    return _backupEndpoint ??= widget.chat.terminalReplayRouteEndpoint(target);
  }

  Future<void> _pairBackup(OxTerminalReconnectTarget target) => _perform((call) async {
    final invite = await OxSheet.show<OxHarnessPairingInvite>(context,
      title: '备用连接地址',
      child: _BackupEndpointField(primary: target.endpoint),
    );
    if (invite == null || !mounted || call.isCancelled || !_pendingCurrent) return;
    final receipt = await OxSheet.show<OxHostPairingReceipt>(context,
      title: '配对备用连接',
      child: HarnessPairingSheet(
        endpoint: invite.endpoint,
        initialCode: invite.code,
        submitLabel: '配对并保存',
        redeem: (code, name, pairingCall) async {
          call.throwIfCancelled();
          if (!_pendingCurrent) throw const OxHarnessException('这条回复的等待状态已改变。');
          final hook = call.attachCancelHook(pairingCall.cancel);
          try {
            return await widget.chat.pairTerminalReplayRoute(target,
              endpoint: invite.endpoint, code: code, name: name, call: pairingCall,
            );
          } finally {
            call.detachCancelHook(hook);
          }
        },
      ),
    );
    if (receipt != null && mounted && !call.isCancelled) {
      setState(() {
        _backupEndpoint = null;
        _notice = '已保存备用连接。主连接中断时可继续接收同一条回复。';
      });
    }
  }, failure: '无法保存备用连接。请核对电脑的共享地址后重试。');

  Future<void> _removeBackup(OxTerminalReconnectTarget target) => _perform((call) async {
    await widget.chat.removeTerminalReplayRoute(target, call: call);
    if (mounted && !call.isCancelled) {
      setState(() {
        _backupEndpoint = null;
        _notice = '已移除本机保存的备用连接。';
      });
    }
  }, failure: '无法移除备用连接，请重试。');

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.chat, widget.providers]),
      builder: (context, _) {
        final session = widget.session;
        final pending = widget.pending;
        if (!_pendingCurrent) {
          return Text('这条回复的等待状态已改变。', style: t.typography.body);
        }
        final target = widget.chat.terminalReconnectTarget(session.id);
        final agent = widget.providers.activeAgentById(session.agentId);
        final busy = _call != null;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(session.title, style: t.typography.sectionTitle),
            SizedBox(height: t.spacing.xs),
            Text(
              [
                if (agent != null) agent.name,
                oxHarnessLabel(session.desktopHarness),
                if (session.desktopModel.isNotEmpty) session.desktopModel,
              ].join(' · '),
              style: t.typography.bodyMuted,
            ),
            SelectableText(session.desktopDirectory, style: t.typography.mono),
            SizedBox(height: t.spacing.md),
            if (target != null) ...[
              SelectableText(target.endpoint, style: t.typography.mono),
              SizedBox(height: t.spacing.xs),
              Text(
                target.connectionChanged
                    ? '使用此 Agent 已保存的新连接核验原电脑与原生会话。'
                    : pending != null
                    ? '使用当前地址核验电脑会话，接收这条回复剩余的内容。'
                    : '填写新地址，用电脑上的一次性配对码配对，并沿用原 CLI、工作目录和模型。',
                style: t.typography.body,
              ),
              SizedBox(height: t.spacing.md),
              OxButton(
                label: pending != null || target.connectionChanged
                    ? '核验并继续'
                    : '打开连接设置',
                busy: busy,
                onPressed: busy ? null : () => _confirm(target),
              ),
              if (pending != null && !target.connectionChanged)
                OxButton(
                  label: '更换电脑连接',
                  tone: OxButtonTone.secondary,
                  onPressed: busy ? null : () => _confirm(target, openSettings: true),
                ),
              if (!target.connectionChanged) ...[
                SizedBox(height: t.spacing.md),
                FutureBuilder<String?>(
                  key: ValueKey(target),
                  future: _savedBackup(target),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Text('无法读取备用连接设置。请先核验主连接。', style: t.typography.body);
                    }
                    final endpoint = snapshot.data;
                    final loading = snapshot.connectionState != ConnectionState.done;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (endpoint != null)
                          SelectableText('备用地址 $endpoint', style: t.typography.mono),
                        OxButton(
                          label: endpoint == null ? '添加备用连接' : '重新配对备用连接',
                          tone: OxButtonTone.secondary,
                          onPressed: loading || busy ? null : () => _pairBackup(target),
                        ),
                        if (endpoint != null)
                          OxButton(
                            label: '移除备用连接',
                            tone: OxButtonTone.ghost,
                            onPressed: loading || busy ? null : () => _removeBackup(target),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ] else
              Text('请为此 Agent 配置原电脑上的 CLI。', style: t.typography.body),
            if (agent != null && target?.connectionChanged != false)
              OxButton(
                label: '编辑连接',
                tone: OxButtonTone.ghost,
                onPressed: busy ? null : () => _configure(),
              ),
            if (pending != null)
              OxButton(
                label: '结束本机等待',
                tone: OxButtonTone.ghost,
                onPressed: busy ? null : () => _endWaiting(pending),
              ),
            if (busy)
              OxButton(
                label: '取消本次操作',
                tone: OxButtonTone.ghost,
                onPressed: () => _call?.cancel(),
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

class _BackupEndpointField extends StatefulWidget {
  const _BackupEndpointField({required this.primary});

  final String primary;

  @override
  State<_BackupEndpointField> createState() => _BackupEndpointFieldState();
}

class _BackupEndpointFieldState extends State<_BackupEndpointField> {
  final _address = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _continue() {
    final input = _address.text.trim();
    final OxHarnessPairingInvite? invite;
    try {
      if (input.startsWith(oxHarnessPairingInvitePrefix)) {
        invite = parseOxHarnessPairingInvite(input);
      } else {
        final endpoint = oxHarnessPairedRouteEndpoint(input);
        invite = endpoint == null ? null : (endpoint: endpoint, code: '');
      }
    } on FormatException {
      setState(() => _error = '配对邀请无效。请从电脑重新复制。');
      return;
    }
    final endpoint = invite == null ? null : oxHarnessPairedRouteEndpoint(invite.endpoint);
    if (endpoint == null || endpoint == oxHarnessPairedRouteEndpoint(widget.primary)) {
      setState(() => _error = '请填写电脑的另一条局域网 IP 或 HTTPS 地址。');
      return;
    }
    Navigator.of(context).pop((endpoint: endpoint, code: invite!.code));
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('在电脑上为备用地址生成一次性配对码或配对邀请。', style: t.typography.body),
        SizedBox(height: t.spacing.md),
        OxTextField(
          label: '备用地址或配对邀请',
          controller: _address,
          maxLength: 4096,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error, style: t.typography.body)),
        SizedBox(height: t.spacing.md),
        OxButton(label: '继续配对', onPressed: _continue),
      ],
    );
  }
}
