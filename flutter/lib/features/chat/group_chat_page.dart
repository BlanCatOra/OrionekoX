import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/chat_features/ox_group_conversation_store.dart';
import 'package:orionekox/core/services/migration/ox_legacy_group_history.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';

import 'chat_runtime_state.dart';
import 'group_chat_controller.dart';
import 'widgets/chat_thinking_block.dart';
import 'widgets/ox_live_markdown.dart';
import 'widgets/ox_tool_call_card.dart';
import 'widgets/ox_user_question_card.dart';

class OxGroupChatListPage extends StatelessWidget {
  const OxGroupChatListPage({
    super.key,
    required this.controller,
    required this.onOpen,
  });

  final OxGroupChatController controller;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final groups = controller.store.groups;
      final t = OxThemeScope.of(context);
      final problem = controller.loadingError;
      return OxPageScaffold(
        title: '群聊',
        trailing: OxIconButton(
          icon: Icons.add_rounded,
          semanticLabel: '新建群聊',
          onPressed: problem == null
              ? () async {
                  final group = await showOxGroupEditor(context, controller);
                  if (context.mounted && group != null) onOpen(group.id);
                }
              : null,
        ),
        listDelegate: SliverChildBuilderDelegate((context, index) {
          if (problem != null || groups.isEmpty) {
            return Text(problem ?? '暂无群聊', style: t.typography.bodyMuted);
          }
          final group = groups[index];
          return OxListTile(
            key: ValueKey(group.id),
            title: group.title,
            subtitle: group.members.map((member) => member.name).join('、'),
            leading: const Icon(Icons.groups_outlined),
            showChevron: true,
            onTap: () => onOpen(group.id),
          );
        }, childCount: problem != null || groups.isEmpty ? 1 : groups.length),
      );
    },
  );
}

Future<OxGroupConversation?> showOxGroupEditor(
  BuildContext context,
  OxGroupChatController controller, {
  OxGroupConversation? existing,
  OxLegacyGroupHistory? legacy,
}) {
  final initialTitle = existing?.title ?? legacy?.title ?? '';
  var title = initialTitle;
  final selected = <String>{
    ...?existing?.members.map((member) => member.agentId),
    ...?legacy?.memberAgentIds,
  };
  var error = '';
  return OxSheet.show<OxGroupConversation>(
    context,
    title: existing != null
        ? '群聊设置'
        : legacy != null
        ? '继续群聊'
        : '新建群聊',
    child: StatefulBuilder(
      builder: (context, update) {
        final t = OxThemeScope.of(context);
        final agents = controller.providers.agents
            .where((agent) => controller.memberAvailable(agent.id))
            .toList();
        final members = [
          for (final agent in agents)
            if (selected.contains(agent.id))
              OxGroupMember(agentId: agent.id, name: agent.name),
        ];
        final valid = members.isNotEmpty && title.trim().isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: t.spacing.sm,
          children: [
            OxTextField(
              label: '群名称',
              initialValue: initialTitle,
              maxLength: 80,
              onChanged: (text) => update(() => title = text),
            ),
            if (legacy != null)
              Text('已选成员会收到旧群的正文历史。', style: t.typography.bodyMuted),
            for (final agent in agents)
              OxListTile(
                key: ValueKey(agent.id),
                title: agent.name,
                leading: OxAvatar(
                  name: agent.name,
                  avatarSpec: agent.avatar,
                  isAssistant: true,
                ),
                trailing: Icon(
                  selected.contains(agent.id)
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  color: selected.contains(agent.id)
                      ? t.colors.brandPrimary
                      : t.colors.contentSecondary,
                ),
                onTap: () => update(() {
                  if (!selected.remove(agent.id)) selected.add(agent.id);
                }),
              ),
            if (error.isNotEmpty) Text(error, style: t.typography.bodyMuted),
            OxButton(
              label: existing != null
                  ? '保存'
                  : legacy != null
                  ? '继续群聊'
                  : '创建群聊',
              onPressed: !valid
                  ? null
                  : () {
                      try {
                        if (existing != null) {
                          controller.update(
                            existing.id,
                            title: title,
                            members: members,
                          );
                          Navigator.of(context)
                              .pop(controller.store.byId(existing.id));
                        } else {
                          Navigator.of(context).pop(
                            controller.create(
                              title: title,
                              members: members,
                              legacyGroupId: legacy?.id,
                              legacyMessages:
                                  legacy?.sourceMessages ?? const [],
                            ),
                          );
                        }
                      } catch (_) {
                        update(() => error = '群聊暂未保存，请重试。');
                      }
                    },
            ),
          ],
        );
      },
    ),
  );
}

