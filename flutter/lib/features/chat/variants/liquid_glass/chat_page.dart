import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'runtime_projection.dart';
import 'widgets/chat_composer.dart';
import 'widgets/message_list.dart';

enum GlassMessageKind {
  user,
  agentMarkdown,
  thinking,
  toolCall,
  toolResult,
  approval,
  systemEvent,
}

enum GlassToolStatus { running, success, failed, pendingApproval }

enum GlassApprovalState { pending, approved, rejected }

@immutable
class GlassChatMessage {
  const GlassChatMessage({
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
    this.approvalState = GlassApprovalState.pending,
  });

  final String id;
  final GlassMessageKind kind;
  final String text;
  final String? timestamp;
  final String? codeLanguage;
  final String? codeSnippet;
  final String? toolName;
  final String? toolSummary;
  final GlassToolStatus? toolStatus;
  final String? fullOutput;
  final String? approvalTitle;
  final String? approvalCommand;
  final String? approvalImpact;
  final GlassApprovalState approvalState;

  GlassChatMessage copyWith({
    String? text,
    GlassToolStatus? toolStatus,
    GlassApprovalState? approvalState,
  }) {
    return GlassChatMessage(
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

class LiquidGlassChatPage extends StatefulWidget {
  const LiquidGlassChatPage({super.key, this.runtime});

  /// 真实会话数据层。传入后消息与发送都由它驱动；
  /// 为空时保留本地演示行为。
  final OxChatRuntimeController? runtime;

  @override
  State<LiquidGlassChatPage> createState() => _LiquidGlassChatPageState();
}

class _LiquidGlassChatPageState extends State<LiquidGlassChatPage> {
  static const Color _canvasBg = Color(0xFF0B0F17);
  static const Color _textPrimary = Color(0xFFF2F5F9);
  static const Color _textMuted = Color(0xFF94A3B8);
  static const Color _iceCyan = Color(0xFF7DD3FC);

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  late List<GlassChatMessage> _messages;
  ValueNotifier<GlassChatMessage>? _streamingNotifier;
  Timer? _streamTimer;
  bool _isStreaming = false;
  bool _isPinnedToBottom = true;
  bool _showScrollToBottom = false;

  /// 距离底部 <= 48.0px 视为处于跟随区；用户上翻超出该阈值后不再强行拽回底部。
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
    final projected = projectGlassRuntimeMessages(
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

    final userMsg = GlassChatMessage(
      id: 'g_${DateTime.now().microsecondsSinceEpoch}',
      kind: GlassMessageKind.user,
      text: text,
      timestamp: '15:48',
    );
    final replyInit = GlassChatMessage(
      id: 'g_${DateTime.now().microsecondsSinceEpoch + 1}',
      kind: GlassMessageKind.agentMarkdown,
      text: '',
      timestamp: '15:48',
    );

    _streamingNotifier?.dispose();
    _streamingNotifier = ValueNotifier<GlassChatMessage>(replyInit);

    setState(() {
      _messages = [..._messages, userMsg, replyInit];
      _isStreaming = true;
      _isPinnedToBottom = true;
      _showScrollToBottom = false;
    });
    _scrollToBottomIfPinned();

    const fullReply =
        '已同步更新本地工作区索引策略。建议把热数据缓存保留在内存页中，'
        '仅对超过 7 天的只读切片启用 Zstd 压缩归档。';
    int cursor = 0;
    _streamTimer?.cancel();
    _streamTimer = Timer.periodic(const Duration(milliseconds: 32), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      cursor = (cursor + 4).clamp(0, fullReply.length);
      final updated = replyInit.copyWith(text: fullReply.substring(0, cursor));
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
          current.copyWith(text: '${current.text}（已停止）'),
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
              approved ? GlassApprovalState.approved : GlassApprovalState.rejected,
          toolStatus:
              approved ? GlassToolStatus.success : GlassToolStatus.failed,
        );
      }).toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: _canvasBg,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // 低饱和光学折射环境底，不用高饱和彩色 glow
          Positioned(
            top: -120,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 320,
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF1E3A5F).withValues(alpha: 0.35),
                      _canvasBg.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // 底层：消息流
          Positioned.fill(
            child: GlassMessageList(
              scrollController: _scrollController,
              topInset: topPadding + 64,
              messages: _messages,
              streamingNotifier: _streamingNotifier,
              isStreaming: _isStreaming,
              onApprove: (id) => _handleApproval(id, true),
              onReject: (id) => _handleApproval(id, false),
            ),
          ),
          // 顶层：悬浮玻璃顶栏
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: OxGlassSurface(
              blurSigma: 22,
              saturation: 1.25,
              borderRadius: BorderRadius.zero,
              tintColor: const Color(0xFF131926).withValues(alpha: 0.68),
              fallbackColor: const Color(0xFF131926).withValues(alpha: 0.92),
              borderColor: Colors.white.withValues(alpha: 0.10),
              borderWidth: 0.8,
              innerHighlightColor: Colors.white.withValues(alpha: 0.08),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 54,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                          color: _textPrimary,
                          tooltip: '返回',
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Orioneko Spatial',
                                style: TextStyle(
                                  color: _textPrimary,
                                  fontSize: 13.5,
                                  height: 1.1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: _isStreaming
                                          ? const Color(0xFFF59E0B)
                                          : _iceCyan,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _isStreaming ? '正在生成回复' : '在线 · 实时索引同步',
                                    style: const TextStyle(
                                      color: _textMuted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.search, size: 20),
                          color: _textPrimary,
                          tooltip: '搜索',
                          onPressed: () {},
                        ),
                        IconButton(
                          icon: const Icon(Icons.more_horiz, size: 20),
                          color: _textPrimary,
                          tooltip: '更多',
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 顶层：回到底部悬浮胶囊
          if (_showScrollToBottom)
            Positioned(
              right: 18,
              bottom: 96,
              child: GestureDetector(
                onTap: _jumpToBottomNow,
                child: OxGlassSurface(
                  blurSigma: 18,
                  saturation: 1.2,
                  borderRadius: BorderRadius.circular(18),
                  tintColor: const Color(0xFF1A2333).withValues(alpha: 0.72),
                  fallbackColor: const Color(0xFF1A2333).withValues(alpha: 0.94),
                  borderColor: Colors.white.withValues(alpha: 0.16),
                  borderWidth: 0.8,
                  innerHighlightColor: Colors.white.withValues(alpha: 0.12),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.arrow_downward_rounded,
                          size: 14,
                          color: _iceCyan,
                        ),
                        SizedBox(width: 4),
                        Text(
                          '回到底部',
                          style: TextStyle(
                            fontSize: 12,
                            color: _textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // 顶层：悬浮输入胶囊
          Positioned(
            left: 12,
            right: 12,
            bottom: 0,
            child: GlassChatComposer(
              controller: _composerController,
              focusNode: _composerFocus,
              isStreaming: _isStreaming,
              onAttach: () {},
              onSend: _handleSend,
              onStop: _handleStopStreaming,
            ),
          ),
        ],
      ),
    );
  }

  List<GlassChatMessage> _buildInitialMessages() {
    return const [
      GlassChatMessage(
        id: 'g_01',
        kind: GlassMessageKind.systemEvent,
        text: '会话已恢复 · 同步节点 sin-edge-04',
      ),
      GlassChatMessage(
        id: 'g_02',
        kind: GlassMessageKind.user,
        text: '把最近 7 天的对话归档导出成 Parquet，顺便检查一下压缩率。',
        timestamp: '15:39',
      ),
      GlassChatMessage(
        id: 'g_03',
        kind: GlassMessageKind.thinking,
        text: '先统计近 7 天 messages 表的总行数与平均单条字节数，确认是否需要按 session_id 分区写入。\n'
            '采用 Zstd level 6 兼顾导出速度与体积。',
      ),
      GlassChatMessage(
        id: 'g_04',
        kind: GlassMessageKind.toolCall,
        toolName: 'archive.export_parquet',
        toolSummary: 'window: 7d, codec: zstd(6), partition: session_id',
        toolStatus: GlassToolStatus.success,
        text: '',
      ),
      GlassChatMessage(
        id: 'g_05',
        kind: GlassMessageKind.toolResult,
        toolName: 'archive.export_parquet',
        toolSummary: '已导出 12,480 条记录，原始 46.8 MB 压缩至 8.9 MB（压缩率 81.0%）。',
        fullOutput: 'output_path: /Volumes/Archive/orioneko_20261114.parquet\n'
            'row_groups: 4 | rows: 12480\n'
            'raw_bytes: 49,073,356 | zstd_bytes: 9,332,326',
        text: '',
      ),
      GlassChatMessage(
        id: 'g_06',
        kind: GlassMessageKind.agentMarkdown,
        timestamp: '15:40',
        text: '导出已完成，文件保存在 `/Volumes/Archive/orioneko_20261114.parquet`，'
            '共 `12,480` 条消息，体积从 `46.8 MB` 压缩至 `8.9 MB`。\n\n'
            '可用 DuckDB 直接校验列结构与空值比例：',
        codeLanguage: 'sql',
        codeSnippet: "SELECT count(*) AS total, min(created_at) AS earliest\n"
            "FROM read_parquet('/Volumes/Archive/orioneko_20261114.parquet');",
      ),
      GlassChatMessage(
        id: 'g_07',
        kind: GlassMessageKind.user,
        text: '校验没问题，把本地 SQLite 里已归档的那批旧消息清掉吧。',
        timestamp: '15:42',
      ),
      GlassChatMessage(
        id: 'g_08',
        kind: GlassMessageKind.toolCall,
        toolName: 'db.prune_archived',
        toolSummary: 'before: 2026-11-07T00:00:00Z, vacuum: true',
        toolStatus: GlassToolStatus.pendingApproval,
        text: '',
      ),
      GlassChatMessage(
        id: 'g_09',
        kind: GlassMessageKind.approval,
        approvalTitle: '清理本地库中已归档的 12,480 条历史消息',
        approvalCommand: 'DELETE FROM messages WHERE created_at < "2026-11-07" AND archived = 1; VACUUM;',
        approvalImpact: '本地数据库将不可逆移除这批记录（已备份至 Parquet），VACUUM 期间将短暂锁表约 1.2 秒。',
        toolStatus: GlassToolStatus.pendingApproval,
        text: '',
      ),
      GlassChatMessage(
        id: 'g_10',
        kind: GlassMessageKind.systemEvent,
        text: '等待用户确认高危操作',
      ),
    ];
  }
}
