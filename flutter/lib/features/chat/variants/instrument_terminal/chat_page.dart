import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'runtime_projection.dart';
import 'widgets/chat_composer.dart';
import 'widgets/message_list.dart';

enum TermMessageKind {
  user,
  agentMarkdown,
  thinking,
  toolCall,
  toolResult,
  approval,
  systemEvent,
}

enum TermToolStatus { running, success, failed, pendingApproval }

enum TermApprovalState { pending, approved, rejected }

@immutable
class TermChatMessage {
  const TermChatMessage({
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
    this.approvalState = TermApprovalState.pending,
  });

  final String id;
  final TermMessageKind kind;
  final String text;
  final String? timestamp;
  final String? codeLanguage;
  final String? codeSnippet;
  final String? toolName;
  final String? toolSummary;
  final TermToolStatus? toolStatus;
  final String? fullOutput;
  final String? approvalTitle;
  final String? approvalCommand;
  final String? approvalImpact;
  final TermApprovalState approvalState;

  TermChatMessage copyWith({
    String? text,
    TermToolStatus? toolStatus,
    TermApprovalState? approvalState,
  }) {
    return TermChatMessage(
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

class InstrumentTerminalChatPage extends StatefulWidget {
  const InstrumentTerminalChatPage({super.key, this.runtime});

  /// 真实会话数据层。传入后消息与发送都由它驱动；
  /// 为空时保留本地演示行为。
  final OxChatRuntimeController? runtime;

  @override
  State<InstrumentTerminalChatPage> createState() =>
      _InstrumentTerminalChatPageState();
}

class _InstrumentTerminalChatPageState
    extends State<InstrumentTerminalChatPage> {
  static const Color _bg = Color(0xFF0E1114);
  static const Color _panel = Color(0xFF161B20);
  static const Color _border = Color(0xFF28303A);
  static const Color _textPrimary = Color(0xFFE6EDF3);
  static const Color _textMuted = Color(0xFF7D8590);
  static const Color _signalBlue = Color(0xFF58A6FF);
  static const Color _signalAmber = Color(0xFFD29922);

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  late List<TermChatMessage> _messages;
  ValueNotifier<TermChatMessage>? _streamingNotifier;
  Timer? _streamTimer;
  bool _isStreaming = false;
  bool _isPinnedToBottom = true;
  bool _showScrollToBottom = false;

  /// 距离底部 <= 48.0px 视为处于自动跟随区；上翻超出阈值则锁住当前阅读位置。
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
    final projected = projectTermRuntimeMessages(
      rt.messagesOf(rt.activeSessionId),
    );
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
    final pos = _scrollController.position;
    final pinned = (pos.maxScrollExtent - pos.pixels) <= _autoFollowThreshold;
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
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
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

    final userMsg = TermChatMessage(
      id: 't_${DateTime.now().microsecondsSinceEpoch}',
      kind: TermMessageKind.user,
      text: text,
      timestamp: '15:48:12',
    );
    final replyInit = TermChatMessage(
      id: 't_${DateTime.now().microsecondsSinceEpoch + 1}',
      kind: TermMessageKind.agentMarkdown,
      text: '',
      timestamp: '15:48:13',
    );

    _streamingNotifier?.dispose();
    _streamingNotifier = ValueNotifier<TermChatMessage>(replyInit);

    setState(() {
      _messages = [..._messages, userMsg, replyInit];
      _isStreaming = true;
      _isPinnedToBottom = true;
      _showScrollToBottom = false;
    });
    _scrollToBottomIfPinned();

    const fullText =
        '已将网关超时窗口调整为 3000ms，并确认 `orioneko-daemon` 监听在 `127.0.0.1:9420`。'
        '若下游仍偶发 ECONNRESET，建议开启连接池健康探针。';
    int cursor = 0;
    _streamTimer?.cancel();
    _streamTimer = Timer.periodic(const Duration(milliseconds: 30), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      cursor = (cursor + 5).clamp(0, fullText.length);
      final updated = replyInit.copyWith(text: fullText.substring(0, cursor));
      _streamingNotifier?.value = updated;
      _scrollToBottomIfPinned();

      if (cursor >= fullText.length) {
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
          current.copyWith(text: '${current.text} [SIGINT]'),
        ];
      }
      _isStreaming = false;
    });
  }

