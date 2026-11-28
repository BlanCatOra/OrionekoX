import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

Future<bool?> showTerminalReconnect(
  BuildContext context,
  OxAppProviders providers,
  OxChatRuntimeController chat,
  OxChatSessionMeta session,
) => OxSheet.show<bool>(
  context,
  title: '更换电脑连接',
  child: _TerminalReconnectSheet(
    providers: providers,
    chat: chat,
    session: session,
  ),
);

class _TerminalReconnectSheet extends StatefulWidget {
  const _TerminalReconnectSheet({
    required this.providers,
    required this.chat,
    required this.session,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController chat;
  final OxChatSessionMeta session;

  @override
  State<_TerminalReconnectSheet> createState() => _TerminalReconnectState();
}

class _TerminalReconnectState extends State<_TerminalReconnectSheet> {
  OxHarnessCall? _call;
  String _notice = '';

  @override
  void dispose() {
    _call?.cancel();
    super.dispose();
  }

  Future<void> _configure({OxTerminalReconnectTarget? source}) async {
    await Navigator.of(context).push<bool>(
      OxPageRoute<bool>(
        builder: (_) => HarnessConnectionPage(
          providers: widget.providers,
          agentId: widget.session.agentId,
          verifyReconnection: source == null
              ? null
              : (candidate, call) => widget.chat.verifyTerminalEndpoint(
                  source,
                  candidate,
                  call: call,
                ),
        ),
      ),
    );
  }

  Future<void> _confirm(OxTerminalReconnectTarget target) async {
    if (_call != null) return;
    final call = OxHarnessCall();
    setState(() {
      _call = call;
      _notice = '';
    });
    try {
      await widget.chat.confirmTerminalConnection(target, call: call);
      if (!mounted ||
          call.isCancelled ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      if (target.connectionChanged) {
        Navigator.of(context).pop(true);
      } else {
        await _configure(source: target);
      }
    } on OxHarnessException catch (error) {
      if (mounted && !call.isCancelled) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted && !call.isCancelled) {
        setState(() => _notice = '无法核验电脑连接，请检查地址和网络。');
      }
    } finally {
      if (mounted) setState(() => _call = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.chat, widget.providers]),
      builder: (context, _) {
        final session = widget.session;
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
                    : '填写新地址，用电脑上的一次性配对码配对，并沿用原 CLI、工作目录和模型。',
                style: t.typography.body,
              ),
              SizedBox(height: t.spacing.md),
              OxButton(
                label: target.connectionChanged ? '核验并继续' : '打开连接设置',
                busy: busy,
                onPressed: busy ? null : () => _confirm(target),
              ),
            ] else
              Text('请为此 Agent 配置原电脑上的 CLI。', style: t.typography.body),
            if (agent != null && target?.connectionChanged != false)
              OxButton(
                label: '编辑连接',
                tone: OxButtonTone.ghost,
                onPressed: busy ? null : () => _configure(),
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
