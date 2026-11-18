import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

enum SearchScope { all, agent, session, memory, file, setting }

class SearchResultHit {
  const SearchResultHit({
    required this.id,
    required this.scope,
    required this.title,
    required this.locationPath,
    required this.snippet,
    required this.score,
  });

  final String id;
  final SearchScope scope;
  final String title;
  final String locationPath;
  final String snippet;
  final double score;
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.onNavigateHit, this.providers, this.runtime});

  final void Function(SearchResultHit hit)? onNavigateHit;

  /// 全局状态容器；传入后检索真实会话、记忆与工具。
  final OxAppProviders? providers;

  /// 聊天运行时；用于读取真实会话与消息。
  final OxChatRuntimeController? runtime;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  SearchScope _scope = SearchScope.all;
  String _query = '';

  static const List<SearchResultHit> _corpus = <SearchResultHit>[
    SearchResultHit(
      id: 'h1',
      scope: SearchScope.session,
      title: 'material_ui 迁移编译检查',
      locationPath: '会话 A > 第 4 条消息',
      snippet: '已移除 flutter/material.dart，全部改为 package:material_ui/material_ui.dart。',
      score: 0.96,
    ),
    SearchResultHit(
      id: 'h2',
      scope: SearchScope.memory,
      title: 'OxGlassSurface 真实接口参数',
      locationPath: '记忆 > L2 结构化 > m2',
      snippet: 'tier 为 OxGlassBlurTier.{none, staticBlur, live}，非数字。',
      score: 0.91,
    ),
    SearchResultHit(
      id: 'h3',
      scope: SearchScope.file,
      title: 'ox_tokens.dart',
      locationPath: '工作区 > lib/core/design_tokens/ox_tokens.dart:14',
      snippet: 'OxColorTokens / OxTypographyTokens / OxSpacingTokens。',
      score: 0.88,
    ),
    SearchResultHit(
      id: 'h4',
      scope: SearchScope.setting,
      title: '请求超时与重试策略',
      locationPath: '设置 > Provider > 高级选项',
      snippet: '默认超时 30s，失败自动重试 2 次。',
      score: 0.82,
    ),
    SearchResultHit(
      id: 'h5',
      scope: SearchScope.agent,
      title: '文献与综述助手',
      locationPath: 'Agent > researcher > 系统指令',
      snippet: '优先核验一手来源并保留出处链接。',
      score: 0.79,
    ),
  ];

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    _queryController.dispose();
    super.dispose();
  }

  String _scopeLabel(SearchScope s) {
    switch (s) {
      case SearchScope.all:
        return '全部';
      case SearchScope.agent:
        return 'Agent';
      case SearchScope.session:
        return '会话';
      case SearchScope.memory:
        return '记忆';
      case SearchScope.file:
        return '文件';
      case SearchScope.setting:
        return '设置';
    }
  }

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 页面范围映射到检索服务范围；文件与设置暂无真实来源。
  OxSearchScope? get _serviceScope {
    switch (_scope) {
      case SearchScope.all:
        return OxSearchScope.all;
      case SearchScope.session:
        return OxSearchScope.session;
      case SearchScope.memory:
        return OxSearchScope.memory;
      case SearchScope.agent:
        return OxSearchScope.tool;
      case SearchScope.file:
      case SearchScope.setting:
        return null;
    }
  }

  /// 真实检索结果；没有 providers 或 runtime 时为空。
  List<SearchResultHit> get _liveResults {
    final providers = widget.providers;
    final runtime = widget.runtime;
    final scope = _serviceScope;
    if (providers == null || runtime == null || scope == null) {
      return const <SearchResultHit>[];
    }
    final service = OxSearchService(
      sessions: () => runtime.sessions
          .map((s) => (id: s.id, title: s.title))
          .toList(),
      messagesOf: (sessionId) => runtime
          .messagesOf(sessionId)
          .map((m) => (id: m.id, isUser: m.isUser, text: m.text))
          .toList(),
      memoryStore: providers.memoryStore,
      toolRegistry: providers.toolRegistry,
      agentId: () => providers.currentAgentId,
    );
    return service.search(_query, scope).map(_toPageHit).toList();
  }

  /// 服务结果映射到页面结果。
  SearchResultHit _toPageHit(OxSearchHit hit) {
    final scope = switch (hit.scope) {
      OxSearchScope.session => SearchScope.session,
      OxSearchScope.memory => SearchScope.memory,
      OxSearchScope.tool => SearchScope.agent,
      OxSearchScope.all => SearchScope.all,
    };
    return SearchResultHit(
      id: hit.id,
      scope: scope,
      title: hit.title,
      locationPath: hit.locationPath,
      snippet: hit.snippet,
      score: hit.score,
    );
  }

  List<SearchResultHit> get _results {
    if (widget.providers != null && widget.runtime != null) {
      return _liveResults;
    }
    final q = _query.trim().toLowerCase();
    final filtered = _corpus.where((item) {
      if (_scope != SearchScope.all && item.scope != _scope) return false;
      if (q.isEmpty) return true;
      return item.title.toLowerCase().contains(q) ||
          item.snippet.toLowerCase().contains(q) ||
          item.locationPath.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) => b.score.compareTo(a.score));
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final hits = _results;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  OxTextField(
                    controller: _queryController,
                    hint: '搜索消息、记忆、文件或设置项…',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.xs + 2,
                    runSpacing: sp.xs + 2,
                    children: SearchScope.values.map((s) {
                      return OxButton(
                        label: _scopeLabel(s),
                        tone: _scope == s
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() => _scope = s),
                      );
                    }).toList(),
                  ),
                  SizedBox(height: sp.md),
                  if (hits.isEmpty)
                    OxEmptyState(
                      title: '未找到“$_query”的匹配位置',
                      actionHint: '可切换范围到“全部”，或搜索“material_ui”、“超时”、“OxGlassSurface”。',
                      actionLabel: '重置筛选并查看全部',
                      onAction: () {
                        _queryController.clear();
                        setState(() {
                          _query = '';
                          _scope = SearchScope.all;
                        });
                      },
                    )
                  else
                    ...hits.map(
                      (hit) => Padding(
                        padding: EdgeInsets.only(bottom: sp.sm),
                        child: OxCard(
                          onTap: () => widget.onNavigateHit?.call(hit),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      hit.title,
                                      style: t.typography.cardTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  OxBadge(
                                    label: _scopeLabel(hit.scope),
                                    tone: OxBadgeTone.accent,
                                  ),
                                ],
                              ),
                              SizedBox(height: sp.xs),
                              Text(
                                hit.locationPath,
                                style: t.typography.topBarSubtitle.copyWith(
                                  color: c.accent,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: sp.xs),
                              Text(
                                hit.snippet,
                                style: t.typography.bodyMuted,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '全局搜索',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '跨会话 / 记忆 / 文件 / 设置精确定位',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.surface,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.none,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }
}
