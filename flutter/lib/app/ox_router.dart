import 'package:material_ui/material_ui.dart';

enum OxMainTab { chat, memory, life, workspace, settings }

enum OxSubRouteId {
  chatDetail,
  chatToolLogs,
  chatBranches,
  chatQuote,
  chatSessionSettings,
  chatSessions,
  groupChat,
  legacyGroupHistory,
  chatAttachments,
  memoryTimeline,
  memoryDiff,
  memoryRecall,
  memorySource,
  contextGovernance,
  toolChain,
  toolSettings,
  agentWorkspace,
  agentDetail,
  agentToday,
  agentPersona,
  agentQuiz,
  assessments,
  agentStats,
  lifeCollection,
  appearanceHub,
  dataSecurityHub,
  backup,
  privacy,
  permissions,
  credentials,
  dangerZone,
  crossPlatform,
  diagnostics,
  mcpServers,
  skillsManage,
  about,
  agentTemplate,
  appearanceCenter,
  appearanceThemeEditor,
  appearanceWallpaper,
  appearanceFont,
  appearanceMotion,
  automationRules,
  externalConnections,
  terminal,
  terminalSettings,
  terminalHistory,
  accessibility,
  shortcuts,
  updateCheck,
  feedbackLogs,
  componentGallery,
  stateGallery,
  providers,
  memoryWorkbench,
  workspaceFiles,
  dataOverview,
  themePresets,
  notifications,
  systemAssistant,
  phoneDisplay,
  search,
  lifeHub,
  guide,
  networkProxy,
}

@immutable
class OxRouteEntry {
  const OxRouteEntry({
    required this.tab,
    this.subRoute,
    this.targetId,
    this.title,
    this.params = const <String, String>{},
  });

  final OxMainTab tab;
  final OxSubRouteId? subRoute;
  final String? targetId;
  final String? title;
  final Map<String, String> params;

  String toUri() {
    final buffer = StringBuffer('ox://${tab.name}');
    if (targetId != null && targetId!.isNotEmpty) {
      buffer.write('/$targetId');
    } else if (subRoute != null) {
      buffer.write('/${subRoute!.name}');
    }
    if (params.isNotEmpty) {
      final query = params.entries
          .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&');
      buffer.write('?$query');
    }
    return buffer.toString();
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'tab': tab.name,
      'subRoute': subRoute?.name,
      'targetId': targetId,
      'title': title,
      'params': params,
    };
  }

  factory OxRouteEntry.fromJson(Map<String, dynamic> json) {
    final tabName = json['tab'] as String?;
    final subName = json['subRoute'] as String?;
    final rawParams = json['params'];
    final parsedParams = <String, String>{};
    if (rawParams is Map) {
      for (final entry in rawParams.entries) {
        parsedParams[entry.key.toString()] = entry.value.toString();
      }
    }
    return OxRouteEntry(
      tab: OxMainTab.values.firstWhere(
        (t) => t.name == tabName,
        orElse: () => OxMainTab.chat,
      ),
      subRoute: subName == null
          ? null
          : OxSubRouteId.values.firstWhere(
              (s) => s.name == subName,
              orElse: () => OxSubRouteId.about,
            ),
      targetId: json['targetId'] as String?,
      title: json['title'] as String?,
      params: parsedParams,
    );
  }
}

abstract final class OxDeepLinkParser {
  static OxRouteEntry parse(String rawUri) {
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null) {
      return const OxRouteEntry(tab: OxMainTab.chat);
    }

    final host = uri.host.toLowerCase();
    final segs = uri.pathSegments;
    final firstSeg = segs.isNotEmpty ? segs.first : null;
    final params = Map<String, String>.from(uri.queryParameters);

    if (host == 'chat') {
      if (firstSeg != null && firstSeg.isNotEmpty) {
        if (firstSeg == 'sessions') {
          return OxRouteEntry(
            tab: OxMainTab.chat,
            subRoute: OxSubRouteId.chatSessions,
            params: params,
          );
        }
        return OxRouteEntry(
          tab: OxMainTab.chat,
          subRoute: OxSubRouteId.chatDetail,
          targetId: firstSeg,
          params: params,
        );
      }
      return OxRouteEntry(tab: OxMainTab.chat, params: params);
    }

