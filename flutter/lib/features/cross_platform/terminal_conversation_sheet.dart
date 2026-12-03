import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_motion.dart' show OxCollapsible;
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'failed_continuation_activity.dart';
import 'remote_harness_agents.dart';
import 'native_conversation_browser.dart';

Future<String?> showTerminalConversation(
  BuildContext context,
  OxAppProviders providers,
  OxChatRuntimeController chat,
) => OxSheet.show<String>(
  context,
  title: '从电脑终端接入',
  bodyHandlesScroll: true,
  child: _TerminalConversationSheet(providers: providers, chat: chat),
);

List<OxHarnessContinuation> _completedTurns(OxHarnessContinuationPage page) =>
    page.turns
        .where(
          (turn) =>
              turn.status == 'completed' &&
              turn.seq <= page.nextAfter &&
              (turn.userText.trim().isNotEmpty ||
                  turn.assistantText.trim().isNotEmpty),
        )
        .toList();

class _TerminalConversationSheet extends StatefulWidget {
  const _TerminalConversationSheet({
    required this.providers,
    required this.chat,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController chat;

  @override
  State<_TerminalConversationSheet> createState() =>
      _TerminalConversationState();
}

class _TerminalConversationState extends State<_TerminalConversationSheet> {
  static final _bridgeId = RegExp(r'^oxs_[0-9a-f]{16}$');
  final _bridge = TextEditingController();
  String? _agentId, _binding;
  OxHarnessTerminalPreview? _preview;
  OxHarnessCall? _call;
  String? _existing, _inputError;
  String _notice = '';
  bool _browseNative = false;

  @override
  void initState() {
    super.initState();
    final agents = remoteHarnessAgents(
      widget.providers,
      requireAuth: true,
      includeDesktop: true,
    );
    if (agents.length == 1) {
      final agent = agents.single;
      _agentId = agent.id;
      _binding = widget.providers.resolveHarnessConfig(agent).memoryBinding;
    }
    widget.providers.addListener(_configurationChanged);
  }

  void _discard() {
    _call?.cancel();
    _call = null;
    _preview = null;
    _browseNative = false;
    _existing = null;
    _notice = '';
    _inputError = null;
  }

  void _configurationChanged() {
    if (!mounted) return;
    final agent = widget.providers.activeAgentById(_agentId ?? '');
    setState(() {
      if (_agentId != null &&
          (agent == null ||
              widget.providers.resolveHarnessConfig(agent).memoryBinding !=
                  _binding)) {
        _discard();
        _agentId = null;
        _binding = null;
        _notice = '连接已更改，请重新选择远端 Agent。';
      }
    });
  }

  void _choose(OxAgentSummary choice) {
    if (_agentId == choice.id) return;
    setState(() {
      _discard();
      _agentId = choice.id;
      _binding = widget.providers.resolveHarnessConfig(choice).memoryBinding;
    });
  }

  bool _current(OxHarnessCall call) =>
      mounted &&
      identical(call, _call) &&
      !call.isCancelled &&
      ModalRoute.isCurrentOf(context) != false;

  OxChatSessionMeta? _local(String id) => widget.chat.sessions
      .where(
        (s) =>
            s.id == id && widget.providers.activeAgentById(s.agentId) != null,
      )
      .firstOrNull;

  void _openExisting() {
    final session = _local(_existing ?? '');
    if (session != null) {
      Navigator.pop(context, session.id);
    } else {
      setState(() {
        _discard();
        _notice = '原对话已不可用，请重新预览。';
      });
    }
  }

  Future<void> _submit({bool refresh = false}) async {
    final agent = widget.providers.activeAgentById(_agentId ?? '');
    if (_call != null || agent == null) return;
    if (widget.providers.resolveHarnessConfig(agent).memoryBinding !=
        _binding) {
      _configurationChanged();
      return;
    }
    final id = _bridge.text.trim();
    if (!_bridgeId.hasMatch(id)) {
      setState(() => _inputError = '请输入 oxs_ 开头、后接 16 位小写十六进制字符的会话 ID。');
      return;
    }
    FocusScope.of(context).unfocus();
    final navigator = Navigator.of(context);
    final call = OxHarnessCall();
    final preview = _preview;
    setState(() {
      _call = call;
      _notice = '';
    });
    try {
      if (preview == null || refresh) {
        final value = await widget.chat.previewTerminalConversation(
          agent.id,
          id,
          call: call,
        );
        if (_current(call)) setState(() => _preview = value);
      } else {
        final localId = await widget.chat.acceptTerminalConversation(
          agent.id,
          preview,
          call: call,
        );
        if (!_current(call)) return;
        if (_local(localId)?.agentId != agent.id) {
          throw OxHarnessException('本地会话归属已更改，请重新预览。');
        }
        navigator.pop(localId);
      }
    } on OxHarnessTerminalConflict catch (error) {
      if (!_current(call)) return;
      final session = _local(error.existingOwner);
      setState(() {
        _preview = null;
        _existing = session?.id;
        _notice = session == null
            ? '该电脑会话已有绑定，本机未找到原对话。请重新预览。'
            : '已接入本机对话「${session.title}」。';
      });
    } catch (error) {
      if (!_current(call)) return;
      setState(() {
        _preview = refresh ? preview : null;
        _notice = error is OxHarnessException
            ? error.message
            : '无法读取主机会话，请检查连接后重试。';
      });
    } finally {
      if (_current(call)) setState(() => _call = null);
    }
  }

  @override
  void dispose() {
    widget.providers.removeListener(_configurationChanged);
    _call?.cancel();
    _bridge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agents = remoteHarnessAgents(
      widget.providers,
      requireAuth: true,
      includeDesktop: true,
    );
    final agent = agents.where((a) => a.id == _agentId).firstOrNull;
    final directories = oxProjectDirectoryLabels(
      agents.map((a) => a.harnessCwd),
    );
    final hosts = oxRemoteHostLabels(agents);
    final preview = _preview;
    final review = preview != null && agent != null;
    final config = review ? widget.providers.resolveHarnessConfig(agent) : null;
    final completed = preview == null
        ? const <OxHarnessContinuation>[]
        : _completedTurns(preview.page);
    final busy = _call != null;
    if (_browseNative && agent != null) {
      return SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: OxNativeConversationBrowser(
          key: ValueKey((agent.id, _binding)),
          agentId: agent.id,
          cliName: oxBrowsableNativeClis[agent.harness]!,
          chat: widget.chat,
          onBack: () => setState(() => _browseNative = false),
        ),
      );
    }
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_notice.isNotEmpty) ...[
          Semantics(
            liveRegion: true,
            child: Text(_notice, style: t.typography.body),
          ),
          if (_existing == null) SizedBox(height: t.spacing.sm),
        ],
        if (agents.isEmpty)
          Text('请先在 Agent 的 Harness 连接中配置远端主机和鉴权。', style: t.typography.body)
        else if (review)
          _TerminalSettings(
            preview: preview,
            completed: completed,
            agent: agent.name,
            endpoint: config!.usesDesktop ? '本机项目' : config.normalizedEndpoint,
          )
        else if (_existing == null) ...[
          OxTextField(
            label: '电脑会话 ID',
            hint: 'oxs_…',
            helperText: '复制 ox 或 Host 终端显示的会话 ID。',
            controller: _bridge,
            mono: true,
            errorText: _inputError,
            onChanged: (_) => setState(_discard),
            onSubmitted: (_) => _submit(),
          ),
          SizedBox(height: t.spacing.md),
          Text('接收对话的 Agent', style: t.typography.sectionTitle),
          for (final choice in agents)
            OxRemoteHarnessAgentTile(
              agent: choice,
              selected: choice.id == _agentId,
              projectDirectoryLabel:
                  directories[choice.harnessCwd.trim()] ?? '',
              hostLabel: hosts[choice.id],
              onTap: () => _choose(choice),
            ),
          SizedBox(height: t.spacing.md),
          if (agent != null && oxBrowsableNativeClis.containsKey(agent.harness))
            OxButton(
              label: '浏览 ${oxBrowsableNativeClis[agent.harness]} 会话',
              icon: Icons.forum_outlined,
              tone: OxButtonTone.secondary,
              onPressed: busy
                  ? null
                  : () => setState(() => _browseNative = true),
            ),
        ],
      ],
    );
    final editing = !review && _existing == null;
    final actions = agents.isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(top: t.spacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_existing != null)
                  OxButton(label: '打开原对话', onPressed: _openExisting)
                else if (review && completed.isEmpty)
                  OxButton(
                    label: '刷新预览',
                    busy: busy,
                    onPressed: busy ? null : () async => _submit(refresh: true),
                  )
                else
                  OxButton(
                    label: review ? '接入并打开' : '预览会话',
                    busy: busy,
                    onPressed:
                        agent == null || _bridge.text.trim().isEmpty || busy
                        ? null
                        : _submit,
                  ),
                if (!editing)
                  OxButton(
                    label: '修改输入',
                    tone: OxButtonTone.ghost,
                    onPressed: busy ? null : () => setState(_discard),
                  ),
              ],
            ),
          );
    final layout = LayoutBuilder(
      builder: (context, constraints) {
        final textHeight =
            MediaQuery.textScalerOf(context)
                .scale(t.typography.body.fontSize ?? 16) *
            1.25;
        final actionHeight =
            (t.components.buttonMinHeight + textHeight) * (editing ? 1 : 2);
        final pinActions =
            actions != null &&
            constraints.maxHeight >= actionHeight + t.components.rowMinHeight;
        final scrollable = SingleChildScrollView(
          key: ValueKey((review, _existing, completed.isNotEmpty)),
          physics: const ClampingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [body, if (!pinActions && actions != null) actions],
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: scrollable),
            if (pinActions) actions,
          ],
        );
      },
    );
    if (!editing) {
      return OxSheetBackStep(
        onBack: () => setState(_discard),
        onClosed: () => _call?.cancel(),
        child: layout,
      );
    }
    return PopScope<String>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _call?.cancel();
      },
      child: layout,
    );
  }
}

