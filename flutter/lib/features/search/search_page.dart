import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/settings/searchable_settings.dart';

enum SearchScope { all, agent, session, memory, file, tool, settings }

typedef _SearchHitKey = (SearchScope, String, Object);

class SearchResultHit {
  const SearchResultHit({
    required this.id,
    required this.scope,
    required this.title,
    required this.locationPath,
    required this.snippet,
    required this.score,
    this.sessionId = '',
    this.messageId = '',
    this.agentId = '',
    this.memory,
    this.memoryQuery = '',
    this.setting,
    this.workspace,
    this.tool,
  });

  final String id;
  final SearchScope scope;
  final String title;
  final String locationPath;
  final String snippet;
  final double score;
  final String sessionId;
  final String messageId;
  final String agentId;
  final OxMemoryRecord? memory;
  final String memoryQuery;
  final OxSearchSetting? setting;
  final OxWorkspaceSearchHit? workspace;
  final OxToolSpec? tool;
}

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    this.onNavigateHit,
    this.onExit,
    this.history,
    this.providers,
    this.runtime,
  });

  final void Function(SearchResultHit hit)? onNavigateHit;
  final VoidCallback? onExit;
  final PageStorageBucket? history;
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _queryFocus = FocusNode(debugLabel: '全局搜索输入框');
  SearchScope _scope = SearchScope.all;
  String _query = '';
  final _workspace = OxWorkspaceSearch();
  List<SearchResultHit> _visibleHits = const [];
  _SearchHitKey? _selection;
  int _selectedIndex = -1;
  BuildContext? _selectedRow;
  bool _resultsChanged = true;
  bool _revealSelection = false;

  bool get _desktop => !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.windows => true,
        _ => false,
      };

  _SearchHitKey _hitKey(SearchResultHit hit) => (
    hit.scope,
    hit.id,
    hit.tool?.registration ?? hit.memory?.agentId ?? hit.sessionId,
  );

  @override
  void initState() {
    super.initState();
    final saved = widget.history?.readState(
      context,
      identifier: widget.providers?.currentAgentId ?? '',
    );
    if (saved is ({String query, SearchScope scope})) {
      _query = saved.query;
      _queryController.text = saved.query;
      _scope = saved.scope;
    }
    _syncWorkspace();
    _workspace.addListener(_onChanged);
    widget.providers?.addListener(_onProvidersChanged);
    widget.runtime?.addListener(_onChanged);
  }

  void _syncWorkspace() => _workspace.update(
    _scope == SearchScope.all || _scope == SearchScope.file
        ? widget.providers?.workspaceStore
        : null,
    _query,
    ownerId: widget.providers?.currentAgentId ?? '',
    documentIndex: widget.providers?.workspaceDocumentIndex,
  );

  @override
  void didUpdateWidget(SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resultsChanged = true;
    if (!identical(oldWidget.providers, widget.providers)) {
      oldWidget.providers?.removeListener(_onProvidersChanged);
      widget.providers?.addListener(_onProvidersChanged);
      _syncWorkspace();
    }
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime?.removeListener(_onChanged);
      widget.runtime?.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    widget.runtime?.removeListener(_onChanged);
    _workspace.dispose();
    _queryFocus.dispose();
    _queryController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() => _resultsChanged = true);
  }

  void _onProvidersChanged() {
    _syncWorkspace();
    _onChanged();
  }

  void _editQuery(String value) {
    setState(() {
      if (value.trim() != _query.trim()) _selection = null;
      _query = value;
      _resultsChanged = true;
      _revealSelection = true;
    });
    _syncWorkspace();
  }

  void _chooseScope(SearchScope scope) {
    setState(() {
      _scope = scope;
      _resultsChanged = true;
      _revealSelection = true;
    });
    _syncWorkspace();
    if (_desktop) _queryFocus.requestFocus();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final editing = _queryController.value;
    if (_queryFocus.hasFocus &&
        editing.isComposingRangeValid &&
        !editing.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && widget.onExit != null) {
      if (event is KeyDownEvent) widget.onExit!();
      return KeyEventResult.handled;
    }
    if (!_queryFocus.hasPrimaryFocus) return KeyEventResult.ignored;
    final hasSelection = !_resultsChanged && _selectedIndex >= 0;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (hasSelection && event is KeyDownEvent) {
        _openHit(_visibleHits[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (hasSelection &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      final step = key == LogicalKeyboardKey.arrowUp ? -1 : 1;
      _selectAt((_selectedIndex + step).clamp(0, _visibleHits.length - 1));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _selectAt(int index) {
    setState(() {
      _selectedIndex = index;
      _selection = _hitKey(_visibleHits[index]);
      _revealSelection = true;
    });
  }

  void _syncSelection(List<SearchResultHit> hits, OxMotionConfig motion) {
    _visibleHits = hits;
    _resultsChanged = false;
    _selectedRow = null;
    final oldIndex = _selectedIndex;
    final oldSelection = _selection;
    if (_desktop && hits.isNotEmpty) {
      final index = hits.indexWhere((hit) => _hitKey(hit) == _selection);
      _selectedIndex = index < 0 ? 0 : index;
      _selection = _hitKey(hits[_selectedIndex]);
      if (_revealSelection ||
          oldIndex != _selectedIndex ||
          oldSelection != _selection) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showSelection(motion);
        });
      }
    } else {
      _selectedIndex = -1;
      _selection = null;
    }
    _revealSelection = false;
  }

  void _showSelection(OxMotionConfig motion) {
    final row = _selectedRow;
    if (row == null || !row.mounted || _resultsChanged) return;
    final render = row.findRenderObject();
    if (render == null || !render.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(render);
    final position = Scrollable.maybeOf(row)?.position;
    if (viewport == null || position == null || !position.hasContentDimensions) {
      return;
    }
    final top = viewport.getOffsetToReveal(render, 0).offset;
    final bottom = viewport.getOffsetToReveal(render, 1).offset;
    final pixels = position.pixels;
    final target =
        (pixels > top
                ? top
                : pixels < bottom
                ? bottom
                : pixels)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if (target == pixels) return;
    final duration = motion.scale(OxMotionSpec.microDuration);
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      unawaited(
        position.animateTo(
          target,
          duration: duration,
          curve: OxMotionSpec.standardCurve,
        ),
      );
    }
  }

  void _openHit(SearchResultHit hit) {
    final file = hit.workspace?.file;
    if (file != null) {
      final providers = widget.providers;
      if ((file.ownerId.isNotEmpty &&
              file.ownerId != providers?.currentAgentId) ||
          !identical(
            providers?.workspaceStore.byPath(file.path, ownerId: file.ownerId),
            file,
          )) {
        return;
      }
    }
    widget.history?.writeState(context, (
      query: _query,
      scope: _scope,
    ), identifier: widget.providers?.currentAgentId ?? '');
    widget.onNavigateHit?.call(hit);
  }

  String _scopeLabel(SearchScope s) {
    return switch (s) {
      SearchScope.all => '全部',
      SearchScope.agent => '智能体',
      SearchScope.session => '会话',
      SearchScope.memory => '记忆',
      SearchScope.file => '便签与文件',
      SearchScope.tool => '工具',
      SearchScope.settings => '设置',
    };
  }

  IconData _scopeIcon(SearchScope s) {
    return switch (s) {
      SearchScope.all => Icons.search_rounded,
      SearchScope.agent => Icons.auto_awesome_outlined,
      SearchScope.session => Icons.chat_bubble_outline_rounded,
      SearchScope.memory => Icons.psychology_alt_outlined,
      SearchScope.file => Icons.widgets_outlined,
      SearchScope.tool => Icons.build_outlined,
      SearchScope.settings => Icons.settings_outlined,
    };
  }

  List<SearchResultHit> get _results {
    final q = _query.trim();
    if (q.isEmpty) return const <SearchResultHit>[];

    final pattern = OxSearchText.literal(q);
    final hits = <SearchResultHit>[];
    final providers = widget.providers;
    final runtime = widget.runtime;

    if (providers != null) {
      if (_scope == SearchScope.all ||
          _scope == SearchScope.session ||
          _scope == SearchScope.memory ||
          _scope == SearchScope.tool) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final service = OxSearchService(
          sessions: () =>
              runtime?.sessions.map((s) => (id: s.id, title: s.title)).toList() ??
              const [],
          messagesOf: (sessionId) =>
              runtime?.messagesOf(sessionId)
                  .map((m) => (id: m.id, isUser: m.isUser, text: m.visibleTextAt(now)))
                  .toList() ??
              const [],
          memoryStore: providers.memoryStore,
          toolRegistry: providers.toolRegistry,
          agentId: () => providers.currentAgentId,
        );
        final scopeArg = switch (_scope) {
          SearchScope.tool => OxSearchScope.tool,
          SearchScope.session => OxSearchScope.session,
          SearchScope.memory => OxSearchScope.memory,
          _ => OxSearchScope.all,
        };
        for (final hit in service.search(_query, scopeArg)) {
          final mapped = switch (hit.scope) {
            OxSearchScope.session => SearchScope.session,
            OxSearchScope.memory => SearchScope.memory,
            OxSearchScope.tool => SearchScope.tool,
            OxSearchScope.all => SearchScope.all,
          };
          hits.add(
            SearchResultHit(
              id: hit.id,
              scope: mapped,
              title: hit.title,
              locationPath: hit.locationPath,
              snippet: hit.snippet,
              score: hit.score,
              sessionId: hit.sessionId,
              messageId: hit.messageId,
              memory: hit.memory,
              memoryQuery: hit.memory == null ? '' : q,
              tool: hit.tool,
            ),
          );
        }
      }

      if (_scope == SearchScope.all || _scope == SearchScope.agent) {
        for (final ag in providers.agents) {
          final match = pattern.firstMatch(ag.systemPrompt);
          if (pattern.hasMatch(ag.name) || match != null) {
            hits.add(
              SearchResultHit(
                id: 'ag_${ag.id}',
                scope: SearchScope.agent,
                title: ag.name,
                locationPath: '智能体 · ${ag.model.isEmpty ? "跟随默认" : ag.model}',
                snippet: ag.systemPrompt.isEmpty
                    ? '无系统提示词'
                    : OxSearchText.snippet(ag.systemPrompt, match),
                score: 0.9,
                agentId: ag.id,
              ),
            );
          }
        }
      }

      if (_scope == SearchScope.all || _scope == SearchScope.file) {
        for (final file in _workspace.hits) {
          hits.add(
            SearchResultHit(
              id: 'workspace_${file.file.ownerId.length}:${file.file.ownerId}:${file.file.path.length}:${file.file.path}:${file.documentSection ?? -1}',
              scope: SearchScope.file,
              title: file.title,
              locationPath: file.file.ownerId.isEmpty
                  ? file.location
                  : '${providers.workspaceAgent(file.file.ownerId)?.name ?? '专属工作区'} · ${file.location}',
              snippet: file.snippet,
              score: 0.85,
              workspace: file,
            ),
          );
        }
        for (final app in providers.homeAppsStore.apps) {
          final match = pattern.firstMatch(app.content);
          if (pattern.hasMatch(app.title) || match != null) {
            hits.add(
              SearchResultHit(
                id: 'desk_${app.id}',
                scope: SearchScope.file,
                title: app.title,
                locationPath: '应用桌面 · ${app.type.label}',
                snippet: OxSearchText.snippet(app.content, match),
                score: 0.85,
              ),
            );
          }
        }
      }
    }

    if (providers != null && (_scope == SearchScope.all || _scope == SearchScope.settings)) {
      final term = q.toLowerCase();
      for (final setting in OxSearchSetting.values) {
        final score = setting.score(term);
        if (score == 0) continue;
        hits.add(SearchResultHit(
          id: 'setting_${setting.name}',
          scope: SearchScope.settings,
          title: setting.title,
          locationPath: '设置 · ${setting.group}',
          snippet: '',
          score: score,
          setting: setting,
        ));
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits;
  }

  String? _agentRestriction(OxToolSpec tool) {
    final app = widget.providers!;
    final agent = app.currentAgent;
    if (!agent.allowsAppToolCalls) return '当前 Agent 已关闭本机工具调用';
    if (tool.disabledFor(agent.disabledTools)) return '当前 Agent 已停用此工具';
    if (tool.source == OxToolSource.mcp && !app.mcpChatTools.available(tool, agent.id)) {
      return '当前 Agent 暂不可调用此 MCP 工具';
    }
    return null;
  }

  Widget _buildHitLeading(OxThemeTokens t, SearchResultHit hit) {
    final c = t.colors;
    final pv = widget.providers;
    if (hit.scope == SearchScope.agent &&
        hit.agentId.isNotEmpty &&
        pv != null) {
      final ag = pv.resolveAgent(hit.agentId);
      return OxAvatar(
        name: ag.name,
        avatarSpec: ag.avatar,
        size: 34,
        isAssistant: true,
      );
    }
    final iconColor = switch (hit.scope) {
      SearchScope.session => c.accentInk,
      SearchScope.memory => c.statusInfo,
      SearchScope.file => c.statusSuccess,
      _ => c.contentSecondary,
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: iconColor.withValues(
          alpha: t.brightness == Brightness.dark ? 0.16 : 0.10,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: iconColor.withValues(alpha: 0.24),
          width: 0.8,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(_scopeIcon(hit.scope), size: 17, color: iconColor),
    );
  }

  Widget _buildHitRow(
    OxThemeTokens t,
    OxMotionConfig motion,
    SearchResultHit hit,
  ) {
    final c = t.colors;
    final sp = t.spacing;
    final key = _hitKey(hit);
    final selected = key == _selection;
    final row = InkWell(
      onTap: () => _openHit(hit),
      onFocusChange: _desktop
          ? (focused) {
              if (!focused || _resultsChanged) return;
              final index = _visibleHits.indexWhere(
                (candidate) => _hitKey(candidate) == key,
              );
              if (index >= 0 && index != _selectedIndex) _selectAt(index);
            }
          : null,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: sp.cardPadding, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHitLeading(t, hit),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: OxSearchHighlight(
                          hit.title,
                          query: _query,
                          baseStyle: t.typography.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                          maxLines: 1,
                        ),
                      ),
                      const SizedBox(width: 8),
                      OxBadge(
                        label: _scopeLabel(hit.scope),
                        tone: OxBadgeTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hit.locationPath,
                    maxLines: hit.tool == null ? 1 : null,
                    overflow: hit.tool == null
                        ? TextOverflow.ellipsis
                        : TextOverflow.visible,
                    style: t.typography.label.copyWith(color: c.inkMuted),
                  ),
                  if (hit.tool case final tool?) ...[
                    Text(
                      tool.permissionLabel,
                      style: t.typography.label.copyWith(color: c.inkMuted),
                    ),
                    if (_agentRestriction(tool) case final restriction?)
                      Text(
                        restriction,
                        style: t.typography.label.copyWith(color: c.inkMuted),
                      ),
                  ],
                  if (hit.snippet.trim().isNotEmpty &&
                      hit.snippet.trim() != hit.title.trim()) ...[
                    const SizedBox(height: 4),
                    OxSearchHighlight(
                      hit.snippet.trim(),
                      query: _query,
                      baseStyle: t.typography.bodyMuted,
                      maxLines: 2,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!_desktop) return row;
    return Semantics(
      key: ValueKey(key),
      container: true,
      selected: selected,
      liveRegion: selected,
      child: Builder(
        builder: (rowContext) {
          if (selected) _selectedRow = rowContext;
          return AnimatedContainer(
            duration: motion.scale(OxMotionSpec.microDuration),
            curve: OxMotionSpec.standardCurve,
            decoration: BoxDecoration(
              color: selected ? c.surfaceTinted : Colors.transparent,
              border: BorderDirectional(
                start: BorderSide(
                  color: selected ? c.brandPrimary : Colors.transparent,
                  width: t.components.borderFocus,
                ),
              ),
            ),
            child: Material(type: MaterialType.transparency, child: row),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final hits = _revealSelection && !_resultsChanged ? _visibleHits : _results;
    _syncSelection(hits, motion);
    final hasQuery = _query.trim().isNotEmpty;

    final content = <Widget>[
      OxTextField(
        controller: _queryController,
        focusNode: _queryFocus,
        autofocus: _desktop,
        hint: '搜索本机内容与设置',
        prefixIcon: Icons.search_rounded,
        showClearButton: true,
        onChanged: _editQuery,
      ),
      SizedBox(height: sp.sm),
      OxChoiceChipGroup<SearchScope>(
        scrollable: false,
        compact: true,
        items: SearchScope.values
            .map(
              (s) =>
                  OxSegmentItem<SearchScope>(value: s, label: _scopeLabel(s)),
            )
            .toList(),
        selectedValue: _scope,
        onChanged: _chooseScope,
      ),
      SizedBox(height: sp.md),
      if (hits.isEmpty) ...[
        OxCard(
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    hasQuery
                        ? Icons.search_off_rounded
                        : Icons.manage_search_rounded,
                    size: 28,
                    color: c.inkMuted,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _workspace.error ??
                        (_workspace.pending
                            ? '正在查询工作区文件…'
                            : hasQuery
                            ? '未找到“$_query”的相关记录'
                            : '输入关键词检索本机内容'),
                    textAlign: TextAlign.center,
                    style: t.typography.bodyMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ] else ...[
        OxSectionHeader(
          title: '匹配结果',
          trailing: Text(
            '共 ${hits.length} 条',
            style: t.typography.label.copyWith(color: c.inkMuted),
          ),
        ),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < hits.length; i++) ...[
                _buildHitRow(t, motion, hits[i]),
                if (i < hits.length - 1)
                  Divider(
                    height: 1,
                    indent: sp.cardPadding + 46,
                    color: c.borderSubtle,
                  ),
              ],
            ],
          ),
        ),
      ],
    ];
    final page = OxPageScaffold(
      title: '全局搜索',
      children: _desktop
          ? [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: content,
              ),
            ]
          : content,
    );
    return _desktop
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleKey,
            child: page,
          )
        : page;
  }
}