    if (host == 'memory') {
      if (firstSeg != null && firstSeg.isNotEmpty) {
        if (firstSeg == 'recall') {
          return OxRouteEntry(
            tab: OxMainTab.memory,
            subRoute: OxSubRouteId.memoryRecall,
            params: params,
          );
        }
        return OxRouteEntry(
          tab: OxMainTab.memory,
          subRoute: OxSubRouteId.memorySource,
          targetId: firstSeg,
          params: params,
        );
      }
      return OxRouteEntry(tab: OxMainTab.memory, params: params);
    }

    if (host == 'settings') {
      final mapped = _mapSettingsSection(firstSeg);
      return OxRouteEntry(
        tab: OxMainTab.settings,
        subRoute: mapped,
        targetId: firstSeg,
        params: params,
      );
    }

    if (host == 'life') {
      return OxRouteEntry(
        tab: OxMainTab.life,
        subRoute: firstSeg == 'collection'
            ? OxSubRouteId.lifeCollection
            : (firstSeg == 'hub' ? OxSubRouteId.lifeHub : null),
        targetId: firstSeg,
        params: params,
      );
    }

    if (host == 'search') {
      return OxRouteEntry(
        tab: OxMainTab.chat,
        subRoute: OxSubRouteId.search,
        targetId: firstSeg,
        params: params,
      );
    }

    if (host == 'providers') {
      return OxRouteEntry(
        tab: OxMainTab.settings,
        subRoute: OxSubRouteId.providers,
        targetId: firstSeg,
        params: params,
      );
    }

    if (host == 'workspace') {
      return OxRouteEntry(
        tab: OxMainTab.workspace,
        targetId: firstSeg,
        params: params,
      );
    }

    final fallbackTab = OxMainTab.values.firstWhere(
      (t) => t.name == host,
      orElse: () => OxMainTab.chat,
    );
    return OxRouteEntry(tab: fallbackTab, targetId: firstSeg, params: params);
  }

  static OxSubRouteId? _mapSettingsSection(String? section) {
    switch (section) {
      case 'appearance':
        return OxSubRouteId.appearanceHub;
      case 'agent':
        return OxSubRouteId.agentWorkspace;
      case 'context':
        return OxSubRouteId.contextGovernance;
      case 'tools':
        return OxSubRouteId.toolChain;
      case 'data':
      case 'security':
        return OxSubRouteId.dataSecurityHub;
      case 'backup':
        return OxSubRouteId.backup;
      case 'privacy':
        return OxSubRouteId.privacy;
      case 'permissions':
        return OxSubRouteId.permissions;
      case 'phoneDisplay':
      case 'phone-display':
        return OxSubRouteId.phoneDisplay;
      case 'credentials':
        return OxSubRouteId.credentials;
      case 'danger':
        return OxSubRouteId.dangerZone;
      case 'cross_platform':
      case 'lan':
        return OxSubRouteId.crossPlatform;
      case 'diagnostics':
        return OxSubRouteId.diagnostics;
      case 'mcp':
        return OxSubRouteId.mcpServers;
      case 'skills':
        return OxSubRouteId.skillsManage;
      case 'about':
        return OxSubRouteId.about;
      case 'guide':
        return OxSubRouteId.guide;
      case 'agent_template':
        return OxSubRouteId.agentTemplate;
      case 'appearance_center':
        return OxSubRouteId.appearanceCenter;
      case 'theme_editor':
        return OxSubRouteId.appearanceThemeEditor;
      case 'wallpaper':
        return OxSubRouteId.appearanceWallpaper;
      case 'font':
        return OxSubRouteId.appearanceFont;
      case 'motion':
        return OxSubRouteId.appearanceMotion;
      case 'automation':
        return OxSubRouteId.automationRules;
      case 'connections':
        return OxSubRouteId.externalConnections;
      case 'network_proxy':
      case 'network-proxy':
        return OxSubRouteId.networkProxy;
      case 'terminal':
        return OxSubRouteId.terminal;
      case 'terminal_settings':
        return OxSubRouteId.terminalSettings;
      case 'terminal_history':
        return OxSubRouteId.terminalHistory;
      case 'file_transfer':
        return OxSubRouteId.terminalSettings;
      case 'accessibility':
        return OxSubRouteId.accessibility;
      case 'shortcuts':
        return OxSubRouteId.shortcuts;
      case 'update':
        return OxSubRouteId.updateCheck;
      case 'feedback':
        return OxSubRouteId.feedbackLogs;
      case 'components':
        return OxSubRouteId.componentGallery;
      case 'states':
        return OxSubRouteId.stateGallery;
      case 'providers':
      case 'models':
        return OxSubRouteId.providers;
      case 'memory_workbench':
        return OxSubRouteId.memoryWorkbench;
      case 'workspace_files':
        return OxSubRouteId.workspaceFiles;
      case 'data_overview':
        return OxSubRouteId.dataOverview;
      case 'theme_presets':
        return OxSubRouteId.themePresets;
      case 'notifications':
        return OxSubRouteId.notifications;
      case 'assessments':
        return OxSubRouteId.assessments;
      case 'systemAssistant':
        return OxSubRouteId.systemAssistant;
      default:
        return null;
    }
  }
}