class _TerminalSettings extends StatefulWidget {
  const _TerminalSettings({
    required this.preview,
    required this.completed,
    required this.agent,
    required this.endpoint,
  });

  final OxHarnessTerminalPreview preview;
  final List<OxHarnessContinuation> completed;
  final String agent, endpoint;

  @override
  State<_TerminalSettings> createState() => _TerminalSettingsState();
}

class _TerminalSettingsState extends State<_TerminalSettings> {
  bool _details = false;

  static String _excerpt(String source) {
    final chars = source.trimLeft().characters.take(81).toList();
    final text = chars
        .take(80)
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trimRight();
    return chars.length > 80 ? '$text…' : text;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final preview = widget.preview;
    final completed = widget.completed;
    final page = preview.page;
    final directory = oxBriefConnectionValue(preview.cwd, limit: 24);
    final model = oxBriefConnectionValue(preview.model, limit: 26);
    final agent = oxBriefConnectionValue(widget.agent);
    final running = page.turns.any((turn) => !turn.isTerminal);
    final skipped = page.turns
        .where((turn) => turn.isTerminal && turn.status != 'completed')
        .length;
    Widget field(String label, String value) => Padding(
      padding: EdgeInsets.only(top: t.spacing.xs),
      child: SelectableText.rich(
        TextSpan(
          style: t.typography.body,
          children: [
            TextSpan(text: '$label　', style: t.typography.bodyMuted),
            TextSpan(text: value),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('可接收 ${completed.length} 轮', style: t.typography.sectionTitle),
        if (running) Text('电脑有一轮正在回复。', style: t.typography.bodyMuted),
        if (page.hasGap)
          Text(
            '第 ${page.after + 1} 至 ${page.retainedAfter} 轮已过期。',
            style: t.typography.bodyMuted,
          ),
        SizedBox(height: t.spacing.md),
        Text('沿用电脑会话设置', style: t.typography.label),
        field('工作目录', directory.isEmpty ? '主机未提供' : directory),
        field(
          '模型',
          '${oxHarnessLabel(preview.harness)} · ${model.isEmpty ? '默认模型' : model}',
        ),
        field('接收 Agent', agent),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            expanded: _details,
            child: OxButton(
              label: _details ? '收起连接详情' : '连接详情',
              icon: _details ? Icons.expand_less : Icons.expand_more,
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => setState(() => _details = !_details),
            ),
          ),
        ),
        OxCollapsible(
          expanded: _details,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field('主机', widget.endpoint),
              field('会话 ID', preview.bridge),
              if (directory != preview.cwd) field('工作目录', preview.cwd),
              if (model != preview.model) field('模型', preview.model),
              if (agent != widget.agent) field('接收 Agent', widget.agent),
              if (preview.agent.isNotEmpty) field('CLI Agent', preview.agent),
            ],
          ),
        ),
        field(
          '工具权限',
          preview.interactivePermissions ? '由发起本轮的一端确认' : '沿用电脑 CLI 的权限设置',
        ),
        SizedBox(height: t.spacing.md),
        if (completed.isNotEmpty)
          for (final turn in [
            completed.first,
            if (completed.length > 1) completed.last,
          ]) ...[
            SizedBox(height: t.spacing.sm),
            Text('第 ${turn.seq} 轮', style: t.typography.bodyMuted),
            if (turn.userText.trim().isNotEmpty)
              Text(
                '提问　${_excerpt(turn.userText)}',
                style: t.typography.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            if (turn.assistantText.trim().isNotEmpty)
              Text(
                '回复　${_excerpt(turn.assistantText)}',
                style: t.typography.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        if (skipped > 0)
          Text('本页另有 $skipped 轮未取得完整回复。', style: t.typography.bodyMuted),
        OxFailedContinuationActivity(turns: page.turns),
        if (page.hasMore) Text('主机还有后续记录。', style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        Text('对话在前台时自动接收后续记录，可在「在电脑上继续」关闭。', style: t.typography.bodyMuted),
      ],
    );
  }
}
