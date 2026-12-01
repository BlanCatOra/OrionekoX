import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_chat/ox_chat.dart';

Future<void> showOxAgentReading(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  OxWorkflowRuntime? workflows,
}) async {
  await oxPushPage<void>(
    context,
    AgentReadingPage(
      providers: providers,
      agentId: agentId,
      workflows: workflows,
    ),
  );
}

Future<void> showOxAgentReadingNote(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  required String itemId,
}) async {
  await OxSheet.show<void>(
    context,
    title: '阅读记录',
    bodyHandlesScroll: true,
    child: _ReadingNote(providers: providers, agentId: agentId, itemId: itemId),
  );
}

String _status(OxAgentReadingItem item) {
  if (item.finishedAtMs != null) return '已读';
  if (item.startedAtMs != null) return '阅读中 · ${item.progress}%';
  return '待读';
}

String _sourceScope(String ownerId) => ownerId.isEmpty ? '共享文件' : '专属文件';

String _sourceLocation(String ownerId, String path, String title) {
  final scope = _sourceScope(ownerId);
  return path == title ? scope : '$scope · $path';
}

class AgentReadingPage extends StatefulWidget {
  const AgentReadingPage({
    super.key,
    required this.providers,
    required this.agentId,
    this.workflows,
  });

  final OxAppProviders providers;
  final String agentId;
  final OxWorkflowRuntime? workflows;

  @override
  State<AgentReadingPage> createState() => _AgentReadingPageState();
}

