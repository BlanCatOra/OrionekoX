import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/ox_providers.dart';
import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/backup/ox_java_memory_files.dart';
import '../../core/services/backup/ox_java_memory_import.dart';
import '../../core/services/memory/ox_memory_store.dart';
import '../../core/widgets/ox_page_scaffold.dart';
import '../../core/widgets/ox_widgets.dart';

class JavaMemoryImportPage extends StatefulWidget {
  const JavaMemoryImportPage({
    super.key,
    required this.providers,
    this.pick = OxJavaMemoryFiles.pick,
  });
  final OxAppProviders providers;
  final Future<OxJavaMemoryImport?> Function(bool directory) pick;
  @override
  State<JavaMemoryImportPage> createState() => _JavaMemoryImportPageState();
}

class _JavaMemoryImportPageState extends State<JavaMemoryImportPage> {
  OxJavaMemoryImport? _source;
  OxJavaMemoryPlan? _plan;
  final _targets = <String, String>{};
  bool _copies = false, _busy = false;
  String? _message;
  int _shown = 20;
  List<OxJavaLocalMemory> _installed = const [];

  @override
  void initState() {
    super.initState();
    _findInstalled();
  }

  Future<void> _findInstalled() async {
    try {
      final found = await OxJavaMemoryFiles.installed();
      if (mounted && found.isNotEmpty) setState(() => _installed = found);
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    }
  }

  void _preview() {
    final source = _source;
    _plan = null;
    if (source == null) return;
    _plan = widget.providers.memoryStore.previewJavaImport(
      source,
      _targets,
      keepCopies: _copies,
    );
  }

  void _refresh() {
    try {
      _message = null;
      _preview();
    } on OxMemoryStorageException catch (error) {
      _message = error.message;
    }
    setState(() {});
  }

