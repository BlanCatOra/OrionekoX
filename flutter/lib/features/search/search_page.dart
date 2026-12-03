import 'dart:async';
import 'dart:typed_data' show Float32List;

import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_v4_drawer.dart' show OxV4NavDestination;
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_index.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart' show OxHomeAppType;
import 'package:orionekox/core/services/settings/ox_data_usage.dart'
    show formatBytes;
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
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
    this.query = '',
    this.setting,
    this.settingValue,
    this.workspace,
    this.deskNoteId,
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
  final String query;
  final OxSearchSetting? setting;
  final String? settingValue;
  final OxWorkspaceSearchHit? workspace;
  final String? deskNoteId;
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
    this.origin,
    this.transition,
    this.focusOnOpen = false,
    this.autofocusBlocked,
    this.inputResume,
  });

  final void Function(SearchResultHit hit)? onNavigateHit;
  final VoidCallback? onExit;
  final PageStorageBucket? history;
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final OxSearchOrigin? origin;
  final Animation<double>? transition;
  final bool focusOnOpen;
  final ValueListenable<bool>? autofocusBlocked;
  final Object? inputResume;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _queryFocus = FocusNode(debugLabel: '全局搜索输入框');
  final FocusNode _resultsFocus = FocusNode(debugLabel: '搜索结果');
  final ScrollController _scrollController = ScrollController();
  late final bool _focusOnOpen;
  SearchScope _scope = SearchScope.all;
  String _query = '';
  final _workspace = OxWorkspaceSearch();
  Float32List? _reference;
  String? _referenceName, _pictureError;
  bool _loadingReference = false;
  List<SearchResultHit> _visibleHits = const [];
  _SearchHitKey? _selection;
  int _selectedIndex = -1;
  BuildContext? _selectedRow;
  bool _resultsChanged = true;
  bool _revealSelection = false;
  bool _selectPageStart = false;
  _SearchHitKey? _documentReturnSelection;

  bool get _desktop => !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.windows => true,
        _ => false,
      };

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _keyboardSelection => _desktop || _android;

  bool get _composing {
    final editing = _queryController.value;
    return editing.isComposingRangeValid && !editing.composing.isCollapsed;
  }

  _SearchHitKey _hitKey(SearchResultHit hit) => (
    hit.scope,
    hit.id,
    hit.tool?.registration ?? hit.memory?.agentId ?? hit.sessionId,
  );

  @override
  void initState() {
    super.initState();
    final history = widget.history;
    _focusOnOpen = widget.focusOnOpen &&
        history?.readState(context, identifier: #searchFocusedOnOpen) != true;
    if (_focusOnOpen) {
      history?.writeState(context, true, identifier: #searchFocusedOnOpen);
    }
    final owner = widget.providers?.currentAgentId ?? '';
    final saved = history?.readState(
      context,
      identifier: owner,
    );
    var documentPage = 0;
    if (saved is ({String query, SearchScope scope})) {
      _query = saved.query;
      _queryController.text = saved.query;
      _scope = saved.scope;
      final page = history?.readState(context, identifier: (#workspaceDocumentPage, owner));
      if (page is int) documentPage = page;
    }
    if (_android) {
      final selection = history?.readState(
        context,
        identifier: (#searchResultSelection, owner),
      );
      if (selection is _SearchHitKey) _selection = selection;
    }
    _syncWorkspace(initialDocumentPage: documentPage);
    _workspace.addListener(_onChanged);
    widget.providers?.addListener(_onProvidersChanged);
    widget.runtime?.addListener(_onChanged);
  }

  void _syncWorkspace({int initialDocumentPage = 0}) => _workspace.update(
    _scope == SearchScope.all || _scope == SearchScope.file
        ? widget.providers?.workspaceStore
        : null,
    _query,
    ownerId: widget.providers?.currentAgentId ?? '',
    documentIndex: widget.providers?.workspaceDocumentIndex,
    vision: widget.providers?.workspaceVisionIndex,
    frames: widget.providers?.workspaceVideoFrames,
    referenceImage: _reference,
    initialDocumentPage: initialDocumentPage,
  );

  @override
  void didUpdateWidget(SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resultsChanged = true;
    if (!identical(oldWidget.providers, widget.providers)) {
      oldWidget.providers?.removeListener(_onProvidersChanged);
      widget.providers?.addListener(_onProvidersChanged);
      _reference = null;
      _referenceName = null;
      _syncWorkspace();
    }
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime?.removeListener(_onChanged);
      widget.runtime?.addListener(_onChanged);
    }
    final resume = widget.inputResume;
    if (resume != null && !identical(oldWidget.inputResume, resume)) {
      final document = _documentReturnSelection;
      _documentReturnSelection = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(widget.inputResume, resume) ||
            ModalRoute.isCurrentOf(context) != true ||
            widget.autofocusBlocked?.value == true ||
            _reference != null) {
          return;
        }
        final index = document == null
            ? -1
            : _visibleHits.indexWhere((hit) => _hitKey(hit) == document);
        if (index >= 0) {
          // 固定工具栏的输入框重新获焦时会滚到页首。
          setState(() {
            _selectedIndex = index;
            _selection = document;
          });
          _resultsFocus.requestFocus();
        } else if (_queryFocus.canRequestFocus) {
          _queryFocus.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    widget.runtime?.removeListener(_onChanged);
    _workspace.dispose();
    _queryFocus.dispose();
    _resultsFocus.dispose();
    _scrollController.dispose();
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
      _pictureError = null;
      _resultsChanged = true;
      _revealSelection = true;
    });
    _syncWorkspace();
  }

  void _chooseScope(SearchScope scope) {
    setState(() {
      _scope = scope;
      if (scope != SearchScope.file) {
        _reference = null;
        _referenceName = null;
        _pictureError = null;
      }
      _resultsChanged = true;
      _revealSelection = true;
    });
    _syncWorkspace();
    if (_desktop) _queryFocus.requestFocus();
  }

  void _clearReference() {
    setState(() {
      _reference = null;
      _referenceName = null;
      _pictureError = null;
      _resultsChanged = true;
    });
    _syncWorkspace();
    if (_desktop) _queryFocus.requestFocus();
  }

  Future<void> _showPictureSearch(OxWorkspaceVisionIndex index) async {
    _queryFocus.unfocus();
    unawaited(index.check());
    final pick = await OxSheet.show<bool>(
      context,
      title: '图片检索',
      child: _ImageSearchOptions(index: index),
    );
    if (!mounted || !identical(widget.providers?.workspaceVisionIndex, index)) {
      return;
    }
    if (!index.ready && _reference != null) _clearReference();
    if (pick != true || !index.ready) return;
    final providers = widget.providers;
    final agent = providers?.currentAgentId;
    OxPickedWorkspaceFile? file;
    setState(() {
      _loadingReference = true;
      _pictureError = null;
    });
    try {
      file = await OxWorkspaceDocuments.pick(imageOnly: true);
      if (file == null) return;
      final path = file.path;
      if (path == null ||
          OxWorkspaceFileKind.fromPath(file.name) !=
              OxWorkspaceFileKind.image) {
        throw const FormatException('请选择 JPG、PNG、WebP 或 GIF 图片。');
      }
      final vector = await index.encodeReference(path);
      if (!mounted ||
          !identical(widget.providers, providers) ||
          providers?.currentAgentId != agent ||
          !index.ready) {
        return;
      }
      setState(() {
        _reference = vector;
        _referenceName = file!.name;
        _scope = SearchScope.file;
        _selection = null;
        _resultsChanged = _revealSelection = true;
      });
      _syncWorkspace();
    } on FormatException catch (error) {
      if (mounted) setState(() => _pictureError = error.message);
    } on Exception {
      if (mounted) setState(() => _pictureError = '未能打开参考图片，请重新选择。');
    } finally {
      await file?.release();
      if (mounted) setState(() => _loadingReference = false);
    }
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
    final key = event.logicalKey;
    final enter = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    final vertical = key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown;
    if (_queryFocus.hasFocus && _composing) {
      return _android && (enter || vertical)
          ? KeyEventResult.skipRemainingHandlers
          : KeyEventResult.ignored;
    }
    if (_desktop && key == LogicalKeyboardKey.escape && widget.onExit != null) {
      if (event is KeyDownEvent) widget.onExit!();
      return KeyEventResult.handled;
    }
    final inQuery = _queryFocus.hasPrimaryFocus;
    if (!inQuery && !_resultsFocus.hasPrimaryFocus) return KeyEventResult.ignored;
    final hasSelection = !_resultsChanged && _selectedIndex >= 0;
    if (enter) {
      if (event is KeyDownEvent) {
        if (hasSelection) {
          _openHit(_visibleHits[_selectedIndex]);
        } else if (_android && inQuery) {
          _finishQuery();
        }
      }
      return KeyEventResult.handled;
    }
    if (vertical && !_resultsChanged && _visibleHits.isNotEmpty) {
      final up = key == LogicalKeyboardKey.arrowUp;
      final last = _visibleHits.length - 1;
      final next = hasSelection
          ? (_selectedIndex + (up ? -1 : 1)).clamp(0, last)
          : (up ? last : 0);
      if (next != _selectedIndex) _selectAt(next);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _finishQuery() {
    if (_composing) return;

    void focusResults() {
      if (!_queryFocus.hasPrimaryFocus || _composing) return;
      if (_visibleHits.isEmpty) {
        _queryFocus.unfocus();
        return;
      }
      _selectAt(_selectedIndex < 0 ? 0 : _selectedIndex);
      _resultsFocus.requestFocus();
    }

    if (!_resultsChanged) {
      focusResults();
      return;
    }

    final submission = (_query, _scope, widget.providers?.currentAgentId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _resultsChanged) return;
      if (submission == (_query, _scope, widget.providers?.currentAgentId)) {
        focusResults();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
    final atPageStart = _selectPageStart;
    _selectPageStart = false;
    if (_keyboardSelection && hits.isNotEmpty) {
      final index = atPageStart
          ? 0
          : hits.indexWhere((hit) => _hitKey(hit) == _selection);
      _selectedIndex = index < 0 && _desktop ? 0 : index;
      _selection = _selectedIndex < 0 ? null : _hitKey(hits[_selectedIndex]);
      if (!atPageStart &&
          _selectedIndex >= 0 &&
          (_revealSelection ||
              oldIndex != _selectedIndex ||
              oldSelection != _selection)) {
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

  Future<void> _moveDocumentPage(int direction) async {
    if (!await _workspace.moveDocumentPage(direction) ||
        !mounted ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    _selectPageStart = true;
    _queryFocus.unfocus();
    if (_keyboardSelection) _resultsFocus.requestFocus();
    // 新结果绘制前归位，避免用旧页的滚动位置显示新页。
    if (_scrollController.hasClients) {
      final position = _scrollController.position;
      position.jumpTo(position.minScrollExtent);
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
    final owner = widget.providers?.currentAgentId ?? '';
    widget.history?.writeState(context, (
      query: _query,
      scope: _scope,
    ), identifier: owner);
    widget.history?.writeState(
      context,
      _workspace.documentPage,
      identifier: (#workspaceDocumentPage, owner),
    );
    if (_android) {
      widget.history?.writeState(
        context,
        _selection == _hitKey(hit) ? _selection : null,
        identifier: (#searchResultSelection, owner),
      );
    }
    _documentReturnSelection =
        _desktop &&
            hit.workspace?.documentSection != null &&
            (_workspace.documentPage > 0 || _workspace.hasNextDocumentPage)
        ? _hitKey(hit)
        : null;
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
    final image = _reference != null;
    if (q.isEmpty && !image) return const <SearchResultHit>[];

    final pattern = OxSearchText.literal(q);
    final hits = <SearchResultHit>[];
    final providers = widget.providers;
    final runtime = widget.runtime;

    if (providers != null) {
      if (!image &&
          (_scope == SearchScope.all ||
              _scope == SearchScope.session ||
              _scope == SearchScope.memory ||
              _scope == SearchScope.tool)) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final sessions = runtime?.sessions ?? const <OxChatSessionMeta>[];
        final owners = {for (final session in sessions) session.id: session.agentId};
        final service = OxSearchService(
          sessions: () =>
              sessions.map((s) => (id: s.id, title: s.title)).toList(),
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
              agentId: owners[hit.sessionId] ?? '',
              memory: hit.memory,
              query: q,
              tool: hit.tool,
            ),
          );
        }
      }

      if (!image &&
          (_scope == SearchScope.all || _scope == SearchScope.agent)) {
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
          final anchor = file.videoFrame
              ? 'frame-${file.audioStartMs}' : file.documentSection ?? -1;
          hits.add(
            SearchResultHit(
              id: 'workspace_${file.file.ownerId.length}:${file.file.ownerId}:${file.file.path.length}:${file.file.path}:$anchor',
              scope: SearchScope.file,
              title: file.title,
              locationPath: file.file.ownerId.isEmpty
                  ? file.location
                  : '${providers.workspaceAgent(file.file.ownerId)?.name ?? '专属工作区'} · ${file.location}',
              snippet: file.snippet,
              score: file.imageSimilarity == null
                  ? (file.title.toLowerCase() == q.toLowerCase() ? 1.0 : 0.85)
                  : 0.55 + 0.23 * file.imageSimilarity!.clamp(0.0, 1.0),
              workspace: file,
            ),
          );
        }
        for (final app in providers.homeAppsStore.apps) {
          if (image) break;
          final match = pattern.firstMatch(app.content);
          if (pattern.hasMatch(app.title) || match != null) {
            hits.add(
              SearchResultHit(
                id: 'desk_${app.id}',
                deskNoteId: app.type == OxHomeAppType.note ? app.id : null,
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

    if (!image &&
        providers != null &&
        (_scope == SearchScope.all || _scope == SearchScope.settings)) {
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
          settingValue: setting == OxSearchSetting.startup
              ? OxV4NavDestination.labelForStartupKey(
                  providers.defaultStartupRoot,
                )
              : null,
        ));
      }
    }

    final ranked = hits.indexed.toList();
    ranked.sort((a, b) {
      final score = b.$2.score.compareTo(a.$2.score);
      return score == 0 ? a.$1.compareTo(b.$1) : score;
    });
    return [for (final (_, hit) in ranked) hit];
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
    final image = hit.workspace?.file;
    final leading = Container(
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
      child: Icon(
        image?.displayKind == OxWorkspaceFileKind.image
            ? Icons.image_outlined
            : _scopeIcon(hit.scope),
        size: 17,
        color: iconColor,
      ),
    );
    if (pv == null ||
        image?.displayKind != OxWorkspaceFileKind.image ||
        image?.original?.imported != true) {
      return leading;
    }
    return _ImageSearchThumbnail(
      key: ValueKey((image!.ownerId, image.path, image.original!.sha256)),
      providers: pv,
      file: image,
      fallback: leading,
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
    final assistantSection = hit.setting?.isAssistantSection == true;
    final metadataStyle = t.typography.label.copyWith(color: c.inkMuted);
    final group = _scope == SearchScope.settings ? hit.setting?.group : null;
    final location = Text(
      group ?? hit.locationPath,
      semanticsLabel: group == null ? null : hit.locationPath,
      maxLines: assistantSection ? 2 : (hit.tool == null ? 1 : null),
      overflow: hit.tool == null ? TextOverflow.ellipsis : TextOverflow.visible,
      style: metadataStyle,
    );
    final row = InkWell(
      onTap: () => _openHit(hit),
      onFocusChange: _keyboardSelection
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
                          query: _reference == null ? _query : '',
                          baseStyle: t.typography.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.contentPrimary,
                          ),
                          maxLines:
                              hit.settingValue != null || assistantSection ? 2 : 1,
                        ),
                      ),
                      if (_scope == SearchScope.all) ...[
                        const SizedBox(width: 8),
                        OxBadge(
                          label: _scopeLabel(hit.scope),
                          tone: OxBadgeTone.neutral,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  if (hit.settingValue case final value?)
                    Wrap(
                      spacing: sp.sm,
                      runSpacing: sp.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        location,
                        Text(
                          value,
                          semanticsLabel: '当前值 $value',
                          style: metadataStyle.copyWith(
                            color: c.contentPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  else
                    location,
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
                      keepFirstMatchVisible: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!_keyboardSelection) return row;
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
            ),
            foregroundDecoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: selected ? c.accentInk : Colors.transparent,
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

  Widget _buildResultList(
    List<SearchResultHit> hits,
    OxThemeTokens t,
    OxMotionConfig motion,
  ) {
    final list = Column(
      children: [
        for (var i = 0; i < hits.length; i++) ...[
          _buildHitRow(t, motion, hits[i]),
          if (i < hits.length - 1)
            Divider(
              height: 1,
              indent: t.spacing.cardPadding + 46,
              color: t.colors.borderSubtle,
            ),
        ],
      ],
    );
    final results = OxCard(
      padding: EdgeInsets.zero,
      child: _keyboardSelection
          ? Focus(focusNode: _resultsFocus, skipTraversal: true, child: list)
          : list,
    );
    if (!_workspace.hasNextDocumentPage) return results;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        results,
        SizedBox(height: t.spacing.sm),
        if (_workspace.documentPageError case final error?)
          Text(
            error,
            style: t.typography.bodyMuted.copyWith(color: t.colors.danger),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _buildNextDocumentPageButton(),
        ),
      ],
    );
  }

  Widget _buildNextDocumentPageButton() => OxButton(
    label: '查看更多',
    tone: OxButtonTone.secondary,
    size: OxButtonSize.compact,
    onPressed: _workspace.documentPaging ? null : () => _moveDocumentPage(1),
  );

  Widget _buildDocumentPager(OxThemeTokens t, int count) {
    final page = _workspace.documentPage;
    final busy = _workspace.documentPaging;
    final sp = t.spacing;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: sp.sm,
      runSpacing: sp.xs,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            page == 0 ? '已显示 $count 条' : '第 ${page + 1} 页 · $count 条',
            style: t.typography.label.copyWith(color: t.colors.contentSecondary),
          ),
        ),
        Wrap(
          spacing: sp.xs,
          runSpacing: sp.xs,
          children: [
            if (page > 0)
              OxButton(
                label: '上一页',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: busy ? null : () => _moveDocumentPage(-1),
              ),
            if (_workspace.hasNextDocumentPage) _buildNextDocumentPageButton(),
          ],
        ),
      ],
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
    final image = _reference != null;
    final hasQuery = _query.trim().isNotEmpty || image;
    final vision = widget.providers?.workspaceVisionIndex;
    final scopes = OxChoiceChipGroup<SearchScope>(
      key: PageStorageKey((#searchScopes, widget.providers?.currentAgentId)),
      scrollable: true,
      compact: true,
      items: [
        for (final scope in SearchScope.values)
          OxSegmentItem(value: scope, label: _scopeLabel(scope)),
      ],
      selectedValue: _scope,
      onChanged: _chooseScope,
    );

    final content = <Widget>[
      if (image)
        OxCard(
          padding: EdgeInsetsDirectional.only(
            start: sp.cardPadding,
            end: sp.xs,
          ),
          child: Row(
            children: [
              Icon(Icons.image_outlined, size: 20, color: c.accentInk),
              SizedBox(width: sp.sm),
              Expanded(
                child: Text(
                  _referenceName ?? '参考图',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: _clearReference,
                tooltip: '清除参考图',
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
        ),
      SizedBox(height: sp.sm),
      if (widget.history case final history?)
        PageStorage(bucket: history, child: scopes)
      else
        scopes,
      SizedBox(height: sp.md),
      if (_loadingReference)
        const LinearProgressIndicator(semanticsLabel: '正在读取参考图'),
      if (_pictureError case final message?)
        Text(message, style: t.typography.bodyMuted.copyWith(color: c.danger)),
      if (vision != null &&
          hasQuery &&
          (_scope == SearchScope.file || _scope == SearchScope.all))
        ListenableBuilder(
          listenable: vision,
          builder: (context, _) =>
              vision.indexing && vision.total > vision.indexed
              ? Padding(
                  padding: EdgeInsets.only(bottom: sp.sm),
                  child: Text(
                    '图片索引 ${vision.indexed}/${vision.total}',
                    style: t.typography.label.copyWith(color: c.inkMuted),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      if (hits.isEmpty && hasQuery) ...[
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
                    Icons.search_off_rounded,
                    size: 28,
                    color: c.inkMuted,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _workspace.error ??
                        (_workspace.pending
                            ? '正在查询工作区文件…'
                            : image
                            ? '未找到相似图片'
                            : '未找到“$_query”的相关记录'),
                    textAlign: TextAlign.center,
                    style: t.typography.bodyMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ] else if (hits.isNotEmpty) ...[
        if (_workspace.hasNextDocumentPage || _workspace.documentPage > 0)
          _buildDocumentPager(t, hits.length)
        else
          OxSectionHeader(
            title: '匹配结果',
            trailing: Text(
              '共 ${hits.length} 条',
              style: t.typography.label.copyWith(color: c.inkMuted),
            ),
          ),
        if (_workspace.documentPageError case final error?)
          Text(error, style: t.typography.bodyMuted.copyWith(color: c.danger)),
        SizedBox(height: sp.xs),
        _buildResultList(hits, t, motion),
      ],
    ];
    final page = OxPageScaffold(
      title: '全局搜索',
      scrollController: _scrollController,
      contentTransition: widget.origin != null && motion.physicsEnabled
          ? widget.transition
          : null,
      toolbarContent: image
          ? null
          : OxSearchField(
              controller: _queryController,
              focusNode: _queryFocus,
              autofocus: _desktop || _focusOnOpen,
              autofocusBlocked: widget.autofocusBlocked,
              hint: '搜索本机内容与设置',
              onChanged: _editQuery,
              onEditingComplete: _android ? _finishQuery : null,
              origin: widget.origin,
              transition: widget.transition,
            ),
      trailing: vision == null
          ? null
          : IconButton(
              tooltip: '图片检索',
              icon: const Icon(Icons.image_search_rounded),
              onPressed: _loadingReference
                  ? null
                  : () => _showPictureSearch(vision),
            ),
      children: _desktop
          ? [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: content,
              ),
            ]
          : content,
    );
    return _keyboardSelection
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleKey,
            child: page,
          )
        : page;
  }
}

class _ImageSearchOptions extends StatelessWidget {
  const _ImageSearchOptions({required this.index});

  final OxWorkspaceVisionIndex index;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: index,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'SigLIP 2 · ${formatBytes(OxWorkspaceVisionIndex.downloadBytes)}',
            style: t.typography.bodyMuted,
          ),
          if (index.ready) ...[
            SizedBox(height: t.spacing.xs),
            Text(
              '已索引 ${index.indexed}/${index.total} 张图片',
              style: t.typography.label,
            ),
            if (index.skipped > 0)
              Text('${index.skipped} 张图片未索引', style: t.typography.label),
          ],
          if (index.installing) ...[
            SizedBox(height: t.spacing.md),
            LinearProgressIndicator(
              semanticsLabel: '模型下载进度',
              value:
                  (index.receivedBytes / OxWorkspaceVisionIndex.downloadBytes)
                      .clamp(0.0, 1.0),
            ),
            SizedBox(height: t.spacing.xs),
            Text(formatBytes(index.receivedBytes), style: t.typography.label),
          ],
          if (index.error case final message?) ...[
            SizedBox(height: t.spacing.sm),
            Text(
              message,
              style: t.typography.bodyMuted.copyWith(color: t.colors.danger),
            ),
          ],
          SizedBox(height: t.spacing.md),
          if (index.ready) ...[
            OxButton(
              label: '选择参考图',
              icon: Icons.image_outlined,
              onPressed: index.checking
                  ? null
                  : () => Navigator.of(context).pop(true),
            ),
            SizedBox(height: t.spacing.xs),
            OxButton(
              label: '移除模型',
              tone: OxButtonTone.ghost,
              onPressed: index.checking
                  ? null
                  : () => unawaited(index.remove()),
            ),
          ] else if (index.installing)
            OxButton(
              label: '取消下载',
              tone: OxButtonTone.secondary,
              onPressed: index.cancelInstall,
            )
          else
            OxButton(
              label: index.removing
                  ? '正在移除'
                  : index.checking
                  ? '正在校验'
                  : '下载模型',
              icon: index.checking || index.removing
                  ? null
                  : Icons.download_outlined,
              busy: index.checking || index.removing,
              onPressed: index.checking || index.removing
                  ? null
                  : () => unawaited(index.install()),
            ),
        ],
      ),
    );
  }
}

class _ImageSearchThumbnail extends StatefulWidget {
  const _ImageSearchThumbnail({
    super.key,
    required this.providers,
    required this.file,
    required this.fallback,
  });
  final OxAppProviders providers;
  final OxWorkspaceFile file;
  final Widget fallback;

  @override
  State<_ImageSearchThumbnail> createState() => _ImageSearchThumbnailState();
}

class _ImageSearchThumbnailState extends State<_ImageSearchThumbnail> {
  late Future<ImageProvider?> _image = _resolve();

  Future<ImageProvider?> _resolve() async {
    final file = await widget.providers.resolveImportedWorkspaceOriginal(
      widget.file,
    );
    return file == null
        ? null
        : ResizeImage(
            FileImage(file),
            width: 112,
            height: 112,
            policy: ResizeImagePolicy.fit,
          );
  }

  @override
  void didUpdateWidget(_ImageSearchThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.file, widget.file) ||
        oldWidget.providers != widget.providers) {
      _image = _resolve();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ImageProvider?>(
    future: _image,
    builder: (context, snapshot) =>
        switch (snapshot.connectionState == ConnectionState.done
        ? snapshot.data
        : null) {
          final image? => ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image(
              image: image,
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, stack) => widget.fallback,
            ),
          ),
          null => widget.fallback,
        },
  );
}