class _AgentReadingPageState extends State<AgentReadingPage> {
  OxAgentSummary? _agent;
  List<OxAgentReadingItem>? _items;
  bool _failed = false;
  bool _adding = false;
  int _binding = 0;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant AgentReadingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers ||
        oldWidget.agentId != widget.agentId) {
      _unbind(oldWidget.providers);
      _bind();
    }
  }

  void _bind() {
    _agent = widget.providers.activeAgentById(widget.agentId);
    _items = null;
    _failed = false;
    _adding = false;
    widget.providers.addListener(_onAgentChanged);
    widget.providers.agentReading.addListener(_onReadingChanged);
    _onReadingChanged();
  }

  void _unbind(OxAppProviders providers) {
    _binding++;
    _request++;
    providers.removeListener(_onAgentChanged);
    providers.agentReading.removeListener(_onReadingChanged);
  }

  @override
  void dispose() {
    _unbind(widget.providers);
    super.dispose();
  }

  void _onAgentChanged() {
    final next = widget.providers.activeAgentById(widget.agentId);
    if (identical(next, _agent)) return;
    final availabilityChanged = (next == null) != (_agent == null);
    setState(() {
      _agent = next;
      if (availabilityChanged) {
        _binding++;
        _items = null;
        _failed = false;
        _adding = false;
      }
    });
    if (availabilityChanged) _onReadingChanged();
  }

  void _onReadingChanged() => unawaited(_read());

  Future<void> _read() async {
    final request = ++_request;
    if (_agent == null) return;
    final store = widget.providers.agentReading;
    final agentId = widget.agentId;
    const pageSize = 100;
    final items = <OxAgentReadingItem>[];
    try {
      while (true) {
        final batch = await store.items(
          agentId,
          limit: pageSize,
          offset: items.length,
        );
        if (!mounted || request != _request) return;
        items.addAll(batch);
        if (batch.length < pageSize) break;
      }
      setState(() {
        _items = items;
        _failed = false;
      });
    } on OxAgentReadingException {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  Future<void> _add() async {
    final agent = _agent;
    if (_adding || agent == null || ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final providers = widget.providers;
    final workspace = providers.workspaceStore;
    final binding = _binding;
    bool current() => mounted && _binding == binding && _agent != null;

    try {
      final options = [
        for (final ownerId in [agent.id, ''])
          ...workspace
              .filesForOwner(ownerId)
              .reversed
              .where(OxAgentReadingStore.supports),
      ];
      final selected = await OxSheet.show<OxWorkspaceFile>(
        context,
        title: '选择工作区资料',
        bodyHandlesScroll: true,
        child: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: options.length + 1,
          itemBuilder: (context, index) {
            final t = OxThemeScope.of(context);
            if (index == 0) {
              return Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('添加给 ${agent.name}', style: t.typography.cardTitle),
                    if (options.isEmpty)
                      Text(
                        '工作区暂无可用的文本资料。请先导入资料。',
                        style: t.typography.bodyMuted,
                      ),
                  ],
                ),
              );
            }
            final file = options[index - 1];
            final name = OxWorkspaceDocuments.displayName(file) ?? file.path;
            return OxListTile(
              key: ValueKey((file.ownerId, file.path)),
              title: name,
              subtitle: _sourceLocation(file.ownerId, file.path, name),
              leading: const Icon(Icons.description_outlined, size: 19),
              showChevron: true,
              onTap: () => Navigator.of(context).pop(file),
            );
          },
        ),
      );
      if (!current() || selected == null) return;

      void checkCurrent() {
        if (!current() || providers.activeAgentById(agent.id) == null) {
          throw const OxAgentReadingException('当前 Agent 已不可用。');
        }
        if (!identical(
          workspace.byPath(selected.path, ownerId: selected.ownerId),
          selected,
        )) {
          throw const OxAgentReadingException('所选资料已发生变化，请重新选择。');
        }
      }

      checkCurrent();
      if (!mounted) return;
      final confirmed = await OxDialog.confirm(
        context,
        title: '加入阅读资料',
        message:
            '将“${selected.path}”（${_sourceScope(selected.ownerId)}）加入 ${agent.name} 的阅读资料？',
        confirmLabel: '加入清单',
      );
      if (!confirmed || !current()) return;
      setState(() => _adding = true);
      await providers.agentReading.enqueue(
        agent.id,
        selected.path,
        ownerId: selected.ownerId,
        checkCurrent: checkCurrent,
      );
      if (mounted && current()) {
        OxToast.show(context, '已加入阅读资料', tone: OxToastTone.success);
      }
    } on OxAgentReadingException catch (error) {
      if (mounted && current()) {
        OxToast.show(context, error.message, tone: OxToastTone.error);
      }
    } finally {
      if (current() && _adding) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agent = _agent;
    if (agent == null) {
      return const OxPageScaffold(
        title: '阅读资料',
        children: [Text('Agent 资料已不可用。')],
      );
    }
    final t = OxThemeScope.of(context);
    final items = _items;
    final workflows = widget.workflows;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            OxButton(
              label: '添加资料',
              icon: Icons.add_rounded,
              busy: _adding,
              onPressed: _adding ? null : _add,
            ),
            if (workflows != null)
              OxButton(
                label: '安排阅读',
                tone: OxButtonTone.secondary,
                onPressed: () => AutomationRulesPage.showLeisureReadingPreset(
                  context,
                  runtime: workflows,
                  agentId: agent.id,
                ),
              ),
          ],
        ),
        SizedBox(height: t.spacing.md),
        if (_failed)
          OxErrorState(
            whatHappened: '暂时无法读取阅读资料',
            howToFix: '请重试。',
            onRetry: _read,
          )
        else if (items == null)
          const OxLoadingTrack(label: '正在读取清单')
        else if (items.isEmpty)
          Text('暂无阅读资料', style: t.typography.bodyMuted),
      ],
    );
    return OxPageScaffold(
      title: '阅读资料',
      subtitle: agent.name,
      showSubtitle: true,
      onRefresh: _read,
      listDelegate: SliverChildBuilderDelegate((context, index) {
        final child = index == 0
            ? header
            : _readingRow(context, items![index - 1]);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: child,
          ),
        );
      }, childCount: 1 + (items?.length ?? 0)),
    );
  }

  Widget _readingRow(BuildContext context, OxAgentReadingItem item) {
    final status = _status(item);
    final source = _sourceLocation(
      item.workspaceOwnerId,
      item.path,
      item.title,
    );
    return OxListTile(
      key: ValueKey(item.id),
      title: item.title,
      subtitle: '$status · $source',
      leading: const Icon(Icons.menu_book_outlined, size: 19),
      showChevron: true,
      onTap: () => showOxAgentReadingNote(
        context,
        providers: widget.providers,
        agentId: widget.agentId,
        itemId: item.id,
      ),
    );
  }
}

class _ReadingNote extends StatefulWidget {
  const _ReadingNote({
    required this.providers,
    required this.agentId,
    required this.itemId,
  });

  final OxAppProviders providers;
  final String agentId;
  final String itemId;

  @override
  State<_ReadingNote> createState() => _ReadingNoteState();
}

class _ReadingNoteState extends State<_ReadingNote> {
  late final _store = widget.providers.agentReading;
  late final _workspace = widget.providers.workspaceStore;
  OxAgentReadingItem? _item;
  bool _loaded = false;
  bool _failed = false;
  bool _removing = false;
  int _request = 0;

  OxAgentSummary? get _agent =>
      widget.providers.activeAgentById(widget.agentId);

  @override
  void initState() {
    super.initState();
    _store.addListener(_onReadingChanged);
    _workspace.addListener(_onWorkspaceChanged);
    widget.providers.addListener(_onReadingChanged);
    _onReadingChanged();
  }

  @override
  void dispose() {
    _store.removeListener(_onReadingChanged);
    _workspace.removeListener(_onWorkspaceChanged);
    widget.providers.removeListener(_onReadingChanged);
    _request++;
    super.dispose();
  }

  void _onWorkspaceChanged() => setState(() {});

  void _onReadingChanged() => unawaited(_read());