  void _handleApproval(String id, bool approved) {
    setState(() {
      _messages = _messages.map((m) {
        if (m.id != id) return m;
        return m.copyWith(
          approvalState:
              approved ? TermApprovalState.approved : TermApprovalState.rejected,
          toolStatus:
              approved ? TermToolStatus.success : TermToolStatus.failed,
        );
      }).toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      resizeToAvoidBottomInset: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(52),
        child: Container(
          decoration: const BoxDecoration(
            color: _panel,
            border: Border(bottom: BorderSide(color: _border)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, size: 19),
                    color: _textPrimary,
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
                          'ORIONEKO-OPS // NODE-02',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 13,
                            height: 1.1,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _isStreaming ? _signalAmber : _signalBlue,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                              _isStreaming
                                  ? 'STATE: STREAMING'
                                  : 'STATE: READY · 127.0.0.1:9420',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _textMuted,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search, size: 19),
                    color: _textPrimary,
                    tooltip: '搜索日志',
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert, size: 19),
                    color: _textPrimary,
                    tooltip: '更多选项',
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
                TermMessageList(
                  scrollController: _scrollController,
                  messages: _messages,
                  streamingNotifier: _streamingNotifier,
                  isStreaming: _isStreaming,
                  onApprove: (id) => _handleApproval(id, true),
                  onReject: (id) => _handleApproval(id, false),
                ),
                if (_showScrollToBottom)
                  Positioned(
                    right: 16,
                    bottom: 12,
                    child: Material(
                      color: _panel,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                        side: const BorderSide(color: _signalBlue),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(3),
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
                                Icons.vertical_align_bottom,
                                size: 14,
                                color: _signalBlue,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'TAIL',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                  color: _signalBlue,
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
          TermChatComposer(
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

  List<TermChatMessage> _buildInitialMessages() {
    return const [
      TermChatMessage(
        id: 't_01',
        kind: TermMessageKind.systemEvent,
        text: 'SESSION RESTORED // 2026-11-14 15:36:04 +0800',
      ),
      TermChatMessage(
        id: 't_02',
        kind: TermMessageKind.user,
        text: '排查下 9420 端口为什么被占用，顺便把旧的 systemd unit 重载一下。',
        timestamp: '15:36:18',
      ),
      TermChatMessage(
        id: 't_03',
        kind: TermMessageKind.thinking,
        text: '调用 lsof/ss 查询 9420 TCP 监听进程，判断是旧版 orioneko-daemon 还是调试遗留的 socat 转发。\n'
            '如果是孤儿进程占用，需先确认其启动时间与命令行参数，再决定是否发 SIGTERM。',
      ),
      TermChatMessage(
        id: 't_04',
        kind: TermMessageKind.toolCall,
        toolName: 'net.inspect_port',
        toolSummary: 'port=9420 proto=tcp',
        toolStatus: TermToolStatus.success,
        text: '',
      ),
      TermChatMessage(
        id: 't_05',
        kind: TermMessageKind.toolResult,
        toolName: 'net.inspect_port',
        toolSummary: 'PID 18204 (orioneko-daemon-v0.8) 占用 *:9420，已运行 19 小时。',
        fullOutput: 'COMMAND            PID   USER   FD   TYPE  DEVICE SIZE/OFF NODE NAME\n'
            'orioneko-daemon  18204  admin   11u  IPv4  914820      0t0  TCP 127.0.0.1:9420 (LISTEN)\n'
            'uptime: 19h 14m 08s | rss: 64.2 MB',
        text: '',
      ),
      TermChatMessage(
        id: 't_06',
        kind: TermMessageKind.agentMarkdown,
        timestamp: '15:36:25',
        text: '端口被昨天手动启动的旧版二进制 `orioneko-daemon`（PID `18204`，RSS `64.2 MB`）占用，'
            '导致 systemd 拉起新实例时 bind 失败。\n\n'
            '先平滑终止该孤儿进程，再执行 daemon-reload：',
        codeLanguage: 'bash',
        codeSnippet: 'kill -TERM 18204\n'
            'systemctl --user daemon-reload\n'
            'systemctl --user restart orioneko-daemon.service',
      ),
      TermChatMessage(
        id: 't_07',
        kind: TermMessageKind.user,
        text: '直接帮我执行重启吧，顺便确认新实例状态。',
        timestamp: '15:37:02',
      ),
      TermChatMessage(
        id: 't_08',
        kind: TermMessageKind.toolCall,
        toolName: 'sys.service_restart',
        toolSummary: 'unit=orioneko-daemon.service kill_pid=18204',
        toolStatus: TermToolStatus.pendingApproval,
        text: '',
      ),
      TermChatMessage(
        id: 't_09',
        kind: TermMessageKind.approval,
        approvalTitle: '终止旧进程并重启用户级服务',
        approvalCommand: 'kill -TERM 18204 && systemctl --user restart orioneko-daemon.service',
        approvalImpact: '会中断当前 9420 端口上的 2 个本地长连接，预计恢复耗时 < 800ms。',
        toolStatus: TermToolStatus.pendingApproval,
        text: '',
      ),
      TermChatMessage(
        id: 't_10',
        kind: TermMessageKind.systemEvent,
        text: 'HEARTBEAT OK // LATENCY 11ms',
      ),
    ];
  }
}