/// 用户正在查看记忆引用的原文。返回时恢复打开它的页签和会话导航栈。
class OxMemoryChatVisit {
  OxMemoryChatVisit._(this._originTab, this._chatStack, this._onReturn, {
    required this.agentId,
    required this.sessionId,
    required this.returnLabel,
  });

  final String agentId;
  final String sessionId;
  final String returnLabel;
  final OxMainTab _originTab;
  final List<OxRouteEntry> _chatStack;
  final VoidCallback _onReturn;
}

class OxRouter extends ChangeNotifier {
  /// 全局导航深度上限：主界面（L0）-> 功能页（L1）-> 配置/操作页（L2）。
  static const int maxSubDepth = 2;

  OxMainTab _tab = OxMainTab.chat;
  final List<OxMainTab> _tabHistory = <OxMainTab>[];
  final _resultOrigin = Expando<OxRouteEntry>();
  final _popCallbacks = Expando<VoidCallback>();
  final Map<OxMainTab, List<OxRouteEntry>> _subStacks =
      <OxMainTab, List<OxRouteEntry>>{
    for (final t in OxMainTab.values) t: <OxRouteEntry>[],
  };

  OxMemoryChatVisit? _memoryVisit;
  OxMemoryChatVisit? get memoryVisit => _memoryVisit;

  OxMemoryChatVisit visitMemoryChat({
    required String agentId,
    required String sessionId,
    required String returnLabel,
    required VoidCallback onReturn,
  }) {
    final visit = OxMemoryChatVisit._(
      _tab,
      List.of(_subStacks[OxMainTab.chat]!),
      onReturn,
      agentId: agentId,
      sessionId: sessionId,
      returnLabel: returnLabel,
    );
    _memoryVisit = visit;
    _tab = OxMainTab.chat;
    _subStacks[_tab]!.clear();
    notifyListeners();
    return visit;
  }

  void discardMemoryVisit() {
    if (_memoryVisit == null) return;
    _memoryVisit = null;
    notifyListeners();
  }

  String? _lastDeepLink;

  OxMainTab get tab => _tab;
  String? get lastDeepLink => _lastDeepLink;

  /// 当前所在导航层级：0=主界面，1=一级功能页，2=二级配置/操作页。
  int get currentDepth => _subStacks[_tab]?.length ?? 0;

  List<OxRouteEntry> stackFor(OxMainTab t) =>
      List<OxRouteEntry>.unmodifiable(_subStacks[t] ?? const <OxRouteEntry>[]);

  OxRouteEntry? get activeSubEntry {
    final stack = _subStacks[_tab];
    if (stack == null || stack.isEmpty) return null;
    return stack.last;
  }

  bool get hasSubRoute => (_subStacks[_tab]?.isNotEmpty ?? false);

  bool get canPop => _memoryVisit != null || hasSubRoute || _tabHistory.isNotEmpty;