  Future<void> _read() async {
    final request = ++_request;
    if (_agent == null) {
      setState(() {
        _item = null;
        _loaded = false;
        _failed = false;
      });
      return;
    }
    try {
      final item = await _store.find(widget.agentId, widget.itemId);
      if (!mounted || request != _request) return;
      setState(() {
        _item = item;
        _loaded = true;
        _failed = false;
      });
    } on OxAgentReadingException {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  String _when(BuildContext context, int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${date.year}年${date.month}月${date.day}日 $time';
  }

  Future<void> _openSource(OxAgentReadingItem item) async {
    if (_agent == null) return;
    final source = _workspace.byPath(item.path, ownerId: item.workspaceOwnerId);
    if (source == null || !_store.sourceAvailable(item)) {
      OxToast.show(context, '原文版本已不可用。', tone: OxToastTone.warning);
      return;
    }
    if (source.isArtifact) {
      await showOxWorkspaceArtifact(
        context,
        providers: widget.providers,
        path: source.path,
        ownerId: source.ownerId,
        publicationId: source.publication?.id,
        expectedSource: source.artifactSource,
      );
      return;
    }
    final focus = OxWorkspaceSearchHit(
      source,
      item.title,
      _sourceLocation(source.ownerId, source.path, item.title),
      '',
      true,
      null,
      null,
    );
    await oxPushPage<void>(
      context,
      Theme(
        data: Theme.of(context),
        child: OxThemeScope(
          tokens: OxThemeScope.of(context),
          child: OxMotionScope(
            config: OxMotionScope.of(context),
            child: WorkspacePage(
              providers: widget.providers,
              agentId: source.ownerId.isEmpty ? null : source.ownerId,
              searchHit: focus,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _remove(OxAgentReadingItem item) async {
    if (_removing ||
        _agent == null ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    try {
      final title = item.finishedAtMs == null ? '移出清单' : '删除阅读记录';
      final confirmed = await OxDialog.confirm(
        context,
        title: title,
        message:
            '清除“${item.path}”（${_sourceScope(item.workspaceOwnerId)}）的阅读记录，包括进度和读后感？',
        confirmLabel: title,
        destructive: true,
      );
      if (!mounted || !confirmed || _agent == null) return;
      setState(() => _removing = true);
      await _store.remove(widget.agentId, item.id);
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } on OxAgentReadingException catch (error) {
      if (mounted) {
        OxToast.show(context, error.message, tone: OxToastTone.error);
      }
    } finally {
      if (mounted && _removing) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agent = _agent;
    final item = _item;
    if (agent == null || _failed || item == null) {
      return ListView(
        padding: EdgeInsets.zero,
        children: [
          if (agent == null)
            Text('Agent 资料已不可用。', style: t.typography.bodyMuted)
          else if (_failed)
            OxErrorState(
              whatHappened: '暂时无法读取阅读记录',
              howToFix: '请重试。',
              onRetry: _read,
            )
          else if (_loaded)
            Text('这条阅读记录已移除。', style: t.typography.bodyMuted)
          else
            const OxLoadingTrack(label: '正在读取记录'),
        ],
      );
    }
    final available = _store.sourceAvailable(item);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(item.title, style: t.typography.resolvedPageTitle),
        SizedBox(height: t.spacing.xs),
        Text(
          _sourceLocation(item.workspaceOwnerId, item.path, item.title),
          style: t.typography.bodyMuted,
        ),
        Text('${agent.name} · ${_status(item)}', style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        OxLoadingTrack(label: '阅读进度', progress: item.progress / 100),
        SizedBox(height: t.spacing.sm),
        Text(
          '加入清单 ${_when(context, item.addedAtMs)}',
          style: t.typography.bodyMuted,
        ),
        if (item.startedAtMs case final start?)
          Text('开始阅读 ${_when(context, start)}', style: t.typography.bodyMuted),
        if (item.finishedAtMs case final end?)
          Text('读完 ${_when(context, end)}', style: t.typography.bodyMuted),
        if (!available) ...[
          SizedBox(height: t.spacing.sm),
          Text('原文版本已不可用。', style: t.typography.bodyMuted),
        ],
        if (item.reflection.isNotEmpty) ...[
          SizedBox(height: t.spacing.md),
          const OxSectionHeader(title: '读后感'),
          OxEditorialMarkdown(
            text: item.reflection,
            theme: buildOxReplyMarkdownTheme(t),
            canOpenLink: (_) => false,
          ),
        ],
        SizedBox(height: t.spacing.md),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (available)
              OxButton(
                label: '查看原文',
                tone: OxButtonTone.secondary,
                onPressed: () => _openSource(item),
              ),
            OxButton(
              label: item.finishedAtMs == null ? '移出清单' : '删除阅读记录',
              tone: OxButtonTone.danger,
              busy: _removing,
              onPressed: _removing ? null : () => _remove(item),
            ),
          ],
        ),
      ],
    );
  }
}
