import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

enum SearchScope { all, agent, session, memory, file }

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
  const SearchPage({
    super.key,
    this.onNavigateHit,
    this.providers,
    this.runtime,
  });

  final void Function(SearchResultHit hit)? onNavigateHit;
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  SearchScope _scope = SearchScope.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    _queryController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  String _scopeLabel(SearchScope s) {
    return switch (s) {
      SearchScope.all => '全部',
      SearchScope.agent => '智能体',
      SearchScope.session => '会话',
      SearchScope.memory => '记忆',
      SearchScope.file => '便签与文件',
    };
  }

  List<SearchResultHit> get _results {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const <SearchResultHit>[];

    final hits = <SearchResultHit>[];
    final providers = widget.providers;
    final runtime = widget.runtime;

    if (providers != null && runtime != null) {
      if (_scope == SearchScope.all ||
          _scope == SearchScope.session ||
          _scope == SearchScope.memory) {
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
        final scopeArg = switch (_scope) {
          SearchScope.session => OxSearchScope.session,
          SearchScope.memory => OxSearchScope.memory,
          _ => OxSearchScope.all,
        };
        for (final hit in service.search(_query, scopeArg)) {
          final mapped = switch (hit.scope) {
            OxSearchScope.session => SearchScope.session,
            OxSearchScope.memory => SearchScope.memory,
            OxSearchScope.tool => SearchScope.agent,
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
            ),
          );
        }
      }

      if (_scope == SearchScope.all || _scope == SearchScope.agent) {
        for (final ag in providers.agents) {
          if (ag.name.toLowerCase().contains(q) ||
              ag.systemPrompt.toLowerCase().contains(q)) {
            hits.add(
              SearchResultHit(
                id: 'ag_${ag.id}',
                scope: SearchScope.agent,
                title: ag.name,
                locationPath: '智能体 · ${ag.model.isEmpty ? "跟随默认" : ag.model}',
                snippet: ag.systemPrompt.isEmpty ? '无系统提示词' : ag.systemPrompt,
                score: 0.9,
              ),
            );
          }
        }
      }

      if (_scope == SearchScope.all || _scope == SearchScope.file) {
        for (final app in providers.homeAppsStore.apps) {
          if (app.title.toLowerCase().contains(q) ||
              app.content.toLowerCase().contains(q)) {
            hits.add(
              SearchResultHit(
                id: 'desk_${app.id}',
                scope: SearchScope.file,
                title: app.title,
                locationPath: '应用桌面 · ${app.type.label}',
                snippet: app.content,
                score: 0.85,
              ),
            );
          }
        }
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hits = _results;

    return OxPageScaffold(
      title: '全局搜索',
      children: [
        OxTextField(
          controller: _queryController,
          hint: '搜索会话、记忆、智能体或便签',
          prefixIcon: Icons.search_rounded,
          showClearButton: true,
          onChanged: (v) => setState(() => _query = v),
        ),
        SizedBox(height: sp.sm),
        OxChoiceChipGroup<SearchScope>(
          scrollable: false,
          compact: true,
          items: SearchScope.values
              .map(
                (s) => OxSegmentItem<SearchScope>(
                  value: s,
                  label: _scopeLabel(s),
                ),
              )
              .toList(),
          selectedValue: _scope,
          onChanged: (s) => setState(() => _scope = s),
        ),
        SizedBox(height: sp.md),
        if (hits.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  _query.trim().isEmpty
                      ? '输入关键词检索本机内容'
                      : '未找到“$_query”的相关记录',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < hits.length; i++)
                  OxListTile(
                    title: hits[i].title,
                    subtitle: '${hits[i].locationPath}\n${hits[i].snippet}',
                    showDivider: i < hits.length - 1,
                    trailing: OxBadge(
                      label: _scopeLabel(hits[i].scope),
                      tone: OxBadgeTone.neutral,
                    ),
                    onTap: () => widget.onNavigateHit?.call(hits[i]),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
