import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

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

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'kind': kind.name,
        'sizeLabel': sizeLabel,
        if (durationLabel != null) 'durationLabel': durationLabel,
      };

  factory OxChatAttachment.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String? ?? 'file';
    final kind = OxAttachmentKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => OxAttachmentKind.file,
    );
    return OxChatAttachment(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      kind: kind,
      sizeLabel: json['sizeLabel'] as String? ?? '',
      durationLabel: json['durationLabel'] as String?,
    );
  }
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

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'toolName': toolName,
        'argsSummary': argsSummary,
        'outputSummary': outputSummary,
        'durationMs': durationMs,
        'success': success,
      };

  factory OxToolCallTrace.fromJson(Map<String, dynamic> json) {
    return OxToolCallTrace(
      id: json['id'] as String? ?? '',
      toolName: json['toolName'] as String? ?? '',
      argsSummary: json['argsSummary'] as String? ?? '',
      outputSummary: json['outputSummary'] as String? ?? '',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      success: json['success'] as bool? ?? true,
    );
  }
}

class OxChatSessionMeta {
  OxChatSessionMeta({
    required this.id,
    required this.title,
    required this.agentId,
    required this.updatedAt,
    this.modelOverride = '',
  });

  final String id;
  String title;
  String agentId;
  String updatedAt;
  String modelOverride;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'agentId': agentId,
        'updatedAt': updatedAt,
        'modelOverride': modelOverride,
      };

  factory OxChatSessionMeta.fromJson(Map<String, dynamic> json) {
    return OxChatSessionMeta(
      id: json['id'] as String? ?? 's_main',
      title: json['title'] as String? ?? '新会话',
      agentId: json['agentId'] as String? ?? 'ox',
      updatedAt: json['updatedAt'] as String? ?? '刚刚',
      modelOverride: json['modelOverride'] as String? ?? '',
    );
  }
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
    this.deliveryState = 'sent',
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
  /// 'streaming' | 'sent' | 'interrupted' | 'failed'
  String deliveryState;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'isUser': isUser,
        'text': text,
        'rawMarkdown': rawMarkdown,
        'thinkingText': thinkingText,
        'toolChain': toolChain.map((t) => t.toJson()).toList(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        if (approvalStatus != null) 'approvalStatus': approvalStatus!.name,
        'branches': branches,
        'branchIndex': branchIndex,
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
        'latencyMs': latencyMs,
        'timestampLabel': timestampLabel,
        'deliveryState': deliveryState,
      };

  factory OxChatMessage.fromJson(Map<String, dynamic> json) {
    final approvalName = json['approvalStatus'] as String?;
    OxApprovalStatus? approval;
    if (approvalName != null) {
      approval = OxApprovalStatus.values.firstWhere(
        (s) => s.name == approvalName,
        orElse: () => OxApprovalStatus.pending,
      );
    }
    final rawDelivery = json['deliveryState'] as String? ?? 'sent';
    return OxChatMessage(
      id: json['id'] as String? ?? '',
      isUser: json['isUser'] as bool? ?? false,
      text: json['text'] as String? ?? '',
      rawMarkdown: json['rawMarkdown'] as String? ?? '',
      thinkingText: json['thinkingText'] as String? ?? '',
      toolChain: (json['toolChain'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(OxToolCallTrace.fromJson)
              .toList() ??
          const <OxToolCallTrace>[],
      attachments: (json['attachments'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(OxChatAttachment.fromJson)
              .toList() ??
          const <OxChatAttachment>[],
      approvalStatus: approval,
      branches: (json['branches'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      branchIndex: (json['branchIndex'] as num?)?.toInt() ?? 0,
      inputTokens: (json['inputTokens'] as num?)?.toInt() ?? 0,
      outputTokens: (json['outputTokens'] as num?)?.toInt() ?? 0,
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
      timestampLabel: json['timestampLabel'] as String? ?? '刚刚',
      deliveryState: rawDelivery == 'streaming' ? 'interrupted' : rawDelivery,
    );
  }
}

class OxChatRuntimeController extends ChangeNotifier {
  OxChatRuntimeController({
    OxAppProviders? appProviders,
    OxPersistenceService? persistence,
    OxChatStreamService? streamService,
    bool seedInitialDemo = true,
  })  : _appProviders = appProviders,
        _persistence = persistence ?? appProviders?.persistence,
        _streamService = streamService ?? OxChatStreamService() {
    final restored = _restoreFromPersistence();
    if (!restored && seedInitialDemo) {
      _seedDemoConversation();
    } else if (sessions.isEmpty) {
      const defaultId = 's_main';
      sessions.add(
        OxChatSessionMeta(
          id: defaultId,
          title: '新对话',
          agentId: _appProviders?.currentAgentId ?? 'ox',
          updatedAt: '刚刚',
        ),
      );
      _sessionMessages[defaultId] = <OxChatMessage>[];
      activeSessionId = defaultId;
    }
    _syncSelectionToAppProviders();
  }

  static const int _maxDraftChars = 8000;

  final OxAppProviders? _appProviders;
  final OxPersistenceService? _persistence;
  final OxChatStreamService _streamService;

  OxStreamPhase phase = OxStreamPhase.idle;
  String activeSessionId = 's_main';
  String? streamingSessionId;
  int _streamTokenCounter = 0;
  int? _activeStreamToken;
  String? highlightedMessageId;
  String? lastErrorMessage;
  bool multiSelect = false;
  final Set<String> selectedIds = <String>{};
  final Map<String, String> _drafts = <String, String>{};
  final Map<String, List<OxChatMessage>> _sessionMessages =
      <String, List<OxChatMessage>>{};
  final List<OxChatSessionMeta> sessions = <OxChatSessionMeta>[];

  Timer? _streamTimer;
  Timer? _draftPersistTimer;
  OxChatMessage? _streamingTarget;
  String _streamingFullText = '';
  int _streamingCursor = 0;

  bool _restoreFromPersistence() {
    final data = _persistence?.loadSync();
    if (data == null || data.isEmpty) return false;
    final rawSessions = data['chatSessions'];
    if (rawSessions is! List<dynamic> || rawSessions.isEmpty) return false;

    sessions
      ..clear()
      ..addAll(
        rawSessions
            .whereType<Map<String, dynamic>>()
            .map(OxChatSessionMeta.fromJson),
      );

    final rawMessages = data['chatMessages'];
    _sessionMessages.clear();
    if (rawMessages is Map<String, dynamic>) {
      for (final entry in rawMessages.entries) {
        if (entry.value is List<dynamic>) {
          _sessionMessages[entry.key] = (entry.value as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(OxChatMessage.fromJson)
              .toList();
        }
      }
    }

    final rawDrafts = data['chatDrafts'];
    _drafts.clear();
    if (rawDrafts is Map<String, dynamic>) {
      for (final entry in rawDrafts.entries) {
        if (entry.value is String && entry.value.trim().isNotEmpty) {
          _drafts[entry.key] = entry.value as String;
        }
      }
    }

    final savedActive = data['sessionId'] as String? ??
        data['activeChatSessionId'] as String? ??
        '';
    if (savedActive.isNotEmpty && sessions.any((s) => s.id == savedActive)) {
      activeSessionId = savedActive;
    } else if (sessions.isNotEmpty) {
      activeSessionId = sessions.first.id;
    }
    return sessions.isNotEmpty;
  }

  void _persistNow() {
    final service = _persistence;
    if (service == null) return;
    final existing = service.loadSync();
    final nonEmptyDrafts = <String, String>{};
    _drafts.forEach((k, v) {
      if (v.trim().isNotEmpty) {
        nonEmptyDrafts[k] =
            v.length > _maxDraftChars ? v.substring(0, _maxDraftChars) : v;
      }
    });
    existing.addAll(<String, dynamic>{
      'activeChatSessionId': activeSessionId,
      'sessionId': activeSessionId,
      'agentId': activeSession.agentId,
      'chatSessions': sessions.map((s) => s.toJson()).toList(),
      'chatMessages': _sessionMessages.map(
        (k, v) => MapEntry(k, v.map((m) => m.toJson()).toList()),
      ),
      'chatDrafts': nonEmptyDrafts,
    });
    service.saveSync(existing);
  }

  void _syncSelectionToAppProviders() {
    if (sessions.isEmpty) return;
    _appProviders?.setSession(activeSessionId);
    _appProviders?.setAgent(activeSession.agentId);
  }

  void _seedDemoConversation() {
    sessions.addAll(<OxChatSessionMeta>[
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
    ]);
    _drafts['s_life'] = '帮我整理今天的待办';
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
    _persistNow();
  }

  List<OxChatMessage> get messages =>
      _sessionMessages[activeSessionId] ?? <OxChatMessage>[];

  OxChatSessionMeta get activeSession => sessions.firstWhere(
        (s) => s.id == activeSessionId,
        orElse: () => sessions.first,
      );

  String get currentDraft => _drafts[activeSessionId] ?? '';

  String get activeAgentLabel {
    final agent = _appProviders?.resolveAgent(activeSession.agentId);
    return agent?.name ?? activeSession.agentId;
  }

  String get activeEffectiveModel {
    return _appProviders?.resolveEffectiveModel(
          agentId: activeSession.agentId,
          modelOverride: activeSession.modelOverride,
        ) ??
        activeSession.modelOverride;
  }

  /// 对齐 Java OxDrafts.save：上限 8000 字符，空内容直接移除记录，300ms 节流写盘。
  void saveDraft(String text) {
    if (text.trim().isEmpty) {
      _drafts.remove(activeSessionId);
    } else {
      _drafts[activeSessionId] = text.length > _maxDraftChars
          ? text.substring(0, _maxDraftChars)
          : text;
    }
    _draftPersistTimer?.cancel();
    _draftPersistTimer = Timer(const Duration(milliseconds: 300), _persistNow);
  }

  void flushDraftNow() {
    _draftPersistTimer?.cancel();
    _persistNow();
  }

  void createSession(String title, {String? agentId, String modelOverride = ''}) {
    flushDraftNow();
    final id = 's_${DateTime.now().millisecondsSinceEpoch}';
    final targetAgentId = agentId ?? _appProviders?.currentAgentId ?? 'ox';
    sessions.insert(
      0,
      OxChatSessionMeta(
        id: id,
        title: title.trim().isEmpty ? '新会话' : title.trim(),
        agentId: targetAgentId,
        updatedAt: '刚刚',
        modelOverride: modelOverride,
      ),
    );
    _sessionMessages[id] = <OxChatMessage>[];
    activeSessionId = id;
    highlightedMessageId = null;
    multiSelect = false;
    selectedIds.clear();
    _syncSelectionToAppProviders();
    _persistNow();
    notifyListeners();
  }

  void switchSession(String id) {
    if (activeSessionId == id) return;
    if (!sessions.any((s) => s.id == id)) return;
    flushDraftNow();
    activeSessionId = id;
    highlightedMessageId = null;
    multiSelect = false;
    selectedIds.clear();
    _syncSelectionToAppProviders();
    _persistNow();
    notifyListeners();
  }

  void updateActiveSessionBinding({
    String? agentId,
    String? modelOverride,
  }) {
    if (agentId != null && agentId.trim().isNotEmpty) {
      activeSession.agentId = agentId.trim();
      _appProviders?.setAgent(activeSession.agentId);
    }
    if (modelOverride != null) {
      activeSession.modelOverride = modelOverride.trim();
    }
    _persistNow();
    notifyListeners();
  }

  void renameActiveSession(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    activeSession.title = trimmed;
    _persistNow();
    notifyListeners();
  }

  void deleteSession(String id) {
    if (sessions.length <= 1) return;
    sessions.removeWhere((s) => s.id == id);
    _sessionMessages.remove(id);
    _drafts.remove(id);
    if (activeSessionId == id) {
      activeSessionId = sessions.first.id;
      _syncSelectionToAppProviders();
    }
    _persistNow();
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
      deliveryState: 'streaming',
    );
    list.add(reply);
    _drafts.remove(activeSessionId);
    streamingSessionId = activeSessionId;
    _streamingTarget = reply;
    _streamingFullText = '已收到：「$trimmed」。流式输出逐字符追加中，支持随时中断或断线重连恢复。';
    _streamingCursor = 0;
    _persistNow();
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
        streamingSessionId = null;
        notifyListeners();
        return;
      }
      _streamingCursor += 1;
      if (_streamingCursor >= _streamingFullText.length) {
        target.text = _streamingFullText;
        target.rawMarkdown = _streamingFullText;
        target.branches = <String>[_streamingFullText];
        target.deliveryState = 'sent';
        phase = OxStreamPhase.idle;
        streamingSessionId = null;
        _streamingTarget = null;
        timer.cancel();
        _persistNow();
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

  /// 使用当前会话绑定的 Agent、Provider 端点与有效 model 发起真实 SSE 请求；
  /// 未配置有效 Provider/model 时返回 false，保留输入框草稿并写入错误提示。
  Future<bool> sendMessageWithActiveConfig(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return false;

    final providersState = _appProviders;
    if (providersState == null) {
      lastErrorMessage = '全局状态容器未初始化，无法读取模型接口配置。';
      notifyListeners();
      return false;
    }

    final session = activeSession;
    final agent = providersState.resolveAgent(session.agentId);
    final provider = providersState.resolveProviderForAgent(agent);
    final model = providersState.resolveEffectiveModel(
      agentId: session.agentId,
      modelOverride: session.modelOverride,
    );

    if (provider == null || !provider.isConfigured || model.isEmpty) {
      lastErrorMessage = '尚未配置可用的服务商或模型，请先前往「设置 → 模型与服务商」完成配置。';
      notifyListeners();
      return false;
    }

    lastErrorMessage = null;
    final base = provider.endpoint.trim();
    final endpoint = Uri.parse(
      base.endsWith('/') ? '${base}chat/completions' : '$base/chat/completions',
    );
    final headers = <String, String>{
      if (provider.apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${provider.apiKey.trim()}',
    };

    final history = <Map<String, String>>[
      if (agent.systemPrompt.trim().isNotEmpty)
        <String, String>{'role': 'system', 'content': agent.systemPrompt.trim()},
      ...(_sessionMessages[session.id] ?? const <OxChatMessage>[])
          .where((m) => m.text.trim().isNotEmpty)
          .map((m) => <String, String>{
                'role': m.isUser ? 'user' : 'assistant',
                'content': m.text,
              }),
      <String, String>{'role': 'user', 'content': trimmed},
    ];

    await sendLiveSse(
      endpoint: endpoint,
      headers: headers,
      prompt: trimmed,
      model: model,
      historyMessages: history,
    );
    return true;
  }

  /// 发起真实 SSE 流式请求，晚回或切会话后的增量按原 sessionId 归档。
  Future<void> sendLiveSse({
    required Uri endpoint,
    required Map<String, String> headers,
    required String prompt,
    String? model,
    List<Map<String, String>>? historyMessages,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;
    final originSessionId = activeSessionId;
    final reqToken = ++_streamTokenCounter;
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = _sessionMessages.putIfAbsent(
      originSessionId,
      () => <OxChatMessage>[],
    );
    list.add(
      OxChatMessage(
        id: 'u_$now',
        isUser: true,
        text: trimmed,
        rawMarkdown: trimmed,
      ),
    );
    final reply = OxChatMessage(
      id: 'a_${now + 1}',
      isUser: false,
      text: '',
      deliveryState: 'streaming',
    );
    list.add(reply);
    _drafts.remove(originSessionId);
    final originIdx = sessions.indexWhere((s) => s.id == originSessionId);
    if (originIdx >= 0) {
      sessions[originIdx].updatedAt = '刚刚';
    }
    _activeStreamToken = reqToken;
    streamingSessionId = originSessionId;
    phase = OxStreamPhase.streaming;
    _persistNow();
    notifyListeners();

    await _streamService.streamCompletion(
      endpoint: endpoint,
      headers: headers,
      body: <String, dynamic>{
        if (model != null && model.isNotEmpty) 'model': model,
        'stream': true,
        'messages': historyMessages ??
            <Map<String, String>>[
              <String, String>{'role': 'user', 'content': trimmed},
            ],
      },
      sessionId: originSessionId,
      onDelta: (targetSid, delta) {
        if (reply.deliveryState != 'streaming') return;
        final targetList = _sessionMessages[targetSid];
        if (targetList == null) return;
        reply.text += delta;
        reply.rawMarkdown = reply.text;
        reply.branches = <String>[reply.text];
        notifyListeners();
      },
      onDone: (targetSid) {
        if (reply.deliveryState == 'streaming') {
          reply.deliveryState = 'sent';
        }
        if (_activeStreamToken == reqToken) {
          _activeStreamToken = null;
          streamingSessionId = null;
          phase = OxStreamPhase.idle;
        }
        _persistNow();
        notifyListeners();
      },
      onError: (targetSid, err) {
        if (reply.deliveryState != 'streaming') return;
        reply.deliveryState = 'failed';
        if (reply.text.isEmpty) {
          reply.text = err;
        }
        if (_activeStreamToken == reqToken) {
          _activeStreamToken = null;
          streamingSessionId = null;
          phase = activeSessionId == targetSid ? OxStreamPhase.error : OxStreamPhase.idle;
          if (activeSessionId == targetSid) {
            lastErrorMessage = err;
          }
        }
        _persistNow();
        notifyListeners();
      },
    );
  }

  void stopStream() {
    _streamTimer?.cancel();
    _streamService.stop();
    _activeStreamToken = null;
    if (_streamingTarget != null) {
      _streamingTarget!.deliveryState = 'interrupted';
    }
    if (streamingSessionId != null) {
      final list = _sessionMessages[streamingSessionId!];
      if (list != null && list.isNotEmpty && list.last.deliveryState == 'streaming') {
        list.last.deliveryState = 'interrupted';
      }
    }
    streamingSessionId = null;
    phase = OxStreamPhase.idle;
    _streamingTarget = null;
    _persistNow();
    notifyListeners();
  }

  void resolveApproval(String msgId, OxApprovalStatus status) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    messages[idx].approvalStatus = status;
    _persistNow();
    notifyListeners();
  }

  void editMessage(String msgId, String newText) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1 || newText.trim().isEmpty) return;
    messages[idx].text = newText.trim();
    messages[idx].rawMarkdown = newText.trim();
    _persistNow();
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
    _persistNow();
    notifyListeners();
  }

  void selectBranch(String msgId, int index) {
    final idx = messages.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    final msg = messages[idx];
    if (index < 0 || index >= msg.branches.length) return;
    msg.branchIndex = index;
    msg.text = msg.branches[index];
    _persistNow();
    notifyListeners();
  }

  void deleteMessage(String msgId) {
    messages.removeWhere((m) => m.id == msgId);
    selectedIds.remove(msgId);
    _persistNow();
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
    _persistNow();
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
          .map((m) =>
              '### ${m.isUser ? 'User' : 'Agent'} (${m.timestampLabel})\n${m.rawMarkdown.isEmpty ? m.text : m.rawMarkdown}')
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
    _draftPersistTimer?.cancel();
    _streamTimer?.cancel();
    _streamService.stop();
    super.dispose();
  }
}