  void _pushBounded(OxMainTab targetTab, OxRouteEntry entry) {
    final stack = _subStacks[targetTab]!;
    if (stack.isNotEmpty &&
        stack.last.subRoute == entry.subRoute &&
        stack.last.targetId == entry.targetId) {
      stack[stack.length - 1] = entry;
      return;
    }
    if (stack.length >= maxSubDepth) {
      stack[stack.length - 1] = entry;
      return;
    }
    stack.add(entry);
  }

  void switchTab(OxMainTab next) {
    final wasVisiting = _memoryVisit != null;
    _memoryVisit = null;
    if (_tab == next) {
      if (hasSubRoute) {
        _subStacks[_tab]!.clear();
        notifyListeners();
      } else if (wasVisiting) {
        notifyListeners();
      }
      return;
    }
    _tabHistory.add(_tab);
    _tab = next;
    notifyListeners();
  }

  void pushSubRoute(
    OxSubRouteId subRoute, {
    OxMainTab? onTab,
    String? targetId,
    String? title,
    bool returnToResults = false,
    VoidCallback? onPop,
    Map<String, String> params = const <String, String>{},
  }) {
    _memoryVisit = null;
    final targetTab = onTab ?? _tab;
    if (targetTab != _tab) {
      _tabHistory.add(_tab);
      _tab = targetTab;
    }
    final next = OxRouteEntry(
      tab: targetTab,
      subRoute: subRoute,
      targetId: targetId,
      title: title,
      params: params,
    );
    if (onPop != null) _popCallbacks[next] = onPop;
    final stack = _subStacks[targetTab]!;
    if (stack.length >= maxSubDepth &&
        (returnToResults || subRoute != OxSubRouteId.search)) {
      // 在同一层打开搜索或结果详情时，保留返回位置。
      final previous = stack.last;
      _resultOrigin[next] = returnToResults
          ? previous
          : _resultOrigin[previous];
    }
    _pushBounded(targetTab, next);
    notifyListeners();
  }

  void openDeepLink(String rawUri) {
    _memoryVisit = null;
    _lastDeepLink = rawUri;
    final entry = OxDeepLinkParser.parse(rawUri);
    if (entry.tab != _tab) {
      _tabHistory.add(_tab);
      _tab = entry.tab;
    }
    if (entry.subRoute != null) {
      _pushBounded(entry.tab, entry);
    }
    notifyListeners();
  }

  bool pop() {
    final visit = _memoryVisit;
    if (visit != null) {
      _memoryVisit = null;
      _subStacks[OxMainTab.chat]!
        ..clear()
        ..addAll(visit._chatStack);
      _tab = visit._originTab;
      visit._onReturn();
      notifyListeners();
      return true;
    }
    final stack = _subStacks[_tab]!;
    if (stack.isNotEmpty) {
      final popped = stack.removeLast();
      final origin = _resultOrigin[popped];
      if (origin != null) stack.add(origin);
      _popCallbacks[popped]?.call();
      notifyListeners();
      return true;
    }
    if (_tabHistory.isNotEmpty) {
      _tab = _tabHistory.removeLast();
      notifyListeners();
      return true;
    }
    return false;
  }

  void popToRootOfTab() {
    if (_memoryVisit != null) {
      discardMemoryVisit();
      return;
    }
    final stack = _subStacks[_tab]!;
    if (stack.isNotEmpty) {
      stack.clear();
      notifyListeners();
    }
  }

  Map<String, dynamic> exportSnapshot() {
    return <String, dynamic>{
      'tab': _tab.name,
      'activeSub': activeSubEntry?.toJson(),
      'lastDeepLink': _lastDeepLink,
    };
  }

  void restoreSnapshot(Map<String, dynamic> json) {
    _memoryVisit = null;
    final tabName = json['tab'] as String?;
    _tab = OxMainTab.values.firstWhere(
      (t) => t.name == tabName,
      orElse: () => OxMainTab.chat,
    );
    final rawSub = json['activeSub'];
    if (rawSub is Map<String, dynamic>) {
      final restored = OxRouteEntry.fromJson(rawSub);
      if (restored.subRoute != null) {
        _subStacks[_tab]!.add(restored);
      }
    }
    _lastDeepLink = json['lastDeepLink'] as String?;
    notifyListeners();
  }
}
