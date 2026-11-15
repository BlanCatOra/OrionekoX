import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';

enum OxApprovalStatus { pending, approved, rejected, timeout }

enum OxStreamPhase { idle, streaming, reconnecting, error }

enum OxAttachmentKind { image, file, audio }

enum OxExportFormat { markdown, json }

@immutable
class OxChatAttachment {
  const OxChatAttachment({
    required this.id,
    required this.name,
    required this.kind,
    required this.sizeLabel,
    this.durationLabel,
  });

  final String id;
  final String name;
  final OxAttachmentKind kind;
  final String sizeLabel;
  final String? durationLabel;
}

@immutable
class OxToolCallTrace {
  const OxToolCallTrace({
    required this.id,
    required this.toolName,
    required this.argsSummary,
    required this.outputSummary,
    required this.durationMs,
    required this.success,
  });

  final String id;
  final String toolName;
  final String argsSummary;
  final String outputSummary;
  final int durationMs;
  final bool success;
}

class OxChatSessionMeta {
  OxChatSessionMeta({
    required this.id,
    required this.title,
    required this.agentId,
    required this.updatedAt,
  });

  final String id;
  String title;
  final String agentId;
  final String updatedAt;
}

class OxChatMessage {
  OxChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.rawMarkdown = '',
    this.thinkingText = '',
    this.toolChain = const <OxToolCallTrace>[],
    this.attachments = const <OxChatAttachment>[],
    this.approvalStatus,
    this.branches = const <String>[],
    this.branchIndex = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.latencyMs = 0,
    this.timestampLabel = '刚刚',
  });

  final String id;
  final bool isUser;
  String text;
  String rawMarkdown;
  String thinkingText;
  final List<OxToolCallTrace> toolChain;
  final List<OxChatAttachment> attachments;
  OxApprovalStatus? approvalStatus;
  List<String> branches;
  int branchIndex;
  final int inputTokens;
  final int outputTokens;
  final int latencyMs;
  final String timestampLabel;
}

class OxChatRuntimeController extends ChangeNotifier {
  OxStreamPhase phase = OxStreamPhase.idle;
  String activeSessionId = 's_main';
  String? highlightedMessageId;
  bool multiSelect = false;
  final Set<String> selectedIds = <String>{};
  final Map<String, String> _drafts = <String, String>{
    's_main': '',
    's_life': '帮我整理今天的待办',
  };
  final Map<String, List<OxChatMessage>> _sessionMessages =
      <String, List<OxChatMessage>>{};
  final List<OxChatSessionMeta> sessions = <OxChatSessionMeta>[
    OxChatSessionMeta(
      id: 's_main',
      title: '设计令牌与窄屏核验',
      agentId: 'architect',
      updatedAt: '19:18',
    ),
    OxChatSessionMeta(
      id: 's_life',
      title: '生活模块联动草案',
      agentId: 'researcher',
      updatedAt: '昨天',
    ),
  ];

  final OxChatStreamService _streamService = OxChatStreamService();
  Timer? _streamTimer;
  OxChatMessage? _streamingTarget;
  String _streamingFullText = '';
  int _streamingCursor = 0;

  OxChatRuntimeController() {
    _sessionMessages['s_main'] = <OxChatMessage>[
      OxChatMessage(
        id: 'm1',
        isUser: true,
        text: '核对 ox_tokens.dart 与 360dp 窄屏顶栏高度，并附上测试截图与录音说明。',
        rawMarkdown: '核对 `ox_tokens.dart` 与 **360dp** 窄屏顶栏高度。',
        attachments: const <OxChatAttachment>[
          OxChatAttachment(
            id: 'att1',
            name: '360dp_layout_check.png',
            kind: OxAttachmentKind.image,
            sizeLabel: '420 KB · 360×800',
          ),
          OxChatAttachment(
            id: 'att2',
            name: 'voice_note_1912.m4a',
            kind: OxAttachmentKind.audio,
            sizeLabel: '180 KB',
            durationLabel: '00:28',
          ),
        ],
        inputTokens: 128,
        timestampLabel: '19:12',
      ),
      OxChatMessage(
        id: 'm2',
        isUser: false,
        thinkingText:
            '1. 读取 lib/core/design_tokens/ox_tokens.dart\n2. 核对 topBarHeight = 56.0 与 topBarTitle = 14.0\n3. 运行 flutter analyze 确认零告警',
        text: '已完成核验：顶栏 56dp、标题 14sp，Row 文本均已包裹 Expanded，无横向或纵向溢出。',
        rawMarkdown:
            '### 核验结论\n- 顶栏高度：`56dp`\n- 标题字号：`14sp`（行高 `1.2`）\n- `Row` 内文本均已包裹 `Expanded`',
        toolChain: const <OxToolCallTrace>[
          OxToolCallTrace(
            id: 'tc1',
            toolName: 'workspace_reader',
            argsSummary: 'path=lib/core/design_tokens/ox_tokens.dart',
            outputSummary: '132 lines verified',
            durationMs: 36,
            success: true,
          ),
          OxToolCallTrace(
            id: 'tc2',
            toolName: 'flutter_analyze',
            argsSummary: 'target=lib/app',
            outputSummary: 'No issues found',
            durationMs: 420,
            success: true,
          ),
        ],
        attachments: const <OxChatAttachment>[
          OxChatAttachment(
            id: 'att3',
            name: 'analyze_report.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '2.4 KB',
          ),
        ],
        approvalStatus: OxApprovalStatus.pending,
        branches: const <String>[
          '已完成核验：顶栏 56dp、标题 14sp，Row 文本均已包裹 Expanded，无横向或纵向溢出。',
          '简版结论：360dp 窄屏与 material_ui 导入检查全部通过，可以直接落地。',
        ],
        inputTokens: 1420,
        outputTokens: 386,
        latencyMs: 1840,
        timestampLabel: '19:13',
      ),
    ];
    _sessionMessages['s_life'] = <OxChatMessage>[
      OxChatMessage(
        id: 'lm1',
        isUser: true,
        text: '把今天的阅读批注整理成一条待办事项。',
        rawMarkdown: '把今天的阅读批注整理成一条待办事项。',
        inputTokens: 42,
        timestampLabel: '昨天',
      ),
    ];
  }

