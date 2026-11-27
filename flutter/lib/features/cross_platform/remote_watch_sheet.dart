import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'remote_harness_agents.dart';
import 'remote_watch_reader.dart';
import 'remote_watch_reading.dart';

Future<void> showTurnWatchCode(
  BuildContext context,
  OxChatRuntimeController chat,
  String session,
  String reply,
) => OxSheet.show<void>(
  context,
  title: '本轮观看码',
  child: _Share(chat: chat, session: session, reply: reply),
);

class _Share extends StatefulWidget {
  const _Share({
    required this.chat,
    required this.session,
    required this.reply,
  });
  final OxChatRuntimeController chat;
  final String session, reply;
  @override
  State<_Share> createState() => _ShareState();
}

class _ShareState extends State<_Share> {
  String _notice = '';
  DateTime? _expiry;
  Timer? _timer;

  Future<void> _change(bool issue) async {
    setState(() => _notice = '');
    try {
      final chat = widget.chat;
      if (issue) {
        await chat.issueWatchCode(widget.session, widget.reply);
      } else {
        await chat.revokeWatchCode(widget.session, widget.reply);
        if (mounted) setState(() => _notice = '观看码已撤回');
      }
    } on OxWatchException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) setState(() => _notice = '无法联系主机，请检查连接后重试。');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final chat = widget.chat;
    return ListenableBuilder(
      listenable: chat,
      builder: (context, child) {
        final code = chat.issuedWatchCode(widget.session, widget.reply);
        final live = chat.canIssueWatch(widget.session, widget.reply);
        final busy = chat.hasWatchRequest(widget.session, widget.reply);
        if (_expiry != code?.expiresAt) {
          _timer?.cancel();
          _expiry = code?.expiresAt;
          if (code != null) {
            _timer = Timer(code.expiresAt.difference(DateTime.now()), () {
              if (mounted) setState(() {});
            });
          }
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('在另一台设备选中同一主机，输入观看码。', style: t.typography.body),
            SizedBox(height: t.spacing.md),
            if (code != null) ...[
              if (chat.issuedWatchEndpoint(widget.session, widget.reply) case final endpoint?)
                Text(endpoint.authority, style: t.typography.bodyMuted),
              SelectableText(
                code.code,
                style: t.typography.mono.copyWith(fontSize: 23),
              ),
              Text(
                '最迟 ${code.expiresAt.toLocal().toIso8601String().substring(11, 19)} 失效。主机清理本轮后提前失效。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: t.spacing.md),
              Wrap(
                spacing: t.spacing.sm,
                runSpacing: t.spacing.sm,
                children: [
                  OxButton(
                    label: '复制观看码',
                    onPressed: busy
                        ? null
                        : () async {
                            if (chat.issuedWatchCode(
                                  widget.session,
                                  widget.reply,
                                ) !=
                                code) {
                              return;
                            }
                            try {
                              await Clipboard.setData(
                                ClipboardData(text: code.code),
                              );
                              if (mounted) setState(() => _notice = '观看码已复制');
                            } catch (_) {
                              if (mounted) {
                                setState(() => _notice = '复制失败，请重试。');
                              }
                            }
                          },
                  ),
                  OxButton(
                    label: '撤回观看码',
                    tone: OxButtonTone.secondary,
                    onPressed: busy ? null : () => _change(false),
                  ),
                ],
              ),
            ] else if (live)
              OxButton(
                label: '生成观看码',
                busy: busy,
                onPressed: busy ? null : () => _change(true),
              )
            else
              Text('本轮已结束或不再属于此连接。', style: t.typography.bodyMuted),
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

class OxRemoteWatchSheet extends StatefulWidget {
  const OxRemoteWatchSheet({super.key, required this.providers}) : _link = null;

  const OxRemoteWatchSheet._linked(this.providers, this._link);

  final ({OxChatRuntimeController chat, OxDesktopTarget target, String code})? _link;

  static Future<void> showDesktopTurn(
    BuildContext context,
    OxChatRuntimeController chat,
    OxDesktopTarget target,
    String code,
  ) async {
    final providers = chat.appProviders;
    if (providers == null || chat.desktopTarget != target) return;
    await OxSheet.show<void>(
      context,
      title: '电脑实时回复',
      bodyHandlesScroll: true,
      child: OxRemoteWatchSheet._linked(
        providers,
        (chat: chat, target: target, code: code),
      ),
    );
  }

  final OxAppProviders providers;
  static Future<void> show(BuildContext context, OxAppProviders providers) =>
      OxSheet.show<void>(
        context,
        title: '观看远程回复',
        bodyHandlesScroll: true,
        child: OxRemoteWatchSheet(providers: providers),
      );
  @override
  State<OxRemoteWatchSheet> createState() => _OxRemoteWatchSheetState();
}

class _OxRemoteWatchSheetState extends State<OxRemoteWatchSheet> {
  final _code = TextEditingController();
  String? _agent;
  String? _binding;
  String _notice = '';
  OxRemoteWatchReader? _reader;
  List<OxAgentSummary> get _agents => remoteHarnessAgents(widget.providers);

  @override
  void initState() {
    super.initState();
    widget.providers.addListener(_checkSelection);
    final link = widget._link;
    if (link != null) {
      link.chat.addListener(_checkSelection);
      if (link.chat.desktopTarget == link.target) {
        _agent = link.target.agent;
        _binding = link.target.binding;
        _code.text = link.code;
        _start();
      }
    }
  }

  void _checkSelection() {
    if (!mounted) return;
    final link = widget._link;
    if (link != null && link.chat.desktopTarget != link.target) {
      _discard();
      _agent = null;
      _notice = '本轮所属的对话已切换。';
      setState(() {});
      return;
    }
    final selected = _agents.where((a) => a.id == _agent).firstOrNull;
    final config = selected == null ? null : widget.providers.resolveHarnessConfig(selected);
    if (_agent != null &&
        (config == null ||
            config.memoryBinding != _binding ||
            (_reader != null && config.token != _reader!.config.token))) {
      _discard();
      _agent = null;
      _binding = null;
      _notice = '连接已更改，请重新选择远端 Agent。';
    }
    setState(() {});
  }

  void _discard() {
    _reader?.dispose();
    _reader = null;
  }

  void _start() {
    if (_reader != null) return;
    final agent = _agents.where((a) => a.id == _agent).firstOrNull;
    if (agent == null) return;
    final config = widget.providers.resolveHarnessConfig(agent);
    final code = _code.text.trim().toUpperCase().replaceAll(
      RegExp(r'[\s-]'),
      '',
    );
    if (config.memoryBinding != _binding) {
      _checkSelection();
      return;
    }
    if (!RegExp(r'^[A-Z2-7]{12}$').hasMatch(code)) {
      setState(() => _notice = '请输入 12 位观看码（A–Z、2–7）。');
      return;
    }
    if (widget._link == null) FocusScope.of(context).unfocus();
    final reader = OxRemoteWatchReader(
      widget.providers.harnessService,
      config,
      code,
    );
    setState(() {
      _reader = reader;
      _notice = '';
    });
    reader.start();
  }

  @override
  void dispose() {
    widget._link?.chat.removeListener(_checkSelection);
    widget.providers.removeListener(_checkSelection);
    _discard();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final reader = _reader;
    final agents = _agents;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _reader?.close();
      },
      child: reader == null && widget._link != null
          ? Text(_notice.isEmpty ? '本轮连接已更改。' : _notice, style: t.typography.body)
          : reader == null
          ? SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (agents.isEmpty)
                    Text(
                      '请先在 Agent 的 Harness 连接中配置远端主机。',
                      style: t.typography.body,
                    )
                  else ...[
                    Text('选择与源设备连接同一主机的 Agent', style: t.typography.body),
                    for (final agent in agents)
                      OxRemoteHarnessAgentTile(
                        agent: agent,
                        selected: agent.id == _agent,
                        onTap: () => setState(() {
                          _agent = agent.id;
                          _binding = widget.providers
                              .resolveHarnessConfig(agent)
                              .memoryBinding;
                          _notice = '';
                        }),
                      ),
                    SizedBox(height: t.spacing.md),
                    OxTextField(
                      label: '观看码',
                      hint: '12 位字母或数字',
                      controller: _code,
                      onSubmitted: (_) => _start(),
                    ),
                    SizedBox(height: t.spacing.md),
                    OxButton(
                      label: '开始观看',
                      onPressed: _agent == null ? null : _start,
                    ),
                  ],
                  if (_notice.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Text(_notice, style: t.typography.body),
                    ),
                ],
              ),
            )
          : OxRemoteWatchReading(
              key: ObjectKey(reader),
              reader: reader,
              owner:
                  agents.where((a) => a.id == _agent).firstOrNull?.name ?? '',
              onExit: () {
                reader.close();
                Navigator.pop(context);
              },
            ),
    );
  }
}
