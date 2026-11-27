import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'runtime_projection.dart';
import 'widgets/chat_composer.dart';
import 'widgets/message_list.dart';

enum PaperMessageKind {
  user,
  agentMarkdown,
  thinking,
  toolCall,
  toolResult,
  approval,
  systemEvent,
}

enum PaperToolStatus { running, queued, success, failed, pendingApproval, unconfirmed, late, cancelled, rejected, denied, timeout }

enum PaperApprovalState { pending, approved, rejected, timeout }

@immutable
class PaperChatMessage {
  const PaperChatMessage({
    required this.id,
    required this.kind,
    required this.text,
    this.timestamp,
    this.codeLanguage,
    this.codeSnippet,
    this.toolName,
    this.toolSummary,
    this.toolStatus,
    this.fullOutput,
    this.approvalTitle,
    this.approvalCommand,
    this.approvalImpact,
    this.approvalState = PaperApprovalState.pending,
  });

  final String id;
  final PaperMessageKind kind;
  final String text;
  final String? timestamp;
  final String? codeLanguage;
  final String? codeSnippet;
  final String? toolName;
  final String? toolSummary;
  final PaperToolStatus? toolStatus;
  final String? fullOutput;
  final String? approvalTitle;
  final String? approvalCommand;
  final String? approvalImpact;
  final PaperApprovalState approvalState;

  PaperChatMessage copyWith({
    String? text,
    PaperToolStatus? toolStatus,
    PaperApprovalState? approvalState,
  }) {
    return PaperChatMessage(
      id: id,
      kind: kind,
      text: text ?? this.text,
      timestamp: timestamp,
      codeLanguage: codeLanguage,
      codeSnippet: codeSnippet,
      toolName: toolName,
      toolSummary: toolSummary,
      toolStatus: toolStatus ?? this.toolStatus,
      fullOutput: fullOutput,
      approvalTitle: approvalTitle,
      approvalCommand: approvalCommand,
      approvalImpact: approvalImpact,
      approvalState: approvalState ?? this.approvalState,
    );
  }
}

class PaperInkChatPage extends StatefulWidget {
  const PaperInkChatPage({super.key, this.runtime});

  /// 真实会话数据层。传入后消息与发送都由它驱动；
  /// 为空时保留本地演示行为（无全局状态时的既有约定）。
  final OxChatRuntimeController? runtime;

  @override
  State<PaperInkChatPage> createState() => _PaperInkChatPageState();
}

class _PaperInkChatPageState extends State<PaperInkChatPage> {
  static const Color _paperBg = Color(0xFFF7F4EE);
  static const Color _paperBorder = Color(0xFFDCD5C9);
  static const Color _inkPrimary = Color(0xFF1C1B18);
  static const Color _inkMuted = Color(0xFF68635B);
  static const Color _pineBlue = Color(0xFF2E5266);

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  late List<PaperChatMessage> _messages;
  ValueNotifier<PaperChatMessage>? _streamingNotifier;
  Timer? _streamTimer;
  bool _isStreaming = false;
  bool _isPinnedToBottom = true;
  bool _showScrollToBottom = false;

  /// 距离底部 <= 48.0px 视为处于跟随区；用户上翻超出该阈值后，新消息不拽回底部。
  static const double _autoFollowThreshold = 48.0;

  @override
  void initState() {
    super.initState();
    _messages = _buildInitialMessages();
    _scrollController.addListener(_handleScroll);
    final rt = widget.runtime;
    if (rt != null) {
      rt.addListener(_syncFromRuntime);
      _syncFromRuntime();
    }
  }

