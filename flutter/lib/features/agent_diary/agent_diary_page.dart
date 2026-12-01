import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:ox_chat/ox_chat.dart';

part 'agent_diary_timeline.dart';

typedef OxDiaryConversationChoice = ({
  OxAgentDiaryShareScope scope,
  String title,
  String providerLabel,
});

class OxDiaryConversationSharing {
  const OxDiaryConversationSharing({
    required this.choices,
    required this.openConversation,
    this.requestAccess,
  });

  final List<OxDiaryConversationChoice> Function(String agentId) choices;
  final void Function(String sessionId) openConversation;
  final void Function(String sessionId, String entryId, int createdAtMs)? requestAccess;
}

/// 打开日记。传入 [entryId] 时展开对应条目，否则按 [day] 限定本地日期。
Future<void> showOxAgentDiary(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  String? entryId,
  DateTime? day,
  OxDiaryConversationSharing? sharing,
}) async {
  await Navigator.of(context).push<void>(
    _DiaryPageRoute(
      builder: (_) => AgentDiaryPage(
        providers: providers,
        agentId: agentId,
        entryId: entryId,
        day: day,
        sharing: sharing,
      ),
      motionConfig: OxMotionScope.of(context),
    ),
  );
}

class _DiaryPageRoute extends OxPageRoute<void> {
  _DiaryPageRoute({required super.builder, super.motionConfig});

  @override
  bool get allowSnapshotting => false;
}

class AgentDiaryPage extends StatelessWidget {
  const AgentDiaryPage({
    super.key,
    required this.providers,
    required this.agentId,
    this.entryId,
    this.day,
    this.sharing,
  });

  final OxAppProviders providers;
  final String agentId;
  final String? entryId;
  final DateTime? day;
  final OxDiaryConversationSharing? sharing;

  @override
  Widget build(BuildContext context) => _DiaryBook(
    key: ValueKey((providers, agentId, entryId, day)),
    providers: providers,
    agentId: agentId,
    entryId: entryId,
    day: day,
    sharing: sharing,
  );
}

class _DiaryBook extends StatefulWidget {
  const _DiaryBook({
    super.key,
    required this.providers,
    required this.agentId,
    required this.entryId,
    required this.day,
    required this.sharing,
  });

  final OxAppProviders providers;
  final String agentId;
  final String? entryId;
  final DateTime? day;
  final OxDiaryConversationSharing? sharing;

  @override
  State<_DiaryBook> createState() => _DiaryBookState();
}

typedef _DiaryLock = ({bool enabled, bool available, bool screenReady});

class _DiaryBookState extends State<_DiaryBook> with WidgetsBindingObserver {
  static const _pageSize = 40;

  late final _store = widget.providers.agentDiaryStore;
  late OxAgentSummary? _agent;
  late bool _foreground;
  late int _visibilityRevision;
  ModalRoute<dynamic>? _route;
  bool? _current;
  bool _popped = false;
  final _screen = _DiaryScreenProtection();

  int _generation = 0;
  int _limit = _pageSize;
  bool _showAll = false;
  bool _busy = false;
  bool _refreshPending = false;
  bool _awaitingCredential = false;
  Completer<void>? _resumed;
  _DiaryLock? _lock;
  OxAgentDiaryAccess? _access;
  List<OxAgentDiaryEntry>? _entries;
  String? _error;

  String? get _entryId => _showAll ? null : widget.entryId;
  DateTime? get _day => _showAll || _entryId != null ? null : widget.day;

  bool _isCurrent(int generation) =>
      mounted &&
      generation == _generation &&
      !_popped &&
      _current == true &&
      _route?.isCurrent != false &&
      _agent != null;

