import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class ChatWorkbenchPage extends StatefulWidget {
  const ChatWorkbenchPage({
    super.key,
    required this.providers,
    this.onOpenContextGov,
    this.onOpenToolChain,
  });

  final OxAppProviders providers;
  final VoidCallback? onOpenContextGov;
  final VoidCallback? onOpenToolChain;

  @override
  State<ChatWorkbenchPage> createState() => _ChatWorkbenchPageState();
}

class _ChatWorkbenchPageState extends State<ChatWorkbenchPage> {
  final OxChatRuntimeController _runtime = OxChatRuntimeController();
  final ScrollController _scrollCtrl = ScrollController();
  late final TextEditingController _inputCtrl;
  final Set<String> _expandedThinking = <String>{};
  bool _showSearch = false;
  String _searchQuery = '';
  bool _audioPlaying = false;
  bool _composerFocused = false;

  @override
  void initState() {
    super.initState();
    _inputCtrl = TextEditingController(text: _runtime.currentDraft);
  }

  @override
  void dispose() {
    _runtime.dispose();
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  List<OxChatMessage> get _searchHits {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return const <OxChatMessage>[];
    return _runtime.messages
        .where((m) => m.text.toLowerCase().contains(q))
        .toList();
  }

  void _jumpToMessage(String msgId) {
    final index = _runtime.messages.indexWhere((m) => m.id == msgId);
    if (index == -1) return;
    _runtime.highlightMessage(msgId);
    setState(() => _showSearch = false);
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        (index * 160.0).clamp(0.0, _scrollCtrl.position.maxScrollExtent),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return AnimatedBuilder(
      animation: _runtime,
      builder: (context, _) {
        final msgs = _runtime.messages;
        return Scaffold(
          backgroundColor: t.colors.canvas,
          body: DecoratedBox(
            decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
            child: SafeArea(
            child: Column(
              children: [
                _buildTopBar(t),
                if (_runtime.phase == OxStreamPhase.reconnecting)
                  _buildReconnectBanner(t),
                if (_showSearch) _buildSearchPanel(t),
                if (_runtime.multiSelect) _buildBatchBar(t),
                Expanded(
                  child: msgs.isEmpty
                      ? Padding(
                          padding: EdgeInsets.all(sp.pageHorizontal),
                          child: OxEmptyState(
                            title: '当前会话暂无消息',
                            actionHint: '发送指令开始对话，或从左上角切换已有会话。',
                            actionLabel: '新建默认问候',
                            onAction: () => _runtime.sendStreaming('你好，开始今天的工作'),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          padding: EdgeInsets.all(sp.pageHorizontal),
                          itemCount: msgs.length,
                          itemBuilder: (ctx, i) => Padding(
                            padding: EdgeInsets.only(bottom: sp.sm),
                            child: _buildMessageCard(t, msgs[i]),
                          ),
                        ),
                ),
                _buildComposer(t),
              ],
            ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openSessionSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _runtime.activeSession.title,
                    style: t.typography.topBarTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${widget.providers.currentAgentId} · 点此切换/导出',
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          OxButton(
            label: '上下文',
            tone: OxButtonTone.ghost,
            onPressed: widget.onOpenContextGov,
          ),
          OxButton(
            label: _showSearch ? '关闭' : '搜索',
            tone: OxButtonTone.ghost,
            onPressed: () => setState(() => _showSearch = !_showSearch),
          ),
        ],
      ),
    );
  }

  Widget _buildReconnectBanner(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.xs + 2),
      color: t.colors.accentSoft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '流式连接已中断，已保留已生成文本',
              style: t.typography.label.copyWith(color: t.colors.danger),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: sp.sm),
          OxButton(
            label: '断线重连',
            onPressed: _runtime.reconnectStream,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchPanel(OxThemeTokens t) {
    final sp = t.spacing;
    final hits = _searchHits;
    return Container(
      padding: EdgeInsets.all(sp.sm),
      decoration: BoxDecoration(
        color: t.colors.surfaceSubtle,
        border: Border(bottom: BorderSide(color: t.colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxTextField(
            hint: '输入关键词搜索会话消息…',
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
          if (_searchQuery.isNotEmpty) ...[
            SizedBox(height: sp.xs),
            if (hits.isEmpty)
              Text('未命中相关消息', style: t.typography.topBarSubtitle)
            else
              ...hits.take(3).map(
                    (h) => OxListTile(
                      title: h.text,
                      subtitle: '${h.timestampLabel} · 点击跳转定位',
                      onTap: () => _jumpToMessage(h.id),
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  Widget _buildBatchBar(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.xs),
      color: t.colors.accentSoft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '多选模式 · 已选 ${_runtime.selectedIds.length} 条',
              style: t.typography.label.copyWith(color: t.colors.accent),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OxButton(
            label: '全选',
            tone: OxButtonTone.ghost,
            onPressed: _runtime.selectAll,
          ),
          OxButton(
            label: '导出',
            tone: OxButtonTone.secondary,
            onPressed: _runtime.selectedIds.isEmpty
                ? null
                : () => _openExportSheet(selectedOnly: true),
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '删除',
            tone: OxButtonTone.danger,
            onPressed:
                _runtime.selectedIds.isEmpty ? null : _runtime.deleteSelected,
          ),
          OxButton(
            label: '退出',
            tone: OxButtonTone.ghost,
            onPressed: _runtime.clearMultiSelect,
          ),
        ],
      ),
    );
  }

  Widget _buildMessageCard(OxThemeTokens t, OxChatMessage m) {
    final sp = t.spacing;
    final c = t.colors;
    final selected = _runtime.selectedIds.contains(m.id);
    final isHighlighted = _runtime.highlightedMessageId == m.id;
    final thinkingOpen = _expandedThinking.contains(m.id);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${m.isUser ? 'YOU' : widget.providers.currentAgentId.toUpperCase()} · ${m.timestampLabel}',
                style: t.typography.label.copyWith(
                  color: m.isUser ? c.accent : c.inkMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (m.branches.length > 1)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openBranchesSheet(m),
                child: OxBadge(
                  label: '分支 ${m.branchIndex + 1}/${m.branches.length}',
                  tone: OxBadgeTone.accent,
                ),
              ),
          ],
        ),
        if (m.thinkingText.isNotEmpty) ...[
          SizedBox(height: sp.xs),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              thinkingOpen
                  ? _expandedThinking.remove(m.id)
                  : _expandedThinking.add(m.id);
            }),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OxIcon(
                  thinkingOpen ? OxIconGlyph.chevronDown : OxIconGlyph.chevronRight,
                  size: 14,
                  color: c.inkMuted,
                ),
                SizedBox(width: sp.xs),
                Text(
                  thinkingOpen ? '思考过程' : '思考过程 · 点击展开',
                  style: t.typography.topBarSubtitle,
                ),
              ],
            ),
          ),
          OxCollapsible(
            expanded: thinkingOpen,
            child: Container(
              margin: EdgeInsets.only(top: sp.xs),
              padding: EdgeInsets.only(left: sp.md),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.accent, width: 2.0)),
              ),
              child: Text(m.thinkingText, style: t.typography.bodyMuted),
            ),
          ),
        ],
        SizedBox(height: sp.xs),
        Text(
          m.text.isEmpty ? '…' : m.text,
          style: m.isUser ? t.typography.body : t.typography.resolvedBodyReading,
        ),
            if (m.attachments.isNotEmpty) ...[
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.xs + 2,
                runSpacing: sp.xs,
                children: m.attachments.map((att) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openAttachmentPreview(att),
                    child: OxBadge(
                      label: '${att.kind.name.toUpperCase()}: ${att.name}',
                      tone: OxBadgeTone.neutral,
                    ),
                  );
                }).toList(),
              ),
            ],
            if (m.toolChain.isNotEmpty) ...[
              SizedBox(height: sp.sm),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenToolChain,
                child: OxBadge(
                  label: '工具链 (${m.toolChain.length} 步) · 点击溯源',
                  tone: OxBadgeTone.accent,
                ),
              ),
            ],
            if (m.approvalStatus == OxApprovalStatus.pending) ...[
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                children: [
                  OxButton(
                    label: '批准执行',
                    onPressed: () => _runtime.resolveApproval(
                      m.id,
                      OxApprovalStatus.approved,
                    ),
                  ),
                  OxButton(
                    label: '拒绝',
                    tone: OxButtonTone.danger,
                    onPressed: () => _runtime.resolveApproval(
                      m.id,
                      OxApprovalStatus.rejected,
                    ),
                  ),
                ],
              ),
            ] else if (m.approvalStatus != null) ...[
              SizedBox(height: sp.xs),
              OxBadge(
                label: '审批: ${m.approvalStatus!.name}',
                tone: m.approvalStatus == OxApprovalStatus.approved
                    ? OxBadgeTone.success
                    : OxBadgeTone.warning,
              ),
            ],
            SizedBox(height: sp.xs),
            Wrap(
              spacing: sp.xs,
              runSpacing: sp.xs,
              children: [
                OxButton(
                  label: '详情',
                  tone: OxButtonTone.ghost,
                  onPressed: () => _openMessageDetailSheet(m),
                ),
                OxButton(
                  label: '编辑',
                  tone: OxButtonTone.ghost,
                  onPressed: () => _openEditMessageSheet(m),
                ),
                OxButton(
                  label: '引用',
                  tone: OxButtonTone.ghost,
                  onPressed: () {
                    _inputCtrl.text = '> ${m.text}\n';
                    _runtime.saveDraft(_inputCtrl.text);
                  },
                ),
                if (!m.isUser)
                  OxButton(
                    label: '重试',
                    tone: OxButtonTone.ghost,
                    onPressed: () => _runtime.regenerateMessage(m.id),
                  ),
                OxButton(
                  label: '删除',
                  tone: OxButtonTone.ghost,
                  onPressed: () => _runtime.deleteMessage(m.id),
                ),
              ],
            ),
          ],
    );

    if (m.isUser) {
      return GestureDetector(
        onLongPress: () => _runtime.enterMultiSelect(m.id),
        onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: sp.lg,
                vertical: sp.md,
              ),
              decoration: BoxDecoration(
                color: selected || isHighlighted ? c.selectionBg : c.accentSoft,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(6),
                ),
              ),
              child: content,
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onLongPress: () => _runtime.enterMultiSelect(m.id),
      onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: sp.sm),
        decoration: selected || isHighlighted
            ? BoxDecoration(
                border: Border(left: BorderSide(color: c.accent, width: 2)),
              )
            : null,
        child: Padding(
          padding: selected || isHighlighted
              ? EdgeInsets.only(left: sp.md)
              : EdgeInsets.zero,
          child: content,
        ),
      ),
    );
  }

  Widget _buildComposer(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final streaming = _runtime.phase == OxStreamPhase.streaming;

    final capsuleBorder = _composerFocused ? c.accent : c.glassBorder;
    final capsule = Container(
      margin: EdgeInsets.fromLTRB(sp.pageHorizontal, sp.xs, sp.pageHorizontal, sp.sm),
      padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
      decoration: BoxDecoration(
        color: t.glass.blurSigma > 0 ? c.glassTint : c.surface,
        borderRadius: t.radius.capsuleBorderRadius,
        border: Border.all(
          color: capsuleBorder,
          width: _composerFocused ? 1.5 : 1.0,
        ),
        boxShadow: t.resolvedCardShadows,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (streaming)
            Padding(
              padding: EdgeInsets.only(bottom: sp.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '正在流式生成…',
                      style: t.typography.topBarSubtitle,
                    ),
                  ),
                  OxButton(
                    label: '模拟断线',
                    tone: OxButtonTone.ghost,
                    onPressed: _runtime.simulateDisconnect,
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Semantics(
                button: true,
                label: '添加附件',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    final res = await OxFilePickerService().pickFiles();
                    if (!mounted) return;
                    if (res.outcome == OxPickOutcome.selected && res.files.isNotEmpty) {
                      OxToast.show(context, '已添加 \${res.files.length} 个附件');
                    } else if (res.message != null) {
                      OxToast.show(context, res.message!);
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.all(sp.sm),
                    child: OxIcon(OxIconGlyph.attach, size: t.components.iconMd, color: c.accent),
                  ),
                ),
              ),
              Expanded(
                child: Focus(
                  onFocusChange: (hasFocus) {
                    if (mounted && _composerFocused != hasFocus) {
                      setState(() => _composerFocused = hasFocus);
                    }
                  },
                  child: OxTextField(
                    controller: _inputCtrl,
                    hint: '输入指令，草稿自动按会话保存…',
                    onChanged: _runtime.saveDraft,
                  ),
                ),
              ),
              SizedBox(width: sp.sm),
              OxButton(
                label: streaming ? '停止' : '发送',
                tone: streaming ? OxButtonTone.danger : OxButtonTone.primary,
                onPressed: () {
                  if (streaming) {
                    _runtime.stopStream();
                  } else {
                    _runtime.sendStreaming(_inputCtrl.text);
                    _inputCtrl.clear();
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
    if (t.glass.blurSigma <= 0 || !oxGlassEnabled) {
      return capsule;
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(sp.pageHorizontal, sp.xs, sp.pageHorizontal, sp.sm),
      child: ClipRRect(
        borderRadius: t.radius.capsuleBorderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: 16,
            sigmaY: 16,
            tileMode: ui.TileMode.clamp,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.glassTint,
              borderRadius: t.radius.capsuleBorderRadius,
              border: Border.all(
                color: capsuleBorder,
                width: _composerFocused ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
              child: capsule.child,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSessionSheet() async {
    final renameCtrl = TextEditingController(text: _runtime.activeSession.title);
    await OxSheet.show<void>(
      context,
      title: '会话管理与导出',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: OxTextField(controller: renameCtrl, label: '重命名当前会话')),
              const SizedBox(width: 8),
              OxButton(
                label: '保存',
                onPressed: () {
                  _runtime.renameActiveSession(renameCtrl.text);
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxButton(
                label: '新建会话',
                onPressed: () {
                  _runtime.createSession('新对话 ${_runtime.sessions.length + 1}');
                  _inputCtrl.text = _runtime.currentDraft;
                  Navigator.of(context).pop();
                },
              ),
              OxButton(
                label: '导出会话',
                tone: OxButtonTone.secondary,
                onPressed: () {
                  Navigator.of(context).pop();
                  _openExportSheet();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          ..._runtime.sessions.map(
            (s) => OxListTile(
              title: s.title,
              subtitle: '${s.agentId} · ${s.updatedAt}',
              trailing: s.id == _runtime.activeSessionId
                  ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
                  : OxButton(
                      label: '删除',
                      tone: OxButtonTone.ghost,
                      onPressed: () {
                        _runtime.deleteSession(s.id);
                        Navigator.of(context).pop();
                      },
                    ),
              onTap: () {
                _runtime.switchSession(s.id);
                _inputCtrl.text = _runtime.currentDraft;
                Navigator.of(context).pop();
              },
            ),
          ),
        ],
      ),
    );
    renameCtrl.dispose();
  }

  Future<void> _openBranchesSheet(OxChatMessage m) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '消息分支并排对比 (${m.branches.length})',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(m.branches.length, (i) {
          final active = i == m.branchIndex;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OxCard(
              highlighted: active,
              onTap: () {
                _runtime.selectBranch(m.id, i);
                Navigator.of(context).pop();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('版本 ${i + 1}', style: t.typography.cardTitle),
                      ),
                      OxBadge(
                        label: active ? '当前使用' : '切换',
                        tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(m.branches[i], style: t.typography.bodyMuted),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Future<void> _openAttachmentPreview(OxChatAttachment att) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '附件预览 · ${att.name}',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxBadge(label: '${att.kind.name} · ${att.sizeLabel}'),
              const SizedBox(height: 12),
              if (att.kind == OxAttachmentKind.image)
                Container(
                  height: 140,
                  width: double.infinity,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.cardBorderRadius,
                    border: Border.all(color: t.colors.border),
                  ),
                  child: Text('图片预览画布 (${att.name})', style: t.typography.bodyMuted),
                )
              else if (att.kind == OxAttachmentKind.audio)
                Row(
                  children: [
                    OxButton(
                      label: _audioPlaying ? '暂停播放' : '播放录音',
                      onPressed: () =>
                          setSheetState(() => _audioPlaying = !_audioPlaying),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '时长 ${att.durationLabel ?? '00:00'}',
                        style: t.typography.mono,
                      ),
                    ),
                  ],
                )
              else
                Text('文件已校验，支持导出到本地工作区。', style: t.typography.body),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openMessageDetailSheet(OxChatMessage m) async {
    final t = OxThemeScope.of(context);
    await OxSheet.show<void>(
      context,
      title: '消息详情 · ${m.id}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OxBadge(label: '输入 ${m.inputTokens} tok'),
              OxBadge(label: '输出 ${m.outputTokens} tok', tone: OxBadgeTone.accent),
              OxBadge(label: '耗时 ${m.latencyMs}ms', tone: OxBadgeTone.success),
            ],
          ),
          const SizedBox(height: 12),
          Text('原始 Markdown', style: t.typography.label),
          const SizedBox(height: 4),
          Text(
            m.rawMarkdown.isEmpty ? m.text : m.rawMarkdown,
            style: t.typography.mono,
          ),
          if (m.toolChain.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('工具调用链 (${m.toolChain.length})', style: t.typography.label),
            ...m.toolChain.map(
              (tc) => Text(
                '• ${tc.toolName}: ${tc.argsSummary} -> ${tc.outputSummary}',
                style: t.typography.bodyMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openEditMessageSheet(OxChatMessage m) async {
    final ctrl = TextEditingController(text: m.text);
    await OxSheet.show<void>(
      context,
      title: '编辑消息',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxTextField(controller: ctrl, maxLines: 4),
          const SizedBox(height: 12),
          OxButton(
            label: '保存修改',
            expanded: true,
            onPressed: () {
              _runtime.editMessage(m.id, ctrl.text);
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openExportSheet({bool selectedOnly = false}) async {
    final t = OxThemeScope.of(context);
    OxExportFormat format = OxExportFormat.markdown;
    await OxSheet.show<void>(
      context,
      title: selectedOnly ? '批量导出已选消息' : '导出当前会话',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final preview = _runtime.exportMessages(
            format,
            selectedOnly: selectedOnly,
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  OxButton(
                    label: 'Markdown',
                    tone: format == OxExportFormat.markdown
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () =>
                        setSheetState(() => format = OxExportFormat.markdown),
                  ),
                  OxButton(
                    label: 'JSON',
                    tone: format == OxExportFormat.json
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () =>
                        setSheetState(() => format = OxExportFormat.json),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                preview,
                style: t.typography.mono,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );
        },
      ),
    );
  }
}