  /// 从真实数据层同步消息。
  void _syncFromRuntime() {
    final rt = widget.runtime;
    if (rt == null || !mounted) return;
    final projected = projectRuntimeMessages(rt.messagesOf(rt.activeSessionId));
    setState(() {
      _messages = projected;
      _isStreaming = rt.phase == OxStreamPhase.streaming ||
          rt.phase == OxStreamPhase.reconnecting;
    });
    _scrollToBottomIfPinned();
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_syncFromRuntime);
    _streamTimer?.cancel();
    _streamingNotifier?.dispose();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _composerController.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    final pinned = distanceFromBottom <= _autoFollowThreshold;
    if (pinned != _isPinnedToBottom || (!pinned) != _showScrollToBottom) {
      setState(() {
        _isPinnedToBottom = pinned;
        _showScrollToBottom = !pinned;
      });
    }
  }

  void _scrollToBottomIfPinned() {
    if (!_isPinnedToBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || !_isPinnedToBottom) {
        return;
      }
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    });
  }

  void _jumpToBottomNow() {
    if (!_scrollController.hasClients) return;
    setState(() {
      _isPinnedToBottom = true;
      _showScrollToBottom = false;
    });
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleSend() {
    final text = _composerController.text.trim();
    if (text.isEmpty || _isStreaming) return;
    _composerController.clear();

    // 有真实数据层时交给它驱动，不使用本地演示流。
    final rt = widget.runtime;
    if (rt != null) {
      rt.sendStreaming(text);
      _scrollToBottomIfPinned();
      return;
    }

    final userMsg = PaperChatMessage(
      id: 'msg_${DateTime.now().microsecondsSinceEpoch}',
      kind: PaperMessageKind.user,
      text: text,
      timestamp: '15:48',
    );

    final replyId = 'msg_${DateTime.now().microsecondsSinceEpoch + 1}';
    final initialReply = PaperChatMessage(
      id: replyId,
      kind: PaperMessageKind.agentMarkdown,
      text: '',
      timestamp: '15:48',
    );

    _streamingNotifier?.dispose();
    _streamingNotifier = ValueNotifier<PaperChatMessage>(initialReply);

    setState(() {
      _messages = [..._messages, userMsg, initialReply];
      _isStreaming = true;
      _isPinnedToBottom = true;
      _showScrollToBottom = false;
    });
    _scrollToBottomIfPinned();

    const fullReply =
        '已核对当前工作区索引与缓存配置。建议先保留本地 SQLite WAL 文件，'
        '仅清理超过 14 天的构建快照，这样不会打断后台索引恢复。';
    int cursor = 0;
    _streamTimer?.cancel();
    _streamTimer = Timer.periodic(const Duration(milliseconds: 35), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      cursor = (cursor + 4).clamp(0, fullReply.length);
      final updated = initialReply.copyWith(text: fullReply.substring(0, cursor));
      _streamingNotifier?.value = updated;
      _scrollToBottomIfPinned();

      if (cursor >= fullReply.length) {
        timer.cancel();
        setState(() {
          _messages = [
            ..._messages.sublist(0, _messages.length - 1),
            updated,
          ];
          _isStreaming = false;
        });
      }
    });
  }

  void _handleStopStreaming() {
    _streamTimer?.cancel();
    final current = _streamingNotifier?.value;
    setState(() {
      if (current != null && _messages.isNotEmpty) {
        _messages = [
          ..._messages.sublist(0, _messages.length - 1),
          current.copyWith(text: '${current.text}（已中止）'),
        ];
      }
      _isStreaming = false;
    });
  }

  void _handleApproval(String messageId, bool approved) {
    setState(() {
      _messages = _messages.map((m) {
        if (m.id != messageId) return m;
        return m.copyWith(
          approvalState: approved
              ? PaperApprovalState.approved
              : PaperApprovalState.rejected,
          toolStatus: approved
              ? PaperToolStatus.success
              : PaperToolStatus.failed,
        );
      }).toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final approvals = <String, OxChatApproval>{
      if (runtime != null)
        for (final m in runtime.messages)
          if (m.approvalStatus == OxApprovalStatus.pending)
            '${m.id}__approval': ?runtime.approvalFor(m.id),
    };
    return Scaffold(
      backgroundColor: _paperBg,
      resizeToAvoidBottomInset: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: Container(
          decoration: const BoxDecoration(
            color: _paperBg,
            border: Border(bottom: BorderSide(color: _paperBorder)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, size: 20),
                    color: _inkPrimary,
                    tooltip: '返回',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Orioneko 校对助理',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _inkPrimary,
                            fontSize: 13.5,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        ),
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _isStreaming
                                    ? const Color(0xFFB43E2F)
                                    : _pineBlue,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _isStreaming ? '正在撰写回复…' : '在线 · 本地索引已挂载',
                              style: const TextStyle(
                                color: _inkMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search, size: 20),
                    color: _inkPrimary,
                    tooltip: '搜索会话',
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_horiz, size: 20),
                    color: _inkPrimary,
                    tooltip: '更多操作',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                PaperMessageList(
                  scrollController: _scrollController,
                  messages: _messages,
                  streamingNotifier: _streamingNotifier,
                  isStreaming: _isStreaming,
                  onApprove: runtime == null ? (id) => _handleApproval(id, true)
                      : (id) => approvals[id]?.decide(OxApprovalStatus.approved),
                  onReject: runtime == null ? (id) => _handleApproval(id, false)
                      : (id) => approvals[id]?.decide(OxApprovalStatus.rejected),
                ),
                if (_showScrollToBottom)
                  Positioned(
                    right: 20,
                    bottom: 12,
                    child: Material(
                      color: const Color(0xFFFAF7F2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                        side: const BorderSide(color: _paperBorder),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: _jumpToBottomNow,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_downward,
                                size: 14,
                                color: _inkPrimary,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '回到底部',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _inkPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          PaperChatComposer(
            controller: _composerController,
            focusNode: _composerFocus,
            isStreaming: _isStreaming,
            onAttach: () {},
            onSend: _handleSend,
            onStop: _handleStopStreaming,
          ),
        ],
      ),
    );
  }

  List<PaperChatMessage> _buildInitialMessages() {
    return const [
      PaperChatMessage(
        id: 'p_01',
        kind: PaperMessageKind.systemEvent,
        text: '会话已恢复 · 上次保存于 14:22 · 工作区 orioneko-core',
      ),
      PaperChatMessage(
        id: 'p_02',
        kind: PaperMessageKind.user,
        text: '昨天重装依赖后，本地索引守护进程启动时一直报 SQLite WAL 锁冲突，帮我看下原因并清理过期缓存。',
        timestamp: '15:40',
      ),
      PaperChatMessage(
        id: 'p_03',
        kind: PaperMessageKind.thinking,
        text: '先检查 ~/.orioneko/daemon.pid 与 index.db-wal 的占用进程，确认是否为旧进程残留导致的只读锁。\n'
            '如果 PID 对应的进程已不存在，可以安全移除陈旧的 .pid 文件，但不能直接删除 -wal 文件，否则可能丢失最近一次未 checkpoint 的写入。',
      ),
      PaperChatMessage(
        id: 'p_04',
        kind: PaperMessageKind.toolCall,
        toolName: 'fs.stat_locks',
        toolSummary: 'path: ~/.orioneko/index.db*, include_pid: true',
        toolStatus: PaperToolStatus.success,
        text: '',
      ),
      PaperChatMessage(
        id: 'p_05',
        kind: PaperMessageKind.toolResult,
        toolName: 'fs.stat_locks',
        toolSummary: '发现残留 PID 41892（进程已退出），WAL 体积 18.4 MB，共 3 个未合并事务页。',
        fullOutput: 'lock_file: ~/.orioneko/daemon.pid (pid=41892, alive=false)\n'
            'db_file:   ~/.orioneko/index.db (size=142.6 MB)\n'
            'wal_file:  ~/.orioneko/index.db-wal (size=18.4 MB, frames=4612)\n'
            'shm_file:  ~/.orioneko/index.db-shm (size=32.0 KB)',
        text: '',
      ),
      PaperChatMessage(
        id: 'p_06',
        kind: PaperMessageKind.agentMarkdown,
        timestamp: '15:41',
        text: '锁冲突来自昨晚异常退出留下的残留锁文件 `daemon.pid`（原 PID `41892` 已不存在），'
            '并不是数据库损坏。当前 `index.db-wal` 里还有 `18.4 MB` 未合并的事务页，'
            '直接删库会丢掉昨天的文档切片。\n\n'
            '请先通过一次手动 `PASSIVE` checkpoint 把 WAL 写回主库，再清理旧锁：',
        codeLanguage: 'sql',
        codeSnippet: 'PRAGMA busy_timeout = 3000;\n'
            'PRAGMA wal_checkpoint(TRUNCATE);\n'
            'PRAGMA integrity_check;',
      ),
      PaperChatMessage(
        id: 'p_07',
        kind: PaperMessageKind.user,
        text: 'checkpoint 跑通了，返回 ok。顺便帮我把 ~/.orioneko/snapshots 下超过 30 天的旧快照清掉，腾点空间。',
        timestamp: '15:43',
      ),
      PaperChatMessage(
        id: 'p_08',
        kind: PaperMessageKind.toolCall,
        toolName: 'storage.scan_snapshots',
        toolSummary: 'dir: ~/.orioneko/snapshots, older_than_days: 30',
        toolStatus: PaperToolStatus.success,
        text: '',
      ),
      PaperChatMessage(
        id: 'p_09',
        kind: PaperMessageKind.toolResult,
        toolName: 'storage.scan_snapshots',
        toolSummary: '扫描到 19 个过期快照目录，合计占用 2.37 GB。',
        fullOutput: '2026-09-18_build_8812  412 MB\n'
            '2026-09-24_build_8845  628 MB\n'
            '2026-10-03_build_8901  1.33 GB (17 sub-archives)',
        text: '',
      ),
      PaperChatMessage(
        id: 'p_10',
        kind: PaperMessageKind.approval,
        approvalTitle: '删除 19 个历史快照目录（不可撤销）',
        approvalCommand: 'rm -rf ~/.orioneko/snapshots/2026-09-* ~/.orioneko/snapshots/2026-10-03_*',
        approvalImpact: '将永久释放 2.37 GB 磁盘空间，回滚点将仅保留最近 30 天记录。',
        toolStatus: PaperToolStatus.pendingApproval,
        text: '',
      ),
    ];
  }
}