  List<OxChatMessage> get messages =>
      _sessionMessages[activeSessionId] ?? <OxChatMessage>[];

  OxChatSessionMeta get activeSession => sessions.firstWhere(
        (s) => s.id == activeSessionId,
        orElse: () => sessions.first,
      );

  String get currentDraft => _drafts[activeSessionId] ?? '';

  void saveDraft(String text) {
    _drafts[activeSessionId] = text;
  }

  void createSession(String title) {
    final id = 's_${DateTime.now().millisecondsSinceEpoch}';
    sessions.insert(
      0,
      OxChatSessionMeta(
        id: id,
        title: title.trim().isEmpty ? '新会话' : title.trim(),
        agentId: 'architect',
        updatedAt: '刚刚',
      ),
    );
    _sessionMessages[id] = <OxChatMessage>[];
    activeSessionId = id;
    highlightedMessageId = null;
    multiSelect = false;
    selectedIds.clear();
    notifyListeners();
  }

  void switchSession(String id) {
    if (activeSessionId == id) return;
    activeSessionId = id;
    highlightedMessageId = null;
    multiSelect = false;
    selectedIds.clear();
    notifyListeners();
  }

  void renameActiveSession(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    activeSession.title = trimmed;
    notifyListeners();
  }

  void deleteSession(String id) {
    if (sessions.length <= 1) return;
    sessions.removeWhere((s) => s.id == id);
    _sessionMessages.remove(id);
    _drafts.remove(id);
    if (activeSessionId == id) {
      activeSessionId = sessions.first.id;
    }
    notifyListeners();
  }

  void sendStreaming(String prompt) {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;
    final list = _sessionMessages.putIfAbsent(
      activeSessionId,
      () => <OxChatMessage>[],
    );
    list.add(
      OxChatMessage(
        id: 'u_${DateTime.now().millisecondsSinceEpoch}',
        isUser: true,
        text: trimmed,
        rawMarkdown: trimmed,
        inputTokens: trimmed.length * 2,
      ),
    );
    final reply = OxChatMessage(
      id: 'a_${DateTime.now().millisecondsSinceEpoch}',
      isUser: false,
      thinkingText: '正在检索上下文切片与关联记忆…',
      text: '',
      inputTokens: 960,
      outputTokens: 64,
      latencyMs: 920,
    );
    list.add(reply);
    _drafts[activeSessionId] = '';
    _streamingTarget = reply;
    _streamingFullText = '已收到：「$trimmed」。流式输出逐字符追加中，支持随时中断或断线重连恢复。';
    _streamingCursor = 0;
    _runStreamLoop();
  }

  void _runStreamLoop() {
    phase = OxStreamPhase.streaming;
    notifyListeners();
    _streamTimer?.cancel();
    _streamTimer = Timer.periodic(const Duration(milliseconds: 35), (timer) {
      final target = _streamingTarget;
      if (target == null) {
        timer.cancel();
        phase = OxStreamPhase.idle;
        notifyListeners();
        return;
      }
      _streamingCursor += 1;
      if (_streamingCursor >= _streamingFullText.length) {
        target.text = _streamingFullText;
        target.rawMarkdown = _streamingFullText;
        target.branches = <String>[_streamingFullText];
        phase = OxStreamPhase.idle;
        _streamingTarget = null;
        timer.cancel();
      } else {
        target.text = _streamingFullText.substring(0, _streamingCursor);
      }
      notifyListeners();
    });
  }

