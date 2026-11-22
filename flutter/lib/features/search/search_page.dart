import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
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
    this.sessionId = '',
    this.messageId = '',
    this.agentId = '',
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

  IconData _scopeIcon(SearchScope s) {
    return switch (s) {
      SearchScope.all => Icons.search_rounded,
      SearchScope.agent => Icons.auto_awesome_outlined,
      SearchScope.session => Icons.chat_bubble_outline_rounded,
      SearchScope.memory => Icons.psychology_alt_outlined,
      SearchScope.file => Icons.widgets_outlined,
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
              sessionId: hit.sessionId,
              messageId: hit.messageId,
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
                locationPath:
                    '智能体 · ${ag.model.isEmpty ? "跟随默认" : ag.model}',
                snippet: ag.systemPrompt.isEmpty ? '无系统提示词' : ag.systemPrompt,
                score: 0.9,
                agentId: ag.id,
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

  Widget _buildHighlightedText(
    OxThemeTokens t,
    String text, {
    required TextStyle baseStyle,
    int maxLines = 2,
  }) {
    final q = _query.trim();
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final lower = text.toLowerCase();
    final qLower = q.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final idx = lower.indexOf(qLower, start);
      if (idx == -1) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start)));
        }
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx)));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: baseStyle.copyWith(
            color: t.colors.accentInk,
            fontWeight: FontWeight.w700,
            backgroundColor: t.colors.accentSoft,
          ),
        ),
      );
      start = idx + q.length;
    }
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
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
        color: iconColor.withValues(alpha: t.brightness == Brightness.dark ? 0.16 : 0.10),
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

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final hits = _results;
    final hasQuery = _query.trim().isNotEmpty;
    final recentSessions = (!hasQuery &&
            widget.providers != null &&
            widget.runtime != null)
        ? widget.runtime!.sessions.take(4).toList()
        : const <OxChatSessionMeta>[];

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
        if (hits.isEmpty) ...[
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    hasQuery
                        ? Icons.search_off_rounded
                        : Icons.manage_search_rounded,
                    size: 26,
                    color: c.inkMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasQuery
                        ? '未找到“$_query”的相关记录'
                        : '输入关键词检索本机内容',
                    textAlign: TextAlign.center,
                    style: t.typography.bodyMuted,
                  ),
                ],
              ),
            ),
          ),
          if (recentSessions.isNotEmpty) ...[
            SizedBox(height: sp.md),
            OxSectionHeader(
              title: '最近会话',
              trailing: Text(
                '${recentSessions.length} 条',
                style: t.typography.label.copyWith(color: c.inkMuted),
              ),
            ),
            SizedBox(height: sp.xs),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < recentSessions.length; i++)
                    Builder(
                      builder: (_) {
                        final s = recentSessions[i];
                        final ag = widget.providers!.resolveAgent(s.agentId);
                        final msgCount =
                            widget.runtime!.messagesOf(s.id).length;
                        return OxListTile(
                          leading: OxAvatar(
                            name: ag.name,
                            avatarSpec: ag.avatar,
                            size: 32,
                            isAssistant: true,
                          ),
                          title: s.title,
                          subtitle: '${ag.name} · $msgCount 条消息 · ${s.updatedAt}',
                          showChevron: true,
                          showDivider: i < recentSessions.length - 1,
                          onTap: () {
                            widget.onNavigateHit?.call(
                              SearchResultHit(
                                id: 's_${s.id}',
                                scope: SearchScope.session,
                                title: s.title,
                                locationPath: '最近会话',
                                snippet: s.title,
                                score: 1.0,
                                sessionId: s.id,
                              ),
                            );
                          },
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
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
                  InkWell(
                    onTap: () => widget.onNavigateHit?.call(hits[i]),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.cardPadding,
                        vertical: 12,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHitLeading(t, hits[i]),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: _buildHighlightedText(
                                        t,
                                        hits[i].title,
                                        baseStyle: t.typography.body.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: c.contentPrimary,
                                        ),
                                        maxLines: 1,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OxBadge(
                                      label: _scopeLabel(hits[i].scope),
                                      tone: OxBadgeTone.neutral,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  hits[i].locationPath,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.label.copyWith(
                                    color: c.inkMuted,
                                  ),
                                ),
                                if (hits[i].snippet.trim().isNotEmpty &&
                                    hits[i].snippet.trim() !=
                                        hits[i].title.trim()) ...[
                                  const SizedBox(height: 4),
                                  _buildHighlightedText(
                                    t,
                                    hits[i].snippet.trim(),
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
                  ),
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
      ],
    );
  }
}