  Future<void> _read(Future<OxJavaMemoryImport?> Function() pick) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final selected = await pick();
      if (!mounted || selected == null) return;
      _source = selected;
      _copies = false;
      _shown = 20;
      _targets.clear();
      for (final agent in selected.agents) {
        if (widget.providers.activeAgentById(agent) != null) {
          _targets[agent] = agent;
        }
      }
      _preview();
      if (selected.agents.isEmpty) {
        _message =
            '所选位置没有旧版 Agent 的 memory.md 或 core.md。请从原机读取，或选择 Java 版的本地备份 ZIP。';
      }
    } on FormatException catch (error) {
      if (mounted) _pickFailed(error.message);
    } on OxMemoryStorageException catch (error) {
      if (mounted) _message = error.message;
    } on PlatformException catch (error) {
      if (mounted) _pickFailed(error.message ?? '无法读取文件。');
    } catch (_) {
      if (mounted) _pickFailed('读取失败，请检查所选目录或 ZIP 后重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pickFailed(String reason) {
    _source = null;
    _plan = null;
    _targets.clear();
    _message = reason;
  }

  void _apply() {
    final plan = _plan;
    if (plan == null || _busy) return;
    if (plan.targets.values.any(
      (id) => widget.providers.activeAgentById(id) == null,
    )) {
      _targets.removeWhere(
        (_, id) => widget.providers.activeAgentById(id) == null,
      );
      _refresh();
      setState(() => _message = '原目标 Agent 已不可用，请重新选择归属。');
      return;
    }
    try {
      final count = widget.providers.memoryStore.applyJavaImport(plan);
      if (count > 0) widget.providers.notifyMemoryChanged();
      _preview();
      setState(() => _message = '已导入 $count 条记忆。');
    } on OxMemoryStorageException catch (error) {
      setState(() {
        _message = error.message;
        _plan = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context), p = widget.providers;
    final source = _source, plan = _plan;
    return Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: '导入旧版记忆',
          onBack: () => Navigator.of(context).maybePop(),
          children: [
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '选择 Java 版的本地备份 ZIP、oxagents 目录或单个 Agent 目录。',
                    style: theme.typography.body,
                  ),
                  SizedBox(height: theme.spacing.sm),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    Padding(
                      padding: EdgeInsets.only(bottom: theme.spacing.sm),
                      child: Text(
                        '若系统把 ZIP 打开成目录，返回上一层，长按 ZIP 后点“打开”。',
                        style: theme.typography.bodyMuted,
                      ),
                    ),
                  Wrap(
                    spacing: theme.spacing.sm,
                    runSpacing: theme.spacing.xs,
                    children: [
                      for (final local in _installed.where((s) => s.directory))
                        OxButton(
                          label: '读取本机旧版记忆',
                          onPressed: _busy
                              ? null
                              : () => _read(
                                  () => OxJavaMemoryFiles.readInstalled(local),
                                ),
                        ),
                      if (_installed.any((s) => !s.directory))
                        PopupMenuButton<OxJavaLocalMemory>(
                          enabled: !_busy,
                          onSelected: (local) => _read(
                            () => OxJavaMemoryFiles.readInstalled(local),
                          ),
                          itemBuilder: (_) => [
                            for (final local in _installed.where(
                              (s) => !s.directory,
                            ))
                              PopupMenuItem(
                                value: local,
                                child: Text(local.name),
                              ),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('选择本机旧备份'),
                          ),
                        ),
                      OxButton(
                        label: '选择备份 ZIP',
                        onPressed: _busy
                            ? null
                            : () => _read(() => widget.pick(false)),
                      ),
                      OxButton(
                        label: '选择记忆目录',
                        onPressed: _busy
                            ? null
                            : () => _read(() => widget.pick(true)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_busy) const Text('正在读取旧版记忆…'),
            if (_message != null && (source == null || source.agents.isEmpty))
              Text(_message!, style: theme.typography.body),
            if (source != null && source.agents.isNotEmpty) ...[
              Text('选择归属', style: theme.typography.sectionTitle),
              for (final owner in source.agents)
                OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('旧版 Agent · $owner', style: theme.typography.label),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: p.activeAgentById(_targets[owner] ?? '') == null
                            ? ''
                            : _targets[owner],
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('不导入此目录'),
                          ),
                          for (final agent in p.agents)
                            DropdownMenuItem(
                              value: agent.id,
                              child: Text('${agent.name} · ${agent.id}'),
                            ),
                        ],
                        onChanged: (id) {
                          if (id == null || id.isEmpty) {
                            _targets.remove(owner);
                          } else {
                            _targets[owner] = id;
                          }
                          _refresh();
                        },
                      ),
                    ],
                  ),
                ),
              if (source.excluded > 0)
                Text('跳过 ${source.excluded} 条已归档、被替代或非 L2/L3 的记录。'),
              if (source.staleMirrors > 0)
                Text(
                  'core.md 中有 ${source.staleMirrors} 条镜像与 memory.md 不符，沿用 memory.md。',
                ),
              if (source.sections.isNotEmpty)
                ExpansionTile(
                  title: const Text('查看原常驻设置'),
                  subtitle: const Text('这些独立章节保留在原文件中。'),
                  children: [
                    for (final part in source.sections)
                      ListTile(
                        title: Text('${part.agent} · ${part.name}'),
                        subtitle: SelectableText(part.text),
                      ),
                  ],
                ),
              if (plan != null) ...[
                if (plan.entries.any(
                  (entry) =>
                      entry.local.isNotEmpty &&
                      entry.action != OxJavaMemoryAction.duplicate,
                ))
                  SwitchListTile(
                    title: const Text('冲突时保留两份'),
                    subtitle: const Text('开启后为传入版本建立副本，本地正文和历史继续保留。'),
                    value: _copies,
                    onChanged: (value) {
                      _copies = value;
                      _refresh();
                    },
                  ),
                Text(
                  '导入预览 · ${plan.entries.where((e) => e.writes).length} 条待写入',
                  style: theme.typography.sectionTitle,
                ),
                for (final row in plan.entries.take(_shown))
                  ExpansionTile(
                    title: Text(
                      row.record.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        switch (row.action) {
                          OxJavaMemoryAction.add => '新增',
                          OxJavaMemoryAction.copy => '保留副本',
                          OxJavaMemoryAction.duplicate => '已导入',
                          OxJavaMemoryAction.keepLocal => '冲突 · 保留本地',
                        },
                        row.record.layer.key,
                        row.record.agentId,
                      ].join(' · '),
                    ),
                    children: [
                      ListTile(
                        title: Text('原标识 · ${row.record.javaSource!.publicId}'),
                        subtitle: SelectableText(row.record.content),
                      ),
                      ListTile(
                        title: Text(
                          '来源通道 · ${row.record.javaSource!.channel.isEmpty ? '未知' : row.record.javaSource!.channel}',
                        ),
                        subtitle: Text(
                          [
                            row.record.sourceTurnId.isEmpty
                                ? '原始轮次未知'
                                : '原始轮次 · ${row.record.sourceTurnId}',
                            '历史版本 ${row.record.history.length} 条',
                            if (row.record.javaSource!.sourceDeleted) '原始对话已删除',
                          ].join(' · '),
                        ),
                      ),
                      for (final local in row.local)
                        ListTile(
                          title: const Text('本地正文'),
                          subtitle: SelectableText(local.content),
                        ),
                    ],
                  ),
                if (plan.entries.length > _shown)
                  TextButton(
                    onPressed: () => setState(() => _shown += 20),
                    child: const Text('显示更多记忆'),
                  ),
                OxButton(
                  label: '按预览导入',
                  expanded: true,
                  tone: OxButtonTone.primary,
                  onPressed: !_busy && plan.entries.any((e) => e.writes)
                      ? _apply
                      : null,
                ),
              ] else
                OxButton(label: '重新预览', onPressed: _refresh),
              if (_message != null)
                Semantics(
                  liveRegion: true,
                  child: Text(_message!, style: theme.typography.body),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