class OxGroupChatPage extends StatefulWidget {
  const OxGroupChatPage({
    super.key,
    required this.controller,
    required this.groupId,
    required this.openArchive,
  });

  final OxGroupChatController controller;
  final String groupId;
  final ValueChanged<String> openArchive;

  @override
  State<OxGroupChatPage> createState() => _OxGroupChatPageState();
}

class _OxGroupChatPageState extends State<OxGroupChatPage> {
  late final _input = TextEditingController(text: _group?.draft.text);
  late List<Map<String, dynamic>> _files = [...?_group?.draft.attachments];
  late Map<String, dynamic>? _quote = _group?.draft.quote;
  final _scroll = ScrollController();
  final _toolsExpanded = <String>{};
  final _thinkingExpanded = <String>{};
  Timer? _saveTimer;
  bool _picking = false;
  bool _follow = true;
  bool _scrollPending = false;

  OxGroupConversation? get _group =>
      widget.controller.store.byId(widget.groupId);
  OxGroupDraft get _draft =>
      OxGroupDraft(text: _input.text, attachments: _files, quote: _quote);

  void _saveDraft({bool showError = true}) {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      widget.controller.saveDraft(widget.groupId, _draft);
    } catch (_) {
      if (showError && mounted) OxToast.show(context, '草稿暂未保存。');
    }
  }

  void _textChanged(String _) {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _saveDraft);
    setState(() {});
  }

  void _send() {
    if (_input.text.trim().isEmpty && _files.isEmpty) return;
    try {
      widget.controller.send(widget.groupId, _draft);
    } catch (_) {
      OxToast.show(context, '消息暂未发送，请检查群成员或存储空间。');
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _input.clear();
    setState(() {
      _files = [];
      _quote = null;
      _follow = true;
    });
  }

  Future<void> _pickFiles() async {
    if (_picking) return;
    _picking = true;
    try {
      final result = await OxFilePickerService().pickFiles();
      if (!mounted || result.outcome != OxPickOutcome.selected) {
        if (mounted && result.message != null) {
          OxToast.show(context, result.message!);
        }
        return;
      }
      final time = DateTime.now().microsecondsSinceEpoch;
      final added = <Map<String, dynamic>>[];
      for (final (index, file) in result.files.indexed) {
        final digest = await file.fingerprint();
        if (!mounted) return;
        added.add(
          OxChatAttachment.local(
            id: 'group_${time}_$index',
            name: file.name,
            path: file.path,
            bytes: file.sizeBytes,
            sha256: digest,
          ).toJson(),
        );
      }
      setState(() => _files = [..._files, ...added]);
      _saveDraft();
    } on Exception catch (error) {
      if (mounted) {
        OxToast.show(
          context,
          error is FormatException ? error.message : '无法读取所选附件。',
        );
      }
    } finally {
      _picking = false;
    }
  }

  void _followLatest() {
    if (!_follow || _scrollPending) return;
    _scrollPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollPending = false;
      if (mounted && _follow && _scroll.hasClients) {
        final target = _scroll.position.maxScrollExtent;
        if ((_scroll.offset - target).abs() > 0.5) _scroll.jumpTo(target);
      }
    });
  }

  void _mutate(VoidCallback action) {
    try {
      action();
    } catch (_) {
      OxToast.show(context, '群聊暂未保存，请重试。');
    }
  }

  Future<void> _groupSettings(OxGroupConversation group) async {
    final action = await OxSheet.show<String>(
      context,
      title: group.title,
      child: Column(
        children: [
          OxListTile(
            title: '编辑名称与成员',
            leading: const Icon(Icons.edit_outlined),
            onTap: widget.controller.isRunning(group.id)
                ? null
                : () => Navigator.of(context).pop('settings'),
          ),
          if (group.legacyGroupId != null)
            OxListTile(
              title: '旧版记录',
              leading: const Icon(Icons.history_rounded),
              onTap: () => Navigator.of(context).pop('archive'),
            ),
          OxListTile(
            title: '删除群聊',
            leading: Icon(
              Icons.delete_outline,
              color: OxThemeScope.of(context).colors.danger,
            ),
            onTap: widget.controller.isRunning(group.id)
                ? null
                : () => Navigator.of(context).pop('remove'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'settings') {
      await showOxGroupEditor(context, widget.controller, existing: group);
    } else if (action == 'archive') {
      widget.openArchive(group.legacyGroupId!);
    } else if (action == 'remove') {
      final confirmed = await OxDialog.confirm(
        context,
        title: '删除群聊',
        message: '删除「${group.title}」及其新消息？',
        confirmLabel: '删除',
        destructive: true,
      );
      if (!mounted || !confirmed) return;
      _mutate(() => widget.controller.remove(group.id));
      if (_group == null && mounted) {
        await OxTopBarBackAction.popContext(context);
      }
    }
  }

  Future<void> _messageActions(String id, String author, String text) async {
    if (text.trim().isEmpty) return;
    final action = await OxSheet.show<String>(
      context,
      title: author,
      child: Column(
        children: [
          OxListTile(
            title: '复制',
            leading: const Icon(Icons.content_copy_rounded),
            onTap: () => Navigator.of(context).pop('copy'),
          ),
          OxListTile(
            title: '引用',
            leading: const Icon(Icons.format_quote_rounded),
            onTap: () => Navigator.of(context).pop('quote'),
          ),
        ],
      ),
    );
    if (action == 'copy') await Clipboard.setData(ClipboardData(text: text));
    if (action == 'quote' && mounted) {
      setState(() => _quote = {'id': id, 'sender': author, 'text': text});
      _saveDraft();
    }
  }

  @override
  void dispose() {
    if (_saveTimer != null) _saveDraft(showError: false);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final group = _group;
      if (group == null) return const OxPageScaffold(title: '群聊');
      final t = OxThemeScope.of(context);
      final latestPending = group.runs
          .where((run) => run.members.any((member) => member.state.isPending))
          .firstOrNull;
      final problem = widget.controller.problem(group.id);
      final rows = <Widget Function()>[
        if (group.runs.isEmpty && group.legacyMessages.isEmpty)
          () => Text(
            group.members.map((member) => member.name).join('、'),
            style: t.typography.bodyMuted,
          ),
        for (final row in group.legacyMessages)
          if (row['role'] == 'user' || row['role'] == 'assistant')
            () => _message(
              t,
              id: row['id'] as String? ?? '',
              name: row['sender'] as String? ?? '群成员',
              text: row['text'] as String? ?? '',
              isUser: row['role'] == 'user',
            ),
        for (final run in group.runs) ...[
          () => _message(
            t,
            id: run.id,
            name: '我',
            text: run.text,
            isUser: true,
            attachments: run.attachments,
            quote: run.quote,
          ),
          for (final member in run.members)
            () => _memberRow(context, t, group, run, member),
          if (run.members.any((member) => member.state.canRetry))
            () => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OxButton(
                label: problem == null ? '重试未完成成员' : '重试保存',
                size: OxButtonSize.compact,
                tone: OxButtonTone.ghost,
                onPressed: () =>
                    _mutate(() => widget.controller.retry(group.id, run.id)),
              ),
            ),
        ],
        if (problem != null) () => Text(problem, style: t.typography.bodyMuted),
      ];
      _followLatest();
      return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is UserScrollNotification &&
              notification.metrics.axis == Axis.vertical) {
            _follow = notification.metrics.extentAfter < 120;
          }
          return false;
        },
        child: OxPageScaffold(
          title: group.title,
          scrollController: _scroll,
          trailing: OxIconButton(
            icon: Icons.more_horiz_rounded,
            semanticLabel: '群聊设置',
            onPressed: () => _groupSettings(group),
          ),
          listDelegate: SliverChildBuilderDelegate(
            (context, index) => rows[index](),
            childCount: rows.length,
          ),
          bottom: _composer(t, latestPending),
        ),
      );
    },
  );

  Widget _composer(OxThemeTokens t, OxGroupRun? pending) {
    final c = t.colors;
    final canSend = _input.text.trim().isNotEmpty || _files.isNotEmpty;
    final stop = pending != null && !canSend;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        t.spacing.pageHorizontal,
        4,
        t.spacing.pageHorizontal,
        8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_quote case final quote?)
            OxListTile(
              title: '引用 ${quote['sender']}',
              subtitle: '${quote['text']}',
              showDivider: false,
              trailing: OxIconButton(
                icon: Icons.close_rounded,
                semanticLabel: '移除引用',
                onPressed: () {
                  setState(() => _quote = null);
                  _saveDraft();
                },
              ),
            ),
          if (_files.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final file in _files)
                    InputChip(
                      label: Text('${file['name']}'),
                      onDeleted: () {
                        setState(() => _files.remove(file));
                        _saveDraft();
                      },
                    ),
                ],
              ),
            ),
          OxComposerCapsule(
            tintColor: c.glassTint,
            fallbackColor: c.glassFallback,
            borderColor: c.glassBorder,
            dividerColor: c.borderSubtle,
            shadowColor: c.shadowColor,
            leading: OxIconButton(
              icon: Icons.add_rounded,
              semanticLabel: '添加群聊附件',
              onPressed: _pickFiles,
            ),
            input: Semantics(
              identifier: 'group_message_input',
              child: TextField(
                controller: _input,
                onChanged: _textChanged,
                maxLength: OxChatRuntimeController.maxDraftChars,
                minLines: 1,
                maxLines: 4,
                style: t.typography.body,
                decoration: const InputDecoration(
                  hintText: '发消息给群成员',
                  border: InputBorder.none,
                  isDense: true,
                  counterText: '',
                ),
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pending != null && canSend)
                  OxIconButton(
                    icon: Icons.stop_rounded,
                    semanticLabel: '停止本轮',
                    onPressed: () => _mutate(
                      () =>
                          widget.controller.cancel(widget.groupId, pending.id),
                    ),
                  ),
                OxIconButton(
                  icon: stop ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                  semanticLabel: stop ? '停止本轮' : '发送群消息',
                  tone: OxIconButtonTone.tinted,
                  circular: true,
                  onPressed: stop
                      ? () => _mutate(
                          () => widget.controller.cancel(
                            widget.groupId,
                            pending.id,
                          ),
                        )
                      : canSend
                      ? _send
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memberRow(
    BuildContext context,
    OxThemeTokens t,
    OxGroupConversation group,
    OxGroupRun run,
    OxGroupMemberRun member,
  ) {
    final runtime = widget.controller.activeMember(group.id, member.id);
    final live = runtime?.messages
        .where((row) => row.id == member.id)
        .firstOrNull;
    final saved = member.reply;
    final message =
        live ?? (saved == null ? null : OxChatMessage.fromJson(saved));
    final approval = runtime?.approvalFor(member.id);
    final host = runtime?.harnessApprovalFor(member.id);
    final hostPanel = host != null && approval != null
        ? OxApprovalPanel(
            key: ValueKey(host.id),
            title: host.title,
            detail: host.detail,
            embedded: message?.toolChain.isNotEmpty == true,
            state: host.submitting
                ? OxApprovalPanelState.submitting
                : host.error != null
                ? OxApprovalPanelState.retry
                : OxApprovalPanelState.waiting,
            statusMessage: host.error,
            onApprove: () => approval.decide(OxApprovalStatus.approved),
            onReject: () => approval.decide(OxApprovalStatus.rejected),
          )
        : null;
    final status = switch (member.state) {
      OxGroupMemberState.queued => '等待回复',
      OxGroupMemberState.sending =>
        runtime?.pendingUserQuestion != null
            ? '等你回答'
            : approval != null
            ? '等你确认'
            : '正在回复',
      OxGroupMemberState.complete => null,
      OxGroupMemberState.failed => member.error ?? '回复失败',
      OxGroupMemberState.cancelled => '已停止',
      OxGroupMemberState.interrupted => '回复已中断',
    };
    final question = runtime?.pendingUserQuestion;
    return Column(
      key: ValueKey(member.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _message(
          t,
          id: member.id,
          name: member.name,
          text: message?.text ?? '',
          isUser: false,
          status: status,
          message: message,
          approval: approval,
          hostApproval: hostPanel,
        ),
        if (question != null && runtime != null)
          OxUserQuestionCard(
            key: ValueKey(question),
            questions: question.questions,
            onSubmit: (answers) => runtime.answerUserQuestion(
              question,
              answers,
              selectionRevision: runtime.sessionSelectionRevision,
            ),
            onCancel: () => runtime.cancelUserQuestion(
              question,
              selectionRevision: runtime.sessionSelectionRevision,
            ),
            onStop: () => _mutate(
              () => widget.controller.cancel(
                group.id,
                run.id,
                memberRunId: member.id,
              ),
            ),
          ),
      ],
    );
  }

  Widget _message(
    OxThemeTokens t, {
    required String id,
    required String name,
    required String text,
    required bool isUser,
    OxChatMessage? message,
    OxChatApproval? approval,
    OxApprovalPanel? hostApproval,
    String? status,
    Map<String, dynamic>? quote,
    List<Map<String, dynamic>> attachments = const [],
  }) {
    final body = message?.rawMarkdown.isNotEmpty == true
        ? message!.rawMarkdown
        : text;
    final c = t.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: t.spacing.lg),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.stretch,
        spacing: t.spacing.xs,
        children: [
          if (!isUser)
            Row(
              spacing: t.spacing.xs,
              children: [
                OxAvatar(
                  name: name,
                  size: 26,
                  isAssistant: true,
                  circular: true,
                ),
                Expanded(child: Text(name, style: t.typography.label)),
                if (status != null && body.isEmpty)
                  Expanded(child: Text(status, style: t.typography.bodyMuted)),
              ],
            ),
          if (quote != null)
            Text('引用 ${quote['sender']}', style: t.typography.label),
          if (message?.thinkingText.isNotEmpty == true)
            ChatThinkingBlock(
              text: message!.thinkingText,
              expanded: _thinkingExpanded.contains(id),
              onToggle: () => setState(() {
                if (!_thinkingExpanded.remove(id)) _thinkingExpanded.add(id);
              }),
            ),
          if (message != null &&
              (message.toolChain.isNotEmpty || hostApproval != null))
            OxToolCallCard(
              message: message,
              approval: approval?.tool == null ? null : approval,
              harnessApproval: hostApproval,
              expanded: _toolsExpanded.contains(id),
              highlighted: false,
              onToggle: () => setState(() {
                if (!_toolsExpanded.remove(id)) _toolsExpanded.add(id);
              }),
            ),
          if (body.isNotEmpty)
            GestureDetector(
              onLongPress: () => _messageActions(id, name, body),
              child: isUser
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.surfaceTinted,
                        borderRadius: t.radius.cardBorderRadius,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(t.spacing.sm),
                        child: SelectableText(body, style: t.typography.body),
                      ),
                    )
                  : SelectionArea(
                      child: OxEditorialMarkdown(
                        text: body,
                        theme: buildOxReplyMarkdownTheme(t),
                        streaming: message?.deliveryState == 'streaming',
                      ),
                    ),
            ),
          for (final file in attachments)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: t.spacing.xs,
              children: [
                Icon(Icons.attach_file_rounded, color: c.inkMuted, size: 16),
                Flexible(
                  child: Text('${file['name']}', style: t.typography.bodyMuted),
                ),
              ],
            ),
          if (status != null && body.isNotEmpty)
            Text(status, style: t.typography.bodyMuted),
        ],
      ),
    );
  }
}