  bool _canRead(int generation) => _foreground && _isCurrent(generation);

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _agent = widget.providers.activeAgentById(widget.agentId);
    _visibilityRevision = _store.visibilityRevision;
    WidgetsBinding.instance.addObserver(this);
    widget.providers.addListener(_onAgentChanged);
    _store.addListener(_onStoreChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final current = _route?.isCurrent ?? true;
    if (_current == current) return;
    _current = current;
    if (current) {
      _refresh();
    } else {
      _closeBook();
      if (!_popped) _screen.releaseAfterFrame();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground && state != AppLifecycleState.detached) {
      return;
    }
    setState(() {
      _foreground = foreground;
      // 系统凭据窗口可能暂时接管前台。验证期间书页保持合上。
      if (!foreground &&
          (!_awaitingCredential || state == AppLifecycleState.detached)) {
        _closeBook();
      }
    });
    if (foreground) {
      _resumeWaitingOperation();
      if (!_busy) _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.providers.removeListener(_onAgentChanged);
    _store.removeListener(_onStoreChanged);
    _closeBook();
    _screen.releaseAfterFrame();
    super.dispose();
  }

  void _resumeWaitingOperation() {
    final resumed = _resumed;
    _resumed = null;
    resumed?.complete();
  }

  void _closeBook() {
    _generation++;
    _access?.close();
    _access = null;
    _entries = null;
    _limit = _pageSize;
    _lock = null;
    _error = null;
    _busy = false;
    _refreshPending = false;
    _awaitingCredential = false;
    _resumeWaitingOperation();
  }

  void _onAgentChanged() {
    final next = widget.providers.activeAgentById(widget.agentId);
    if (identical(_agent, next)) {
      if (widget.sharing != null && _entries != null && _canRead(_generation)) {
        setState(() {});
      }
      return;
    }
    final wasAvailable = _agent != null;
    setState(() {
      _agent = next;
      if (next == null) _closeBook();
    });
    if (next == null) {
      _screen.releaseAfterFrame();
    } else if (!wasAvailable) {
      _refresh();
    }
  }

  void _onStoreChanged() {
    if (_visibilityRevision != _store.visibilityRevision) {
      setState(() {
        _visibilityRevision = _store.visibilityRevision;
        _entries = null;
      });
    }
    _refresh();
  }

  void _refresh() {
    if (_access?.isOpen == false) {
      setState(_closeBook);
      if (_canRead(_generation)) unawaited(_screen.protect());
    }
    if (!_canRead(_generation)) return;
    if (_busy) {
      _refreshPending = true;
      return;
    }
    unawaited(_run(_access == null ? _inspectBook : _loadEntries));
  }

  Future<void> _run(Future<void> Function(int) operation) async {
    final generation = _generation;
    if (!_canRead(generation) || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation(generation);
    } on OxAgentDiaryException catch (error) {
      if (_canRead(generation)) {
        setState(() {
          if (_entries == null) {
            _access?.close();
            _access = null;
          }
          _error = error.message;
        });
      }
    } finally {
      if (_isCurrent(generation)) {
        final refresh = _refreshPending;
        setState(() {
          _busy = false;
          _awaitingCredential = false;
          _refreshPending = false;
        });
        if (refresh) _refresh();
      }
    }
  }

  Future<void> _inspectBook(int generation) async {
    final enabled = await _store.isProtected(widget.agentId);
    if (!_canRead(generation)) return;
    final screenReady = !enabled || await _screen.protect();
    if (!_canRead(generation)) return;
    final available = await _store.supportsLock();
    if (!_canRead(generation)) return;

    setState(
      () => _lock = (
        enabled: enabled,
        available: available,
        screenReady: screenReady,
      ),
    );
    if (enabled) return;
    _screen.releaseAfterFrame();
    await _openBook(generation, requestAuthentication: false);
  }

  Future<bool> _afterCredential(int generation) async {
    if (!_isCurrent(generation)) return false;
    if (!_foreground) {
      final resumed = _resumed = Completer<void>();
      await resumed.future;
    }
    if (!_canRead(generation)) return false;
    _awaitingCredential = false;
    return true;
  }

  Future<void> _openBook(
    int generation, {
    required bool requestAuthentication,
  }) async {
    _awaitingCredential = requestAuthentication;
    final access = await _store.open(
      widget.agentId,
      requestAuthentication: requestAuthentication,
    );
    if (!_isCurrent(generation)) {
      access?.close();
      return;
    }
    _access = access;
    if ((requestAuthentication && !await _afterCredential(generation)) ||
        !_canRead(generation)) {
      access?.close();
      if (identical(_access, access)) _access = null;
      return;
    }
    if (access == null) {
      setState(
        () => _error = requestAuthentication ? '未完成设备验证。' : '日记状态已更改，请重试。',
      );
      return;
    }
    if (!access.isOpen || access.isProtected != _lock?.enabled) {
      access.close();
      _access = null;
      _refreshPending = true;
      return;
    }
    // 显示任何日记内容前，确认这一书页的保护已生效。
    if (access.isProtected) {
      final screenReady = await _screen.protect();
      if (!_canRead(generation) || !access.isOpen) return;
      if (!screenReady) {
        access.close();
        _access = null;
        setState(
          () => _lock = (
            enabled: true,
            available: _lock!.available,
            screenReady: false,
          ),
        );
        return;
      }
    }
    await _loadEntries(generation);
  }

  Future<void> _loadEntries(int generation) async {
    final access = _access;
    if (!_canRead(generation) || access == null || !access.isOpen) return;
    _refreshPending = false;
    final revision = _visibilityRevision;
    final day = _day?.toLocal();
    final entries = await access.list(
      limit: _limit + 1,
      entryId: _entryId,
      day: day == null
          ? null
          : (
              startMs: DateUtils.dateOnly(day).millisecondsSinceEpoch,
              endMs: DateUtils.addDaysToDate(day, 1).millisecondsSinceEpoch,
            ),
    );
    if (_canRead(generation) && access.isOpen && revision == _visibilityRevision) {
      setState(() => _entries = entries);
    }
  }

  void _showAllEntries() {
    setState(() {
      _showAll = true;
      _limit = _pageSize;
      _entries = null;
    });
    _refresh();
  }

  Future<void> _changeLock() async {
    final lock = _lock;
    if (lock == null || !lock.available || _busy || !_canRead(_generation)) {
      return;
    }
    setState(() {
      _closeBook();
      _lock = lock;
    });
    await _run((generation) async {
      if (!lock.enabled) await _screen.protect();
      // 合上书页后才打开系统验证窗口。
      await WidgetsBinding.instance.endOfFrame;
      if (!_canRead(generation)) return;
      _awaitingCredential = true;
      final changed = await _store.setProtected(widget.agentId, !lock.enabled);
      if (!await _afterCredential(generation)) return;
      await _inspectBook(generation);
      if (mounted && !changed && _canRead(generation)) {
        OxToast.show(context, '未更改日记锁。');
      }
    });
  }

  Future<void> _remove(String id) => _run((generation) async {
    final access = _access;
    if (access == null || !access.isOpen) return;
    await access.remove(id);
    await _loadEntries(generation);
  });

  List<OxDiaryConversationChoice> _conversationChoices() {
    final sharing = widget.sharing;
    if (sharing == null || !_canRead(_generation) || _access?.isOpen != true) {
      return const [];
    }
    return sharing
        .choices(widget.agentId)
        .where((choice) => choice.scope.agentId == widget.agentId)
        .toList(growable: false);
  }

  Future<void> _requestAccess(OxAgentDiaryEntry entry) async {
    final request = widget.sharing?.requestAccess;
    if (request == null) return;
    final choices = _conversationChoices();
    if (choices.isEmpty) {
      OxToast.show(context, '请先与这个 Agent 建立支持工具的会话。');
      return;
    }
    final id = choices.length == 1
        ? choices.single.scope.sessionId
        : await showOxSearchPicker(
            context,
            title: '向 Agent 请求查看',
            choices: {for (final choice in choices) choice.scope.sessionId: choice.title},
            selectedId: '',
            searchHint: '搜索会话',
            emptyLabel: '没有匹配的会话',
            showIdentifiers: false,
          );
    if (!mounted || !_foreground || _popped || id == null ||
        widget.sharing?.choices(widget.agentId).any((choice) => choice.scope.sessionId == id) != true) {
      return;
    }
    request(id, entry.id, entry.createdAtMs);
  }

  Set<OxAgentDiaryShareScope> _sharedScopes(String id) {
    final access = _access;
    if (!_canRead(_generation) || access == null || !access.isOpen) {
      return const {};
    }
    return access.sharedScopes(id);
  }

  Future<String?> _updateSharing(
    String id,
    OxAgentDiaryShareScope scope, {
    OxDiaryConversationChoice? shareWith,
  }) async {
    const unavailable = OxAgentDiaryException('日记状态已更改，请重试。');
    String? message = unavailable.message;
    await _run((generation) async {
      final access = _access;
      final sharing = widget.sharing;
      if (access == null || sharing == null) return;

      void checkAccess() {
        if (!_canRead(generation) ||
            !identical(_access, access) ||
            !access.isOpen ||
            !identical(widget.sharing, sharing)) {
          throw unavailable;
        }
      }

      void checkTarget() {
        checkAccess();
        if (shareWith?.scope != scope ||
            !_conversationChoices().contains(shareWith)) {
          throw const OxAgentDiaryException('对话或 Provider 已变更，请重新选择。');
        }
      }

      try {
        if (shareWith == null) {
          checkAccess();
          await access.revokeEntry(id, scope: scope, checkCurrent: checkAccess);
          checkAccess();
        } else {
          checkTarget();
          await access.shareEntry(id, scope: scope, checkCurrent: checkTarget);
          checkTarget();
          if (!access.sharedScopes(id).contains(scope)) {
            throw const OxAgentDiaryException('分享状态已变更，请重试。');
          }
        }
        message = null;
      } on OxAgentDiaryException catch (error) {
        message = error.message;
        return;
      }

      if (shareWith != null) sharing.openConversation(scope.sessionId);
    });
    return message;
  }

  Widget _closedPage() {
    if (_agent == null) {
      return const _DiaryCover(
        title: 'Agent 资料已不可用',
        icon: Icons.person_off_outlined,
      );
    }
    if (!_canRead(_generation)) {
      return const _DiaryCover(title: '日记已合上', icon: Icons.book_outlined);
    }
    if (_lock case (enabled: true, :final available, :final screenReady)) {
      return _DiaryCover(
        title: '日记本受设备保护',
        icon: Icons.lock_outline_rounded,
        description:
            _error ??
            (!screenReady
                ? '暂时无法保护日记画面。'
                : !available
                ? '当前设备锁不可用。'
                : null),
        action: OxButton(
          label: available && screenReady ? '通过设备验证' : '重试',
          busy: _busy,
          onPressed: available && screenReady
              ? () => _run(
                  (generation) =>
                      _openBook(generation, requestAuthentication: true),
                )
              : _refresh,
        ),
      );
    }
    if (_error case final message?) {
      return OxErrorState(
        whatHappened: '无法打开日记',
        howToFix: message,
        onRetry: _refresh,
      );
    }
    return OxLoadingState(title: _awaitingCredential ? '等待设备验证' : '正在读取日记');
  }

  @override
  Widget build(BuildContext context) {
    final agent = _agent;
    final canRead = _canRead(_generation);
    final lock = canRead ? _lock : null;
    final lockAction = lock?.available != true
        ? '设备锁不可用'
        : lock!.enabled
        ? '关闭设备保护'
        : '启用设备保护';
    final entries = canRead && _access?.isOpen == true ? _entries : null;
    final focused = _entryId != null || _day != null;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        setState(() {
          _popped = true;
          _closeBook();
        });
      },
      child: OxPageScaffold(
        key: ValueKey(_generation),
        title: agent == null ? '日记' : '${agent.name}的日记',
        trailing: lock == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (focused && entries != null)
                    OxIconButton(
                      icon: Icons.view_list_outlined,
                      semanticLabel: '查看全部日记',
                      tooltip: '查看全部日记',
                      onPressed: _busy ? null : _showAllEntries,
                    ),
                  OxIconButton(
                    icon: lock.enabled
                        ? Icons.lock_outline_rounded
                        : Icons.lock_open_outlined,
                    semanticLabel: lockAction,
                    tooltip: lockAction,
                    onPressed: lock.available && !_busy ? _changeLock : null,
                  ),
                ],
              ),
        listDelegate: entries == null || entries.isEmpty
            ? null
            : _diaryTimeline(
                entries: entries,
                limit: _limit,
                expandedEntryId: _entryId,
                busy: _busy,
                error: _error,
                onRemove: _remove,
                onRequestAccess: widget.sharing?.requestAccess == null ? null : _requestAccess,
                shareActions: widget.sharing == null
                    ? null
                    : (
                        choices: _conversationChoices,
                        sharedScopes: _sharedScopes,
                        update: _updateSharing,
                      ),
                onLoadMore: () {
                  _limit += _pageSize;
                  _refresh();
                },
              ),
        children: [
          if (entries == null)
            _closedPage()
          else if (entries.isEmpty)
            _DiaryCover(
              title: _entryId != null
                  ? '这条日记已不可用'
                  : _day != null
                  ? '当天暂无日记'
                  : '暂无日记',
              icon: Icons.auto_stories_outlined,
              description: _error ?? (focused ? null : 'Agent 写下的日记会出现在这里。'),
              action: _error == null
                  ? null
                  : OxButton(label: '重试', onPressed: _refresh),
            ),
        ],
      ),
    );
  }
}

class _DiaryScreenProtection {
  static const _channel = MethodChannel('orionekox/agent-diary');
  static int _nextToken = 0;

  final String _token = 'diary-${_nextToken++}';
  bool _requested = false;

  Future<bool> protect() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    _requested = true;
    return _setProtection(true);
  }

  void releaseAfterFrame() {
    if (!_requested) return;
    _requested = false;
    final binding = WidgetsBinding.instance;
    // 先移除标题、日期和正文，再释放原生窗口保护。
    binding.addPostFrameCallback((_) {
      if (!_requested) unawaited(_setProtection(false));
    });
    binding.ensureVisualUpdate();
  }

  Future<bool> _setProtection(bool enabled) async {
    try {
      return await _channel.invokeMethod<Object?>('protectScreen', {
            'token': _token,
            'enabled': enabled,
          }) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