  void simulateDisconnect() {
    if (phase != OxStreamPhase.streaming) return;
    _streamTimer?.cancel();
    phase = OxStreamPhase.reconnecting;
    notifyListeners();
  }

  void reconnectStream() {
    if (phase != OxStreamPhase.reconnecting || _streamingTarget == null) return;
    _runStreamLoop();
  }

  /// 发起真实 SSE 流式请求，晚回或切会话后的增量按原 sessionId 归档。
  Future<void> sendLiveSse({
    required Uri endpoint,
    required Map<String, String> headers,
    required String prompt,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;
    final originSessionId = activeSessionId;
    final list = _sessionMessages.putIfAbsent(
      originSessionId,
      () => <OxChatMessage>[],
    );
    list.add(
      OxChatMessage(
        id: 'u_\${DateTime.now().millisecondsSinceEpoch}',
        isUser: true,
        text: trimmed,
        rawMarkdown: trimmed,
      ),
    );
    final reply = OxChatMessage(
      id: 'a_\${DateTime.now().millisecondsSinceEpoch}',
      isUser: false,
      text: '',
    );
    list.add(reply);
    phase = OxStreamPhase.streaming;
    notifyListeners();

    await _streamService.streamCompletion(
      endpoint: endpoint,
      headers: headers,
      body: <String, dynamic>{
        'stream': true,
        'messages': <Map<String, String>>[
          <String, String>{'role': 'user', 'content': trimmed},
        ],
      },
      sessionId: originSessionId,
      onDelta: (targetSid, delta) {
        final targetList = _sessionMessages[targetSid];
        if (targetList == null) return;
        reply.text += delta;
        reply.rawMarkdown = reply.text;
        notifyListeners();
      },
      onDone: (_) {
        phase = OxStreamPhase.idle;
        notifyListeners();
      },
      onError: (_, err) {
        phase = OxStreamPhase.error;
        if (reply.text.isEmpty) {
          reply.text = err;
        }
        notifyListeners();
      },
    );
  }

  void stopStream() {
    _streamTimer?.cancel();
    _streamService.stop();
    phase = OxStreamPhase.idle;
    _streamingTarget = null;
    notifyListeners();
  }

  void resolveApproval(String msgId, OxApprovalStatus status) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    messages[idx].approvalStatus = status;
    notifyListeners();
  }

  void editMessage(String msgId, String newText) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1 || newText.trim().isEmpty) return;
    messages[idx].text = newText.trim();
    messages[idx].rawMarkdown = newText.trim();
    notifyListeners();
  }

  void regenerateMessage(String msgId) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    final msg = messages[idx];
    final nextVersion =
        '重新生成版本 #${msg.branches.length + 1}：已基于当前上下文重算结论，耗时 1.12s。';
    msg.branches = <String>[...msg.branches, nextVersion];
    msg.branchIndex = msg.branches.length - 1;
    msg.text = nextVersion;
    msg.rawMarkdown = nextVersion;
    notifyListeners();
  }

  void selectBranch(String msgId, int index) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    final msg = messages[idx];
    if (index < 0 || index >= msg.branches.length) return;
    msg.branchIndex = index;
    msg.text = msg.branches[index];
    notifyListeners();
  }

  void deleteMessage(String msgId) {
    messages.removeWhere((m) => m.id == msgId);
    selectedIds.remove(msgId);
    notifyListeners();
  }

  void enterMultiSelect(String initialId) {
    multiSelect = true;
    selectedIds.add(initialId);
    notifyListeners();
  }

  void toggleSelect(String id) {
    selectedIds.contains(id) ? selectedIds.remove(id) : selectedIds.add(id);
    notifyListeners();
  }

  void selectAll() {
    selectedIds.addAll(messages.map((m) => m.id));
    notifyListeners();
  }

  void clearMultiSelect() {
    multiSelect = false;
    selectedIds.clear();
    notifyListeners();
  }

  void deleteSelected() {
    messages.removeWhere((m) => selectedIds.contains(m.id));
    clearMultiSelect();
  }

  void highlightMessage(String msgId) {
    highlightedMessageId = msgId;
    notifyListeners();
  }

  String exportMessages(OxExportFormat format, {bool selectedOnly = false}) {
    final source = selectedOnly
        ? messages.where((m) => selectedIds.contains(m.id)).toList()
        : messages;
    if (format == OxExportFormat.markdown) {
      return source
          .map((m) => '### ${m.isUser ? 'User' : 'Agent'} (${m.timestampLabel})\n${m.rawMarkdown.isEmpty ? m.text : m.rawMarkdown}')
          .join('\n\n');
    }
    final items = source
        .map((m) =>
            '{"id":"${m.id}","role":"${m.isUser ? 'user' : 'assistant'}","tokens":${m.inputTokens + m.outputTokens},"text":"${m.text.replaceAll('"', '\\"')}"}')
        .join(',');
    return '{"session":"${activeSession.title}","messages":[$items]}';
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    super.dispose();
  }
}
