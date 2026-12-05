import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:orionekox/core/services/agents/ox_profile_delivery.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profile_receipt.dart';
import 'package:orionekox/core/services/chat_features/ox_sent_prompt_snapshot.dart';
import 'package:orionekox/core/services/attachments/ox_image_mime.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_bytes.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals, mapEquals, setEquals;
import 'package:flutter/services.dart' show MethodCall, MissingPluginException, PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_sharing.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart'
    show OxDesktopHarnessHost, OxDesktopHarnessProjectRoutes, OxDesktopHarnessSharing,
        OxDesktopProjectRoute, OxDesktopProjectRoutesUnsupported;
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/chat_features/ox_local_compaction.dart';
import 'package:orionekox/core/services/chat_features/ox_named_desktop_chat_state.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/chat_features/ox_attachment_prompt.dart';
import 'package:orionekox/core/services/chat_features/ox_archive_store.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';
import 'package:orionekox/core/services/voice/ox_voice_audio.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_tool_search.dart';
import 'package:orionekox/core/services/providers/ox_image_generation.dart';
import 'package:orionekox/core/services/providers/ox_openai_responses_tool_search.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_request_parameters.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/services/tools/ox_agent_identity_tool.dart';
import 'package:orionekox/core/services/tools/ox_deepseek_ocr_tool.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_skill_read_tool.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_local_tool_output.dart';
import 'package:orionekox/core/services/tools/ox_phone_display_tools.dart';
import 'package:orionekox/core/services/tools/ox_browser_tool.dart';
import 'package:orionekox/core/services/tools/ox_desktop_window_tool.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connect_tool.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart' show OxMcpCatalog;
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_estimate.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_summary.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_prompt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_lifecycle.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_workspace_document_tools.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:ox_chat/ox_chat.dart' show OxEditorialMarkdown, OxPlanQuestionnaire;

import 'ox_voice_conversation.dart';

export 'package:orionekox/core/services/chat_features/ox_chat_transcript.dart' show OxExportFormat;
export 'package:orionekox/core/services/providers/ox_image_generation.dart'
    show OxImageContextScope, OxImageGenerationRequest, OxImageGenerationSize;

part 'chat_desktop_pet.dart';
part 'chat_project_routes.dart';
part 'chat_project_route_persistence.dart';
part 'chat_watch.dart';
part 'chat_shared_draft.dart';
part 'chat_quote_draft.dart';
part 'chat_session_library.dart';
part 'chat_feedback.dart';
part 'chat_plan_handoff.dart';
part 'chat_user_question.dart';
part 'chat_mcp_connection.dart';
part 'chat_mcp_elicitation.dart';
part 'chat_credential_request.dart';
part 'chat_api_attachments.dart';
part 'chat_image_generation.dart';
part 'chat_local_compaction.dart';
part 'chat_continuation.dart';
part 'chat_task_activity.dart';
part 'chat_terminal_adoption.dart';
part 'chat_native_adoption.dart';
part 'chat_group_dispatch.dart';
part 'chat_assistant_reply.dart';

enum OxApprovalStatus { pending, approved, rejected, timeout }

typedef OxChatApproval = ({
  OxToolCallTrace? tool,
  void Function(OxApprovalStatus) decide,
});

class _HarnessPendingApproval {
  _HarnessPendingApproval({
    required this.id,
    required this.messageId,
    required this.title,
    required this.detail,
    required this.submit,
  });

  final String id;
  final String messageId;
  final String title;
  final String detail;
  final Future<void> Function(bool) submit;
  bool submitting = false;
  String? error;
}

enum OxStreamPhase { idle, streaming, reconnecting, error }

enum OxAttachmentKind { image, file, audio }

@immutable
class OxChatAttachment {
  const OxChatAttachment({
    required this.id,
    required this.name,
    required this.kind,
    required this.sizeLabel,
    this.durationLabel,
    this.path = '',
    this.mime = '',
    this.sha256 = '',
    this.bytes = -1,
  });

  factory OxChatAttachment.local({
    required String id,
    required String name,
    required String path,
    required int bytes,
    String mime = '',
    String sha256 = '',
    OxAttachmentKind? kind,
  }) => OxChatAttachment(
    id: id, name: name, path: path, bytes: bytes, sizeLabel: _formatBytes(bytes),
    mime: mime, sha256: sha256,
    kind: kind ?? (mime.startsWith('image/') ? OxAttachmentKind.image
        : mime.startsWith('audio/') ? OxAttachmentKind.audio : _kindOf(name)),
  );

  static OxAttachmentKind _kindOf(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif')) {
      return OxAttachmentKind.image;
    }
    if (lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.ogg')) {
      return OxAttachmentKind.audio;
    }
    return OxAttachmentKind.file;
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  final String id;
  final String name;
  final OxAttachmentKind kind;
  final String sizeLabel;
  final String? durationLabel;

  /// 本地可读定位。旧记录只有显示名，该字段为空串，不能当作路径使用。
  final String path;

  /// 文件格式标识；空串表示按扩展名推断。
  final String mime;

  /// 内容摘要，64 位小写十六进制；空串表示尚未计算。
  final String sha256;

  /// 字节数；-1 表示未知，需要按文件实际长度读取。
  final int bytes;

  /// 是否具备可读取的本地定位。
  bool get hasLocalFile => path.trim().isNotEmpty;

  OxChatAttachment copyWith({
    String? name,
    String? sizeLabel,
    String? path,
    String? mime,
    String? sha256,
    int? bytes,
  }) {
    return OxChatAttachment(
      id: id,
      name: name ?? this.name,
      kind: kind,
      sizeLabel: sizeLabel ?? this.sizeLabel,
      durationLabel: durationLabel,
      path: path ?? this.path,
      mime: mime ?? this.mime,
      sha256: sha256 ?? this.sha256,
      bytes: bytes ?? this.bytes,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'kind': kind.name,
    'sizeLabel': sizeLabel,
    if (durationLabel != null) 'durationLabel': durationLabel,
    if (path.isNotEmpty) 'path': path,
    if (mime.isNotEmpty) 'mime': mime,
    if (sha256.isNotEmpty) 'sha256': sha256,
    if (bytes >= 0) 'bytes': bytes,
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
      path: json['path'] as String? ?? '',
      mime: json['mime'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? -1,
    );
  }
}

/// 工具调用的终态。
///
/// 与布尔 success 相比，这里区分了「为什么没成功」：用户拒绝、被取消、
/// 超时，以及结果晚于本轮结束才到达。晚回不是失败——它只是来晚了，
/// 单独成条归档，不覆盖已结束的轮次。
enum OxToolCallOutcome {
  /// 已发起，尚无结果。
  pending('等待结果'),

  /// 正常返回。
  success('成功'),

  /// 执行报错。
  failed('失败'),

  /// 用户拒绝执行。
  rejected('已拒绝'),

  /// 执行前的工具权限检查未通过。
  denied('未获授权'),

  /// 被取消。
  cancelled('已取消'),

  /// 超时。
  timeout('超时'),

  /// 轮次已经结束，桥接未返回此调用的结果。
  unconfirmed('未收到结果'),

  /// 结果在本轮结束后才到达。
  late('晚回');

  const OxToolCallOutcome(this.label);

  /// 可读终态名。
  final String label;

  /// 是否已终结（不再等待结果）。
  bool get isTerminal => this != OxToolCallOutcome.pending;

  /// 是否算作失败（拒绝、取消、超时、报错都算）。
  ///
  /// 晚回不算失败：它只是来晚了。
  bool get isFailure =>
      this == OxToolCallOutcome.failed ||
      this == OxToolCallOutcome.rejected ||
      this == OxToolCallOutcome.denied ||
      this == OxToolCallOutcome.cancelled ||
      this == OxToolCallOutcome.timeout;

  /// 从持久化键还原；未知值按 pending 处理。
  static OxToolCallOutcome fromKey(String? key) {
    for (final o in OxToolCallOutcome.values) {
      if (o.name == key) return o;
    }
    return OxToolCallOutcome.pending;
  }
}

@immutable
/// 本轮工具调用的组装记录。
///
/// 标准流式序列里，首片带 id/name，后续分片只带 index 与参数片段。
/// 按 index 维护这份记录，才能把分片拼成一条完整调用。
///
/// 这是可变的工作副本，不是不可变数据模型。
// ignore: must_be_immutable
class _ToolCallSlot {
  /// 配对调用和结果。服务商未给出标识时可使用本地生成值。
  String callId = '';
  bool hasProviderCallId = false;

  /// 函数名；首片携带。
  String name = '';

  /// 已建记录在 toolChain 里的位置；-1 表示还没建。
  int traceIndex = -1;
}

/// 单轮流式内容块的可变拼装副本，按服务端 `index` 或分片到达顺序累积。
class _MutableContentBlock {
  _MutableContentBlock({
    required this.index,
    required this.type,
    this.text = '',
    this.thinking = '',
    this.signature = '',
    this.data = '',
    this.id = '',
    this.hasExplicitId = false,
    this.name = '',
    this.arguments = '',
    this.hasTextField = false,
  });

  final int index;
  String type;
  String text;
  String thinking;
  String signature;
  String data;
  String id;
  bool hasExplicitId;
  String name;
  String arguments;
  bool hasTextField;
  Map<String, dynamic>? serverBlock;
}

/// 单轮工具调用在 `reply.toolChain` 中的位置与调用快照。
class _RoundToolCall {
  _RoundToolCall({
    required this.traceIndex,
    required this.trace,
    required this.registration,
    this.replayId,
    this.chatEffect,
  });

  final int traceIndex;
  final OxToolCallTrace trace;
  final OxToolRegistration? registration;
  final OxToolRegistration? chatEffect;
  final String? replayId;
  bool get declared => registration != null;
  bool lifecycleInitialized = false;
  OxOperitToolInvocation? lifecycle;
}

typedef _MemoryToolResult = ({
  OxMemoryToolSources sources,
  OxToolRegistration registration,
  bool confirmed,
});

typedef _AgentActivityResult = ({
  OxToolRegistration registration,
  bool confirmed,
  List<OxWorkspaceArtifactLink> artifacts,
});

class _SkillToolRead {
  _SkillToolRead(this.skill, this.registration, {required this.confirmed, this.chatEffect});

  static const unavailable = '技能、操作说明或读取授权已变更，请重新列出可用条目。';
  final OxSkillEntry skill;
  final OxToolRegistration registration;
  final OxToolRegistration? chatEffect;
  final bool confirmed;
  Map<String, dynamic>? message;
}

class _WorkspaceToolRead {
  _WorkspaceToolRead(this.sources, this.registration, {required this.confirmed});

  final List<OxWorkspaceToolSource> sources;
  final OxToolRegistration registration;
  final bool confirmed;
  Map<String, dynamic>? message;
}

const _agentActivityTools = {
  OxAgentActivityTool.name,
  OxAgentActivityTool.shareName,
};

const _interactiveChatTools = {
  OxMcpConnectTool.name,
  OxCredentialRequestTool.name,
};

class _SseConversation {
  _SseConversation({
    required this.messages,
    required this.imageRecipient,
    required this.systemPrompt,
    required this.turnPrompt,
    required this.inputSource,
    required this.pet,
    required this.currentInput,
    required this.sourceMessageDigest,
    required this.retrySelectionRevision,
    this.planClarification,
    this.presentChatEffect,
    this.assistantRequestId,
  });

  final List<Map<String, dynamic>> messages;
  // 工具结果会随同轮历史重发，每次写入前都核对来源。
  final memoryToolResults = <_MemoryToolResult>[];
  final toolSearchReferences = <String, OxToolRegistration>{};
  bool hasToolSearchHistory = false;
  OxResponsesToolSearchTurn? responsesToolSearch;
  final responsesMemoryChecks = <void Function()>[];
  final skillReads = <OxToolExecutionResult, _SkillToolRead>{};
  final workspaceReads = <OxToolExecutionResult, _WorkspaceToolRead>{};
  final userQuestionResults = <_UserQuestionAuthorization>[];
  final mcpElicitationCatalogs = <OxToolRegistration, OxMcpCatalog>{};
  final mcpConnectionResults = <_McpConnectionResult>[];
  final mcpListedConnections = <String>{};
  final credentialGrants = <OxAgentAccount>[];
  final deviceUsageReads = <OxDeviceUsageRead>[];
  final agentActivityResults = <_AgentActivityResult>[];
  final readingPages = <({OxAgentReadingPage page, bool confirmed})>[];
  final sharedDiaryReads =
      <({List<OxAgentDiarySharedEntry> entries, bool confirmed})>[];
  OxAgentDiaryShareScope? diaryShareScope;
  final toolFrames = <String, ({String tool, String callId, OxToolImage image})>{};
  final OxProviderConfig? imageRecipient;
  final String Function(OxAgentSummary)? systemPrompt;
  final OxTurnPromptBuilder? turnPrompt;
  final OxChatInputSource inputSource;
  final OxPetBinding? pet;
  final OxOperitInputText currentInput;
  final String sourceMessageDigest;
  final int retrySelectionRevision;
  final OxChatEffectPresenter? presentChatEffect;
  final String? assistantRequestId;
  final ({OxChatPlanClarificationSubmission send, void Function() check})?
      planClarification;
  void Function()? checkInputAuthorization;

  bool get supportsUserQuestions => imageRecipient != null &&
      !inputSource.isBackground && inputSource != OxChatInputSource.voice;
}

/// 等待用户审批的工具链挂起上下文，用于审批后精确续跑当前轮次。
class _PendingToolApproval {
  _PendingToolApproval({
    required this.toolContext,
    required this.reply,
    required this.endpoint,
    required this.headers,
    required this.model,
    required this.protocol,
    required this.requestOptions,
    required this.timeoutSec,
    required this.conversation,
    required this.roundCalls,
    required this.roundResults,
    required this.pendingIndex,
    required this.roundAssistantText,
    required this.roundContentBlocks,
    required this.roundDepth,
  });

  final OxToolContext toolContext;
  String get sessionId => toolContext.sessionId;
  final OxChatMessage reply;
  final Uri endpoint;
  final Map<String, String> headers;
  final String? model;
  final OxProviderProtocol protocol;
  final OxProviderRequestOptions? requestOptions;
  final int? timeoutSec;
  final _SseConversation conversation;
  final List<_RoundToolCall> roundCalls;
  final List<OxToolExecutionResult> roundResults;
  final int pendingIndex;
  final String roundAssistantText;
  final List<Map<String, dynamic>> roundContentBlocks;
  final int roundDepth;
}

class OxToolCallTrace {
  const OxToolCallTrace({
    required this.id,
    required this.toolName,
    required String argsSummary,
    required this.outputSummary,
    required this.durationMs,
    required this.success,
    this.callId = '',
    this.mcpLabel = '',
    this.memorySources,
    this.workspaceArtifact,
    this.mcpConnection,
    this.mcpElicitation,
    this.credentialRequest,
    this.followUpRuleId,
    this.operitHooks = const [],
    this.isError = false,
    this.outcome,
    this._nameResolved = true,
  }) : _arguments = argsSummary;

  final String id;
  final String toolName;
  final String mcpLabel;
  final OxMemoryToolSources? memorySources;
  final OxWorkspaceArtifactLink? workspaceArtifact;
  final OxChatMcpConnection? mcpConnection;
  final OxChatMcpElicitationReceipt? mcpElicitation;
  final OxChatCredentialRequest? credentialRequest;
  final String? followUpRuleId;
  final List<OxOperitToolHookReceipt> operitHooks;
  final String _arguments;
  final bool _nameResolved;
  bool get _hasPrivateArguments =>
      toolName == OxAgentDiaryTool.name || toolName == OxAgentAccountsTool.name ||
      toolName == oxDeviceUsageToolName ||
      (mcpLabel.isEmpty &&
          (toolName == OxScheduleReminderTool.name ||
              toolName == OxScheduleFollowUpTool.name ||
              toolName == OxChatEffectTool.name ||
              toolName == OxAgentDiaryTool.readName ||
              toolName == OxAgentDiaryTool.visibilityName ||
              toolName == OxAgentReadingTool.name ||
              _interactiveChatTools.contains(toolName) ||
              _agentActivityTools.contains(toolName)));

  /// 待确认提醒的正文仅交给该审批卡。
  String get reminderApprovalArguments =>
      _nameResolved && toolName == OxScheduleReminderTool.name &&
          mcpLabel.isEmpty && resolvedOutcome == OxToolCallOutcome.pending
      ? _arguments
      : '';

  String get followUpApprovalArguments =>
      _nameResolved && toolName == OxScheduleFollowUpTool.name &&
          mcpLabel.isEmpty && resolvedOutcome == OxToolCallOutcome.pending
      ? _arguments
      : '';

  /// 用于工具详情、搜索和导出。私密参数仅在运行中的调用里使用。
  String get argsSummary =>
      !_nameResolved || _hasPrivateArguments ? '' : _arguments;
  final String outputSummary;
  final int durationMs;
  final bool success;

  /// 后端给出的稳定调用标识，用于把调用与结果配对。
  ///
  /// 旧记录没有该字段时为空串，此时按 [id] 配对。
  final String callId;

  /// 结果是否标记为失败。与 [success] 分开：成功执行但业务失败的工具
  /// 结果是 `success=true, isError=true`。
  final bool isError;

  /// 显式终态；为空时由 [success] / [isError] 推导。
  ///
  /// 旧记录没有该字段，推导保证行为不变。
  final OxToolCallOutcome? outcome;

  /// 实际终态：显式值优先，否则按 success / isError 推导。
  OxToolCallOutcome get resolvedOutcome {
    final explicit = outcome;
    if (explicit != null) return explicit;
    if (isError) return OxToolCallOutcome.failed;
    return success ? OxToolCallOutcome.success : OxToolCallOutcome.pending;
  }

  /// 配对用的键：优先后端调用标识。
  String get pairingKey => callId.isNotEmpty ? callId : id;

  bool get showsInToolCallCard => mcpConnection == null &&
      credentialRequest == null &&
      (mcpElicitation?.status != OxChatMcpElicitationStatus.waiting ||
          resolvedOutcome.isTerminal);

  OxToolCallTrace copyWith({
    OxMemoryToolSources? memorySources,
    OxWorkspaceArtifactLink? workspaceArtifact,
    OxChatMcpConnection? mcpConnection,
    OxChatMcpElicitationReceipt? mcpElicitation,
    OxChatCredentialRequest? credentialRequest,
    String? followUpRuleId,
    List<OxOperitToolHookReceipt>? operitHooks,
    String? argsSummary,
    String? outputSummary,
    int? durationMs,
    bool? success,
    bool? isError,
    OxToolCallOutcome? outcome,
  }) {
    return OxToolCallTrace(
      id: id,
      toolName: toolName,
      mcpLabel: mcpLabel,
      memorySources: memorySources ?? this.memorySources,
      workspaceArtifact: workspaceArtifact ?? this.workspaceArtifact,
      mcpConnection: mcpConnection ?? this.mcpConnection,
      mcpElicitation: mcpElicitation ?? this.mcpElicitation,
      credentialRequest: credentialRequest ?? this.credentialRequest,
      followUpRuleId: followUpRuleId ?? this.followUpRuleId,
      operitHooks: operitHooks ?? this.operitHooks,
      argsSummary: argsSummary ?? _arguments,
      outputSummary: outputSummary ?? this.outputSummary,
      durationMs: durationMs ?? this.durationMs,
      success: success ?? this.success,
      callId: callId,
      isError: isError ?? this.isError,
      outcome: outcome ?? this.outcome,
      nameResolved: _nameResolved,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'toolName': toolName,
    if (mcpLabel.isNotEmpty) 'mcpLabel': mcpLabel,
    if (memorySources != null) 'localMemorySources': memorySources!.toJson(),
    if (workspaceArtifact != null) 'localWorkspaceArtifact': workspaceArtifact!.toJson(),
    if (mcpConnection != null) 'localMcpConnection': mcpConnection!.toJson(),
    if (mcpElicitation != null)
      'localMcpElicitation': mcpElicitation!.toJson(),
    if (credentialRequest != null)
      'localCredentialRequest': credentialRequest!.toJson(),
    if (followUpRuleId != null) 'localFollowUpRule': followUpRuleId,
    if (operitHooks.isNotEmpty)
      'localOperitToolHooks': [for (final hook in operitHooks) hook.toJson()],
    'argsSummary': argsSummary,
    'outputSummary': OxProviderWebTool.savedSummary(toolName, outputSummary) ?? outputSummary,
    'durationMs': durationMs,
    'success': success,
    if (callId.isNotEmpty) 'callId': callId,
    if (isError) 'isError': isError,
    if (outcome != null) 'outcome': outcome!.name,
  };

  factory OxToolCallTrace.fromJson(Map<String, dynamic> json, {bool allowLocalSources = true}) {
    final name = json['toolName'] as String? ?? '';
    final mcpLabel = json['mcpLabel'] is String ? json['mcpLabel'] as String : '';
    final output = json['outputSummary'] as String? ?? '';
    final rawOutcome = json['outcome'] as String?;
    final followUpId = json['localFollowUpRule'];
    // 旧版的 rejected 同时保存人工拒绝和权限拦截，只识别宿主当时写入的明确原因。
    final outcome = rawOutcome == null ? null : OxToolCallOutcome.fromKey(rawOutcome);
    final legacyDenial = outcome == OxToolCallOutcome.rejected &&
        (output == '工具已停用：$name' ||
            output == '工具策略为禁止：$name' ||
            output == '此 Agent 已停用工具：$name' ||
            const {
              '发起调用的 Agent 已不可用',
              'Agent 已归档，无法调用工具',
              '此 Agent 的工具策略为「从不调用」',
              '此工具未列入本轮请求',
              '此 Agent 没有可用的 MCP 连接',
              '此工具不在工作流允许使用的本地工具范围内。',
            }.contains(output));
    return OxToolCallTrace(
      id: json['id'] as String? ?? '',
      toolName: name,
      mcpLabel: mcpLabel,
      memorySources: allowLocalSources &&
              (name == 'memory_search' || name == 'memory_add') &&
              (json['mcpLabel'] == null || json['mcpLabel'] == '')
          ? OxMemoryToolSources.restore(json['localMemorySources'])
          : null,
      workspaceArtifact: allowLocalSources &&
              (name == OxWorkspacePublish.name || name == OxAgentActivityTool.shareName) &&
              (json['mcpLabel'] == null || json['mcpLabel'] == '') &&
              (outcome == OxToolCallOutcome.success ||
                  (outcome == null && json['success'] == true && json['isError'] != true))
          ? OxWorkspaceArtifactLink.read(json['localWorkspaceArtifact'])
          : null,
      mcpConnection: allowLocalSources && name == OxMcpConnectTool.name &&
              (json['mcpLabel'] == null || json['mcpLabel'] == '')
          ? OxChatMcpConnection.read(json['localMcpConnection'])
          : null,
      mcpElicitation: allowLocalSources && mcpLabel.isNotEmpty
          ? OxChatMcpElicitationReceipt.read(json['localMcpElicitation'])
          : null,
      credentialRequest: allowLocalSources && name == OxCredentialRequestTool.name &&
              (json['mcpLabel'] == null || json['mcpLabel'] == '')
          ? OxChatCredentialRequest.read(json['localCredentialRequest'])
          : null,
      followUpRuleId: allowLocalSources &&
              name == OxScheduleFollowUpTool.name &&
              mcpLabel.isEmpty &&
              (outcome == OxToolCallOutcome.success ||
                  (outcome == null && json['success'] == true && json['isError'] != true)) &&
              followUpId is String &&
              RegExp(r'^[0-9a-f]{32}$').hasMatch(followUpId)
          ? followUpId
          : null,
      operitHooks: allowLocalSources
          ? OxOperitToolHookReceipt.read(json['localOperitToolHooks'])
          : const [],
      argsSummary: json['argsSummary'] as String? ?? '',
      outputSummary: rawOutcome == 'rejected' && output == '用户拒绝执行：$name'
          ? '用户拒绝执行' : output,
      durationMs: legacyDenial ? 0 : (json['durationMs'] as num?)?.toInt() ?? 0,
      success: json['success'] as bool? ?? true,
      callId: json['callId'] as String? ?? '',
      isError: json['isError'] as bool? ?? false,
      outcome: legacyDenial ? OxToolCallOutcome.denied : outcome,
    );
  }
}

typedef OxReplyVersion = ({
  String agentId,
  String sessionId,
  String messageId,
  int legacyIndex,
  String deliveryState,
  String text,
  bool selected,
});

extension OxReplyVersionDisplay on OxReplyVersion {
  String get preview {
    if (text.isNotEmpty) return text;
    return switch (deliveryState) {
      'streaming' => '正在生成…',
      'failed' => '生成失败',
      'interrupted' => '已停止生成',
      _ => '此回复没有正文',
    };
  }
}

class _ReplyFork {
  const _ReplyFork(
    this.agent,
    this.sourceSession,
    this.sourceReply,
    this.question,
  );

  final String agent;
  final String sourceSession;
  final String sourceReply;
  final String question;

  Map<String, String> toJson() => {
    'agent': agent,
    'session': sourceSession,
    'reply': sourceReply,
    'question': question,
  };

  static _ReplyFork? read(Object? value) {
    if (value
        case {
          'agent': String agent,
          'session': String session,
          'reply': String reply,
          'question': String question,
        }
        when session.isNotEmpty && reply.isNotEmpty && question.isNotEmpty) {
      return _ReplyFork(agent, session, reply, question);
    }
    return null;
  }
}

typedef OxTranscriptImportMatch = ({
  OxChatSessionMeta session,
  bool canSaveVersion,
  int? previousSourceCount,
});

String oxChatTime(
  int milliseconds, {
  DateTime? now,
  bool detailed = false,
  String fallback = '',
}) {
  if (milliseconds <= 0 || milliseconds > 253402300799999) {
    return switch (fallback.trim()) {
      '刚刚' || '昨天' || '今天' => '',
      final label => label,
    };
  }
  final at = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  String pad(int n) => n.toString().padLeft(2, '0');
  final time = '${pad(at.hour)}:${pad(at.minute)}';
  final md = '${pad(at.month)}-${pad(at.day)}';
  if (detailed) {
    return '${at.year}-$md $time:${pad(at.second)}.'
        '${at.millisecond.toString().padLeft(3, '0')}';
  }
  final today = now?.toLocal() ?? DateTime.now();
  if (today.year != at.year) return '${at.year}-$md $time';
  if (today.month != at.month || today.day != at.day) return '$md $time';
  return time;
}

class OxChatSessionMeta {
  OxChatSessionMeta({
    required this.id,
    required this.title,
    required this.agentId,
    required this.updatedAt,
    this.modelOverride = '',
    this.providerOverride = '',
    this.memoryScope = OxHarnessMemoryScope.off,
    this.memoryBinding = '',
    this.desktopPetId = '',
    this.transcriptDigest = '',
    this.transcriptRevision,
  });

  final String id;
  String title;
  String agentId;
  String updatedAt;
  String modelOverride;
  String providerOverride;
  OxHarnessMemoryScope memoryScope;
  String memoryBinding;
  String desktopPetId;
  final String transcriptDigest;
  final ({String digest, int rowCount})? transcriptRevision;
  int _pinTime = 0;
  ({String tail, int count})? _archive;
  String _archivedAt = '';
  int _archivedThroughSeq = 0;
  String _sessionKind = OxSessionKind.standard.wire;
  String _summaryStatus = '';
  bool get isArchived => _archive != null;
  OxSessionKind get sessionKind => OxSessionKind.parse(_sessionKind);
  String get archiveSummaryStatus => _summaryStatus;
  bool get isPinned => !isArchived && _pinTime > 0;
  String _conversationSearchQuery = '';
  _ReplyFork? _fork;
  _DesktopProjectChatBinding? _projectBinding;
  bool _namedDesktopProfileHistory = false;
  bool get _protectsNamedDesktopHistory =>
      _namedDesktopProfileHistory ||
      (_projectBinding != null &&
          _projectBinding!.route.profile != oxHarnessDefaultProviderProfile);
  bool _initialProjectRoutePending = false;
  OxDesktopProjectRoute? get desktopProjectRoute => _projectBinding?.route;
  _TerminalLink? _terminalLink;
  OxHarnessReplay? _parkedTerminalReplay;
  bool _terminalReplayTemporarilyDisconnected = false;
  bool _endingTerminalReplay = false;
  Future<void>? _terminalTurnDrain;
  bool get usesDesktopSettings => OxHarnessTerminalPreview.isTerminalOwner(id);
  String get desktopHarness => _terminalLink?.harness ?? '';
  String get desktopModel => _terminalLink?.model ?? '';
  String get desktopDirectory => _terminalLink?.cwd ?? '';
  String _desktopSync = '';
  String _desktopReceipt = '';
  int _desktopThrough = 0;
  ({int length, String digest})? _nativeHistoryPrefix;
  List<_ChatFeedback> _pendingChatFeedback = [];

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'agentId': agentId,
    'updatedAt': updatedAt,
    'modelOverride': modelOverride,
    if (providerOverride.isNotEmpty) 'providerOverride': providerOverride,
    if (memoryScope != OxHarnessMemoryScope.off) 'memoryScope': memoryScope.name,
    if (memoryBinding.isNotEmpty) 'memoryBinding': memoryBinding,
    if (desktopPetId.isNotEmpty) 'desktopPetId': desktopPetId,
    if (transcriptDigest.isNotEmpty) 'transcriptDigest': transcriptDigest,
    if (transcriptRevision case final revision?)
      'transcriptRevision': [revision.digest, revision.rowCount],
    if (_pinTime > 0) 'pinTime': _pinTime,
    if (_archive case final mark?) 'archiveMark': [mark.tail, mark.count],
    if (_archivedAt.isNotEmpty) 'archivedAt': _archivedAt,
    if (_archivedThroughSeq > 0) 'archivedThroughSeq': _archivedThroughSeq,
    if (_sessionKind != OxSessionKind.standard.wire) 'sessionKind': _sessionKind,
    if (_summaryStatus.isNotEmpty) 'archiveSummaryStatus': _summaryStatus,
    if (_pendingChatFeedback.isNotEmpty)
      'pendingChatFeedback': _pendingChatFeedback.map((event) => event.toJson()).toList(),
    if (_fork != null) 'replyFork': _fork!.toJson(),
    if (_projectBinding case final binding?) 'desktopProjectRoute': binding.toJson(),
    if (_protectsNamedDesktopHistory) OxNamedDesktopChatState.historyMarker: true,
    if (_initialProjectRoutePending) 'initialProjectRoutePending': true,
    if (usesDesktopSettings && _terminalLink != null) 'terminalSession': _terminalLink!.toJson(),
    if (_parkedTerminalReplay case final replay?)
      'terminalReplay': replay.toJson(),
    if (_desktopSync.isNotEmpty) 'desktopSync': _desktopSync,
    if (_desktopReceipt.isNotEmpty) 'desktopReceipt': [_desktopReceipt, _desktopThrough],
    if (_nativeHistoryPrefix case final prefix?)
      'nativeHistoryPrefix': [prefix.length, prefix.digest],
  };

  factory OxChatSessionMeta.fromJson(Map<String, dynamic> json) {
    final transcriptRevision = switch (json['transcriptRevision']) {
      [String digest, int rowCount] when digest.isNotEmpty && rowCount > 0 =>
        (digest: digest, rowCount: rowCount),
      _ => null,
    };
    final meta = OxChatSessionMeta(
      id: json['id'] as String? ?? 's_main',
      title: json['title'] as String? ?? '新会话',
      agentId: json['agentId'] as String? ?? 'ox',
      updatedAt: json['updatedAt'] as String? ?? '',
      modelOverride: json['modelOverride'] as String? ?? '',
      providerOverride: switch (json['providerOverride']) {
        final String id => id.trim(),
        _ => '',
      },
      transcriptDigest: json['transcriptDigest'] is String ? json['transcriptDigest'] as String : '',
      transcriptRevision: transcriptRevision,
      desktopPetId: json['desktopPetId'] is String ? json['desktopPetId'] as String : '',
      memoryScope: OxHarnessMemoryScope.fromKey(json['memoryScope']),
      memoryBinding: json['memoryBinding'] is String
          ? json['memoryBinding'] as String
          : '',
    ).._fork = _ReplyFork.read(json['replyFork']);
    if (json['pinTime'] case final int time when time > 0) meta._pinTime = time;
    if (json['archiveMark'] case [String tail, int count] when count >= 0) {
      meta._archive = (tail: tail, count: count);
    }
    if (json['archivedAt'] case final String stamp) meta._archivedAt = stamp;
    if (json['archivedThroughSeq'] case final int seq when seq >= 0) {
      meta._archivedThroughSeq = seq;
    }
    meta._sessionKind = OxSessionKind.parse(json['sessionKind']).wire;
    if (json['archiveSummaryStatus'] case final String status) {
      meta._summaryStatus = status;
    }
    if (json['pendingChatFeedback'] case final List<dynamic> events) {
      meta._pendingChatFeedback = events.take(12).map(_ChatFeedback.fromJson)
          .whereType<_ChatFeedback>().toList();
    }
    if (meta.usesDesktopSettings) {
      meta._terminalLink = _TerminalLink.read(json['terminalSession']);
      final replay = OxHarnessReplay.fromJson(json['terminalReplay']);
      if (replay != null && meta._ownsTerminalReplay(replay)) {
        meta._parkedTerminalReplay = replay;
      }
    } else {
      meta._projectBinding = _DesktopProjectChatBinding.read(json['desktopProjectRoute']);
      meta._namedDesktopProfileHistory = OxNamedDesktopChatState.protectsSession(json);
      meta._initialProjectRoutePending =
          meta.id == 's_main' && meta._projectBinding == null &&
          json['initialProjectRoutePending'] == true;
    }
    if (json['desktopSync'] case final String key) meta._desktopSync = key;
    if (json['desktopReceipt'] case [final String key, final int seq] when seq > 0) {
      meta._desktopReceipt = key;
      meta._desktopThrough = seq;
    }
    if (json['nativeHistoryPrefix'] case [final int length, final String digest]
        when meta._terminalLink?.nativeAdopted == true && length > 0 &&
            length <= 512 && RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      meta._nativeHistoryPrefix = (length: length, digest: digest);
    }
    return meta;
  }

  bool _ownsTerminalReplay(OxHarnessReplay replay) {
    final link = _terminalLink;
    return link != null &&
        id == replay.owner &&
        agentId == link.agent &&
        link.agent == replay.agent &&
        link.binding == replay.connection &&
        link.bridge == replay.bridge;
  }
}

enum OxChatInputSource {
  chat, voice, workflow, desktopPet, planImplementation, planClarification, followUp, group, interaction;

  bool get isBackground =>
      this == workflow || this == desktopPet || this == followUp || this == interaction;
}

enum _TerminalStopState {
  confirming('本机已停止接收，正在确认电脑是否收到停止请求'),
  accepted('电脑已收到停止请求'),
  alreadyFinished('电脑上的原回复已结束'),
  unconfirmed('本机已停止接收，电脑未确认停止'),
  beforeSubmit('已停止本机发送');

  const _TerminalStopState(this.label);

  final String label;
}

typedef OxMemoryReceiptRow = ({
  OxCoreMemorySource source,
  String state,
  OxMemoryRecord? current,
  OxMemorySentBody? sent,
  String? sentUnavailable,
});

typedef OxMemorySentBody = ({
  String text,
  ({String session, String turn, List<OxDreamingSource> dreaming})? origin,
});

class OxChatMessage {
  OxChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this._sentQuote,
    this.inputSource = OxChatInputSource.chat,
    this.cardGreeting,
    this.fromTranscript = false,
    this.transcriptAuthor,
    this.isTranscriptSummary = false,
    this.isHistoricalOnly = false,
    this.terminalActivity = const [],
    this.rawMarkdown = '',
    this.thinkingText = '',
    this.characterBookSources = const [],
    List<OxToolCallTrace>? toolChain,
    List<OxChatAttachment>? attachments,
    this.approvalStatus,
    this.branches = const <String>[],
    this.branchIndex = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.latencyMs = 0,
    String timestampLabel = '',
    int? createdAtMs,
    this.deliveryState = 'sent',
    this.turnId = '',
    this.nativeSession = '',
    this.backend = '',
    this.remoteOrigin = '',
    this.remoteReceivedViaBackup = false,
    this.model = '',
    this.imageGenerationRequest,
    List<Map<String, dynamic>>? harnessEvents,
    List<Map<String, dynamic>>? replayContentBlocks,
    this.replyRules,
    this.replySegments = const [],
  }) : toolChain = toolChain == null
           ? <OxToolCallTrace>[]
           : List<OxToolCallTrace>.of(toolChain),
       attachments = attachments == null
           ? <OxChatAttachment>[]
           : List<OxChatAttachment>.of(attachments),
       harnessEvents = harnessEvents == null
           ? <Map<String, dynamic>>[]
           : List<Map<String, dynamic>>.of(harnessEvents),
       replayContentBlocks = replayContentBlocks == null
           ? <Map<String, dynamic>>[]
           : List<Map<String, dynamic>>.of(replayContentBlocks),
       _timestampLabel = timestampLabel,
       createdAtMs = createdAtMs ??
           (timestampLabel.isEmpty || timestampLabel == '刚刚'
               ? DateTime.now().millisecondsSinceEpoch
               : 0);

  final String id;
  final OxChatSentQuote? _sentQuote;
  OxChatSentQuote? get sentQuote {
    final quote = _sentQuote;
    return isUser &&
            quote != null &&
            quote.sourceMessageId != id &&
            quote.bodyOf(text) != null
        ? quote
        : null;
  }

  ({String emoji, String digest})? _reaction;
  Map<int, ({String emoji, String digest})>? _segmentReactions;

  String? reactionAt(int? index) {
    if (index == null) return reaction;
    if (index < 0 || index >= replySegments.length) return null;
    if (index == replySegments.length - 1) return reaction;
    final stamp = _segmentReactions?[index];
    return stamp != null && stamp.digest == _segmentDigest(index)
        ? stamp.emoji
        : null;
  }

  ({String source, String digest})? _reactionSource;
  String get _reactionDigest {
    final cached = _reactionSource;
    if (cached != null && identical(cached.source, text)) return cached.digest;
    final digest = OxHarnessDigest.sha256Hex(text);
    _reactionSource = (source: text, digest: digest);
    return digest;
  }

  String _segmentDigest(int index) => OxHarnessDigest.sha256Hex(
    jsonEncode([_reactionDigest, index, replySegments[index].text]),
  );

  String? get reaction {
    final stamp = _reaction;
    return stamp != null && stamp.digest == _reactionDigest
        ? stamp.emoji
        : null;
  }

  (String, String)? _activitySource;
  ({String owner, String binding, String bridge, String digest})? _desktopSource;
  (String, String)? _dreamingCompletion;
  (String, String)? _dreamingRegistration;
  bool? _suppliedAttachmentCaption;
  bool _boundToVoice = false;
  bool _contactReply = false;
  bool get isContactReply => !isUser && _contactReply;
  OxHarnessAttachmentProgress? _harnessAttachmentProgress;
  ({int sentBytes, int totalBytes})? _providerAttachmentProgress;
  ({int indexed, int total})? _memoryRecallProgress;

  OxHarnessAttachmentProgress? get harnessAttachmentProgress =>
      deliveryState == 'streaming' ? _harnessAttachmentProgress : null;

  ({int sentBytes, int totalBytes})? get providerAttachmentProgress =>
      deliveryState == 'streaming' ? _providerAttachmentProgress : null;

  ({int indexed, int total})? get memoryRecallProgress =>
      deliveryState == 'streaming' ? _memoryRecallProgress : null;

  final bool isUser;
  String _deliveredChatFeedback = '';
  String get _modelInputText => _withChatFeedback(text, _deliveredChatFeedback);
  final OxChatInputSource inputSource;
  final ({String agentId, String name})? cardGreeting;
  final bool fromTranscript;
  final String? transcriptAuthor;
  final bool isTranscriptSummary;
  final bool isHistoricalOnly;
  final List<OxHarnessContinuationActivity> terminalActivity;
  final OxImageGenerationRequest? imageGenerationRequest;
  bool get isImageGenerationReply => !isUser && imageGenerationRequest != null;
  String _imageGenerationError = '';
  String get imageGenerationError => _imageGenerationError;
  bool get isModelHistory =>
      !isCardGreeting &&
      !isTranscriptSummary &&
      !isHistoricalOnly &&
      inputSource != OxChatInputSource.followUp &&
      inputSource != OxChatInputSource.interaction &&
      imageGenerationRequest == null;
  OxLocalCompaction? _localCompaction;
  bool get isLocalSummary => _localCompaction != null ||
      (!isUser && !fromTranscript && !isTranscriptSummary &&
       id.startsWith('compact_') && text.startsWith('【结构化上下文压缩摘要'));
  int get localOriginalCount => _localCompaction?.messages.length ?? 0;

  String? get sourceAuthorLabel {
    final author = transcriptAuthor;
    if (isTranscriptSummary) {
      return author == null || author.trim().isEmpty ? '会话摘要' : '$author · 会话摘要';
    }
    if (isHistoricalOnly && isUser && deliveryState == 'interrupted') {
      return author == null || author.trim().isEmpty
          ? '发送中断'
          : '$author · 发送中断';
    }
    if (author == null) return null;
    return author.trim().isEmpty ? (isUser ? '用户' : '助手') : author;
  }
  bool get isCardGreeting => cardGreeting != null;
  bool _greetingLocked = false;
  String text;
  String rawMarkdown;
  OxReplyRules? replyRules;
  List<OxReplySegment> replySegments;
  List<OxReplySegment> _streamSegments = const [];
  String? _streamBody;
  List<OxReplySegment> get displaySegments => holdsStreamingText
      ? (identical(_streamBody, text) ? _streamSegments : const [])
      : replySegments;

  void _appendReplyText(String delta) {
    final prior = displaySegments;
    text += delta;
    final rules = replyRules;
    if (rules == null || !rules.live) return;
    _streamBody = text;
    _streamSegments = rules.streaming(
      text, delta, DateTime.now().millisecondsSinceEpoch, prior,
    );
  }

  bool awaitingSegmentCommit = false;
  bool get holdsStreamingText =>
      replyRules != null && deliveryState == 'streaming';

  /// 只检索此刻已经在会话正文中展示的内容。
  String visibleTextAt(int epochMs) {
    if (isUser) return text;
    if (awaitingSegmentCommit) return '';
    if (holdsStreamingText) {
      return displaySegments.takeWhile((part) => part.availableAt <= epochMs)
          .map((part) => part.text).join('\n');
    }
    if (replySegments.isEmpty || replySegments.last.availableAt <= epochMs) return text;
    return replySegments.takeWhile((segment) => segment.availableAt <= epochMs)
        .map((segment) => segment.text).join('\n');
  }

  /// 协议结束后保存完整的展示计划，沿用已显示短句的时刻。
  void _finishReplySegments() {
    final rules = replyRules;
    replyRules = null;
    if (rules == null || text.isEmpty) return;
    replySegments = rules.schedule(
      text, DateTime.now().millisecondsSinceEpoch, previous: _streamSegments,
    );
    _streamBody = null;
    _streamSegments = const [];
    awaitingSegmentCommit = replySegments.isNotEmpty;
  }

  String thinkingText;
  bool? _receivingThought;
  bool get receivingThought => deliveryState == 'streaming' &&
      (_receivingThought ?? (thinkingText.isNotEmpty && text.isEmpty && toolChain.isEmpty));

  OxToolContext? _apiActivityOwner;
  OxAgentTaskStage? _agentTaskStage;
  OxAgentTaskStage? get agentTaskStage => _agentTaskStage;
  int? _agentTaskUpdatedAtMs;

  bool _markAgentTaskStage(OxAgentTaskStage? stage) {
    if (_agentTaskStage == stage && _agentTaskUpdatedAtMs != null) return false;
    _agentTaskStage = stage;
    _agentTaskUpdatedAtMs = DateTime.now().millisecondsSinceEpoch;
    return true;
  }

  List<String> characterBookSources;
  OxCoreMemoryReceipt? _firstCoreMemory;
  OxCoreMemoryReceipt? get firstCoreMemory => _firstCoreMemory;
  OxCoreMemoryReceipt? _firstRecallMemory;
  OxCoreMemoryReceipt? get firstRecallMemory => _firstRecallMemory;
  OxHarnessMemoryReceipt? _harnessMemoryReceipt;
  OxHarnessMemoryReceipt? get harnessMemoryReceipt {
    if (!_isCompletedLocalHarnessReply) return null;
    return _harnessMemoryReceipt;
  }

  OxRequestParameters? _firstRequest;
  OxRequestParameters? get firstRequest => _firstRequest;
  OxPromptProfileReceipt? _firstPromptProfile;
  OxPromptProfileReceipt? get firstPromptProfile => _firstPromptProfile;
  OxOperitPromptReceipt? _firstOperitPrompt;
  OxOperitPromptReceipt? get firstOperitPrompt => _firstOperitPrompt;
  OxSentPromptSnapshot? _sentPromptSnapshot;
  OxSentPromptSnapshot? get sentPromptSnapshot => _sentPromptSnapshot;

  bool get _isApiReply =>
      !isUser &&
      !isCardGreeting &&
      !isImageGenerationReply &&
      !fromTranscript &&
      backend.isEmpty &&
      nativeSession.isEmpty &&
      remoteOrigin.isEmpty;

  bool get _isLocalHarnessReply =>
      !isUser &&
      !isCardGreeting &&
      !fromTranscript &&
      _desktopSource == null &&
      oxHarnessSupports(backend);

  bool get _isCompletedLocalHarnessReply =>
      deliveryState == 'sent' && _isLocalHarnessReply;

  bool get hasPromptProfileDetails =>
      (_isCompletedLocalHarnessReply &&
          firstPromptProfile?.hostContext == true) ||
      (_isApiReply &&
          !isLocalSummary &&
          (firstPromptProfile != null ||
              firstRequest != null ||
              firstCoreMemory != null ||
              firstRecallMemory != null ||
              deliveryState == 'sent' && model.isNotEmpty));

  String harnessMemoryNotice = '';
  String harnessError = '';
  bool _terminalRetryReady = false;
  bool _hostTurnInterrupted = false;
  bool get hostTurnInterrupted => _hostTurnInterrupted;
  bool _terminalWaitEnded = false;
  bool get terminalWaitEnded => _terminalWaitEnded;
  _TerminalStopState? _terminalStop;
  String? get terminalStopLabel => _terminalStop?.label;
  bool get waitingForTerminalStop =>
      _terminalStop == _TerminalStopState.confirming;
  OxStreamCompletion? _providerEnd;

  String? get providerEndLabel => switch (_providerEnd) {
    OxStreamCompletion.interrupted => '连接中断',
    OxStreamCompletion.limited => '达到输出上限',
    OxStreamCompletion.rejected => '服务端已停止回复',
    _ => null,
  };
  final List<OxToolCallTrace> toolChain;
  final List<OxChatAttachment> attachments;
  OxApprovalStatus? approvalStatus;
  List<String> branches;
  int branchIndex;
  int inputTokens;
  int outputTokens;
  int latencyMs;
  bool _reportedInput = false;
  bool _reportedOutput = false;
  bool _reportedLatency = false;
  bool get hasLatency => _reportedLatency || latencyMs > 0;

  String formatLatency({int fractionDigits = 2}) {
    if (!hasLatency) return '';
    if (latencyMs < 1000) return '${latencyMs}ms';
    return '${(latencyMs / 1000).toStringAsFixed(fractionDigits)}s';
  }

  bool get hasInputUsage => _reportedInput || inputTokens > 0;
  bool get hasOutputUsage => _reportedOutput || outputTokens > 0;

  Stopwatch? _requestTimer;
  void _beginRequest() {
    _endRequest();
    _requestTimer = Stopwatch()..start();
  }

  void _endRequest() {
    final timer = _requestTimer;
    if (timer == null) return;
    timer.stop();
    _reportedLatency = true;
    latencyMs += timer.elapsedMilliseconds;
    _requestTimer = null;
  }

  final String _timestampLabel;
  String get timestampLabel => oxChatTime(createdAtMs, fallback: _timestampLabel);
  String get timestampDetail =>
      oxChatTime(createdAtMs, fallback: _timestampLabel, detailed: true);

  /// 消息产生的毫秒时间戳，用于统计与排序。
  ///
  /// 旧记录没有该字段，回读时按 0 处理并视为未知。
  final int createdAtMs;

  /// 'streaming' | 'sent' | 'interrupted' | 'failed'
  String deliveryState;

  /// 本轮所属的用户消息标识。回复行用它把结果归到发起它的那一轮。
  ///
  /// 旧记录为空串，表示该行在补齐字段之前产生。
  String turnId;

  /// 本轮使用的后端原生会话标识。
  String nativeSession;

  /// 产出这条消息的后端标识；空串表示本地 Provider。
  String backend;

  /// 远端来源的协议、主机与端口。接入的电脑会话记录最近接收回复的地址。
  String remoteOrigin;
  bool remoteReceivedViaBackup;

  /// 发起本轮请求时选用的模型。旧消息可能没有记录。
  final String model;

  String get modelLabel {
    final recordedModel = model.trim();
    if (recordedModel.isNotEmpty) return recordedModel;
    return backend.isEmpty ? '' : oxHarnessLabel(backend);
  }

  /// 原始 Harness 事件，按到达顺序保留服务端字段与标识。
  ///
  /// 只做追加，不裁剪不改写，回放与诊断都以它为准。
  final List<Map<String, dynamic>> harnessEvents;

  /// 最终回复轮的签名内容块快照（Anthropic `thinking`+`signature` / Gemini `thoughtSignature`）。
  final List<Map<String, dynamic>> replayContentBlocks;

  void _closePendingToolResults() {
    for (var i = 0; i < toolChain.length; i++) {
      final trace = toolChain[i];
      if (trace.resolvedOutcome == OxToolCallOutcome.pending) {
        toolChain[i] = trace.copyWith(outcome: OxToolCallOutcome.unconfirmed);
      }
    }
  }

  Map<String, dynamic> toJson({
    bool includeHarnessMemoryReceipt = true,
  }) => <String, dynamic>{
    'id': id,
    if (_activitySource case (final owner, final row)) 'activitySource': [owner, row],
    if (_desktopSource case final source?)
      'desktopSource': [source.owner, source.binding, source.bridge, source.digest],
    'attachmentCaption': ?_suppliedAttachmentCaption,
    if (isContactReply) 'contactReply': true,
    if (_dreamingCompletion case (final agent, final epoch)) 'dreamingCompletion': [agent, epoch],
    if (_dreamingRegistration case (final agent, final epoch) when _dreamingCompletion == null)
      'dreamingRegistration': [agent, epoch],
    'isUser': isUser,
    if (fromTranscript) 'fromTranscript': true,
    if (transcriptAuthor != null) 'transcriptAuthor': transcriptAuthor,
    if (isTranscriptSummary) 'transcriptSummary': true,
    if (isHistoricalOnly) 'historicalOnly': true,
    if (fromTranscript && !isUser && terminalActivity.isNotEmpty)
      'terminalActivity': [for (final entry in terminalActivity) entry.toJson()],
    if (cardGreeting case final source?)
      'cardGreeting': {
        'agentId': source.agentId,
        'name': source.name,
        if (_greetingLocked) 'locked': true,
      },
    if (inputSource == OxChatInputSource.followUp ||
        inputSource == OxChatInputSource.interaction ||
        (isUser && inputSource != OxChatInputSource.chat))
      'inputSource': inputSource.name,
    'text': text,
    if (sentQuote case final quote?) 'sentQuote': quote.toJson(),
    if (_deliveredChatFeedback.isNotEmpty) 'deliveredChatFeedback': _deliveredChatFeedback,
    if (_segmentReactions case final stamps? when stamps.isNotEmpty)
      'segmentReactions': [
        for (final entry in stamps.entries)
          {'part': entry.key, 'emoji': entry.value.emoji, 'digest': entry.value.digest},
      ],
    if (_reaction case final stamp?)
      'localReaction': {'emoji': stamp.emoji, 'digest': stamp.digest},
    'rawMarkdown': rawMarkdown,
    'thinkingText': thinkingText,
    if (characterBookSources.isNotEmpty)
      'characterBookSources': characterBookSources,
    'toolChain': toolChain.map((t) => t.toJson()).toList(),
    'attachments': attachments.map((a) => a.toJson()).toList(),
    if (approvalStatus != null) 'approvalStatus': approvalStatus!.name,
    'branches': branches,
    'branchIndex': branchIndex,
    'inputTokens': inputTokens,
    'outputTokens': outputTokens,
    if (_reportedInput && inputTokens == 0) 'reportedInput': true,
    if (_reportedOutput && outputTokens == 0) 'reportedOutput': true,
    if (_reportedLatency && latencyMs == 0) 'reportedLatency': true,
    'latencyMs': latencyMs,
    'timestampLabel': _timestampLabel,
    if (createdAtMs != 0) 'createdAtMs': createdAtMs,
    'deliveryState': deliveryState,
    if (turnId.isNotEmpty) 'turnId': turnId,
    if (nativeSession.isNotEmpty) 'nativeSession': nativeSession,
    if (backend.isNotEmpty) 'backend': backend,
    if (remoteOrigin.isNotEmpty) 'remoteOrigin': remoteOrigin,
    if (remoteOrigin.isNotEmpty && remoteReceivedViaBackup)
      'remoteReceivedViaBackup': true,
    if (model.isNotEmpty) 'model': model,
    if (imageGenerationRequest case final request?)
      'imageGeneration': request.toJson(),
    if (_imageGenerationError.isNotEmpty)
      'imageGenerationError': _imageGenerationError,
    if (_firstCoreMemory case final receipt?) 'firstCoreMemory': receipt.toJson(),
    if (_firstRecallMemory case final receipt?)
      'firstRecallMemory': receipt.toJson(),
    if (harnessMemoryReceipt case final receipt? when includeHarnessMemoryReceipt)
      'harnessMemoryReceipt': receipt.toJson(),
    if (_firstRequest case final params?) 'firstRequest': params.toJson(),
    if (_firstPromptProfile case final receipt?)
      'firstPromptProfile': receipt.toJson(),
    if (_firstOperitPrompt case final receipt?)
      'firstOperitPrompt': receipt.toJson(),
    if (_sentPromptSnapshot case final snapshot?)
      'sentPromptSnapshot': snapshot.toJson(),
    if (harnessEvents.isNotEmpty) 'harnessEvents': harnessEvents,
    if (harnessError.isNotEmpty) 'harnessError': harnessError,
    if (_terminalRetryReady) 'terminalRetryReady': true,
    if (hostTurnInterrupted) 'hostTurnInterrupted': true,
    if (terminalWaitEnded) 'terminalWaitEnded': true,
    if (_terminalStop case final stop?) 'terminalStop': stop.name,
    if (_providerEnd case final end?) 'providerEnd': end.name,
    if (replyRules != null) 'replyRules': replyRules!.toJson(),
    if (replySegments.isNotEmpty)
      'replySegments': replySegments.map((s) => s.toJson()).toList(),
    if (replayContentBlocks.isNotEmpty)
      'replayContentBlocks': replayContentBlocks,
  };

  factory OxChatMessage.fromJson(Map<String, dynamic> json) {
    final rawApproval = OxApprovalStatus.values
        .where((status) => status.name == json['approvalStatus'])
        .firstOrNull;
    final rawDelivery = json['deliveryState'] as String? ?? 'sent';
    final backend = json['backend'] as String? ?? '';
    final harness = oxHarnessSupports(backend);
    final expiredLocalApproval = !harness && rawApproval == OxApprovalStatus.pending;
    final approval = expiredLocalApproval
        ? OxApprovalStatus.timeout
        : harness && rawDelivery == 'streaming' && rawApproval == OxApprovalStatus.pending
            ? null
            : rawApproval;
    final message = OxChatMessage(
      id: json['id'] as String? ?? '',
      isUser: json['isUser'] as bool? ?? false,
      fromTranscript: json['fromTranscript'] == true,
      isTranscriptSummary: json['fromTranscript'] == true && json['transcriptSummary'] == true,
      isHistoricalOnly: json['fromTranscript'] == true &&
          json['historicalOnly'] == true,
      terminalActivity: json['fromTranscript'] == true && json['isUser'] != true
          ? OxHarnessContinuationActivity.read(json['terminalActivity'])
          : const [],
      transcriptAuthor: json['fromTranscript'] == true && json['transcriptAuthor'] is String
          ? json['transcriptAuthor'] as String : null,
      cardGreeting: switch (json['cardGreeting']) {
        {'agentId': String owner, 'name': String name}
            when owner.isNotEmpty && json['isUser'] != true =>
          (agentId: owner, name: name),
        _ => null,
      },
      inputSource: OxChatInputSource.values.where((value) => value.name == json['inputSource']).firstOrNull ?? OxChatInputSource.chat,
      text: json['text'] as String? ?? '',
      sentQuote: OxChatSentQuote.read(json['sentQuote']),
      rawMarkdown: json['rawMarkdown'] as String? ?? '',
      thinkingText: json['thinkingText'] as String? ?? '',
      characterBookSources: json['characterBookSources'] is List
          ? (json['characterBookSources'] as List).whereType<String>().toList()
          : const [],
      toolChain:
          (json['toolChain'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map((row) => OxToolCallTrace.fromJson(row,
                  allowLocalSources: !harness && json['isUser'] != true && json['fromTranscript'] != true))
              .toList() ??
          const <OxToolCallTrace>[],
      attachments:
          (json['attachments'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(OxChatAttachment.fromJson)
              .toList() ??
          const <OxChatAttachment>[],
      approvalStatus: approval,
      branches:
          (json['branches'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      branchIndex: (json['branchIndex'] as num?)?.toInt() ?? 0,
      inputTokens: (json['inputTokens'] as num?)?.toInt() ?? 0,
      outputTokens: (json['outputTokens'] as num?)?.toInt() ?? 0,
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
      timestampLabel: json['timestampLabel'] as String? ?? '',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      deliveryState: rawDelivery == 'streaming' ? 'interrupted' : rawDelivery,
      turnId: json['turnId'] as String? ?? '',
      nativeSession: json['nativeSession'] as String? ?? '',
      backend: backend,
      remoteOrigin: json['remoteOrigin'] is String
          ? OxAppProviders.harnessEndpointOrigin(json['remoteOrigin'] as String) ?? ''
          : '',
      remoteReceivedViaBackup: json['remoteReceivedViaBackup'] == true,
      model: json['model'] is String ? json['model'] as String : '',
      imageGenerationRequest: OxImageGenerationRequest.read(json['imageGeneration']),
      harnessEvents:
          (json['harnessEvents'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[],
      replyRules: OxReplyRules.readSnapshot(json['replyRules']),
      replySegments: OxReplySegment.read(json['replySegments']),
      replayContentBlocks:
          (json['replayContentBlocks'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          <Map<String, dynamic>>[],
    );
    if (json['deliveredChatFeedback'] case final String feedback
        when message.isUser && feedback.length <= 8192) {
      message._deliveredChatFeedback = feedback;
    }
    message._contactReply = !message.isUser && json['contactReply'] == true;
    if (json['segmentReactions'] case final List rows when !message.isUser) {
      for (final row in rows.take(message.replySegments.length)) {
        if (row case {'part': int part, 'emoji': String emoji, 'digest': String digest}
            when part >= 0 && part < message.replySegments.length - 1 &&
                oxIsChatReaction(emoji) && digest == message._segmentDigest(part)) {
          (message._segmentReactions ??= {})[part] = (emoji: emoji, digest: digest);
        }
      }
    }
    if (json['localReaction'] case {
      'emoji': final String emoji,
      'digest': final String digest,
    } when !message.isUser && oxIsChatReaction(emoji) &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      message._reaction = (emoji: emoji, digest: digest);
    }
    if (message.isImageGenerationReply) {
      message._imageGenerationError = switch (json['imageGenerationError']) {
        _ when rawDelivery == 'streaming' => '上次图片生成已中断。',
        final String error => error,
        _ => '',
      };
    }
    final promptProfile = OxPromptProfileReceipt.read(json['firstPromptProfile']);
    if (message._isApiReply) {
      message._firstRequest = OxRequestParameters.read(json['firstRequest']);
      if (promptProfile?.hostContext == false) {
        message._firstPromptProfile = promptProfile;
      }
      if (!message.inputSource.isBackground) {
        message._firstOperitPrompt = OxOperitPromptReceipt.read(json['firstOperitPrompt']);
        message._firstCoreMemory = OxCoreMemoryReceipt.read(json['firstCoreMemory']);
        message._firstRecallMemory = OxCoreMemoryReceipt.read(
          json['firstRecallMemory'],
          recall: true,
        );
      }
      message._sentPromptSnapshot = OxSentPromptSnapshot.read(
        json['sentPromptSnapshot'],
      );
    }
    message._providerEnd = OxStreamCompletion.values
        .where((end) => end.name == json['providerEnd'])
        .firstOrNull;
    if (json['cardGreeting'] case {'locked': true}) {
      message._greetingLocked = true;
    }
    if (json['desktopSource'] case [String owner, String binding, String bridge, String digest]) {
      message._desktopSource = (owner: owner, binding: binding, bridge: bridge, digest: digest);
    }
    if (message._isCompletedLocalHarnessReply) {
      if (promptProfile?.hostContext == true) {
        message._firstPromptProfile = promptProfile;
        message._firstOperitPrompt = OxOperitPromptReceipt.readHostContext(
          json['firstOperitPrompt'],
        );
      }
      message._harnessMemoryReceipt = OxHarnessMemoryReceipt.read(
        json['harnessMemoryReceipt'],
      );
    }
    message._reportedInput = json['reportedInput'] == true;
    message._reportedOutput = json['reportedOutput'] == true;
    message._reportedLatency = json['reportedLatency'] == true;
    if (json['activitySource'] case [String owner, String row]
        when owner.isNotEmpty && row.isNotEmpty) {
      message._activitySource = (owner, row);
    }
    if (expiredLocalApproval) {
      // 工具按声明顺序执行。第一个未完成的调用正在等审批，后续调用尚未轮到。
      final index = message.toolChain.indexWhere(
        (trace) => trace.resolvedOutcome == OxToolCallOutcome.pending,
      );
      if (index >= 0) {
        message.toolChain[index] = message.toolChain[index].copyWith(
          success: false,
          isError: true,
          outcome: OxToolCallOutcome.timeout,
          outputSummary: '审批已过期',
        );
      }
    }
    if (harness || expiredLocalApproval || rawDelivery == 'streaming') {
      message._closePendingToolResults();
    }
    if (harness) {
      if (json['harnessError'] case final String error) message.harnessError = error;
      message._terminalRetryReady = json['terminalRetryReady'] == true &&
          (rawDelivery == 'interrupted' || rawDelivery == 'failed');
      message._hostTurnInterrupted =
          rawDelivery == 'interrupted' && json['hostTurnInterrupted'] == true;
      message._terminalWaitEnded =
          message.deliveryState == 'interrupted' && json['terminalWaitEnded'] == true;
      if (message.deliveryState == 'interrupted') {
        message._terminalStop = _TerminalStopState.values
            .where((stop) => stop.name == json['terminalStop'])
            .firstOrNull;
        if (message.waitingForTerminalStop) {
          message._terminalStop = _TerminalStopState.unconfirmed;
        }
      }
    }
    if (json['attachmentCaption'] case bool caption) message._suppliedAttachmentCaption = caption;
    if (json['dreamingRegistration'] case [String agent, String epoch]) {
      message._dreamingRegistration = (agent, epoch);
    }
    if (json['dreamingCompletion'] case [String agent, String epoch]) {
      message._dreamingCompletion = (agent, epoch);
    }
    return message;
  }
}

const oxLegacyChatSessionPrefix = 'legacy-android-chat-';

class OxChatRuntimeController extends ChangeNotifier {
  OxChatRuntimeController({
    OxAppProviders? appProviders,
    OxPersistenceService? persistence,
    OxChatStreamService? streamService,
    OxHarnessService? harnessService,
    bool seedInitialDemo = true,
    bool seedCardGreeting = true,
    bool resumeHarness = true,
    OxGroupMemberDispatch? groupDispatch,
  }) : _appProviders = appProviders,
       _groupDispatch = groupDispatch,
       _persistence = groupDispatch == null ? persistence ?? appProviders?.persistence : null,
       _streamService = streamService ?? OxChatStreamService(),
       _harnessService =
           harnessService ??
           appProviders?.harnessService ??
           OxHarnessService() {
    final restored = groupDispatch != null || _restoreFromPersistence();
    if (groupDispatch case final dispatch?) {
      final task = dispatch.task;
      sessions.add(
        OxChatSessionMeta(
          id: task.session,
          title: dispatch.title,
          agentId: task.agent,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
      activeSessionId = task.session;
      _sessionMessages[task.session] = List.of(dispatch.history);
      if (dispatch.attachments.isNotEmpty) {
        _pendingAttachments[task.session] = List.of(dispatch.attachments);
      }
    } else if (!restored && seedInitialDemo) {
      _seedDemoConversation();
    } else if (sessions.isEmpty || activeSessionId.isEmpty) {
      const defaultId = 's_main';
      sessions.insert(
        0,
        OxChatSessionMeta(
          id: defaultId,
          title: '新对话',
          agentId: _appProviders?.currentAgentId ?? 'ox',
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ).._initialProjectRoutePending = _appProviders?.desktopHarnessHost != null,
      );
      activeSessionId = defaultId;
      final initial = seedCardGreeting
          ? _newChatMessages(defaultId, sessions.first.agentId)
          : <OxChatMessage>[];
      _sessionMessages[defaultId] = initial;
      if (initial.isNotEmpty) _persistSafely();
    }
    if (groupDispatch == null) {
      _syncSelectionToAppProviders(restoring: true);
      _appProviders?.bindChatMemory(
        this,
        (agent) => memoryConversationRecords(agent, includeOriginals: false),
        dreamingChatSource,
      );
    }
    _appProviders?.addListener(_checkPetAgents);
    _appProviders?.addListener(_checkPendingUserQuestion);
    _appProviders?.addListener(_checkPendingMcpConnection);
    _appProviders?.addListener(_checkPendingCredentialRequest);
    _appProviders?.addListener(_checkPendingMcpElicitation);
    _appProviders?.addListener(_syncAgentTaskActivity);
    _appProviders?.addListener(_syncAgentRequests);
    if (resumeHarness && groupDispatch == null) _resumeSavedHarnessTurn();
    _syncAgentTaskActivity();
  }

  void Function(({String agent, String session}) owner)? onHumanTurnAccepted;
  bool get hasSavedHarnessTurn =>
      _harnessReplay != null ||
      _deferredNamedHarnessReplays.isNotEmpty ||
      _routableTerminalReplay() != null;
  void resumeRetainedHarnessTurn() {
    _resumeSavedHarnessTurn();
  }
  // 外部内容直接合入草稿时沿用原有的 UTF-16 长度限制。
  static const int maxDraftChars = 8000;

  final OxAppProviders? _appProviders;
  final OxGroupMemberDispatch? _groupDispatch;
  OxAppProviders? get appProviders => _appProviders;
  final OxPersistenceService? _persistence;
  final _uncommittedReplies = <OxChatMessage>{};
  final OxChatStreamService _streamService;
  Timer? _chatFeedbackTimer;
  OxChatStreamService? _chatFeedbackProbe;
  final OxHarnessService _harnessService;
  OxImageGenerationCall? _activeImageGeneration;

  List<OxProviderConfig> imageGenerationProvidersFor(String sessionId) =>
      _imageGenerationProvidersFor(sessionId);

  OxProviderConfig? imageGenerationProviderFor(String sessionId) =>
      imageGenerationProvidersFor(sessionId).firstOrNull;

  /// 将请求记入原会话后，异步生成并保存图片。
  Future<bool> generateImage(
    OxImageGenerationRequest request, {
    required String sessionId,
  }) async => _startImageGeneration(request, sessionId);

  /// 使用已保存的请求重试失败或中断的图片，沿用原回复位置。
  Future<bool> retryImageGeneration(
    String assistantMessageId, {
    required String sessionId,
  }) async => _retryImageGeneration(assistantMessageId, sessionId);

  /// 等待用户确认的工具链上下文，键为回复消息 ID。
  final Map<String, _PendingToolApproval> _pendingApprovals =
      <String, _PendingToolApproval>{};
  OxPendingUserQuestion? _pendingUserQuestion;
  OxPendingMcpConnection? _pendingMcpConnection;
  OxPendingCredentialRequest? _pendingCredentialRequest;
  OxPendingMcpElicitation? _pendingMcpElicitation;

  /// 当前进行中的 Harness 轮次句柄。
  OxHarnessTurnHandle? _activeHarnessCall;
  OxOperitPromptCancellation? _activeHarnessPrompt;

  /// 当前轮次的操作令牌。
  ///
  /// 在第一处异步等待之前生成：准备、请求、接收、持久化、完成与取消
  /// 全过程都由它标识。旧操作只能释放自己持有的令牌，不会清掉后来者。
  Object? _activeOperationToken;
  OxOperitLinuxTrial? _activeOperitRun;
  OxOperitToolInvocation? _activeOperitToolHook;
  ({OxChatMessage reply, OxToolCancellation cancellation})? _activeCancellableToolCall;
  bool _desktopSaving = false;
  OxHarnessCall? _nativeHistoryCall;

  /// 当前轮次的操作令牌（只读，供诊断与测试）。
  Object? get activeOperationToken => _activeOperationToken;

  /// 已被取消的操作令牌。
  ///
  /// 取消后令牌会从 _activeOperationToken 清空，但旧请求的收尾仍要知道
  /// 「这一轮是被取消的」，不能把它的回复状态改回 streaming，也不能
  /// 释放新请求的所有权。
  final Set<Object> _cancelledOperations = <Object>{};

  /// 进行中的 compact 操作令牌；为空表示没有 compact 在跑。
  ///
  /// 用独立令牌而不是会话字符串：同一会话上先后两次压缩能被区分，
  /// 旧操作的收尾不会释放新操作的状态。
  Object? _activeCompactToken;

  /// 进行中的 compact 所属会话，用于诊断。
  String? _activeCompactOwner;

  /// 是否有压缩正在进行。
  bool get isCompacting => _activeCompactToken != null;

  /// 进行中压缩所属的会话；没有时为 null。
  String? get compactingSessionId => _activeCompactOwner;

  /// 按会话归属的待发送附件。
  ///
  /// 选择结果写在这里，发送时绑定到本轮用户消息；切会话不会串到别的
  /// 对话。每个会话是独立列表，多附件不会互相覆盖。
  final Map<String, List<OxChatAttachment>> _pendingAttachments =
      <String, List<OxChatAttachment>>{};

  /// 当前会话的待发送附件。
  List<OxChatAttachment> get pendingAttachments =>
      List<OxChatAttachment>.unmodifiable(
        _pendingAttachments[activeSessionId] ?? const <OxChatAttachment>[],
      );

  /// 在当前会话添加一个待发送附件。
  void addPendingAttachment(OxChatAttachment attachment) {
    addPendingAttachments([attachment], session: activeSession);
  }

  /// 将同次选择的附件存入发起会话。同一路径更新原项，已删除的会话忽略结果。
  bool addPendingAttachments(
    List<OxChatAttachment> attachments, {
    required OxChatSessionMeta session,
    OxChatAttachment? replace,
  }) {
    if (_disposed || attachments.isEmpty || !sessions.contains(session)) {
      return false;
    }
    final previous = _pendingAttachments[session.id];
    final List<OxChatAttachment> merged;
    if (replace == null) {
      merged = _mergeDraftAttachments(previous, attachments);
    } else {
      if (previous == null || attachments.length != 1) return false;
      final index = previous.indexOf(replace);
      final next = attachments.single;
      if (index < 0 || previous.any((item) => item != replace && item.path == next.path)) {
        return false;
      }
      merged = [...previous]..[index] = next;
    }
    _pendingAttachments[session.id] = merged;
    try {
      _persistNow();
      // 凭据迁移期间的普通保存可能延迟，附件以实际落盘为准。
      if (_persistence case final store? when _groupDispatch == null) {
        final pending = store.loadSync()['chatPendingAttachments'];
        final rows = pending is Map ? pending[session.id] : null;
        if (rows is! List ||
            rows.length != merged.length ||
            merged.indexed.any((entry) {
              final (index, attachment) = entry;
              final row = rows[index];
              return row is! Map || !mapEquals(row, attachment.toJson());
            })) {
          throw const FileSystemException('草稿等待写入');
        }
      }
    } catch (_) {
      if (previous == null) {
        _pendingAttachments.remove(session.id);
      } else {
        _pendingAttachments[session.id] = previous;
      }
      _persistSafely();
      rethrow;
    }
    notifyListeners();
    return true;
  }

  /// 仅释放内存和已保存聊天都未引用的选择器副本。
  List<String> unreferencedPickedAttachments(Iterable<String> paths) {
    final unused = paths.toSet()..remove('');
    for (final files in _pendingAttachments.values) {
      for (final file in files) {
        unused.remove(file.path);
      }
    }
    for (final messages in _sessionMessages.values) {
      for (final message in messages) {
        for (final file in message.attachments) {
          unused.remove(file.path);
        }
      }
    }
    final store = _persistence;
    if (store == null || unused.isEmpty) return unused.toList();

    void keepStoredPaths(Object? rows) {
      if (rows is List) {
        for (final file in rows.whereType<Map>()) {
          unused.remove(file['path']);
        }
      }
    }

    try {
      final state = store.loadSync();
      if (store.stateUnavailable || state.isEmpty) return const [];
      if (state['chatPendingAttachments'] case final Map pending) {
        pending.values.forEach(keepStoredPaths);
      }
      if (state['chatMessages'] case final Map history) {
        for (final rows in history.values.whereType<List>()) {
          for (final message in rows.whereType<Map>()) {
            keepStoredPaths(message['attachments']);
          }
        }
      }
      return unused.toList();
    } catch (_) {
      return const [];
    }
  }

  /// 移除一个待发送附件。
  void removePendingAttachment(String attachmentId) {
    final list = _pendingAttachments[activeSessionId];
    if (list == null) return;
    list.removeWhere((item) => item.id == attachmentId);
    if (list.isEmpty) _pendingAttachments.remove(activeSessionId);
    _persistNow();
    notifyListeners();
  }

  /// 清空当前会话的待发送附件。
  void clearPendingAttachments() {
    if (_pendingAttachments.remove(activeSessionId) != null) {
      _persistNow();
      notifyListeners();
    }
  }

  /// 当前 Harness 轮次所属会话，用于晚回归档。
  String? _harnessSessionId;

  /// 当前 Harness 轮次对应的回复消息。
  OxChatMessage? _harnessReply;
  _HarnessPendingApproval? _harnessApproval;
  OxHarnessReplay? _harnessReplay;
  final _deferredNamedHarnessReplays = <String, OxHarnessReplay>{};
  OxHarnessReplay? _desktopWatchReplay;
  ({
    int token,
    String agent,
    String binding,
    bool usesContainer,
    int? lastSyncedAtMs,
  })? _harnessActivityRun;
  final _watchCodes = <(String, String), ({OxHarnessReplay replay, OxWatchCode code, Uri? endpoint})>{};
  final _finishedWatches = <(String, String), ({OxHarnessReplay replay, DateTime until, Timer timer})>{};
  final _watchRequests = <(String, String)>{};
  OxHarnessConnectionConfig? _replayConfig;
  bool _dirtyHarnessTerminal = false;
  Timer? _containerReplySave;

  ({String id, String title, String detail, bool submitting, String? error})?
  harnessApprovalFor(String messageId, {String? sessionId}) {
    final approval = _harnessApproval;
    if (approval == null || approval.messageId != messageId ||
        phase == OxStreamPhase.reconnecting ||
        _harnessSessionId != (sessionId ?? activeSessionId)) {
      return null;
    }
    return (
      id: approval.id,
      title: approval.title,
      detail: approval.detail,
      submitting: approval.submitting,
      error: approval.error,
    );
  }

  /// 每个按钮对应界面当前展示的调用。同一条消息中的下一项会获得独立决定。
  OxChatApproval? approvalFor(String messageId, {String? sessionId}) {
    final owner = sessionId ?? activeSessionId;
    final local = _pendingApprovals[messageId];
    if (local != null && local.sessionId == owner) {
      return (
        tool: local.roundCalls[local.pendingIndex].trace,
        decide: (status) {
          if (local.sessionId == (sessionId ?? activeSessionId) &&
              identical(_pendingApprovals[messageId], local)) {
            resolveApproval(messageId, status, sessionId: sessionId);
          }
        },
      );
    }
    final remote = _harnessApproval;
    if (remote == null || remote.messageId != messageId ||
        phase == OxStreamPhase.reconnecting || _harnessSessionId != owner) {
      return null;
    }
    return (
      tool: null,
      decide: (status) {
        if (phase != OxStreamPhase.reconnecting &&
            _harnessSessionId == (sessionId ?? activeSessionId) &&
            identical(_harnessApproval, remote)) {
          resolveApproval(messageId, status, sessionId: sessionId);
        }
      },
    );
  }

  OxStreamPhase phase = OxStreamPhase.idle;
  String _selectedSession = 's_main';
  int _sessionSelectionRevision = 0;
  int get sessionSelectionRevision => _sessionSelectionRevision;
  String get activeSessionId => _selectedSession;
  set activeSessionId(String value) {
    if (value == _selectedSession) return;
    _cancelChatFeedbackProbe();
    _streamService.cancelPendingRetries();
    _selectedSession = value;
    _sessionSelectionRevision++;
    if (_pendingCredentialRequest case final request?
        when request._selectionRevision != null) {
      _finishCredentialRequest(
        request,
        OxChatCredentialRequestStatus.expired,
        publish: false,
      );
    }
    if (_pendingMcpElicitation case final request?
        when request._selectionRevision != null) {
      _finishMcpElicitation(
        request,
        OxChatMcpElicitationStatus.cancelled,
        publish: false,
      );
    }
  }
  String? streamingSessionId;

  final _chatEffectClock = Stopwatch()..start();
  Duration? _lastChatEffect;
  OxChatEffectPresenter? Function()? _captureChatEffect;

  /// 在新对话轮次开始时，向当前聊天视口取得本轮播放入口。
  VoidCallback attachChatEffectViewport(OxChatEffectPresenter? Function() capture) {
    _captureChatEffect = capture;
    return () {
      if (identical(_captureChatEffect, capture)) _captureChatEffect = null;
    };
  }

  OxChatEffectPresenter? _presentChatEffectFor(OxToolContext owner, int revision) {
    bool sameOwner() => !_disposed &&
        sessionSelectionRevision == revision &&
        activeSessionId == owner.sessionId &&
        activeSession.agentId == owner.agentId &&
        _appProviders?.currentAgentId == owner.agentId;

    final capture = _captureChatEffect;
    if (capture == null || !sameOwner()) return null;
    final present = capture();
    if (present == null) return null;
    var shown = false;
    return (effect) {
      if (!identical(capture, _captureChatEffect) || !sameOwner()) {
        return OxChatEffectStatus.skipped;
      }
      final now = _chatEffectClock.elapsed;
      final last = _lastChatEffect;
      if (shown || last != null && now - last < const Duration(seconds: 4)) {
        return OxChatEffectStatus.throttled;
      }
      final result = present(effect);
      if (result == OxChatEffectStatus.shown) {
        shown = true;
        _lastChatEffect = now;
      }
      return result;
    };
  }

  OxChatMessage? get activeStreamingReply {
    if (streamingSessionId != activeSessionId) return null;
    final reply = _harnessReply ?? _streamingTarget ?? messages.lastOrNull;
    return reply != null && !reply.isUser && reply.deliveryState == 'streaming'
        ? reply
        : null;
  }

  ({Object operation, String session, bool projectRoute})? _sendPreparation;

  String? get preparingSendSession {
    final preparation = _sendPreparation;
    return preparation != null &&
            identical(_activeOperationToken, preparation.operation)
        ? preparation.session
        : null;
  }

  bool get preparingProjectRoute =>
      preparingSendSession != null && _sendPreparation?.projectRoute == true;

  String? get preparingAttachmentSession =>
      preparingProjectRoute ? null : preparingSendSession;

  void _prepareSend(Object operation, String session, {bool projectRoute = false}) {
    _sendPreparation = (operation: operation, session: session, projectRoute: projectRoute);
    _notifySafely();
  }

  void _endSendPreparation(Object operation) {
    if (_sendPreparation?.operation == operation) {
      _sendPreparation = null;
    }
    _cancelledOperations.remove(operation);
  }

  ({Object operation, String session})? _archiveTurnOwner;

  /// 返回目标 Agent 仍需处理的会话。没有绑定回复的发送准备也保留会话归属。
  OxAgentArchiveActivity? archiveActivityFor(String agent) {
    final task = _appProviders?.agentPresence.archiveActivityFor(agent);
    if (task != null) return task;
    final admitted = _archiveTurnOwner;
    final owner =
        preparingSendSession ??
        streamingSessionId ??
        (admitted != null &&
                identical(admitted.operation, _activeOperationToken)
            ? admitted.session
            : null);
    final session = sessions
        .where((s) => s.id == owner && s.agentId == agent)
        .firstOrNull;
    if (session != null && _activeOperationToken != null) {
      return (
        session: session.id,
        title: session.title,
        status: streamingSessionId == null ? '正在准备发送' : '正在生成回复',
        task: runningNotificationTask,
      );
    }
    for (final reply in _uncommittedReplies) {
      final owner = sessions
          .where((s) => s.agentId == agent && messagesOf(s.id).contains(reply))
          .firstOrNull;
      if (owner != null) {
        return (
          session: owner.id,
          title: owner.title,
          status: '回复待保存',
          task: (
            session: owner.id,
            agent: agent,
            message: reply.id,
            turn: reply.turnId,
          ),
        );
      }
    }
    return null;
  }

  bool prepareAgentArchive(String agent) =>
      !_disposed &&
      archiveActivityFor(agent) == null &&
      (!_chatCheckpointFailed || _persistSafely());

  OxChatTaskRef? get runningNotificationTask {
    final reply = _harnessReply ?? _streamingTarget;
    if (reply == null || reply.turnId.isEmpty ||
        reply.deliveryState != 'streaming' || _activeOperationToken == null) {
      return null;
    }
    final session = sessions.where((s) => s.id == streamingSessionId).firstOrNull;
    if (session == null || _appProviders?.activeAgentById(session.agentId) == null) {
      return null;
    }
    return (agent: session.agentId, session: session.id, message: reply.id, turn: reply.turnId);
  }

  OxChatMessage? notificationMessage(OxChatTaskRef task) {
    if (_appProviders?.activeAgentById(task.agent) == null ||
        !sessions.any((s) => s.id == task.session && s.agentId == task.agent)) {
      return null;
    }
    return _sessionMessages[task.session]?.where((m) =>
        !m.isUser && m.id == task.message && m.turnId == task.turn).firstOrNull;
  }

  bool canPromoteNotificationTask(OxChatTaskRef task) {
    final input = messagesOf(task.session).reversed.where((row) => row.id == task.turn).firstOrNull;
    return input != null && input.isUser && !input.fromTranscript && !input.inputSource.isBackground;
  }

  bool stopNotificationTask(OxChatTaskRef task) {
    if (runningNotificationTask != task || notificationMessage(task) == null) return false;
    stopStream();
    return true;
  }

  int _streamTokenCounter = 0;
  int get requestRevision => _streamTokenCounter;
  int? _activeStreamToken;
  String? highlightedMessageId;
  String? _messageRevealQuery;
  bool _messageRevealPreferContext = false;
  int _messageRevealEpoch = 0;

  int get messageRevealEpoch => _messageRevealEpoch;
  String? get messageRevealQuery => _messageRevealQuery;
  bool get messageRevealPreferContext => _messageRevealPreferContext;
  final _sessionErrors = <String, ({
    String message,
    String? userMessageId,
    (String, String)? attachmentOwner,
    bool needsModelSetup,
  })>{};

  String? get lastErrorMessage => _sessionErrors[activeSessionId]?.message;

  String? get threadErrorMessage {
    final error = _sessionErrors[activeSessionId];
    return error?.needsModelSetup == true ? null : error?.message;
  }

  String? get composerModelSetupError {
    final error = _sessionErrors[activeSessionId];
    final providers = _appProviders;
    if (error == null || !error.needsModelSetup || providers == null) return null;
    final session = activeSession;
    final agent = providers.activeAgentById(session.agentId);
    if (agent == null ||
        session.usesDesktopSettings ||
        harnessConfigForSession(session) != null) {
      return null;
    }
    return _resolveConfiguredApiChatModel(providers, agent, session) == null
        ? error.message
        : null;
  }

  set lastErrorMessage(String? message) {
    if (message == null) {
      _sessionErrors.remove(activeSessionId);
    } else {
      _setSessionError(activeSessionId, message);
    }
  }

  void _setSessionError(String sessionId, String message, {
    String? userMessageId,
    (String, String)? attachmentOwner,
    bool needsModelSetup = false,
  }) {
    _sessionErrors[sessionId] = (
      message: message,
      userMessageId: userMessageId,
      attachmentOwner: attachmentOwner,
      needsModelSetup: needsModelSetup,
    );
  }

  OxChatMessage? get retryableFailedMessage {
    if (_activeOperationToken != null ||
        _activeCompactToken != null ||
        activeSession._parkedTerminalReplay != null) {
      return null;
    }
    final failure = _sessionErrors[activeSessionId];
    final id = failure?.userMessageId;
    if (id == null) return null;
    final config = harnessConfigForSession(activeSession);
    final canRetryFiles = failure?.attachmentOwner != null &&
        config != null &&
        failure!.attachmentOwner == (activeSession.agentId, config.binding);
    final hasDraft = currentDraft.trim().isNotEmpty || pendingAttachments.isNotEmpty;
    return messages
        .where((row) =>
            row.id == id &&
            row.isUser && row.imageGenerationRequest == null && row.inputSource != OxChatInputSource.desktopPet &&
            row.inputSource != OxChatInputSource.planClarification &&
            (!hasDraft || row.inputSource == OxChatInputSource.planImplementation) &&
            (row.attachments.isEmpty ||
                canRetryFiles && row.attachments.every((a) => a.hasLocalFile && a.sha256.isNotEmpty)) &&
            row.text.trim().isNotEmpty)
        .firstOrNull;
  }

  Future<bool> resendFailedMessage() async {
    final message = retryableFailedMessage;
    if (message == null) return false;
    return _sendConfiguredMessage(message.text, retry: message);
  }
  bool multiSelect = false;
  final Set<String> selectedIds = <String>{};
  String _acceptedShare = '';
  final _quoteDrafts = <String, _QuoteDraft>{};
  final Map<String, String> _drafts = <String, String>{};
  final Map<String, List<OxChatMessage>> _sessionMessages =
      <String, List<OxChatMessage>>{};
  OxArchiveStore? _archiveStore;
  OxSessionArchive? _archiveHandle;

  /// 归档会话在内存里保留的尾部窗口条数。
  static const int archiveHotWindow = 120;
  final Map<String, int> _archiveWindowLoaded = <String, int>{};

  /// 冷库与主状态文件同目录。打不开时返回 null，归档退回“只写标记”，
  /// 绝不因为拆库失败而丢原文。
  OxSessionArchive? get _sessionArchive {
    final opened = _archiveHandle;
    if (opened != null) return opened;
    final service = _persistence;
    if (service == null) return null;
    try {
      final store = OxArchiveStore(
        dbPath: '${File(service.filePath).parent.path}/chat_archive.db',
      );
      final archive = OxSessionArchive(store);
      service.archiveForBackup = archive;
      _archiveStore = store;
      return _archiveHandle = archive;
    } catch (_) {
      return null;
    }
  }
  final List<OxChatSessionMeta> sessions = <OxChatSessionMeta>[];
  final Map<String, String> _lastActiveBranchByFamily = <String, String>{};
  static final RegExp _legacyBranchSuffixPattern = RegExp(
    r'\s*·\s*分支(?:\s*\(\d+\)|\s+\d+)?$',
  );

  String branchFamilyKey(OxChatSessionMeta session) {
    final byId = <String, OxChatSessionMeta>{
      for (final s in sessions) s.id: s,
    };
    var cur = session;
    final visited = <String>{cur.id};
    while (true) {
      final fork = cur._fork;
      if (fork == null || fork.agent != cur.agentId) {
        return '${session.agentId}\u0000${cur.id}';
      }
      final parent = byId[fork.sourceSession];
      if (parent == null || parent.agentId != cur.agentId) {
        return '${session.agentId}\u0000${fork.sourceSession}';
      }
      if (!visited.add(parent.id)) {
        return '${session.agentId}\u0000${parent.id}';
      }
      cur = parent;
    }
  }

  List<OxChatSessionMeta> branchFamilyOf(String sessionId) {
    final target = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (target == null) return const [];
    final key = branchFamilyKey(target);
    return [
      for (final s in sessions)
        if (branchFamilyKey(s) == key) s,
    ];
  }

  OxChatSessionMeta? branchFamilyRoot(OxChatSessionMeta session) {
    for (final s in branchFamilyOf(session.id)) {
      if (s._fork == null || s._fork!.agent != s.agentId) return s;
    }
    return null;
  }

  String sessionLibraryTitle(OxChatSessionMeta session) {
    final root = branchFamilyRoot(session);
    if (root != null) return root.title;
    final stripped = session.title.replaceFirst(_legacyBranchSuffixPattern, '').trim();
    return stripped.isEmpty ? session.title : stripped;
  }

  String sessionLibraryTimeLabel(OxChatSessionMeta session) {
    final family = branchFamilyOf(session.id);
    if (family.length <= 1) return sessionTimeLabel(session);
    var maxTime = _sessionTime(session);
    var fallback = session.updatedAt;
    for (final member in family) {
      final t = _sessionTime(member);
      if (t > maxTime) {
        maxTime = t;
        fallback = member.updatedAt;
      }
    }
    return oxChatTime(maxTime, fallback: fallback);
  }

  void _rememberBranchFamilySelection(OxChatSessionMeta? session) {
    if (session == null) return;
    _lastActiveBranchByFamily[branchFamilyKey(session)] = session.id;
  }

  int _sessionTime(OxChatSessionMeta session) {
    final stored = DateTime.tryParse(session.updatedAt)?.millisecondsSinceEpoch ?? 0;
    final rows = _sessionMessages[session.id];
    if (rows != null) {
      for (final message in rows.reversed) {
        final stamp = message.createdAtMs;
        if (stamp > 0 && stamp <= 253402300799999) {
          return stamp > stored ? stamp : stored;
        }
      }
    }
    return stored;
  }

  String sessionTimeLabel(OxChatSessionMeta session) =>
      oxChatTime(_sessionTime(session), fallback: session.updatedAt);

  List<OxChatSessionMeta> get recentSessions =>
      librarySessions.where((s) => !s.isArchived).toList();

  List<OxChatSessionMeta> get librarySessions {
    final grouped = <String, List<({int index, OxChatSessionMeta session, int at})>>{};
    for (final (index, session) in sessions.indexed) {
      final key = branchFamilyKey(session);
      grouped.putIfAbsent(key, () => []).add((
        index: index,
        session: session,
        at: _sessionTime(session),
      ));
    }
    final ordered = <({int index, OxChatSessionMeta session, int pin, int at})>[];
    grouped.forEach((familyKey, group) {
      final allArchived = group.every((row) => row.session.isArchived);
      final pool = [
        for (final row in group)
          if (row.session.isArchived == allArchived) row,
      ];
      final rememberedId = _lastActiveBranchByFamily[familyKey];
      var rep = pool.first;
      var matchedActive = false;
      var matchedRemembered = false;
      for (final row in pool) {
        if (row.session.id == activeSessionId) {
          rep = row;
          matchedActive = true;
          break;
        }
        if (!matchedRemembered && rememberedId != null && row.session.id == rememberedId) {
          rep = row;
          matchedRemembered = true;
        } else if (!matchedRemembered &&
            (row.at > rep.at || (row.at == rep.at && row.index < rep.index))) {
          rep = row;
        }
      }
      if (matchedActive) {
        // Active session always wins as the representative.
      }
      var familyPin = 0;
      var familyAt = 0;
      for (final row in group) {
        if (!row.session.isArchived && row.session.isPinned && row.session._pinTime > familyPin) {
          familyPin = row.session._pinTime;
        }
        if (row.at > familyAt) familyAt = row.at;
      }
      ordered.add((
        index: rep.index,
        session: rep.session,
        pin: familyPin,
        at: familyAt,
      ));
    });
    ordered.sort((a, b) {
      final pin = b.pin.compareTo(a.pin);
      if (pin != 0) return pin;
      final time = b.at.compareTo(a.at);
      return time != 0 ? time : a.index.compareTo(b.index);
    });
    return [for (final row in ordered) row.session];
  }

  bool _hasProjectRouteSnapshots = false;

  Timer? _streamTimer;

  /// 是否已释放。dispose 后任何 notifyListeners 都会抛异常，
  /// 定时器回调可能已在执行队列中，因此需要显式守卫。
  bool _disposed = false;
  _OxAssistantReply? _assistantReply;

  void attachAssistantReply() {
    if (_disposed || _assistantReply != null) return;
    _assistantReply = _OxAssistantReply(this)..attach();
  }
  Timer? _draftPersistTimer;
  OxChatMessage? _streamingTarget;
  String _streamingFullText = '';
  int _streamingCursor = 0;

  bool _restoreFromPersistence([Map<String, dynamic>? saved]) {
    final data = saved ?? _persistence?.loadSync();
    if (data == null || data.isEmpty) return false;
    final rawSessions = data['chatSessions'];
    if (rawSessions is! List<dynamic> || rawSessions.isEmpty) return false;

    final restored = _readSessionsWithProjectRoutes(rawSessions, data);
    sessions
      ..clear()
      ..addAll(restored.sessions);

    final rawMessages = data['chatMessages'];
    _sessionMessages.clear();
    if (rawMessages is Map<String, dynamic>) {
      final owners = {for (final s in sessions) s.id: s.agentId};
      for (final entry in rawMessages.entries) {
        if (entry.value is List<dynamic>) {
          final rows = (entry.value as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map((row) => _readLocalMessage(row, entry.key, owners[entry.key]))
              .toList();
          if (rows.length > 1 && rows.first.isCardGreeting) {
            rows.first._greetingLocked = true;
          }
          _sessionMessages[entry.key] = rows;
        }
      }
    }
    for (final session in sessions) {
      final replay = session._parkedTerminalReplay;
      if (replay != null && _savedReplayReply(replay) == null) {
        session._parkedTerminalReplay = null;
      }
    }

    final savedReplay = OxHarnessReplay.fromJson(data['chatHarnessReplay']);
    _harnessReplay = null;
    if (savedReplay != null && rawMessages is Map) {
      final rows = rawMessages[savedReplay.owner];
      final last = rows is List ? rows.lastOrNull : null;
      if (last is Map &&
          last['deliveryState'] == 'streaming' &&
          _savedReplayReply(savedReplay) != null) {
        _harnessReplay = savedReplay;
      }
    }
    final deferred = data[OxNamedDesktopChatState.deferredReplaysKey];
    _deferredNamedHarnessReplays.clear();
    if (deferred is Map) {
      for (final session in sessions) {
        final replay = OxHarnessReplay.fromJson(deferred[session.id]);
        final prior = replay == null ? null : _savedReplayReply(replay);
        if (replay != null &&
            session._protectsNamedDesktopHistory &&
            session._parkedTerminalReplay == null &&
            replay.owner == session.id &&
            replay.owner != _harnessReplay?.owner &&
            prior != null &&
            prior._terminalStop == null &&
            !prior._terminalWaitEnded &&
            !prior.hostTurnInterrupted) {
          _deferredNamedHarnessReplays[session.id] = replay;
        }
      }
    }

    final receipt = data['chatAcceptedShare'];
    _acceptedShare = receipt is String ? receipt : '';
    _loadQuoteDrafts(data['chatQuoteDrafts']);
    final rawDrafts = data['chatDrafts'];
    _drafts.clear();
    if (rawDrafts is Map<String, dynamic>) {
      for (final entry in rawDrafts.entries) {
        if (entry.value is String && entry.value.trim().isNotEmpty) {
          _drafts[entry.key] = entry.value as String;
        }
      }
    }

    // 恢复按会话保存的待发送附件。旧记录没有该字段时保持为空。
    final rawPending = data['chatPendingAttachments'];
    _pendingAttachments.clear();
    if (rawPending is Map<String, dynamic>) {
      for (final entry in rawPending.entries) {
        final restored = _readPendingAttachments(entry.value);
        if (restored.isNotEmpty) _pendingAttachments[entry.key] = restored;
      }
    }

    _refreshArchivedSessions();
    final savedActive = [data['sessionId'], data['activeChatSessionId']]
        .whereType<String>()
        .where((id) => sessions.any((session) => session.id == id))
        .firstOrNull;
    final fallback = sessions.where((session) =>
        !session.id.startsWith(oxLegacyChatSessionPrefix) ||
        _appProviders == null ||
        _appProviders.activeAgentById(session.agentId) != null).firstOrNull;
    activeSessionId = savedActive ?? fallback?.id ?? '';
    final leaveArchive = activeSessionId.isNotEmpty && activeSession.isArchived;
    if (leaveArchive) {
      activeSessionId = _libraryLanding(activeSession.agentId).id;
    }
    if (sessions.isNotEmpty &&
        activeSessionId.isNotEmpty &&
        (leaveArchive || restored.rewriteRoutes ||
            (data['chatHarnessReplay'] != null && _harnessReplay == null) ||
            (_harnessReplay == null &&
                deferred is Map &&
                deferred.length != _deferredNamedHarnessReplays.length))) {
      _persistSafely();
    }
    for (final entry in _sessionMessages.entries) {
      final last = entry.value.lastOrNull;
      if (last == null ||
          (last.deliveryState != 'failed' &&
              last.deliveryState != 'interrupted')) {
        continue;
      }
      final message = last.harnessError.isNotEmpty
          ? last.harnessError
          : last.providerEndLabel;
      if (message == null) continue;
      _setSessionError(
        entry.key,
        message,
        userMessageId: last.hostTurnInterrupted ||
                (last.deliveryState == 'interrupted' &&
                    OxHarnessTerminalPreview.isTerminalOwner(entry.key))
            ? null
            : last.turnId,
      );
    }
    return sessions.isNotEmpty;
  }

  List<OxChatAttachment> _readPendingAttachments(Object? list) {
    final restored = <OxChatAttachment>[];
    if (list is! List) return restored;
    for (final item in list.whereType<Map>()) {
      try {
        restored.add(OxChatAttachment.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // 单条损坏不影响其他附件恢复。
      }
    }
    return restored;
  }

  /// 备份导入已提交。保留进行中消息对象和审批回调，新增会话立即供规则绑定。
  void refreshWorkflowSessions(Map<String, dynamic> state) {
    if (_disposed) return;
    if (_activeOperationToken == null && _activeCompactToken == null && _pendingApprovals.isEmpty) {
      final selected = activeSessionId;
      final pendingDraft = _draftPersistTimer?.isActive == true ? currentDraft : null;
      if (_restoreFromPersistence(state) && sessions.any((s) => s.id == selected)) {
        activeSessionId = selected;
        if (pendingDraft != null) saveDraft(pendingDraft);
      }
    } else {
      final raw = state['chatSessions'];
      if (raw is! List) return;
      final byId = {for (final s in sessions) s.id: s};
      for (final session in _readSessionsWithProjectRoutes(raw, state).sessions) {
        final old = byId[session.id];
        if (old != null && old.agentId != session.agentId) continue;
        if (old == null) {
          sessions.add(session);
          final quotes = state['chatQuoteDrafts'];
          final quote = _QuoteDraft.read(quotes is Map ? quotes[session.id] : null);
          if (quote?.session == session.id && quote!.agent == session.agentId) _quoteDrafts[session.id] = quote;
          final drafts = state['chatDrafts'];
          final draft = drafts is Map ? drafts[session.id] : null;
          if (draft is String && draft.isNotEmpty) _drafts[session.id] = draft;
          final pending = state['chatPendingAttachments'];
          final attachments = _readPendingAttachments(pending is Map ? pending[session.id] : null);
          if (attachments.isNotEmpty) _pendingAttachments[session.id] = attachments;
        }
        final existing = _sessionMessages.putIfAbsent(session.id, () => []);
        final ids = {for (final message in existing) message.id};
        final messages = state['chatMessages'];
        final rows = messages is Map ? messages[session.id] : null;
        if (rows is List) {
          if (OxLocalCompaction.archivedRows(rows) ||
              existing.any((row) => row._localCompaction != null)) {
            _mergeActiveLocalHistory(existing, rows, session);
          } else {
            existing.insertAll(0, rows.whereType<Map<String, dynamic>>()
                .where((row) => !ids.contains(row['id'])).map(OxChatMessage.fromJson));
          }
        }
      }
    }
    _syncSelectionToAppProviders();
    notifyListeners();
  }

  /// 会话被删除或整体替换后，冷库里的孤儿原文也要一起丢掉。
  ///
  /// 只在会话列表非空时执行：冷启动或导入过程中 `sessions` 可能还是空的，
  /// 此时清库会把还没恢复的归档原文全部误删。
  void _reconcileArchivedStore() {
    final store = _archiveStore;
    if (store == null || sessions.isEmpty) return;
    final alive = <String>{for (final session in sessions) session.id};
    for (final archived in store.sessions()) {
      if (!alive.contains(archived.sessionId)) store.drop(archived.sessionId);
    }
  }

  void _persistNow() {
    _refreshArchivedSessions();
    _reconcileArchivedStore();
    if (_groupDispatch case final dispatch?) {
      final task = dispatch.task;
      final reply = messagesOf(task.session).where(
        (row) => !row.isUser && row.id == task.message && row.turnId == task.turn,
      ).firstOrNull;
      if (reply != null) dispatch.checkpoint(reply);
      _releaseCommittedReplies();
      return;
    }
    final service = _persistence;
    if (service == null) {
      _releaseCommittedReplies();
      return;
    }
    final existing = service.loadSync();
    existing.addAll(_chatState(clearReplay: existing.containsKey('chatHarnessReplay')));
    final deferredKey = OxNamedDesktopChatState.deferredReplaysKey;
    if (_deferredNamedHarnessReplays.isEmpty) {
      existing.remove(deferredKey);
    } else {
      existing[deferredKey] = _deferredNamedHarnessReplays.map(
        (owner, replay) => MapEntry(owner, replay.toJson()),
      );
    }
    service.saveSync(existing);
    _releaseCommittedReplies();
  }

  Map<String, dynamic> _chatState({List<OxChatMessage>? activeRows, bool clearReplay = false}) {
    final nonEmptyDrafts = <String, String>{};
    _drafts.forEach((k, v) {
      if (v.trim().isNotEmpty) {
        nonEmptyDrafts[k] = v;
      }
    });
    // 归档会话的原文在冷库里，不写进主 JSON；活跃会话照旧整段落盘。
    final archivedIds = <String>{
      for (final session in sessions)
        if (session.isArchived) session.id,
    };
    final messages = <String, dynamic>{};
    _sessionMessages.forEach((key, value) {
      if (archivedIds.contains(key)) return;
      messages[key] = (key == activeSessionId ? activeRows ?? value : value)
          .map(_localMessageJson)
          .toList();
    });
    final projectRoutes = _projectRouteSnapshots(messages);
    return <String, dynamic>{
      'activeChatSessionId': activeSessionId,
      'sessionId': activeSessionId,
      'agentId': activeSession.agentId,
      'chatSessions': sessions.map((s) => s.toJson()).toList(),
      'chatMessages': messages,
      if (_hasProjectRouteSnapshots)
        OxPersistenceService.desktopProjectRoutesKey: projectRoutes,
      'chatDrafts': nonEmptyDrafts,
      if (_acceptedShare.isNotEmpty) 'chatAcceptedShare': _acceptedShare,
      if (_harnessReplay != null || clearReplay) 'chatHarnessReplay': _harnessReplay?.toJson(),
      'chatPendingAttachments': _pendingAttachments.map(
        (k, v) => MapEntry(k, v.map((a) => a.toJson()).toList()),
      ),
    };
  }

  void _releaseCommittedReplies() {
    for (final reply in _uncommittedReplies) {
      reply.awaitingSegmentCommit = false;
    }
    _uncommittedReplies.clear();
  }

  bool revealReplyNow(OxChatMessage reply) {
    if (!messages.contains(reply)) return false;
    if (reply.holdsStreamingText) {
      reply.replyRules = null;
      reply._streamBody = null;
      reply._streamSegments = const [];
      _notifySafely();
      return true;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final prior = reply.replySegments;
    if (reply.deliveryState != 'sent' || reply.awaitingSegmentCommit ||
        prior.isEmpty || prior.last.availableAt <= now) return false;
    reply.replySegments = [
      for (final part in prior)
        part.availableAt <= now ? part : OxReplySegment(part.text, now),
    ];
    final saved = _persistSafely();
    if (!saved) reply.replySegments = prior;
    _notifySafely();
    return saved;
  }

  void _completeReplyBody(OxChatMessage reply) {
    reply._finishReplySegments();
    if (reply.awaitingSegmentCommit) _uncommittedReplies.add(reply);
  }

  /// 应用退到后台时保存刚编辑的草稿和已经收到的回复。
  void checkpointActiveReply() {
    if (_draftPersistTimer?.isActive == true ||
        phase == OxStreamPhase.streaming ||
        phase == OxStreamPhase.reconnecting ||
        _dirtyHarnessTerminal ||
        _uncommittedReplies.isNotEmpty) {
      final awaiting = _uncommittedReplies.isNotEmpty;
      if (_persistSafely()) {
        _draftPersistTimer?.cancel();
        _cancelContainerReplySave();
        _dirtyHarnessTerminal = false;
        if (awaiting) _notifySafely();
      }
    }
  }

  void _syncSelectionToAppProviders({bool restoring = false}) {
    if (sessions.isEmpty || _groupDispatch != null) return;
    _appProviders?.setChatSelection(
      activeSessionId, activeSession.agentId, restoring: restoring,
    );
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
        thinkingText: '1. 读取 lib/core/design_tokens/ox_tokens.dart\n2. 核对 topBarHeight = 56.0 与 topBarTitle = 14.0\n3. 运行 flutter analyze 确认零告警',
        text: '已完成核验：顶栏 56dp、标题 14sp，Row 文本均已包裹 Expanded，无横向或纵向溢出。',
        rawMarkdown: '### 核验结论\n- 顶栏高度：`56dp`\n- 标题字号：`14sp`（行高 `1.2`）\n- `Row` 内文本均已包裹 `Expanded`',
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

  List<OxChatMessage> get messages => messagesOf(activeSessionId);

  /// 读取指定会话的消息，用于晚回结果与跨会话核对。
  ///
  /// 归档会话的原文不在主 JSON 里，首次读取时从冷库整段解码并驻留内存，
  /// 之后与普通会话走同一条路径；落盘时归档会话仍被排除在外。
  List<OxChatMessage> messagesOf(String sessionId) {
    final live = _sessionMessages[sessionId];
    if (live != null) return live;
    final hydrated = _hydrateArchivedSession(sessionId);
    if (hydrated == null) return <OxChatMessage>[];
    _sessionMessages[sessionId] = hydrated;
    return hydrated;
  }

  /// 归档会话只把尾部热窗读进内存，更早的原文留在冷库里按页取。
  List<OxChatMessage>? _hydrateArchivedSession(String sessionId) {
    final archive = _sessionArchive;
    if (archive == null || !archive.store.contains(sessionId)) return null;
    final rows = archive.store.page(sessionId: sessionId, limit: archiveHotWindow);
    if (rows.isEmpty) return null;
    final owner = _ownerOf(sessionId);
    final loaded = [
      for (final row in rows) _readLocalMessage(row, sessionId, owner),
    ];
    _archiveWindowLoaded[sessionId] = loaded.length;
    return loaded;
  }

  /// 检索用：归档会话把冷库里热窗之外的原文也一起解码，按原顺序返回。
  ///
  /// 只在用户发起正文检索时调用；查完即弃，不写回 `_sessionMessages`，
  /// 免得一次搜索把整段冷数据留在内存里。
  /// 归档会话的检索用正文：带 `query` 时先用冷库 FTS 索引判断有没有命中，
  /// 整段没命中就直接返回热窗，不再把几千条原文解码出来。
  List<OxChatMessage> searchMessagesOf(String sessionId, {String query = ''}) {
    final live = _sessionMessages[sessionId];
    final archive = _sessionArchive;
    if (archive == null || !archive.store.contains(sessionId)) {
      return live ?? messagesOf(sessionId);
    }
    final liveRows = live ?? const <OxChatMessage>[];
    final liveIds = <String>{for (final row in liveRows) row.id};
    if (archive.store.countOf(sessionId) <= liveIds.length) return liveRows;
    final needle = query.trim();
    if (needle.isNotEmpty &&
        archive.store
            .search(sessionId, needle, limit: 1, snippets: false)
            .isEmpty) {
      return liveRows;
    }
    final owner = _ownerOf(sessionId);
    final older = <OxChatMessage>[];
    for (final row in archive.store.readAll(sessionId)) {
      final message = _readLocalMessage(row, sessionId, owner);
      if (!liveIds.contains(message.id)) older.add(message);
    }
    return <OxChatMessage>[...older, ...liveRows];
  }

  /// 打开检索命中前把那条原文取进内存，命中更早的页时也能直接定位。
  bool ensureMessageLoaded(String sessionId, String messageId) {
    if (messageId.isEmpty) return false;
    final live = _sessionMessages[sessionId];
    if (live != null && live.any((row) => row.id == messageId)) return true;
    final archive = _sessionArchive;
    if (archive == null || !archive.store.contains(sessionId)) return false;
    if (live == null) messagesOf(sessionId);
    var guard = 0;
    while (hasOlderHistory(sessionId) && guard < 200) {
      guard++;
      loadOlderHistory(sessionId);
      final rows = _sessionMessages[sessionId];
      if (rows != null && rows.any((row) => row.id == messageId)) return true;
    }
    final rows = _sessionMessages[sessionId];
    return rows != null && rows.any((row) => row.id == messageId);
  }

  String? _ownerOf(String sessionId) => sessions
      .where((session) => session.id == sessionId)
      .map((session) => session.agentId)
      .firstOrNull;

  /// 热窗外还有多少条更早的原文。
  int olderHistoryCount(String sessionId) {
    final archive = _sessionArchive;
    if (archive == null || !archive.store.contains(sessionId)) return 0;
    final loaded = _sessionMessages[sessionId]?.length ?? 0;
    final total = archive.store.countOf(sessionId);
    return total > loaded ? total - loaded : 0;
  }

  bool hasOlderHistory(String sessionId) => olderHistoryCount(sessionId) > 0;

  /// 触顶分页：把更早一页接到热窗前面，返回本次载入条数。
  int loadOlderHistory(String sessionId, {int limit = archiveHotWindow}) {
    if (_disposed || limit <= 0) return 0;
    final archive = _sessionArchive;
    final live = _sessionMessages[sessionId];
    if (archive == null || live == null) return 0;
    final loaded = _archiveWindowLoaded[sessionId] ?? live.length;
    final before = archive.store.countOf(sessionId) - loaded;
    if (before <= 0) return 0;
    final rows = archive.store.page(
      sessionId: sessionId,
      beforeSeq: before,
      limit: limit,
    );
    if (rows.isEmpty) return 0;
    final owner = _ownerOf(sessionId);
    _sessionMessages[sessionId] = [
      for (final row in rows) _readLocalMessage(row, sessionId, owner),
      ...live,
    ];
    _archiveWindowLoaded[sessionId] = loaded + rows.length;
    notifyListeners();
    return rows.length;
  }

  /// 恢复时整段读回，热窗游标清空，之后按普通会话处理。
  bool restoreArchivedHistory(String sessionId) {
    final archive = _sessionArchive;
    if (archive == null || !archive.store.contains(sessionId)) return false;
    final rows = archive.store.readAll(sessionId);
    if (rows.isEmpty) return false;
    final owner = _ownerOf(sessionId);
    _sessionMessages[sessionId] = [
      for (final row in rows) _readLocalMessage(row, sessionId, owner),
    ];
    _archiveWindowLoaded.remove(sessionId);
    return true;
  }

  String conversationSearchQuery(String session) =>
      activeSessionId == session ? activeSession._conversationSearchQuery : '';

  void updateConversationSearchQuery(String session, String query) {
    if (_disposed || activeSessionId != session) return;
    activeSession._conversationSearchQuery = query;
  }

  /// 旧对话从本机已保存的桥接回执找回来源。回执对应同一连接、轮次和回复正文。
  /// 接入的电脑会话可跨地址续收，来源由回复流记录。
  Future<void> recoverRemoteOrigins() async {
    final providers = _appProviders;
    if (_disposed || providers == null) return;
    var changed = false;
    for (final session in List.of(sessions)) {
      if (session.usesDesktopSettings) continue;
      final config = harnessConfigForSession(session);
      if (config == null || config.harness == 'fake') continue;
      final origin = OxAppProviders.harnessEndpointOrigin(config.endpoint);
      if (origin == null) continue;
      final rows = messagesOf(session.id);
      if (!rows.any((row) => row.backend == config.harness && !row.isUser &&
          row.remoteOrigin.isEmpty && row.deliveryState == 'sent')) {
        continue;
      }
      try {
        final record = await _harnessService.sessions.read(session.id, config);
        if (_disposed) return;
        if (!sessions.contains(session) ||
            harnessConfigForSession(session)?.binding != config.binding) {
          continue;
        }
        final pending = record.pending;
        if (record.bridge.isEmpty || pending == null || pending['generated'] is! String) continue;
        final matching = messagesOf(session.id).where((row) =>
          !row.isUser && row._activitySource == null && row.deliveryState == 'sent' &&
          row.backend == config.harness && row.turnId.isNotEmpty && row.turnId == pending['user'] &&
          row.nativeSession.isNotEmpty && row.nativeSession == record.nativeSession &&
          OxHarnessHistoryRow(id: row.id, role: 'assistant', content: row.text).digest == pending['generated'],
        ).singleOrNull;
        if (matching != null && matching.remoteOrigin.isEmpty) {
          matching.remoteOrigin = origin;
          changed = true;
        }
      } on OxHarnessException {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    if (changed && !_disposed) {
      _persistSafely();
      notifyListeners();
    }
  }

  /// 每个对话最近发起的远端轮次。分支继承的旧消息仍归原对话。
  List<({OxChatSessionMeta session, OxChatMessage reply})> get remoteConversations {
    final records = <({OxChatSessionMeta session, OxChatMessage reply})>[];
    for (final session in sessions) {
      final providers = _appProviders;
      if (providers != null && providers.activeAgentById(session.agentId) == null) continue;
      late final remoteTerminal =
          _terminalReconnectTargetFor(session)?.connectionChanged == false;
      for (final reply in messagesOf(session.id).reversed) {
        if (reply.isUser ||
            reply.turnId.isEmpty || !oxHarnessSupports(reply.backend) ||
            reply.backend == 'fake' || reply._activitySource != null) {
          continue;
        }
        // 接入的远程会话收到回复流前仍显示本轮状态。
        if (reply.remoteOrigin.isEmpty &&
            !terminalReplyNeedsResume(session, reply) &&
            (!remoteTerminal || reply.fromTranscript || reply.backend != session.desktopHarness)) {
          continue;
        }
        records.add((session: session, reply: reply));
        break;
      }
    }
    records.sort((a, b) => b.reply.createdAtMs.compareTo(a.reply.createdAtMs));
    return records;
  }

  /// 分支中继承的消息与原记录共用一次活动计数。删除原会话后仍可从存留的分支统计。
  Iterable<OxChatMessage> uniqueActivityOf(String sessionId, Set<(String, String)> counted) sync* {
    for (final row in messagesOf(sessionId)) {
      if (row.isCardGreeting || row.fromTranscript) continue;
      if (counted.add(row._activitySource ?? (sessionId, row.id))) yield row;
    }
  }

  /// 按需核对本 Agent 的原消息。分支引用原消息，只计一次。
  OxDreamingChatSource dreamingChatSource(String agentId, {String? epoch}) {
    final imported = epoch == null
        ? const <String>{}
        : _appProviders?.memoryStore.dreamingReview(agentId).background.restoredEpochs ?? const <String>{};
    final owned = <String, OxChatSessionMeta?>{};
    for (final session in sessions) {
      final unique = !owned.containsKey(session.id) && session.agentId == agentId;
      owned[session.id] = unique ? session : null;
    }
    final cache = <String, Map<String, OxChatMessage?>>{};
    final archived = <String, Map<String, Map<String, dynamic>?>>{};
    final projected = <String, Map<String, String>>{};
    OxChatMessage? message(String session, String id) {
      if (owned[session]?.agentId != agentId) return null;
      final live = cache.putIfAbsent(session, () {
        final byId = <String, OxChatMessage?>{};
        for (final row in messagesOf(session)) {
          byId[row.id] = byId.containsKey(row.id) ? null : row;
        }
        return byId;
      });
      if (epoch == null) return live[id];
      final originals = archived.putIfAbsent(session, () {
        final byId = <String, Map<String, dynamic>?>{};
        for (final summary in messagesOf(session)) {
          final archive = summary._localCompaction;
          if (archive == null ||
              archive.sessionId != session ||
              archive.agentId != agentId ||
              summary._activitySource != null) {
            continue;
          }
          for (final row in archive.messages) {
            final id = row['id'] as String;
            byId[id] = byId.containsKey(id) ? null : row;
          }
        }
        return byId;
      });
      if (!originals.containsKey(id)) return live[id];
      final row = originals[id];
      if (row == null || live.containsKey(id)) return null;
      try {
        return OxChatMessage.fromJson(row);
      } catch (_) {
        return null;
      }
    }
    String? sourceText(String session, String id, OxChatMessage? live) {
      if (live != null) return live.text.isEmpty ? live.rawMarkdown : live.text;
      final meta = owned[session];
      if (epoch != null ||
          meta == null ||
          meta.agentId != agentId ||
          cache[session]?.containsKey(id) == true) {
        return null;
      }
      return (projected[session] ??= {
        for (final record in _memoryConversationRecords(agentId, [meta]))
          record.sourceTurnId: record.content,
      })[id];
    }
    return (record) {
      if (_disposed || record.agentId != agentId) return null;
      if (record.sourceMessageDigest.isNotEmpty) {
        final source = locateMessageForReading(
          agentId: agentId,
          sessionId: record.sourceSession,
          messageId: record.sourceTurnId,
        );
        if (source == null || source.message.deliveryState != 'sent') {
          return null;
        }
        return (
          session: source.session.id,
          turn: source.message.id,
          text: source.message.text,
        );
      }
      final row = message(record.sourceSession, record.sourceTurnId);
      final (session, turn) = row?._activitySource ?? (record.sourceSession, record.sourceTurnId);
      final original = message(session, turn);
      final text = sourceText(session, turn, original);
      if (text == null || text != sourceText(record.sourceSession, record.sourceTurnId, row)) {
        return null;
      }
      if (epoch != null) {
        if (original == null ||
            !original.isUser ||
            original._activitySource != null) {
          return null;
        }
        final receipt = original._dreamingCompletion;
        if (receipt == null || receipt.$1 != agentId ||
            (receipt.$2 != epoch && !imported.contains(receipt.$2))) {
          return null;
        }
        if (!oxHasAuthoredPrompt(
          text,
          hasAttachments: original.attachments.isNotEmpty,
          suppliedCaption: original._suppliedAttachmentCaption,
        )) {
          return null;
        }
      }
      return (session: session, turn: turn, text: text);
    };
  }

  Map<String, String> memoryChatTitles(String agentId) => {
    for (final session in sessions)
      if (session.agentId == agentId && agentId.isNotEmpty) session.id: session.title,
  };

  List<OxMemoryReceiptRow>? inspectFirstCoreMemory(OxChatMessage reply) =>
      _inspectFirstMemory(reply, reply.firstCoreMemory);

  List<OxMemoryReceiptRow>? inspectFirstRecallMemory(OxChatMessage reply) =>
      _inspectFirstMemory(reply, reply.firstRecallMemory);

  List<OxMemoryReceiptRow>? _inspectFirstMemory(
    OxChatMessage reply,
    OxCoreMemoryReceipt? receipt,
  ) {
    final providers = _appProviders;
    if (_disposed ||
        receipt == null ||
        providers == null ||
        !messages.contains(reply) ||
        activeSession.usesDesktopSettings ||
        activeSession.agentId != receipt.owner) {
      return null;
    }
    final agent = providers.activeAgentById(receipt.owner);
    if (agent == null || !providers.canReadCoreMemory(agent)) return null;
    final recall = identical(receipt, reply.firstRecallMemory);
    if (recall) {
      final settings = agent.promptProfiles;
      final profileId = reply.firstPromptProfile?.profile?.id;
      if (!settings.enabled ||
          !settings.includeRecall ||
          !settings.profiles.any(
            (profile) =>
                (profileId == null || profile.id == profileId) &&
                profile.memoryBinding == 'query' &&
                profile.blocks.any(
                  (block) => block.key == 'memory_top' && block.enabled,
                ),
          )) {
        return null;
      }
    }
    return _inspectMemorySources(
      providers,
      receipt.owner,
      receipt.sources,
      includeSessionSummaries: recall,
      followLayerChanges: true,
      unavailable: (record, sourceAvailable) {
        if (OxCoreMemory.hasSource(record, sourceAvailable)) return null;
        return record.dreaming != null ? '整理来源不可用' : '来源不可用';
      },
    );
  }

  /// 当前会话中的历史回执随原回复保留。
  OxHarnessMemoryReceipt? harnessMemoryReceiptFor(OxChatMessage reply) {
    final receipt = reply.harnessMemoryReceipt;
    if (_disposed ||
        receipt == null ||
        !messages.contains(reply) ||
        activeSession.usesDesktopSettings ||
        activeSession.agentId != receipt.owner) {
      return null;
    }
    return receipt;
  }

  List<OxMemoryReceiptRow>? inspectHarnessMemory(OxChatMessage reply) {
    final receipt = harnessMemoryReceiptFor(reply);
    final providers = _appProviders;
    if (receipt == null || providers == null) return null;
    final agent = providers.activeAgentById(receipt.owner);
    if (agent == null || !_canShareHarnessMemory(agent, providers.toolRegistry)) {
      return null;
    }
    final session = activeSession;
    final scope = effectiveMemoryScope(session);
    if (scope == OxHarnessMemoryScope.off ||
        receipt.connectionBinding != session.memoryBinding) {
      return null;
    }
    final allowedTurns = _harnessMemoryAllowedTurns(session, scope);
    return _inspectMemorySources(
      providers,
      receipt.owner,
      receipt.sources,
      showPausedBody: false,
      showCoreBody: false,
      requireVerifiedOrigin: scope.index < receipt.scope.index,
      followLayerChanges: true,
      unavailable: (record, sourceAvailable) {
        if (scope == OxHarnessMemoryScope.session &&
            !OxHarnessMemory.sourceInSession(record, session.id)) {
          return '超出当前共享范围';
        }
        final allowed = OxHarnessMemory.allowsSource(
          record,
          sessionId: session.id,
          scope: scope,
          allowedTurns: allowedTurns,
          provenanceAvailable: sourceAvailable,
        );
        if (allowed) return null;
        return record.dreaming != null ? '整理来源不可用' : '来源不可用';
      },
    );
  }

  List<OxMemoryReceiptRow> _inspectMemorySources(
    OxAppProviders providers,
    String owner,
    List<OxCoreMemorySource> sources, {
    required String? Function(
      OxMemoryRecord,
      bool Function(OxMemoryRecord),
    ) unavailable,
    bool showPausedBody = true,
    bool showCoreBody = true,
    bool includeSessionSummaries = false,
    bool requireVerifiedOrigin = false,
    bool followLayerChanges = false,
  }) {
    final Map<(OxMemoryLayer, String), OxMemoryRecord> records;
    final List<OxMemoryRecord> saved;
    try {
      saved = providers.memoryStore.readCurrentRecords(owner);
      records = {
        if (includeSessionSummaries)
          for (final r in providers.memorySessionSummaries(owner)) (r.layer, r.id): r,
        for (final r in saved)
          if (r.agentId == owner) (r.layer, r.id): r,
      };
    } on OxMemoryStorageException {
      return [
        for (final source in sources)
          (
            source: source,
            state: '记忆库暂不可读',
            current: null,
            sent: null,
            sentUnavailable: null,
          ),
      ];
    }
    final sourceAvailable = memorySourceCheck(owner, records.values);
    return sources.map<OxMemoryReceiptRow>((source) {
      OxMemoryReceiptRow blocked(String reason) => (
        source: source,
        state: reason,
        current: null,
        sent: null,
        sentUnavailable: null,
      );
      final originalLayer = records[(source.layer, source.id)];
      final follow =
          followLayerChanges &&
          source.layer.isLongTerm && source.sourceDigest != null;
      final matched = follow ? source.locateHistorical(owner, saved) : null;
      if (follow && matched == null && originalLayer != null) {
        return blocked('发送时版本无法从记忆库核对。');
      }
      final record = matched?.record ?? originalLayer;
      if (record == null) return blocked('已删除或移出 ${source.layer.key}');
      final reason = unavailable(record, sourceAvailable);
      if (reason != null) return blocked(reason);
      if (record.recallPaused && !showPausedBody) {
        return blocked('已暂停召回');
      }
      final version = matched?.version ?? source.versionIn(record);
      final sameVersion = version?.number == record.version;
      final state = record.recallPaused
          ? '已暂停召回'
          : source.layer != record.layer
          ? '已移至 ${record.layer.key}'
          : sameVersion
          ? '发送时版本'
          : '已编辑';
      final (sent, failure) = _inspectSentMemory(
        source,
        record,
        version,
        (snapshot) => unavailable(snapshot, sourceAvailable),
        requireVerifiedOrigin: requireVerifiedOrigin,
      );
      return (
        source: source,
        state: state,
        current: showCoreBody || record.layer != OxMemoryLayer.l3
            ? record
            : null,
        sent: sent,
        sentUnavailable: failure,
      );
    }).toList(growable: false);
  }

  (OxMemorySentBody?, String?) _inspectSentMemory(
    OxCoreMemorySource source,
    OxMemoryRecord record,
    OxMemoryVersion? version,
    String? Function(OxMemoryRecord) unavailable, {
    required bool requireVerifiedOrigin,
  }) {
    if (version == null) return (null, '发送时版本无法从记忆库核对。');
    final sourceDigest = source.sourceDigest;
    if (sourceDigest == null
        ? requireVerifiedOrigin
        : sourceDigest != OxCoreMemorySource.fingerprintSource(version)) {
      return (null, '发送时来源无法核对。');
    }
    if (version.number != record.version) {
      final snapshot = record.copyWith(
        content: version.content,
        sourceSession: version.sourceSession,
        sourceTurnId: version.sourceTurnId,
        sourceMessageDigest: version.sourceMessageDigest,
        dreaming: version.dreaming,
        clearDreaming: version.dreaming == null,
      );
      final reason = unavailable(snapshot);
      if (reason != null) return (null, '发送时版本 · $reason');
    }
    final text = source.sentText(version);
    if (text == null) return (null, '发送时节选无法核对。');
    return (
      (
        text: text,
        origin: sourceDigest == null
            ? null
            : (
                session: version.sourceSession,
                turn: version.sourceTurnId,
                dreaming: version.dreaming?.sources ?? const [],
              ),
      ),
      null,
    );
  }

  void _verifyTurnMemories({
    required OxAppProviders providers,
    required String owner,
    required String sessionId,
    required OxProviderConfig? recipient,
    required List<OxMemoryRecord> selected,
    required bool hasRecall,
    required bool Function(OxAgentSummary)? recallAuthorized,
  }) {
    final agent = providers.activeAgentById(owner);
    if (agent == null || !providers.canReadCoreMemory(agent)) {
      throw const FormatException('记忆授权已更改，请重新发送。');
    }
    if (recipient == null ||
        !recipient.hasSameChatDestination(_apiProviderForOwner(providers, agent, sessionId))) {
      throw const FormatException('记忆接收的服务商已更改，请重新发送。');
    }
    if (hasRecall && recallAuthorized?.call(agent) != true) {
      throw const FormatException('相关记忆授权已更改，请重新发送。');
    }
    final Map<(OxMemoryLayer, String), OxMemoryRecord> records;
    try {
      records = {
        if (selected.any((row) => row.layer == OxMemoryLayer.l1))
          for (final row in providers.memorySessionSummaries(owner)) (row.layer, row.id): row,
        for (final record in providers.memoryStore.readCurrentRecords(owner))
          (record.layer, record.id): record,
      };
    } on OxMemoryStorageException {
      throw const FormatException('记忆库暂不可读，请重新发送。');
    }
    final sourceAvailable = memorySourceCheck(owner, records.values);
    for (final original in selected) {
      final current = records[(original.layer, original.id)];
      if (current == null || !current.canRecall ||
          current.version != original.version ||
          current.content != original.content ||
          current.sourceSession != original.sourceSession ||
          current.sourceTurnId != original.sourceTurnId ||
          current.sourceMessageDigest != original.sourceMessageDigest ||
          current.dreaming != original.dreaming ||
          !OxCoreMemory.hasSource(current, sourceAvailable)) {
        final label = original.layer == OxMemoryLayer.l3 ? '常驻记忆' : '相关记忆';
        throw FormatException('$label来源已更改，请重新发送。');
      }
    }
  }

  Iterable<_SkillToolRead> _revokedSkillReads(
    OxAppProviders? providers,
    OxToolContext owner,
    _SseConversation conversation,
  ) {
    if (conversation.skillReads.isEmpty) return const [];
    final reads = conversation.skillReads.values.where(
      (read) => read.message?['is_error'] != true,
    );
    final agent = providers?.activeAgentById(owner.agentId);
    final recipient = conversation.imageRecipient;
    const name = OxSkillReadTool.name;
    if (providers == null ||
        agent == null ||
        providers.agentUsesHarness(agent) ||
        providers.toolExecutor.agentDenyReason?.call(name, owner) != null ||
        providers.toolRegistry.denyReason(name) != null ||
        (recipient != null &&
            !recipient.hasSameChatDestination(
              _apiProviderForOwner(providers, agent, owner.sessionId),
            ))) {
      return reads;
    }
    final registration = providers.toolRegistry.byName(name)?.registration;
    final needsConfirmation = providers.toolNeedsConfirmation(owner.agentId, name, sessionId: owner.sessionId);
    return reads.where(
      (read) =>
          read.registration != registration ||
          (needsConfirmation && !read.confirmed) ||
          !OxSkillReadTool.isCurrent(
            providers.skillStore,
            read.skill,
            includeChatEffect: _canDescribeChatEffect(providers, owner, read.chatEffect),
          ),
    );
  }

  Iterable<_WorkspaceToolRead> _revokedWorkspaceReads(
    OxAppProviders? providers,
    OxToolContext owner,
    _SseConversation conversation,
  ) {
    if (conversation.workspaceReads.isEmpty) return const [];
    final reads = conversation.workspaceReads.values.where(
      (read) => read.message?['is_error'] != true,
    );
    final agent = providers?.activeAgentById(owner.agentId);
    final recipient = conversation.imageRecipient;
    if (providers == null ||
        agent == null ||
        !agent.allowsAppToolCalls ||
        providers.agentUsesHarness(agent) ||
        (recipient != null &&
            !recipient.hasSameChatDestination(
              _apiProviderForOwner(providers, agent, owner.sessionId),
            ))) {
      return reads;
    }
    return reads.where((read) {
      final name = read.registration.name;
      return providers.toolRegistry.byName(name)?.registration != read.registration ||
          providers.toolRegistry.denyReason(name) != null ||
          !providers.toolExecutor.hasBuiltinHandler(name) ||
          providers.toolExecutor.agentDenyReason?.call(name, owner) != null ||
          (providers.toolNeedsConfirmation(owner.agentId, name, sessionId: owner.sessionId) && !read.confirmed) ||
          read.sources.any((source) {
            final file = source.file;
            return (file.ownerId.isNotEmpty && file.ownerId != owner.agentId) ||
                !providers.isCurrentWorkspaceFile(file) ||
                (source.transcriptRevision != null &&
                    providers.workspaceDocumentIndex?.transcriptRevision(file) !=
                        source.transcriptRevision);
          });
    });
  }

  static bool _canDescribeChatEffect(
    OxAppProviders providers,
    OxToolContext owner,
    OxToolRegistration? registered,
  ) {
    const name = OxChatEffectTool.name;
    return registered?.source == OxToolSource.builtin.name &&
        providers.toolRegistry.byName(name)?.registration == registered &&
        providers.toolExecutor.hasBuiltinHandler(name) &&
        providers.toolRegistry.denyReason(name) == null &&
        providers.toolExecutor.agentDenyReason?.call(name, owner) == null;
  }

  void _verifyMemoryToolResults({
    required OxAppProviders providers,
    required String owner,
    required String sessionId,
    required OxProviderConfig? recipient,
    required List<_MemoryToolResult> results,
  }) {
    const noAuthorization = FormatException('记忆工具授权已更改，请重新发送。');
    final agent = providers.activeAgentById(owner);
    if (agent == null ||
        !agent.allowsAppToolCalls ||
        providers.agentUsesHarness(agent)) {
      throw noAuthorization;
    }
    final available = {
      for (final tool in providers.toolsForAgent(agent, sessionId: sessionId))
        tool.name: tool.registration,
    };
    if (results.any((result) {
      final name = result.registration.name;
      return result.sources.agent != owner ||
          available[name] != result.registration ||
          (!result.confirmed && providers.toolNeedsConfirmation(owner, name, sessionId: sessionId));
    })) {
      throw noAuthorization;
    }
    if (recipient != null &&
        !recipient.hasSameChatDestination(
          _apiProviderForOwner(providers, agent, sessionId),
        )) {
      throw const FormatException('记忆工具接收的服务商已更改，请重新发送。');
    }

    final List<OxMemoryRecord> saved;
    try {
      saved = providers.memoryStore.readCurrentRecords(owner);
    } on OxMemoryStorageException {
      throw const FormatException('记忆库暂不可读，请重新发送。');
    }
    final projected = results.any(
      (result) => result.sources.records.any((ref) => ref.layer == 'L1'),
    );
    final current = {
      if (projected)
        for (final record in providers.memorySessionSummaries(owner))
          (id: record.id, layer: record.layer.key): record,
      for (final record in saved)
        (id: record.id, layer: record.layer.key): record,
    };
    final sourceAvailable = OxDreamingEvidence.recallCheck(
      saved,
      chatSource: dreamingChatSource(owner),
    );
    for (final result in results) {
      for (final ref in result.sources.records) {
        final record = current[ref];
        if (record == null ||
            !record.canRecall ||
            result.sources.versionIn(ref, record)?.number != record.version ||
            !sourceAvailable(record)) {
          throw const FormatException('记忆工具来源已更改，请重新发送。');
        }
      }
    }
  }

  bool memorySourceAvailable(OxMemoryRecord record) {
    if (!record.requiresSourceReview) {
      return _linkedMemorySourceAvailable(record);
    }
    try {
      final sourceAvailable = memorySourceCheck(
        record.agentId,
        _appProviders?.memoryStore.readCurrentRecords(record.agentId) ?? const [],
      );
      return sourceAvailable(record);
    } on OxMemoryStorageException {
      return false;
    }
  }

  /// 同一次选择复用当前 Agent 的来源快照。
  bool Function(OxMemoryRecord) memorySourceCheck(
    String owner,
    Iterable<OxMemoryRecord> records,
  ) {
    late final provenance = OxDreamingEvidence.recallCheck(
      records,
      chatSource: dreamingChatSource(owner),
    );
    return (record) =>
        record.agentId == owner &&
        (record.requiresSourceReview
            ? provenance(record)
            : _linkedMemorySourceAvailable(record));
  }

  bool _linkedMemorySourceAvailable(OxMemoryRecord record) {
    if (record.sourceTurnId.isNotEmpty) {
      return locateMessageForReading(
        agentId: record.agentId,
        sessionId: record.sourceSession,
        messageId: record.sourceTurnId,
      ) != null;
    }
    final session = sessions.where((s) => s.id == record.sourceSession).firstOrNull;
    if (session == null) {
      return !record.sourceSession.startsWith('s_');
    }
    return session.agentId == record.agentId;
  }

  OxChatSessionMeta get activeSession => sessions.firstWhere(
    (s) => s.id == activeSessionId,
    orElse: () => sessions.first,
  );

  String get currentDraft => _drafts[activeSessionId] ?? '';

  String get activeAgentLabel {
    final agent = _appProviders?.agentById(activeSession.agentId);
    return agent?.name ?? activeSession.agentId;
  }

  /// 指定 Agent 的显示名；未知时退回标识本身。
  String agentLabelOf(String agentId) {
    final agent = _appProviders?.agentById(agentId);
    return agent?.name ?? agentId;
  }

  ({String model, String harness}) get _activeExecutionIdentity =>
      _executionIdentityOf(activeSession);

  ({String model, String harness}) _executionIdentityOf(OxChatSessionMeta session) {
    final providers = _appProviders;
    if (session.usesDesktopSettings) {
      return (model: session.desktopModel, harness: session._terminalLink?.harness ?? '');
    }
    if (providers == null) return (model: session.modelOverride, harness: '');
    final agent = providers.activeAgentById(session.agentId);
    if (agent == null) return (model: '', harness: '');
    if (harnessConfigForSession(session) case final config?) {
      return (model: config.model.trim(), harness: config.harness);
    }
    return (
      model: _resolveApiModel(providers, agent, session),
      harness: '',
    );
  }

  String get activeEffectiveModel => _activeExecutionIdentity.model;

  String effectiveModelOf(OxChatSessionMeta session) =>
      _executionIdentityOf(session).model;

  int? get activeContextCapacity {
    final provider = apiProviderOf(activeSession);
    final model = activeEffectiveModel;
    return provider?.modelSettings[model]?.contextTokens ??
        provider?.modelCatalog[model]?.contextTokens;
  }

  String get activeModelLabel {
    final execution = _activeExecutionIdentity;
    if (execution.model.isNotEmpty) return execution.model;
    return execution.harness.isEmpty ? '' : oxHarnessLabel(execution.harness);
  }

  /// 当前会话绑定的智能体是否使用外部 Harness 桥接。
  bool get activeAgentUsesHarness => harnessConfigForSession(activeSession) != null;

  /// 按会话保留完整草稿，空内容移除记录，停止编辑 300 毫秒后写盘。
  void saveDraft(String text) {
    if (text.trim().isEmpty) {
      _drafts.remove(activeSessionId);
    } else {
      _drafts[activeSessionId] = text;
    }
    _draftPersistTimer?.cancel();
    _draftPersistTimer = Timer(const Duration(milliseconds: 300), _persistSafely);
  }

  void flushDraftNow({bool bestEffort = false}) {
    _draftPersistTimer?.cancel();
    if (bestEffort) {
      _persistSafely();
      return;
    }
    _persistNow();
  }

  /// 会话标识生成序号：同一毫秒内连续创建时保证唯一。
  int _sessionIdSeq = 0;

  String _allocateSessionId() {
    // 毫秒时间戳单独不足以区分同一毫秒内的连续创建：追加递增序号，
    // 并在冲突时继续递增，避免后建的会话覆盖先建的。
    String candidate;
    do {
      _sessionIdSeq++;
      candidate = 's_${DateTime.now().millisecondsSinceEpoch}_$_sessionIdSeq';
    } while (sessions.any((s) => s.id == candidate));
    return candidate;
  }

  List<OxChatMessage> _newChatMessages(String sessionId, String agentId) {
    final agent = _appProviders?.activeAgentById(agentId);
    final opening = OxCharacterCard.openingFor(agent);
    return [
      if (agent != null && opening.isNotEmpty)
        OxChatMessage(
          id: 'card_greeting_$sessionId',
          isUser: false,
          cardGreeting: (agentId: agent.id, name: agent.name),
          text: opening,
          rawMarkdown: opening,
        ),
    ];
  }

  List<String> cardGreetingChoices(OxChatMessage message) {
    final source = message.cardGreeting;
    if (source == null ||
        message.fromTranscript ||
        message._greetingLocked ||
        messages.length != 1 ||
        !identical(messages.first, message) ||
        currentDraft.isNotEmpty ||
        (_pendingAttachments[activeSessionId]?.isNotEmpty ?? false)) {
      return const [];
    }
    final author = _appProviders?.activeAgentById(source.agentId);
    final choices = OxCharacterCard.openingsFor(author);
    return choices.length > 1 ? choices : const [];
  }

  bool chooseCardGreeting(
    String sessionId,
    OxChatMessage message, {
    required String previous,
    required String selected,
  }) {
    if (activeSessionId != sessionId ||
        message.text != previous ||
        !cardGreetingChoices(message).contains(selected)) {
      return false;
    }
    if (selected == previous) return true;
    final markdown = message.rawMarkdown;
    message.text = selected;
    message.rawMarkdown = selected;
    if (!_persistSafely()) {
      message.text = previous;
      message.rawMarkdown = markdown;
      return false;
    }
    notifyListeners();
    return true;
  }

  void _appendUserMessage(List<OxChatMessage> rows, OxChatMessage user) {
    if (rows.isNotEmpty && rows.first.isCardGreeting) {
      rows.first._greetingLocked = true;
    }
    rows.add(user);
  }

  static String _transcriptTime(int ms) {
    if (ms == 0) return '导入记录';
    final time = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  OxChatSessionMeta? importedTranscriptSession(String agentId, String digest) =>
      sessions.where((s) => s.agentId == agentId && s.transcriptDigest == digest).firstOrNull;

  OxTranscriptImportMatch? transcriptImportMatch(
    String agentId,
    OxImportedTranscript document,
  ) {
    OxChatSessionMeta? priorVersion;
    for (final session in sessions) {
      if (session.agentId != agentId) continue;
      final digest = session.transcriptDigest;
      if (digest != document.digest && !document.legacyDigests.contains(digest)) {
        continue;
      }
      if (document.revision.isEmpty ||
          session.transcriptRevision?.digest == document.revision) {
        return (session: session, canSaveVersion: false, previousSourceCount: null);
      }
      priorVersion ??= session;
    }
    if (priorVersion == null) return null;
    return (
      session: priorVersion,
      canSaveVersion: true,
      previousSourceCount: priorVersion.transcriptRevision?.rowCount,
    );
  }

  OxChatSessionMeta importTranscript(
    OxImportedTranscript document, {
    required String agentId,
    required String title,
    bool saveNewVersion = false,
  }) {
    if (_appProviders != null && _appProviders.activeAgentById(agentId) == null) {
      throw const FormatException('所选 Agent 已不可用，请返回会话列表。');
    }
    if (document.unavailable.isNotEmpty) throw FormatException(document.unavailable);
    final existing = transcriptImportMatch(agentId, document);
    if (existing != null && (!existing.canSaveVersion || !saveNewVersion)) {
      return existing.session;
    }
    final id = _allocateSessionId();
    final session = OxChatSessionMeta(
      id: id,
      agentId: agentId,
      title: _deduplicateSessionTitle(title.trim().isEmpty ? '导入的对话' : title.trim()),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      transcriptDigest: document.digest,
      transcriptRevision: document.revision.isEmpty
          ? null
          : (digest: document.revision, rowCount: document.rows.length),
    );
    _sessionMessages[id] = [
      for (final (index, row) in document.rows.indexed)
        OxChatMessage(
          id: 'import_${id}_$index',
          isUser: row.user,
          text: row.text,
          fromTranscript: true,
          cardGreeting: row.greeting,
          transcriptAuthor: row.author,
          isTranscriptSummary: row.summary,
          createdAtMs: row.timestampMs,
          timestampLabel: _transcriptTime(row.timestampMs),
        ),
    ];
    sessions.insert(0, session);
    try {
      _persistNow();
    } catch (_) {
      sessions.remove(session);
      _sessionMessages.remove(id);
      rethrow;
    }
    notifyListeners();
    return session;
  }

  OxChatSessionMeta createSession(
    String title, {
    String? agentId,
    String modelOverride = '',
    bool select = true,
  }) => _createSession(
    title,
    agentId: agentId ?? _appProviders?.currentAgentId ?? 'ox',
    modelOverride: modelOverride,
    select: select,
  );

  OxChatSessionMeta _createSession(
    String title, {
    required String agentId,
    String modelOverride = '',
    bool select = true,
    _DesktopProjectChatBinding? projectBinding,
  }) {
    if (select) flushDraftNow();
    final id = _allocateSessionId();
    final baseTitle = title.trim().isEmpty ? '新会话' : title.trim();
    final uniqueTitle = _deduplicateSessionTitle(baseTitle);
    final session = OxChatSessionMeta(
      id: id,
      title: uniqueTitle,
      agentId: agentId,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      modelOverride: modelOverride,
    ).._projectBinding = projectBinding;
    sessions.insert(0, session);
    _sessionMessages[id] = _newChatMessages(id, agentId);
    if (select) {
      activeSessionId = id;
      _rememberBranchFamilySelection(session);
      highlightedMessageId = null;
      _messageRevealQuery = null;
      _messageRevealPreferContext = false;
      multiSelect = false;
      selectedIds.clear();
      _syncSelectionToAppProviders();
    }
    try {
      _persistNow();
    } catch (_) {
      if (!select) {
        sessions.remove(session);
        _sessionMessages.remove(id);
      }
      rethrow;
    }
    notifyListeners();
    return session;
  }

  void switchSession(String id) {
    if (activeSessionId == id) return;
    final target = sessions.where((s) => s.id == id).firstOrNull;
    if (target == null) return;
    flushDraftNow();
    activeSessionId = id;
    _rememberBranchFamilySelection(target);
    _checkPendingMcpConnection();
    highlightedMessageId = null;
    _messageRevealQuery = null;
    _messageRevealPreferContext = false;
    multiSelect = false;
    selectedIds.clear();
    _syncSelectionToAppProviders();
    _persistNow();
    notifyListeners();
  }

  void updateActiveSessionBinding({String? agentId, String? modelOverride}) {
    final session = activeSession;
    if (session.usesDesktopSettings) return;
    if (modelOverride != null) {
      session.modelOverride = modelOverride.trim();
      if (session.modelOverride.isEmpty) session.providerOverride = '';
    }
    final nextAgent = agentId?.trim();
    if (nextAgent != null && nextAgent.isNotEmpty) {
      if (session.agentId != nextAgent) {
        if (session.providerOverride.isNotEmpty) {
          session.providerOverride = '';
          if (modelOverride == null) session.modelOverride = '';
        }
        _expirePendingApprovalsForSession(session.id);
        session._namedDesktopProfileHistory = session._protectsNamedDesktopHistory;
        session._projectBinding = null;
        session.memoryScope = OxHarnessMemoryScope.off;
        session.memoryBinding = '';
        session.desktopPetId = '';
        for (final message in messagesOf(session.id)) {
          final archive = message._localCompaction;
          if (archive != null && archive.sessionId == session.id && archive.agentId == session.agentId) {
            message._localCompaction = archive.forAgent(nextAgent);
          }
        }
        session.agentId = nextAgent;
        if (_harnessSessionId == session.id) {
          _interruptReboundHarnessTurn(session.id);
        } else if (streamingSessionId == session.id &&
            _activeOperationToken != null) {
          _streamingTarget?._closePendingToolResults();
          stopStream();
        }
      }
      _appProviders?.setAgent(activeSession.agentId);
    }
    _checkPendingUserQuestion();
    _checkPendingMcpConnection();
    _checkPendingCredentialRequest();
    _checkPendingMcpElicitation();
    _discardInvalidQuotes();
    _persistNow();
    notifyListeners();
  }

  bool updateSessionMemoryScope(String sessionId, OxHarnessMemoryScope scope) {
    final session = sessions.where((item) => item.id == sessionId).firstOrNull;
    if (session == null || session.usesDesktopSettings) return false;
    String binding = '';
    if (scope != OxHarnessMemoryScope.off) {
      final config = harnessConfigForSession(session);
      if (config == null || !config.isConfigured) return false;
      binding = config.memoryBinding;
    }
    final previous = session.memoryScope;
    final previousBinding = session.memoryBinding;
    if (previous == scope && previousBinding == binding) return true;
    session.memoryScope = scope;
    session.memoryBinding = binding;
    if (!_persistSafely()) {
      session.memoryScope = previous;
      session.memoryBinding = previousBinding;
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  OxHarnessMemoryScope effectiveMemoryScope(OxChatSessionMeta session) {
    if (session.usesDesktopSettings || session.memoryBinding.isEmpty) {
      return OxHarnessMemoryScope.off;
    }
    return harnessConfigForSession(session)?.memoryBinding == session.memoryBinding
        ? session.memoryScope
        : OxHarnessMemoryScope.off;
  }

  bool _canShareHarnessMemory(OxAgentSummary agent, OxToolRegistry registry) =>
      agent.allowsAppToolCalls &&
      !agent.disabledTools.contains('memory_search') &&
      (registry.byName('memory_search') == null ||
          (registry.denyReason('memory_search') == null &&
              !registry.needsConfirmation('memory_search')));

  Map<String, Set<String>> _harnessMemoryAllowedTurns(
    OxChatSessionMeta origin,
    OxHarnessMemoryScope scope,
  ) => {
    for (final session in sessions)
      if (session.agentId == origin.agentId &&
          (scope == OxHarnessMemoryScope.agent || session.id == origin.id))
        session.id: {
          for (final row in messagesOf(session.id)) ...[
            if (row.isUser) row.id,
            if (row._localCompaction case final archive?
                when archive.agentId == session.agentId && archive.sessionId == session.id)
              for (final message in archive.messages)
                if (message case {'isUser': true, 'id': String id}) id,
          ],
        },
  };

  void renameActiveSession(String title) {
    renameSession(activeSessionId, title);
  }

  void renameSession(String sessionId, String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final idx = sessions.indexWhere((s) => s.id == sessionId);
    if (idx == -1) return;
    final family = branchFamilyOf(sessionId);
    if (family.length <= 1) {
      sessions[idx].title = trimmed;
    } else {
      for (final member in family) {
        member.title = trimmed;
      }
    }
    _persistNow();
    notifyListeners();
  }

  static final RegExp _defaultSessionTitlePattern = RegExp(
    r'^新(对话|会话)(\s*\d+)?$',
  );

  static bool isUntitledSession(String title) =>
      _defaultSessionTitlePattern.hasMatch(title.trim());

  /// 根据首条用户消息提炼简洁可读的默认会话标题。
  static String suggestSessionTitle(String prompt, {int? maxChars}) {
    final firstLine = prompt
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    if (firstLine.isEmpty) return '';
    final cleaned = firstLine
        .replaceFirst(RegExp(r'^[#>*\-`"\u201c\u300c\s]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    final limit = maxChars ?? 36;
    final title = StringBuffer();
    var width = 0;
    for (final glyph in cleaned.characters) {
      width += maxChars != null || glyph.codeUnitAt(0) <= 0x7f ? 1 : 2;
      if (width > limit) return '${title.toString().trimRight()}…';
      title.write(glyph);
    }
    return cleaned;
  }

  void _maybeAutoTitleSession(OxChatSessionMeta meta, String prompt) {
    if (!isUntitledSession(meta.title)) return;
    final suggested = suggestSessionTitle(prompt);
    if (suggested.isEmpty) return;
    meta.title = suggested;
  }

  void deleteSession(String id) {
    if (sessions.length <= 1) return;
    if (streamingSessionId == id || _harnessSessionId == id) {
      _stopStream(preserveTerminalReplay: false);
    }
    _pendingApprovals.removeWhere((_, pending) => pending.sessionId == id);
    _appProviders?.forgetSessionToolModes([id]);
    sessions.removeWhere((s) => s.id == id);
    _deferredNamedHarnessReplays.remove(id);
    _sessionMessages.remove(id);
    _drafts.remove(id);
    _sessionErrors.remove(id);
    // 会话被删除时一并清掉它的待发送附件引用（原文件按现有所有权保留）。
    _pendingAttachments.remove(id);
    // 会话被删除时一并清掉它在所有连接下的上下文与刷新序号。
    _harnessContexts.removeWhere((key, _) => key.startsWith('$id\u0000'));
    _harnessContextSerial.removeWhere((key, _) => key.startsWith('$id\u0000'));
    if (activeSessionId == id) {
      activeSessionId = sessions.where((s) => !s.isArchived).firstOrNull?.id ??
          _libraryLanding(sessions.first.agentId).id;
      _rememberBranchFamilySelection(
        sessions.where((s) => s.id == activeSessionId).firstOrNull,
      );
      _syncSelectionToAppProviders();
    }
    _discardInvalidQuotes();
    _persistNow();
    notifyListeners();
  }

  void deleteSessionFamily(String id) {
    final family = branchFamilyOf(id);
    if (family.isEmpty || family.length >= sessions.length) return;
    final target = sessions.where((s) => s.id == id).firstOrNull;
    final familyKey = target == null ? null : branchFamilyKey(target);
    final familyIds = <String>{for (final s in family) s.id};
    if (familyIds.contains(streamingSessionId) || familyIds.contains(_harnessSessionId)) {
      _stopStream(preserveTerminalReplay: false);
    }
    _pendingApprovals.removeWhere((_, pending) => familyIds.contains(pending.sessionId));
    _appProviders?.forgetSessionToolModes(familyIds);
    sessions.removeWhere((s) => familyIds.contains(s.id));
    for (final memberId in familyIds) {
      _deferredNamedHarnessReplays.remove(memberId);
      _sessionMessages.remove(memberId);
      _drafts.remove(memberId);
      _sessionErrors.remove(memberId);
      _pendingAttachments.remove(memberId);
      _harnessContexts.removeWhere((key, _) => key.startsWith('$memberId\u0000'));
      _harnessContextSerial.removeWhere((key, _) => key.startsWith('$memberId\u0000'));
    }
    if (familyKey != null) {
      _lastActiveBranchByFamily.remove(familyKey);
    }
    if (familyIds.contains(activeSessionId)) {
      activeSessionId = recentSessions.firstOrNull?.id ??
          _libraryLanding(sessions.first.agentId).id;
      _rememberBranchFamilySelection(
        sessions.where((s) => s.id == activeSessionId).firstOrNull,
      );
      _syncSelectionToAppProviders();
    }
    _discardInvalidQuotes();
    _persistNow();
    notifyListeners();
  }

  /// 清空全部会话数据，只保留一个空会话。
  ///
  /// 保留一个会话是因为运行时要求至少有一个活动会话；Agent、Provider
  /// 与凭据不受影响。返回被清掉的会话数。
  int clearAllSessions() {
    if (_activeOperationToken != null ||
        streamingSessionId != null ||
        _harnessSessionId != null) {
      _stopStream(preserveTerminalReplay: false);
    }
    _pendingApprovals.clear();
    final removed = sessions.length;
    _appProviders?.forgetSessionToolModes(sessions.map((s) => s.id));
    final keepId = sessions.where((s) => !s.usesDesktopSettings).firstOrNull?.id ?? '';
    sessions.clear();
    _deferredNamedHarnessReplays.clear();
    _sessionMessages.clear();
    _drafts.clear();
    _sessionErrors.clear();
    _pendingAttachments.clear();
    _harnessContexts.clear();
    _harnessContextSerial.clear();
    sessions.add(
      OxChatSessionMeta(
        id: keepId.isEmpty
            ? 's_${DateTime.now().millisecondsSinceEpoch}'
            : keepId,
        title: '新对话',
        agentId: '',
        updatedAt: DateTime.now().toIso8601String(),
      ),
    );
    activeSessionId = sessions.first.id;
    _syncSelectionToAppProviders();
    _discardInvalidQuotes();
    _persistNow();
    notifyListeners();
    return removed;
  }

  void sendStreaming(String prompt) {
    if (activeSession.usesDesktopSettings || _activeImageGeneration != null) return;
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;
    _streamTokenCounter++;
    final list = _sessionMessages.putIfAbsent(
      activeSessionId,
      () => <OxChatMessage>[],
    );
    _appendUserMessage(
      list,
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
      // 定时器回调可能已在执行队列中，dispose 后仍会跑一次。
      if (_disposed) {
        timer.cancel();
        return;
      }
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
    if (phase != OxStreamPhase.streaming || _activeImageGeneration != null) return;
    _streamTimer?.cancel();
    phase = OxStreamPhase.reconnecting;
    notifyListeners();
  }

  void reconnectStream() {
    if (isHarnessReconnecting) return;
    if (phase != OxStreamPhase.reconnecting || _streamingTarget == null) return;
    _runStreamLoop();
  }

  /// 使用当前会话绑定的 Agent 发起一轮请求。
  ///
  /// 先解析实际后端：配置了宿主桥接的 Agent 走 Harness，其余走本地
  /// Provider 的 SSE。Harness 分支不要求 Provider/model 有效，因为模型
  /// 由后端自己决定；未配置桥接地址时按配置错误处理并保留输入。
  Future<bool> sendMessageWithActiveConfig(String prompt) =>
      _sendConfiguredMessage(prompt);

  /// 语音输入保留编辑区的草稿和附件，取消仅作用于已绑定的这一轮。
  Future<bool> sendVoiceMessage(
    String prompt, {
    required String sessionId,
    required String agentId,
    required void Function(OxChatMessage reply, Object operation) onBound,
    bool Function()? isCurrent,
    String? assistantRequestId,
  }) {
    final owner = assistantRequestId == null
        ? activeSession
        : sessions.where((row) => row.id == sessionId && !row.usesDesktopSettings).firstOrNull;
    if (owner == null || owner.id != sessionId || owner.agentId != agentId) {
      return Future.value(false);
    }
    bool ownsInput() =>
        !_disposed &&
        (assistantRequestId != null || activeSessionId == sessionId) &&
        sessions.contains(owner) &&
        owner.agentId == agentId &&
        isCurrent?.call() != false;
    if (!ownsInput()) {
      return Future.value(false);
    }
    return _sendConfiguredMessage(
      prompt,
      source: OxChatInputSource.voice,
      target: owner,
      assistantRequestId: assistantRequestId,
      onReplyBound: (reply, operation) {
        reply._boundToVoice = true;
        onBound(reply, operation);
      },
      inputIsCurrent: ownsInput,
    );
  }

  /// 停止语音入口已绑定的回复，包括正在等待审批或审批后继续生成的回复。
  bool cancelVoiceReply(String sessionId, OxChatMessage reply) {
    if (!reply._boundToVoice) return false;
    return _cancelBoundReply(sessionId, reply);
  }

  bool _cancelBoundReply(String sessionId, OxChatMessage reply) {
    if (_disposed) return false;
    if (streamingSessionId == sessionId &&
        _activeOperationToken != null &&
        reply.deliveryState == 'streaming' &&
        (identical(_streamingTarget, reply) ||
            _harnessSessionId == sessionId && identical(_harnessReply, reply))) {
      _stopStream(onlyReply: reply);
      return true;
    }

    final pending = _pendingApprovals[reply.id];
    if (pending == null ||
        pending.sessionId != sessionId ||
        !identical(pending.reply, reply) ||
        reply.approvalStatus != OxApprovalStatus.pending) {
      return false;
    }
    _pendingApprovals.remove(reply.id);
    reply.approvalStatus = null;
    reply.deliveryState = 'interrupted';
    _markInFlightToolsCancelled(reply);
    _persistSafely();
    _notifySafely();
    return true;
  }

  /// 工作流沿用所属会话的服务商、模型与工具审批，不改变当前显示的会话。
  Future<bool> sendWorkflowMessage(String prompt, OxChatTaskRef task, {bool contact = false}) {
    final session = sessions.where((s) => s.id == task.session && s.agentId == task.agent).firstOrNull;
    if (session == null || messagesOf(task.session).any((row) => row.id == task.turn || row.id == task.message)) {
      return Future.value(false);
    }
    return _sendConfiguredMessage(
      prompt,
      source: OxChatInputSource.workflow,
      target: session,
      backgroundTask: task,
      onReplyBound: contact ? (reply, _) { reply._contactReply = true; } : null,
    );
  }

  /// 保存跟进回执。调用者确认后再提交工作流的观察结果。
  bool saveFollowUpUpdate(OxChatTaskRef task, String text, String markdown) {
    if (_disposed || _appProviders?.activeAgentById(task.agent) == null ||
        !sessions.any((s) => s.id == task.session && s.agentId == task.agent)) {
      return false;
    }
    final rows = _sessionMessages.putIfAbsent(task.session, () => []);
    if (rows.any((row) => row.id == task.message || row.id == task.turn)) {
      final saved = notificationMessage(task);
      return saved?.inputSource == OxChatInputSource.followUp &&
          saved?.text == text && saved?.rawMarkdown == markdown;
    }
    final message = OxChatMessage(
      id: task.message,
      turnId: task.turn,
      isUser: false,
      inputSource: OxChatInputSource.followUp,
      text: text,
      rawMarkdown: markdown,
    );
    try {
      if (_persistence?.appendFollowUpReplySync(
        agent: task.agent,
        session: task.session,
        reply: message.toJson(),
      ) == false) {
        return false;
      }
    } catch (_) {
      return false;
    }
    rows.add(message);
    scheduleMicrotask(_notifySafely);
    return true;
  }

  bool get followUpWriteBusy => isCompacting || _desktopSaving;

  String? errorForSession(String session) => _sessionErrors[session]?.message;

  bool hasPendingApproval(String session) => messagesOf(session).any(
    (row) => row.approvalStatus == OxApprovalStatus.pending &&
        (_pendingApprovals.containsKey(row.id) || identical(_harnessReply, row)),
  );

  String? inputBusyReason(String session) => _inputBusyReason(session);

  String? _inputBusyReason(String session, {bool independentContact = false}) {
    if (_pendingUserQuestion?.sessionId == session ||
        _pendingMcpElicitation?.sessionId == session) {
      return '此会话正在等待答复。';
    }
    if (_pendingMcpConnection?.sessionId == session) return '此会话正在等待 MCP 连接。';
    if (_pendingCredentialRequest?.sessionId == session) {
      return '此会话正在等待授权。';
    }
    if (hasPendingApproval(session)) return '此会话有待审批的工具调用。';
    if (_desktopSaving) return '正在保存电脑消息。';
    if (sessions.any((row) => row.id == session && row._parkedTerminalReplay != null)) {
      return _terminalReplayPendingMessage;
    }
    if (isCompacting) return '正在压缩上下文。';
    if (_activeOperationToken != null ||
        phase == OxStreamPhase.streaming || phase == OxStreamPhase.reconnecting) {
      // 主动联系的意愿判断使用独立的请求，不占用另一会话的流式回复。
      final origin = streamingSessionId ?? preparingSendSession;
      if (independentContact && origin != null && origin != session) return null;
      return streamingSessionId != null && streamingSessionId != session
          ? '其他会话有任务正在执行。'
          : '有一轮回复正在进行。';
    }
    return null;
  }

  bool cancelWorkflowTurn(OxChatTaskRef task) => _cancelBackgroundTurn(task, OxChatInputSource.workflow);

  bool _cancelBackgroundTurn(OxChatTaskRef task, OxChatInputSource source) {
    // 归档时仍须撤销原回执。以工作流问题和回复的实际归属定位本轮。
    if (!sessions.any((s) => s.id == task.session && s.agentId == task.agent)) {
      return false;
    }
    final rows = messagesOf(task.session);
    if (!rows.any(
      (m) =>
          m.isUser &&
          m.id == task.turn &&
          m.inputSource == source,
    )) {
      return false;
    }
    final reply = rows
        .where(
          (m) => !m.isUser && m.id == task.message && m.turnId == task.turn,
        )
        .firstOrNull;
    if (reply == null) return false;
    if (streamingSessionId == task.session &&
        _activeOperationToken != null &&
        (identical(_streamingTarget, reply) ||
            identical(_harnessReply, reply))) {
      stopStream();
      return true;
    }
    if (reply.approvalStatus != OxApprovalStatus.pending) return false;
    _expirePendingApprovalsForSession(task.session, onlyReply: task.message);
    if (reply.approvalStatus == OxApprovalStatus.pending) {
      reply.approvalStatus = OxApprovalStatus.timeout;
      reply._closePendingToolResults();
    }
    _persistSafely();
    _notifySafely();
    return true;
  }

  Future<bool> _sendConfiguredMessage(
    String prompt, {
    OxChatInputSource source = OxChatInputSource.chat,
    OxChatComposerTurn? composer,
    OxChatPlanImplementation? planImplementation,
    OxChatPlanClarificationSubmission? planClarification,
    OxChatMessage? retry,
    OxChatSessionMeta? target,
    OxChatTaskRef? backgroundTask,
    OxPetBinding? pet,
    String? petPayload,
    void Function(OxChatMessage reply, Object operation)? onReplyBound,
    bool Function()? inputIsCurrent,
    String? assistantRequestId,
  }) async {
    final trimmed = prompt.trim();
    final session = target ?? activeSession;
    final inputSource = retry?.inputSource ?? source;
    if ((inputSource == OxChatInputSource.group) != (_groupDispatch != null)) {
      return false;
    }
    if ((inputSource == OxChatInputSource.planClarification) !=
        (planClarification != null)) {
      return false;
    }
    if (_desktopSaving) {
      _setSessionError(session.id, '正在保存电脑消息，请稍后发送。');
      _notifySafely();
      return false;
    }
    if (inputSource == OxChatInputSource.desktopPet &&
        pet?._ownsSession(session) != true) {
      return false;
    }
    final pendingNow = List<OxChatAttachment>.of(
      retry?.attachments ?? (onReplyBound == null &&
              (inputSource == OxChatInputSource.chat ||
                  inputSource == OxChatInputSource.group)
          ? _pendingAttachments[session.id]
          : null) ?? const <OxChatAttachment>[],
    );
    if (trimmed.isEmpty && pendingNow.isEmpty) return false;
    _cancelChatFeedbackProbe();
    final effectivePrompt = trimmed.isNotEmpty ? trimmed : oxAttachmentOnlyPrompt;

    final providersState = _appProviders;
    if (providersState == null) {
      _setSessionError(session.id,'全局状态容器未初始化，无法读取模型接口配置。');
      notifyListeners();
      return false;
    }

    if (providersState.isArchivingAgent(session.agentId)) {
      _setSessionError(session.id, '此 Agent 正在归档，请稍后再试。');
      notifyListeners();
      return false;
    }
    final agent = providersState.activeAgentById(session.agentId);
    if (agent == null) {
      _setSessionError(session.id,'此会话的 Agent 已不可用，请重新选择 Agent。');
      notifyListeners();
      return false;
    }

    if (session._parkedTerminalReplay != null) {
      _setSessionError(session.id, _terminalReplayPendingMessage);
      _notifySafely();
      return false;
    }
    if (session.usesDesktopSettings && (_terminalTarget(session) == null ||
        inputSource.isBackground || activeSessionId != session.id)) {
      _setSessionError(session.id, session.usesUbuntuNativeSession
          ? '请打开这条聊天，并通过接入时的 Agent 和本机 Ubuntu 连接发送。'
          : '请通过接入时的 Agent 和 Host 在电脑会话中发送。');
      _notifySafely();
      return false;
    }
    // 并发语义必须在后端分流之前统一校验：API 与 Harness 走同一套
    // 所有权规则，避免只保护其中一条分支。
    if (_activeOperationToken != null) {
      _setSessionError(session.id,'上一轮仍在进行，请等待结束或先停止。');
      notifyListeners();
      return false;
    }
    if (_activeCompactToken != null) {
      _setSessionError(session.id,'正在压缩上下文，请等待完成。');
      notifyListeners();
      return false;
    }

    if (session._initialProjectRoutePending && retry == null &&
        (inputSource == OxChatInputSource.chat ||
            inputSource == OxChatInputSource.voice && assistantRequestId == null) &&
        messagesOf(session.id).every((row) => row.isCardGreeting)) {
      final base = providersState.resolveHarnessConfig(agent);
      final host = providersState.desktopHarnessHost;
      if (host != null && base.usesDesktop && oxHarnessSupports(base.harness) &&
          !await _prepareInitialProjectRoute(session, host, base, inputIsCurrent: inputIsCurrent)) {
        return false;
      }
    }

    final OxReplyRules rules;
    try {
      rules = providersState.waifuStore.resolve(
        agent.id,
        providersState.replyMode,
      );
    } on Exception catch (error) {
      _setSessionError(session.id,'无法读取本轮切句规则，请到 Agent 的「切句规则」检查 waifu.md。$error');
      notifyListeners();
      return false;
    }
    // Harness 分流必须在 Provider 校验之前：Harness 后端不需要本地
    // Provider，也不需要本地 model。
    if (harnessConfigForSession(session) case final config?) {
      if (planClarification != null) return false;
      if (inputSource == OxChatInputSource.planImplementation) {
        _setSessionError(session.id, '请在原 API 会话中发送实施指令。');
        _notifySafely();
        return false;
      }
      if (inputSource == OxChatInputSource.desktopPet) {
        _setSessionError(session.id, '陪伴互动需要使用 API 服务商的 Agent。');
        _notifySafely();
        return false;
      }
      if (inputSource == OxChatInputSource.workflow) {
        _setSessionError(session.id, '此 Harness 宿主无法限制本轮工具权限。请为工作流选择使用 API 服务商的会话。');
        _notifySafely();
        return false;
      }
      return _sendHarnessTurn(
        config: config,
        composer: composer,
        inputSource: inputSource,
        prompt: effectivePrompt,
        suppliedCaption: trimmed.isNotEmpty,
        rules: rules,
        retry: retry,
        onReplyBound: onReplyBound,
        inputIsCurrent: inputIsCurrent,
        target: session,
        agent: agent,
        providersState: providersState,
      );
    }

    final destination = _resolveConfiguredApiChatModel(providersState, agent, session);
    if (destination == null) {
      _setSessionError(
        session.id,
        session.providerOverride.isNotEmpty
            ? '此会话所选服务商或模型不可用，请在「会话设置」重新选择服务商和模型。'
            : agent.providerId.isNotEmpty &&
                providersState.resolveProviderForAgent(agent) == null
            ? '请在 Agent 设置中重新选择 Provider，或在会话设置中指定模型。'
            : '尚未配置可用的服务商或模型，请先前往「设置 → 模型与服务商」完成配置。',
        needsModelSetup: composer != null && !session.usesDesktopSettings,
      );
      notifyListeners();
      return false;
    }
    final (:provider, :model) = destination;

    if (inputIsCurrent == null) _sessionErrors.remove(session.id);
    final protocol = OxProviderRegistry.resolve(provider.protocol);
    final Uri endpoint;
    try {
      endpoint = protocol.resolveChatUri(
        baseUrl: provider.endpoint,
        model: model,
        apiKey: provider.apiKey,
        authTypeOverride: provider.authType,
        stream: true,
      );
    } on FormatException {
      _setSessionError(session.id,'模型接口地址格式有误，请前往「模型与服务商」核对接口地址配置。');
      notifyListeners();
      return false;
    }
    final headers = protocol.buildAuthHeaders(
      apiKey: provider.apiKey,
      headerName: provider.authHeaderName,
      authTypeOverride: provider.authType,
      customHeaders: provider.customHeaders,
    );
    final requestOptions = provider.toRequestOptions(agent: agent, model: model);
    final feedback = inputSource == OxChatInputSource.chat &&
            retry == null && onReplyBound == null
        ? _captureChatFeedback(session)
        : (events: const <_ChatFeedback>[], json: '');
    final feedbackText = retry?._deliveredChatFeedback ?? feedback.json;

    final history = <Map<String, Object?>>[];

    final prior = inputSource == OxChatInputSource.desktopPet
        ? const <OxChatMessage>[]
        : _sessionMessages[session.id] ?? const <OxChatMessage>[];
    // 同一问题的重试记录仍在聊天中，发给服务商的历史沿用完成的回复。
    final completedTurns = {
      for (final m in prior)
        if (!m.isUser &&
            m.turnId.isNotEmpty &&
            m.isModelHistory &&
            m.deliveryState == 'sent' &&
            m.approvalStatus != OxApprovalStatus.pending &&
            m.text.trim().isNotEmpty)
          m.turnId,
    };
    for (final m in prior) {
      // A gesture has no user bubble. Pair its visible reply with an
      // interaction marker so later turns can refer to it.
      if (!m.isUser && m.inputSource == OxChatInputSource.interaction &&
          m.deliveryState == 'sent' && !m.fromTranscript && !m.isHistoricalOnly) {
        final visible = m.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
        if (visible.trim().isNotEmpty) {
          history.add({'role': 'user', 'content': '【会话互动】'});
          history.add({'role': 'assistant', 'content': visible});
        }
        continue;
      }
      if (!m.isModelHistory ||
          identical(m, retry) ||
          !m.isUser && m.deliveryState == 'interrupted' &&
              (m.turnId == retry?.id || completedTurns.contains(m.turnId)) ||
          m.deliveryState == 'failed' && (!m.isUser || m.attachments.isNotEmpty)) {
        continue;
      }
      if (m.text.trim().isEmpty && m.attachments.isEmpty) continue;
      if (m.isUser) {
        history.add(<String, Object?>{
          'role': 'user',
          'content': m._modelInputText,
          if (m.attachments.isNotEmpty)
            '_attachments': List<OxChatAttachment>.of(m.attachments),
        });
      } else {
        final blocks = m.replayContentBlocks
            .where((block) => !OxAnthropicToolSearch.isSearchBlock(block))
            .toList(growable: false);
        history.add(<String, Object?>{
          'role': 'assistant',
          'content': m.text,
          if (blocks.isNotEmpty) 'content_blocks': blocks,
        });
      }
    }

    history.add(<String, Object?>{
      'role': 'user',
      'content': _withChatFeedback(petPayload ?? effectivePrompt, feedbackText),
    });
    final accepted = await sendLiveSse(
      composer: composer,
      planImplementation: planImplementation,
      planClarification: planClarification,
      consumePending: retry == null && pendingNow.isNotEmpty,
      supportsImages: provider.capabilitiesForModel(model).supportsVision,
      imageRecipient: provider,
      inputSource: inputSource,
      target: session,
      workflow: backgroundTask,
      pet: pet,
      endpoint: endpoint,
      headers: headers,
      prompt: effectivePrompt,
      suppliedCaption: trimmed.isNotEmpty,
      rules: rules,
      retryUser: retry,
      onReplyBound: onReplyBound,
      inputIsCurrent: inputIsCurrent,
      assistantRequestId: assistantRequestId,
      model: model,
      historyMessages: history,
      chatFeedback: feedbackText,
      turnPrompt: providersState.captureTurnPrompt(
        agent,
        model: model,
        resolveTurnProvider: (current) =>
            _apiProviderForOwner(providersState, current, session.id),
        recallQuery: trimmed,
        recallSessionId: session.id,
        characterBookConversation: _bookConversation(
          agent,
          session,
          inputSource,
          trimmed,
          retry: retry,
        ),
        workflowTools: inputSource == OxChatInputSource.workflow,
        desktopPet: inputSource == OxChatInputSource.desktopPet,
        groupConversation: inputSource == OxChatInputSource.group,
        sourceAvailable: memorySourceAvailable,
      ),
      protocol: protocol,
      requestOptions: requestOptions,
      timeoutSec: provider.timeoutSec,
      userAttachments: pendingNow,
    );
    if (accepted) _finishChatFeedback(session, feedback.events);
    return accepted;
  }

  // 附件文本、工具回执及内部提示会在协议阶段加入；只从原会话截取公开正文。
  List<String> _bookConversation(
    OxAgentSummary agent,
    OxChatSessionMeta session,
    OxChatInputSource source,
    String input, {
    OxChatMessage? retry,
  }) {
    if (source.isBackground) return const [];
    final depth = agent.activeBookEnabled ? agent.characterBook?.scanDepth ?? 0 : 0;
    if (depth <= 1) {
      return [retry?._suppliedAttachmentCaption == false ? '' : input];
    }
    final result = <String>[
      retry?._suppliedAttachmentCaption == false ? '' : input,
    ];
    final rows = messagesOf(session.id);
    final background = {
      for (final row in rows)
        if (row.isUser && row.inputSource.isBackground) row.id,
    };
    for (final row in rows.reversed) {
      if (result.length >= depth) break;
      if (identical(row, retry) ||
          !row.isModelHistory ||
          row.inputSource.isBackground ||
          background.contains(row.turnId) ||
          row.deliveryState == 'failed' ||
          (row.text.trim().isEmpty && row.attachments.isEmpty)) {
        continue;
      }
      result.add(row._suppliedAttachmentCaption == false ? '' : row.text);
    }
    return result;
  }

  /// 发起一轮 Harness 请求。
  ///
  /// 用户输入只入库一次；回复行带 turnId 指回本轮输入。所有回调按
  /// 发起时的会话归档，切走再切回不会串到别的对话。
  Future<bool> _sendHarnessTurn({
    required OxHarnessConnectionConfig config,
    OxChatComposerTurn? composer,
    required OxChatInputSource inputSource,
    void Function(OxChatMessage reply, Object operation)? onReplyBound,
    bool Function()? inputIsCurrent,
    required OxChatSessionMeta target,
    required OxReplyRules rules,
    required bool suppliedCaption,
    OxChatMessage? retry,
    required String prompt,
    required OxAgentSummary agent,
    required OxAppProviders providersState,
  }) async {
    if (!config.isConfigured) {
      _setSessionError(target.id, 'Harness 桥接地址未配置。请先在 Agent 设置里填写地址并测试连接。');
      notifyListeners();
      return false;
    }
    // 直接调用本方法时也要遵守同一套并发语义（上层入口已校验一次，
    // 这里保留作为防御，两者规则一致）。
    if (_activeOperationToken != null) {
      lastErrorMessage = '上一轮仍在进行，请等待结束或先停止。';
      notifyListeners();
      return false;
    }
    if (_activeCompactToken != null) {
      lastErrorMessage = '正在压缩上下文，请等待完成。';
      notifyListeners();
      return false;
    }

    final originSession = target;
    final originSessionId = originSession.id;
    final originAgentId = originSession.agentId;
    final initialMemoryScope = effectiveMemoryScope(originSession);
    final adopted = originSession.usesDesktopSettings;
    final recallModel = providersState.embeddingModel;
    final recallWithEmbeddings = !adopted && suppliedCaption &&
        OxBgePackage.supportsModelToolSemantics(recallModel);
    final bookConversation = adopted ? const <String>[] : _bookConversation(
      agent,
      originSession,
      inputSource,
      suppliedCaption ? prompt : '',
      retry: retry,
    );
    final renderPrompt = adopted ? null : providersState.captureTurnPrompt(
      agent,
      characterBookConversation: bookConversation,
      groupConversation: inputSource == OxChatInputSource.group,
    );
    final renderTemplate = adopted ? null : providersState.captureTurnPrompt(
      agent,
      keepDateVariable: true,
      characterBookConversation: bookConversation,
      groupConversation: inputSource == OxChatInputSource.group,
    );
    final reqToken = ++_streamTokenCounter;
    // 操作令牌在第一处异步等待之前持有：准备、请求、接收、持久化与
    // 结束全过程都由它标识。停止时按令牌取消，准备阶段也立即生效。
    final operation = Object();
    _activeOperationToken = operation;
    _archiveTurnOwner = (operation: operation, session: originSessionId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = _sessionMessages.putIfAbsent(
      originSessionId,
      () => <OxChatMessage>[],
    );

    final pending = List<OxChatAttachment>.of(
      retry?.attachments ?? (onReplyBound == null ? _pendingAttachments[originSessionId] : null) ?? const <OxChatAttachment>[],
    );
    final draftAtSend = _drafts[originSessionId];
    final localFiles = pending.where((a) => a.hasLocalFile).toList();
    if (pending.isNotEmpty) {
      _prepareSend(operation, originSessionId);
      try {
        if (localFiles.length != pending.length) {
          throw OxHarnessException('有附件缺少本地文件，请移除并重新选择。');
        }
        OxHarnessAttachment.checkCount(localFiles.length);
        final sizes = await Future.wait(localFiles.map((file) async {
          final bytes = retry != null && file.sha256.isNotEmpty && file.bytes >= 0
              ? file.bytes : await File(file.path).length();
          return (kind: file.kind == OxAttachmentKind.image ? 'image' : 'file', bytes: bytes);
        }));
        OxHarnessAttachment.checkTurn(sizes);
        for (var i = 0; i < localFiles.length; i++) {
          if (localFiles[i].bytes >= 0 && sizes[i].bytes != localFiles[i].bytes) {
            throw OxHarnessException('所选附件的大小已改变，请重新选择。');
          }
        }
        if (!identical(_activeOperationToken, operation)) return false;
        if (!sessions.contains(originSession) ||
            originSession.agentId != originAgentId ||
            providersState.activeAgentById(originAgentId) == null) {
          _releaseOperation(operation);
          return false;
        }
        if (retry == null && !listEquals(_pendingAttachments[originSessionId], pending)) {
          throw OxHarnessException('待发送附件已更改，请重新发送。');
        }
        for (var i = 0; i < localFiles.length; i++) {
          final file = localFiles[i];
          if (file.bytes < 0) pending[pending.indexOf(file)] = file.copyWith(bytes: sizes[i].bytes);
        }
      } catch (error) {
        if (!identical(_activeOperationToken, operation)) return false;
        _releaseOperation(operation);
        _setSessionError(originSessionId, error is FileSystemException
            ? '无法读取所选附件，请重新选择。' : _describeHarnessError(error));
        notifyListeners();
        return false;
      } finally {
        _endSendPreparation(operation);
      }
    }

    if (!_composerCurrent(composer, originSession)) {
      _releaseOperation(operation);
      _setSessionError(originSessionId, '引用草稿已更改，请核对后再发送。');
      _notifySafely();
      return false;
    }
    if (inputIsCurrent?.call() == false) {
      _releaseOperation(operation);
      _notifySafely();
      return false;
    }
    // 用户输入只入库一次，并把当前会话的待发送附件绑到这条消息上。
    _expirePendingApprovalsForSession(originSessionId);
    final feedback = inputSource == OxChatInputSource.chat &&
            retry == null && onReplyBound == null
        ? _captureChatFeedback(originSession)
        : (events: const <_ChatFeedback>[], json: '');
    final userMessage =
        retry ??
        OxChatMessage(
          id: _groupDispatch?.task.turn ?? 'u_$now',
          isUser: true,
          text: prompt,
          rawMarkdown: prompt,
          sentQuote: composer?.sentQuote,
          inputSource: inputSource,
          backend: config.harness,
          model: config.model.trim(),
          attachments: pending,
        );
    if (retry == null) {
      userMessage._deliveredChatFeedback = feedback.json;
      if (pending.isNotEmpty) userMessage._suppliedAttachmentCaption = suppliedCaption;
      _enrollDreamingTurn(originSession.agentId, userMessage);
      _appendUserMessage(list, userMessage);
    }
    // 附件已绑定到消息，待发送列表清空。
    if (retry == null && pending.isNotEmpty) _pendingAttachments.remove(originSessionId);

    final reply = OxChatMessage(
      id: _groupDispatch?.task.message ?? 'a_${now + 1}',
      isUser: false,
      text: '',
      deliveryState: 'streaming',
      turnId: userMessage.id,
      replyRules: rules.mode == 'off' ? null : rules,
      backend: config.harness,
      remoteOrigin: adopted
          ? ''
          : OxAppProviders.harnessEndpointOrigin(config.endpoint) ?? '',
      model: config.model.trim(),
    );
    final previous = list.lastOrNull;
    final superseded = adopted && retry != null && previous != null &&
            previous.turnId == retry.id && canResendTerminalReply(previous)
        ? previous
        : null;
    if (superseded == null) {
      list.add(reply);
    } else {
      list[list.length - 1] = reply;
    }

    if (retry == null &&
        onReplyBound == null &&
        _drafts[originSessionId] == draftAtSend) {
      _drafts.remove(originSessionId);
    }
    final originIdx = sessions.indexWhere((s) => s.id == originSessionId);
    if (originIdx >= 0) {
      sessions[originIdx].updatedAt = DateTime.now().toUtc().toIso8601String();
      _maybeAutoTitleSession(sessions[originIdx], prompt);
    }

    _activeStreamToken = reqToken;
    _toolCallSlots.clear();
    streamingSessionId = originSessionId;
    _harnessSessionId = originSessionId;
    _harnessReply = reply;
    phase = OxStreamPhase.streaming;
    onReplyBound?.call(reply, operation);
    if (onReplyBound != null && !_ownsOperation(operation, originSessionId)) {
      _cancelledOperations.remove(operation);
      return false;
    }
    lastErrorMessage = null;
    // 聊天记录和本次消费的引用一并落盘。
    if (!_commitComposer(composer)) {
      if (superseded != null) list[list.length - 1] = superseded;
      if (composer != null) {
        list.remove(reply);
        list.remove(userMessage);
        if (draftAtSend != null) _drafts.putIfAbsent(originSessionId, () => draftAtSend);
      }
      _abortOperation(
        operation: operation,
        reqToken: reqToken,
        reply: reply,
        message: '本地存储暂时不可写，本轮未发送。存储恢复后可直接重发。',
        sessionId: originSessionId,
        restoreAttachments: pending,
      );
      return false;
    }
    composer?.onAccepted();
    if (retry == null) {
      onHumanTurnAccepted?.call((agent: originAgentId, session: originSessionId));
    }
    notifyListeners();

    // 输入快照：后续所有异步步骤只读这份副本。准备期间用户继续编辑、
    // 删除或追加消息都不会改变正在遍历的输入。
    final snapshot = List<OxChatMessage>.unmodifiable(list);

    // 把持久历史转成 Harness 行。turnId 与 finalRow 来自持久记录，
    // 只有完整回复才算 finalRow，中断与失败的行不参与完成回执。
    final historyBinding = config.memoryBinding;
    final rows = <OxHarnessHistoryRow>[
      for (final message in snapshot)
        if (message.isModelHistory &&
            message.text.trim().isNotEmpty &&
            (message.isUser || message.deliveryState != 'failed'))
          OxHarnessHistoryRow(
            id: message.id,
            role: message.isUser ? 'user' : 'assistant',
            content: message._modelInputText,
            turn: message.turnId,
            finalRow: !message.isUser && message.deliveryState == 'sent',
            continuationBridge: _desktopHistoryBridge(message, originSessionId, historyBinding),
            continuationDigest: message._desktopSource?.digest ?? '',
          ),
    ];

    final attachments = <String, OxHarnessAttachmentsForRow>{};
    Future<List<OxHarnessAttachment>> describeRow(
      OxChatMessage row,
      List<OxChatAttachment> sources,
    ) async {
      final result = <OxHarnessAttachment>[];
      var changed = false;
      for (final source in sources) {
        final file = await _harnessService.describeAttachment(
          owner: originSessionId,
          messageId: row.id,
          filePath: source.path,
          displayName: source.name,
          kind: source.kind == OxAttachmentKind.image ? 'image' : 'file',
          mime: source.mime,
          knownSha256: source.sha256,
          knownBytes: source.bytes,
        );
        if (!_ownsOperation(operation, originSessionId)) throw OxHarnessCancelledException();
        result.add(file);
        if (source.sha256 == file.sha256 && source.bytes == file.bytes && source.mime == file.mime) {
          continue;
        }
        final index = row.attachments.indexOf(source);
        if (index >= 0) {
          row.attachments[index] = source.copyWith(
            sha256: file.sha256,
            bytes: file.bytes,
            mime: file.mime,
          );
          changed = true;
        }
      }
      if (changed && !_persistSafely()) {
        throw OxHarnessException('附件校验信息未能保存，请重试。');
      }
      return result;
    }

    try {
      for (final row in snapshot) {
        final files = row.attachments.where((a) => a.hasLocalFile).toList();
        if (files.isEmpty) continue;
        if (identical(row, userMessage)) {
          final current = await describeRow(row, files);
          attachments[row.id] = () => current;
        } else {
          // 已确认的历史沿用远端会话，只有需要重放的行才读取本地文件。
          attachments[row.id] = () => describeRow(row, files);
        }
      }
    } catch (error) {
      if (!_ownsOperation(operation, originSessionId)) return false;
      _abortOperation(
        operation: operation,
        reqToken: reqToken,
        reply: reply,
        message: '附件无法准备：${_describeHarnessError(error)}',
        sessionId: originSessionId,
        restoreAttachments: pending,
      );
      return false;
    }

    // 准备完成后再核对一次：准备期间被停止时不发起请求。
    if (!_ownsOperation(operation, originSessionId)) {
      _releaseOperation(operation);
      return false;
    }

    // 晚回校验：令牌、回复对象与发起会话三者都要对得上，才允许写入。
    bool isCurrent() =>
        _activeStreamToken == reqToken &&
        identical(_harnessReply, reply) &&
        _harnessSessionId == originSessionId;

    final conversationText = {for (final row in rows) row.content.trim()};
    OxCoreMemorySource? semanticSource;
    OxHarnessMemorySnapshot readMemory({
      void Function(OxMemoryRecord)? onCandidate,
    }) {
      final liveAgent = providersState.activeAgentById(originAgentId);
      if (!isCurrent() ||
          !sessions.contains(originSession) ||
          originSession.agentId != originAgentId ||
          liveAgent == null ||
          agent.id != originAgentId) {
        return OxHarnessMemorySnapshot(agentId: originSession.agentId);
      }
      if (harnessConfigForSession(originSession)?.memoryBinding != config.memoryBinding) {
        return OxHarnessMemorySnapshot(
          agentId: originAgentId,
          notice: initialMemoryScope == OxHarnessMemoryScope.off
              ? null
              : 'Harness 连接已更改，本轮未共享记忆。请在会话设置核对授权。',
        );
      }
      final currentScope = effectiveMemoryScope(originSession);
      final scope = currentScope.index < initialMemoryScope.index
          ? currentScope
          : initialMemoryScope;
      if (scope == OxHarnessMemoryScope.off) {
        return OxHarnessMemorySnapshot(
          agentId: originAgentId,
          notice: currentScope == OxHarnessMemoryScope.off &&
                  originSession.memoryScope != OxHarnessMemoryScope.off
              ? 'Harness 连接已更改，本轮未共享记忆。请在会话设置核对授权。'
              : null,
        );
      }

      if (!_canShareHarnessMemory(liveAgent, providersState.toolRegistry)) {
        return OxHarnessMemorySnapshot(
          agentId: originAgentId,
          notice: '记忆读取权限未开放，本轮未共享记忆。',
        );
      }

      try {
        final records = providersState.memoryStore.readCurrentRecords(originAgentId);
        return OxHarnessMemory.select(
          agentId: originAgentId,
          sessionId: originSessionId,
          scope: scope,
          query: prompt,
          records: records,
          allowedTurns: _harnessMemoryAllowedTurns(originSession, scope),
          provenanceAvailable: memorySourceCheck(originAgentId, records),
          conversationText: conversationText,
          onCandidate: onCandidate,
          semanticSource: providersState.embeddingModel == recallModel
              ? semanticSource
              : null,
        );
      } on OxMemoryStorageException {
        return OxHarnessMemorySnapshot(
          agentId: originAgentId,
          notice: '本地记忆暂时无法读取，本轮未共享记忆。',
        );
      }
    }

    Future<void> prepareMemory(OxHarnessCall call) async {
      if (providersState.embeddingModel != recallModel) return;
      final candidates = <OxMemoryRecord>[];
      final selection = readMemory(onCandidate: candidates.add);
      if (selection.excerpts.isNotEmpty || candidates.isEmpty) return;
      final sources = {
        for (final record in candidates)
          (record.id, record.layer.key): OxCoreMemorySource(
            record.id,
            record.version,
            OxCoreMemorySource.fingerprint(record.content),
            layer: record.layer,
          ),
      };
      void updateProgress(({int indexed, int total}) progress) {
        if (!isCurrent() ||
            reply.deliveryState != 'streaming' ||
            reply._memoryRecallProgress == progress) {
          return;
        }
        reply._memoryRecallProgress = progress;
        _notifySafely();
      }

      final job = OxMemoryRecallJob(
        onProgress: (indexed, total) =>
            updateProgress((indexed: indexed, total: total)),
      );
      final cancel = call.attachCancelHook(job.cancel);
      try {
        call.throwIfCancelled();
        updateProgress((indexed: 0, total: 0));
        final result = await providersState.memoryStore.recall(
          originAgentId,
          prompt,
          model: recallModel,
          limit: 1,
          purpose: OxMemoryRecallPurpose.modelTool,
          job: job,
          recordDigests: {
            for (final entry in sources.entries) entry.key: entry.value.digest,
          },
          verifiedVersions: {
            for (final record in candidates)
              if (record.dreaming != null)
                (record.id, record.layer.key): record.currentVersion,
          },
        );
        call.throwIfCancelled();
        final hit = result.hits.singleOrNull;
        if (hit != null && hit.similarity != null) {
          semanticSource = sources[(hit.id, hit.layer)];
        }
      } on OxMemoryStorageException {
        call.throwIfCancelled();
      } finally {
        call.detachCancelHook(cancel);
        reply._memoryRecallProgress = null;
        if (isCurrent()) _notifySafely();
      }
    }

    final current = providersState.activeAgentById(originAgentId);
    if (current == null || originSession.agentId != current.id ||
        (adopted && _terminalTarget(originSession)?.binding != config.memoryBinding)) {
      _abortOperation(
        operation: operation,
        reqToken: reqToken,
        reply: reply,
        message: '会话的 Agent 已变更，请重新发送。',
        sessionId: originSessionId,
        restoreAttachments: pending,
      );
      return false;
    }
    final plan = renderPrompt?.call(current, inputSource.name, const []);
    final baseSystem = plan?.hostText ?? '';
    final baseTemplate = renderTemplate?.call(
      current,
      inputSource.name,
      const [],
    ).hostText ?? '';
    final pipeline = adopted || inputSource.isBackground ||
            inputSource == OxChatInputSource.group
        ? null
        : providersState.operitPromptPipeline;

    bool ownsHostContext() {
      final liveAgent = providersState.activeAgentById(originAgentId);
      return isCurrent() &&
          _ownsOperation(operation, originSessionId) &&
          sessions.contains(originSession) &&
          originSession.agentId == originAgentId &&
          liveAgent != null &&
          harnessConfigForSession(originSession)?.memoryBinding == config.memoryBinding;
    }

    OxOperitPreparedHostContext? adjusted;
    if (pipeline != null) {
      final cancellation = OxOperitPromptCancellation();
      _activeHarnessPrompt = cancellation;
      try {
        final preparing = pipeline.prepareHostContext(
          agentId: originAgentId,
          sessionId: originSessionId,
          system: baseSystem,
          ownsTurn: ownsHostContext,
          cancellation: cancellation,
        );
        if (preparing != null) {
          adjusted = await preparing;
          adjusted.checkCurrent();
          if (adjusted.system.runes.length > 64_000) {
            throw const FormatException('组合后的宿主系统上下文超过 64000 字符。');
          }
        }
      } catch (error) {
        if (_ownsOperation(operation, originSessionId)) {
          _failHarnessTurn(
            originSessionId,
            reply,
            error is FormatException
                ? error.message
                : '无法组合 Operit 系统提示词，请检查工具包后重试。',
            reqToken,
            attachmentOwner: (originAgentId, config.binding),
          );
        }
        return false;
      } finally {
        if (identical(_activeHarnessPrompt, cancellation)) {
          _activeHarnessPrompt = null;
        }
      }
    }
    final system = adjusted?.system ?? baseSystem;
    final rewritten = system != baseSystem;
    final keepsBase = !rewritten ||
        (baseSystem.isNotEmpty && system.contains(baseSystem));
    // 保留原文的回调沿用日期模板。组合正文改变时，主机按提示词版本接续。
    final systemTemplate = !rewritten
        ? baseTemplate
        : 'operit\u0000${keepsBase ? system.replaceFirst(baseSystem, baseTemplate) : system}';
    reply.characterBookSources = keepsBase
        ? plan?.characterBookSources ?? []
        : [];
    var profile = agent.promptProfiles.enabled && !agent.promptProfiles.isEmpty
        ? plan?.profileReceipt
        : null;
    if (adjusted != null) {
      profile ??= const OxPromptProfileReceipt.unmatched(hostContext: true);
      if (rewritten) profile = profile.withoutVerifiedPlacements();
    }

    void checkHostContext() {
      try {
        adjusted!.checkCurrent();
      } on FormatException catch (error) {
        throw OxHarnessException(error.message);
      }
      if (plan?.characterBookSources.isNotEmpty == true) {
        final liveAgent = providersState.activeAgentById(originAgentId);
        if (liveAgent == null ||
            !liveAgent.activeBookEnabled ||
            !liveAgent.sameBookSource(current) ||
            !setEquals(liveAgent.pausedBookEntries, current.pausedBookEntries)) {
          throw const OxHarnessException('角色书设置已更改，请重新发送。');
        }
      }
    }

    _beginHarnessActivity(reqToken, originAgentId, config);
    _syncAgentTaskActivity();
    final handle = _harnessService.turn(
      config: config,
      owner: originSessionId,
      userId: userMessage.id,
      rows: rows,
      system: system,
      systemTemplate: systemTemplate,
      attachments: attachments,
      callbacks: _harnessCallbacks(
        originSessionId,
        originAgentId,
        config,
        reqToken,
        reply,
        prepareMemory: recallWithEmbeddings ? prepareMemory : null,
        readMemory: adopted ? null : readMemory,
        promptProfile: profile,
        operitPrompt: adjusted?.receipt,
        checkHostContext: adjusted == null ? null : checkHostContext,
      ),
    );
    _watchHarnessCall(handle);
    _finishChatFeedback(originSession, feedback.events);
    return true;
  }

  OxHarnessTurnCallbacks _harnessCallbacks(
    String originSessionId,
    String agentId,
    OxHarnessConnectionConfig config,
    int reqToken,
    OxChatMessage reply, {
    Future<void> Function(OxHarnessCall call)? prepareMemory,
    OxHarnessMemorySnapshot Function()? readMemory,
    OxPromptProfileReceipt? promptProfile,
    OxOperitPromptReceipt? operitPrompt,
    void Function()? checkHostContext,
    OxChatMessage? prior,
  }) {
    var visible = prior == null;
    var approvalsLive = prior == null;
    final catchUp = _harnessReplay?.seen ?? 0;
    _HarnessPendingApproval? previewApproval;
    OxHarnessPermissionSender? permissionSender;
    OxHarnessMemoryReceipt? confirmedMemory;
    OxAgentTaskStage? modelStageAfterTools;
    bool isCurrent() =>
        !_disposed &&
        _activeStreamToken == reqToken &&
        _harnessSessionId == originSessionId &&
        identical(_harnessReply, visible ? reply : prior);

    OxHarnessReplay receipt(
      String bridge,
      String attempt,
      String connection, {
      String turn = '',
      String? requestId,
    }) => OxHarnessReplay(
      owner: originSessionId,
      agent: agentId,
      user: reply.turnId,
      reply: reply.id,
      bridge: bridge,
      turn: turn,
      requestId: requestId,
      attempt: attempt,
      connection: connection,
      watchSourceBinding: config.usesDesktop ? config.memoryBinding : '',
      promptProfile: promptProfile,
      operitPrompt: operitPrompt,
    );

    String traceId() {
      final turn = _harnessReplay?.turn;
      final sequence = reply.harnessEvents.lastOrNull?['event_seq'];
      if (turn != null && turn.isNotEmpty && sequence is int) {
        return 'tc_${turn}_$sequence';
      }
      return 'tc_${reply.toolChain.length}_${DateTime.now().microsecondsSinceEpoch}';
    }

    void changed({bool streamingDelta = false}) {
      if (visible) {
        if (streamingDelta) {
          _queueStreamPaint();
        } else {
          _notifySafely();
        }
      } else {
        _syncAgentTaskActivity();
      }
    }

    void observeModelStage(OxAgentTaskStage stage) {
      if (reply._agentTaskStage == OxAgentTaskStage.tool) {
        modelStageAfterTools = stage;
      } else {
        reply._markAgentTaskStage(stage);
      }
    }

    void failed(String message, {bool hostInterrupted = false}) {
      if (!isCurrent()) return;
      _failHarnessTurn(
        originSessionId,
        visible ? reply : prior!,
        message,
        reqToken,
        attachmentOwner: (agentId, config.binding),
        interrupted: prior != null && (_harnessReplay?.requestId != null ||
            OxHarnessTerminalPreview.isTerminalOwner(originSessionId)),
        hostInterrupted: hostInterrupted,
      );
    }

    final startedContent = <String>{};
    void saveContainerProgress(String kind, String piece) {
      if (!config.usesManagedHost || _persistence == null || piece.isEmpty) return;
      if (!startedContent.contains(kind)) {
        if (piece.trim().isEmpty) return;
        startedContent.add(kind);
        _cancelContainerReplySave();
        if (_persistSafely()) return;
      }
      // 同一轮正文和思考共用一次延迟写入，连续到达的分片不会推迟保存。
      _containerReplySave ??= Timer(const Duration(seconds: 1), () {
        _containerReplySave = null;
        if (isCurrent() && reply.deliveryState == 'streaming') _persistSafely();
      });
    }

    _HarnessPendingApproval? approval() =>
        visible && approvalsLive ? _harnessApproval : previewApproval;
    void setApproval(_HarnessPendingApproval? value) {
      previewApproval = value;
      if (visible) _harnessApproval = approvalsLive ? value : null;
    }

    return OxHarnessTurnCallbacks(
      prepareMemory: prepareMemory,
      provideMemory: readMemory,
      checkHostContext: checkHostContext,
      onAttachmentProgress: (progress) {
        if (!isCurrent() || reply.deliveryState != 'streaming' ||
            reply._harnessAttachmentProgress == progress) {
          return;
        }
        reply._harnessAttachmentProgress = progress;
        changed();
      },
      onMemoryReceipt: (receipt) {
        if (!isCurrent() ||
            receipt.owner != agentId ||
            receipt.sources.isEmpty ||
            reply.deliveryState != 'streaming') {
          return;
        }
        final origin = sessions.where((s) => s.id == originSessionId).firstOrNull;
        if (origin != null &&
            !origin.usesDesktopSettings &&
            origin.agentId == agentId) {
          confirmedMemory = OxHarnessMemoryReceipt(
            receipt.owner,
            receipt.scope,
            receipt.sources,
            connectionBinding: config.memoryBinding,
          );
        }
      },
      terminalAgentId: () {
        if (!isCurrent()) return null;
        final session = sessions.where((s) => s.id == originSessionId).firstOrNull;
        if (session == null || _terminalTarget(session)?.binding != config.memoryBinding) return null;
        return session.agentId;
      },
      onSubmissionChanged: _persistence == null || prior != null
          ? null
          : (bridge, requestId, attempt, connection) {
              if (requestId == null) {
                if (isCurrent() && _harnessReplay?.requestId != null) {
                  _forgetReplay();
                  _persistSafely();
                }
                return;
              }
              final replay = receipt(
                bridge, attempt, connection, requestId: requestId,
              );
              if (!isCurrent() || !_matchesReplayOwner(replay)) {
                throw const OxHarnessException(
                  '会话的 Agent 或桥接连接已更改，本轮未发送。',
                );
              }
              _trackReplay(replay, config);
              if (_persistSafely()) {
                final saved = _persistence.loadSync()['chatHarnessReplay'];
                if (saved is Map && saved['request_id'] == requestId) return;
              }
              throw const OxHarnessException(
                '本地存储未能保存提交记录，本轮未发送。',
              );
            },
      onReplayConfirmed: (bridge, turn, attempt, connection) {
        if (!isCurrent()) return;
        final replay = receipt(bridge, attempt, connection, turn: turn);
        if (!_matchesReplayOwner(replay)) return;
        _recordRemoteHarnessSync(reqToken, confirmed: replay);
        if (config.usesDesktop) {
          _desktopWatchReplay = replay;
        } else {
          _trackReplay(replay, config);
          _persistSafely();
        }
        _notifySafely();
      },
      onSequence: (sequence) {
        if (!isCurrent()) return;
        _recordRemoteHarnessSync(reqToken);
        if (!visible && sequence >= catchUp) {
          final rows = _sessionMessages[originSessionId]!;
          final index = rows.indexOf(prior!);
          if (index < 0) return;
          rows[index] = reply;
          _harnessReply = reply;
          _harnessApproval = approvalsLive ? previewApproval : null;
          visible = true;
          changed();
        }
        if (visible) _harnessReplay?.seen = sequence;
        _syncAgentTaskActivity();
      },
      onHeartbeat: () {
        if (!isCurrent()) return;
        _recordRemoteHarnessSync(reqToken);
        final restoreApproval = !approvalsLive && previewApproval != null;
        approvalsLive = true;
        if (restoreApproval) {
          reply.approvalStatus = OxApprovalStatus.pending;
          if (visible) _harnessApproval = previewApproval;
          changed();
        } else {
          _syncAgentTaskActivity();
        }
      },
      onPermissionSender: (sender) => permissionSender = sender,
      onResponseOrigin: (origin, viaBackup) {
        if (!isCurrent() ||
            (reply.remoteOrigin == origin &&
                reply.remoteReceivedViaBackup == viaBackup)) {
          return;
        }
        reply.remoteOrigin = origin;
        reply.remoteReceivedViaBackup = viaBackup;
        if (!visible) {
          prior!.remoteOrigin = origin;
          prior.remoteReceivedViaBackup = viaBackup;
        }
        _persistSafely();
        _notifySafely();
      },
      onReconnectingChanged: (reconnecting) {
        if (!isCurrent()) return;
        if (reconnecting) {
          modelStageAfterTools = null;
          reply._markAgentTaskStage(null);
        }
        if (reconnecting && visible && approvalsLive &&
            (!config.usesContainer || prior != null || permissionSender != null)) {
          previewApproval = _harnessApproval;
          _harnessApproval = null;
          approvalsLive = false;
          if (previewApproval != null) reply.approvalStatus = null;
        }
        phase = reconnecting
            ? OxStreamPhase.reconnecting
            : OxStreamPhase.streaming;
        changed();
      },
      onText: (piece) {
        if (!isCurrent() || reply.deliveryState != 'streaming' || piece.isEmpty) return;
        final first = reply.text.isEmpty || reply._receivingThought == true;
        _recordRemoteHarnessSync(reqToken);
        observeModelStage(OxAgentTaskStage.responding);
        reply._receivingThought = false;
        reply._harnessAttachmentProgress = null;
        reply._appendReplyText(piece);
        reply.rawMarkdown = reply.text;
        reply.branches = <String>[reply.text];
        saveContainerProgress('text', piece);
        changed(streamingDelta: !first);
      },
      onEvent: (event) {
        if (!isCurrent()) return;
        _recordRemoteHarnessSync(reqToken);
        if (event.type == 'permission_request') {
          reply._receivingThought = false;
          reply._harnessAttachmentProgress = null;
          final id = event.raw['approval_id'];
          final title = event.raw['title'];
          final detail = event.raw['detail'];
          final session = event.sessionId;
          if (id is String &&
              title is String &&
              detail is String &&
              session != null &&
              session.isNotEmpty) {
            setApproval(
              _HarnessPendingApproval(
                id: id,
                messageId: reply.id,
                title: title,
                detail: detail,
                submit: (allow) {
                  final routed = permissionSender;
                  return routed != null
                      ? routed(sessionId: session, approvalId: id, allow: allow)
                      : _harnessService.decidePermission(
                          config, sessionId: session, approvalId: id, allow: allow,
                        );
                },
              ),
            );
            reply.approvalStatus = approvalsLive
                ? OxApprovalStatus.pending
                : null;
            changed();
          }
          return;
        }
        if (event.type == 'permission_expired') {
          if (approval()?.id == event.raw['approval_id']) {
            setApproval(null);
            reply.approvalStatus = OxApprovalStatus.timeout;
            changed();
          }
          return;
        }
        if (event.type == 'permission_answered') {
          if (approval()?.id == event.raw['approval_id']) {
            setApproval(null);
            reply.approvalStatus = event.raw['allowed'] == true
                ? OxApprovalStatus.approved
                : OxApprovalStatus.rejected;
            if (visible) _persistSafely();
            changed();
          }
          return;
        }
        if (event.type == 'thinking') {
          if (event.text.isEmpty) return;
          final first = reply._receivingThought != true;
          observeModelStage(OxAgentTaskStage.thinking);
          reply._harnessAttachmentProgress = null;
          reply._receivingThought = true;
          reply.thinkingText += event.text;
          saveContainerProgress('thinking', event.text);
          changed(streamingDelta: !first);
          return;
        }
        // 原始事件原样保留，只追加不裁剪。
        reply.harnessEvents.add(Map<String, dynamic>.from(event.raw));
        changed();
      },
      onToolCall: (name, arguments) {
        if (!isCurrent()) return;
        _recordRemoteHarnessSync(reqToken);
        if (reply._markAgentTaskStage(OxAgentTaskStage.tool)) {
          modelStageAfterTools = null;
        }
        reply._harnessAttachmentProgress = null;
        reply._receivingThought = false;
        // 调用标识取当前这条事件自己的 id：事件在回调前已入列，
        // 因此最后一条 tool_call 就是本次调用。绝不从历史结果反推，
        // 否则连续同名调用会拿到上一次的标识。
        reply.toolChain.add(
          OxToolCallTrace(
            id: traceId(),
            toolName: name,
            argsSummary: arguments,
            outputSummary: '',
            durationMs: 0,
            success: false,
            callId: _currentToolCallId(reply, name),
            outcome: OxToolCallOutcome.pending,
          ),
        );
        changed();
      },
      onToolResult: (name, content, isError, {String? outcome}) {
        if (!isCurrent()) return;
        reply._harnessAttachmentProgress = null;
        reply._receivingThought = false;
        // 后端能给出明确终态时用它；否则按 isError 推导。
        final resolved = outcome == null
            ? (isError ? OxToolCallOutcome.failed : OxToolCallOutcome.success)
            : OxToolCallOutcome.fromKey(outcome);
        // 结果只按它自己的调用标识配对。带明确标识的未知或重复结果
        // 不退回同名配对，避免污染其他调用。
        final result = _currentToolResult(reply, name);
        final callId = result?['id']?.toString() ?? '';
        final args = result?['arguments'];
        var index = callId.isEmpty
            ? -1
            : reply.toolChain.lastIndexWhere(
                (trace) =>
                    trace.callId == callId &&
                    trace.resolvedOutcome == OxToolCallOutcome.pending,
              );
        if (index < 0 && callId.isEmpty) {
          // 只有结果本身没有标识时才退回「同名且尚无结果」。
          index = reply.toolChain.lastIndexWhere(
            (trace) =>
                trace.toolName == name &&
                trace.resolvedOutcome == OxToolCallOutcome.pending,
          );
        }
        if (index >= 0) {
          reply.toolChain[index] = reply.toolChain[index].copyWith(
            argsSummary: args is String && args.isNotEmpty ? args : null,
            outputSummary: content,
            success: resolved == OxToolCallOutcome.success,
            isError: resolved.isFailure,
            outcome: resolved,
          );
          if (reply._agentTaskStage == OxAgentTaskStage.tool &&
              !reply.toolChain.any((trace) =>
                  trace.resolvedOutcome == OxToolCallOutcome.pending)) {
            reply._markAgentTaskStage(modelStageAfterTools);
            modelStageAfterTools = null;
          }
        } else {
          // 没有对应调用的结果单独成条：带标识的孤立结果保留自己的
          // 标识，便于追溯，也不会被错配到别的调用上。
          reply.toolChain.add(
            OxToolCallTrace(
              id: traceId(),
              toolName: name,
              argsSummary: args is String ? args : '',
              outputSummary: content,
              durationMs: 0,
              success: resolved == OxToolCallOutcome.success,
              isError: resolved.isFailure,
              callId: callId,
              // 孤立结果（没有对应调用）按晚回归档：它来晚了，
              // 不覆盖已结束的轮次。
              outcome: OxToolCallOutcome.late,
            ),
          );
        }
        changed();
      },
      onStatus: (state, message) {
        if (!isCurrent()) return;
        if (state == 'memory_unavailable') {
          reply.harnessMemoryNotice = message;
          changed();
          return;
        }
        if (state == 'thinking') observeModelStage(OxAgentTaskStage.thinking);
        _lastHarnessStatus = message.isEmpty ? state : '$state · $message';
        changed();
      },
      onTurnMetrics: (metrics) {
        if (!isCurrent() || reply.deliveryState != 'streaming') return;
        if (metrics.inputTokens case final input?) {
          reply.inputTokens = input;
          reply._reportedInput = true;
        }
        if (metrics.outputTokens case final output?) {
          reply.outputTokens = output;
          reply._reportedOutput = true;
        }
        if (metrics.elapsedMs case final elapsed?) {
          reply.latencyMs = elapsed;
          reply._reportedLatency = true;
        }
      },
      onContext: (context) {
        if (!isCurrent()) return;
        // done 携带的上下文写回发起它的会话与连接，切走或换配置后
        // 都不会覆盖别的会话或别的连接。
        _harnessContexts[_contextKeyFor(originSessionId, config.binding)] =
            context;
        changed();
      },
      onSession: (native) {
        if (!isCurrent()) return;
        _recordRemoteHarnessSync(reqToken);
        reply.nativeSession = native;
        changed();
      },
      onError: failed,
      onReplayInterrupted: (message) => failed(message, hostInterrupted: true),
      onTerminalRetry: (message) {
        if (!isCurrent()) return;
        final current = visible ? reply : prior!;
        current._terminalRetryReady = true;
        current.harnessError = message;
        failed(message);
      },
      onReplayDisconnected: (message, {required temporary}) {
        if (!isCurrent()) return;
        if (_parkTerminalReplay(message: message, temporary: temporary)) {
          _clearHarnessTurn(reqToken);
          _dirtyHarnessTerminal = !_persistSafely();
          _notifySafely();
        } else {
          failed(message);
        }
      },
      onDone: (text, native) {
        if (!isCurrent()) return;
        if (reply.deliveryState != 'streaming') return;
        if (!visible) {
          _failHarnessTurn(
            originSessionId,
            prior!,
            '远端事件未包含本地已收到的内容。',
            reqToken,
            attachmentOwner: (agentId, config.binding),
          );
          return;
        }
        // done 携带的最终文本优先：增量可能因分片丢失而不完整。
        if (text.isNotEmpty) {
          reply.text = text;
          reply.rawMarkdown = text;
          reply.branches = <String>[text];
        }
        if (native.isNotEmpty) reply.nativeSession = native;
        _recordDreamingCompletion(originSessionId, agentId, reply);
        _completeReplyBody(reply);
        reply._harnessMemoryReceipt = confirmedMemory;
        reply._firstPromptProfile = promptProfile;
        reply._firstOperitPrompt = operitPrompt;
        reply.deliveryState = 'sent';
        reply._closePendingToolResults();
        _lastHarnessStatus = null;
        _retainCompletedWatch();
        _clearHarnessTurn(reqToken);
        _dirtyHarnessTerminal = !_persistSafely();
        changed();
      },
    );
  }

  bool _matchesReplayOwner(OxHarnessReplay replay) {
    final session = sessions.where((s) => s.id == replay.owner).firstOrNull;
    if (session == null || session.agentId != replay.agent) return false;
    final config = harnessConfigForSession(session);
    if (config == null) return false;
    return (!session.usesDesktopSettings ||
            (_terminalTarget(session) != null && session._terminalLink?.bridge == replay.bridge)) &&
        config.isConfigured &&
        (config.usesDesktop
            ? config.memoryBinding == replay.watchSourceBinding
            : !config.usesManagedHost && config.memoryBinding == replay.connection);
  }

  void _trackReplay(OxHarnessReplay replay, OxHarnessConnectionConfig config) {
    _replayConfig = config;
    _appProviders?.removeListener(_checkReplayOwnership);
    _harnessReplay = replay;
    _appProviders?.addListener(_checkReplayOwnership);
  }

  void _checkReplayOwnership() {
    final replay = _harnessReplay;
    if (replay == null || _matchesReplayOwner(replay)) return;
    _interruptReboundHarnessTurn(replay.owner);
  }

  static const _reboundHarnessMessage =
      '会话的 Agent 或桥接连接已更改，原轮次的结果未确认。';
  static const _terminalReplayPendingMessage =
      '原电脑回复待续收。请在回复中点「继续接收」。';

  bool _parkTerminalReplay({
    String? message,
    bool stopping = false,
    bool temporary = false,
  }) {
    final replay = _harnessReplay;
    if (replay == null) return false;
    final session = sessions.where((row) => row.id == replay.owner).firstOrNull;
    final reply = _savedReplayReply(replay);
    if (session == null || reply == null || !session._ownsTerminalReplay(replay) ||
        reply.backend != session.desktopHarness ||
        (reply.nativeSession.isNotEmpty && reply.nativeSession != session._terminalLink?.native)) {
      return false;
    }
    session._parkedTerminalReplay = replay;
    session._terminalReplayTemporarilyDisconnected = temporary;
    session._terminalTurnDrain = _activeHarnessCall?.done;
    reply.deliveryState = 'interrupted';
    reply.harnessError = stopping ? '' : message ?? _terminalReplayPendingMessage;
    _closeHarnessApproval(reply, null);
    reply._closePendingToolResults();
    if (stopping) {
      _sessionErrors.remove(replay.owner);
    } else {
      _setSessionError(replay.owner, reply.harnessError);
    }
    return true;
  }

  void _interruptReboundHarnessTurn(String owner) {
    _activeHarnessPrompt?.cancel();
    _activeHarnessCall?.detach();
    final reply = _harnessReply;
    final token = _activeStreamToken;
    if (reply == null || token == null) {
      _forgetReplay();
      return;
    }
    if (!_parkTerminalReplay()) {
      const reason = _reboundHarnessMessage;
      reply.deliveryState = 'interrupted';
      reply.harnessError = reason;
      reply._closePendingToolResults();
      _setSessionError(owner, reason);
      _forgetReplay(invalidate: true);
    }
    _clearHarnessTurn(token);
    _dirtyHarnessTerminal = !_persistSafely();
    _notifySafely();
  }

  void _forgetReplay({bool invalidate = false}) {
    final replay = _harnessReplay;
    final config = _replayConfig;
    if (_desktopWatchReplay case final desktop? when invalidate) {
      _forgetFinishedWatch((desktop.owner, desktop.reply));
    }
    if (invalidate && replay != null && config != null) {
      _forgetFinishedWatch((replay.owner, replay.reply));
      final call = _activeHarnessCall;
      unawaited(
        call == null
            ? _invalidateReplay(config, replay)
            : call.done.then((_) => _invalidateReplay(config, replay)),
      );
    }
    _appProviders?.removeListener(_checkReplayOwnership);
    _harnessReplay = null;
    _desktopWatchReplay = null;
    _replayConfig = null;
  }

  Future<void> _invalidateReplay(
    OxHarnessConnectionConfig config,
    OxHarnessReplay replay, {
    String? interruptedNative,
  }) async {
    try {
      await _harnessService.sessions.forgetReplay(
        config,
        replay,
        interruptedNative: interruptedNative,
      );
    } on Exception {
      if (!_disposed && _dirtyHarnessTerminal) checkpointActiveReply();
    }
  }

  OxChatMessage? _savedReplayReply(OxHarnessReplay replay) {
    final rows = _sessionMessages[replay.owner];
    if (rows == null ||
        rows.length < 2 ||
        rows.last.isUser ||
        !const {'streaming', 'interrupted'}.contains(rows.last.deliveryState) ||
        rows.last.id != replay.reply ||
        rows.last.turnId != replay.user ||
        rows.reversed.where((m) => m.isUser).firstOrNull?.id != replay.user) {
      return null;
    }
    return rows.last;
  }

  OxHarnessReplay? _routableTerminalReplay({
    bool automatic = false,
    bool temporaryOnly = false,
  }) {
    for (final session in sessions) {
      final replay = session._parkedTerminalReplay;
      if (replay != null &&
          !session._endingTerminalReplay &&
          (!temporaryOnly || session._terminalReplayTemporarilyDisconnected) &&
          (!automatic || _savedReplayReply(replay)?._terminalStop == null) &&
          _matchesReplayOwner(replay)) {
        return replay;
      }
    }
    return null;
  }

  bool get _canResumeSavedHarnessTurn =>
      !_disposed &&
      _activeOperationToken == null &&
      !isCompacting &&
      !_desktopSaving &&
      !syncingNativeHistory;

  void _resumeSavedHarnessTurn({OxHarnessReplay? reconnected}) {
    if (!_canResumeSavedHarnessTurn) return;
    if (reconnected == null &&
        _harnessReplay == null &&
        _deferredNamedHarnessReplays.isNotEmpty) {
      _harnessReplay = _deferredNamedHarnessReplays.remove(
        _deferredNamedHarnessReplays.keys.first,
      );
    }
    final replay =
        reconnected ??
        _harnessReplay ??
        _routableTerminalReplay(automatic: true);
    if (replay == null) return;
    final session = sessions.where((row) => row.id == replay.owner).firstOrNull;
    if (session?._endingTerminalReplay == true) return;
    if (reconnected != null &&
        !identical(session?._parkedTerminalReplay, replay)) {
      return;
    }
    final prior = _savedReplayReply(replay);
    if (session == null || prior == null) {
      if (identical(session?._parkedTerminalReplay, replay)) {
        session!._parkedTerminalReplay = null;
      }
      if (identical(_harnessReplay, replay)) _forgetReplay();
      _persistSafely();
      scheduleMicrotask(_resumeDeferredNamedHarnessTurn);
      return;
    }
    final config = harnessConfigForSession(session);
    if (config == null ||
        !_matchesReplayOwner(replay) ||
        prior.backend != config.harness) {
      if (!identical(_harnessReplay, replay)) return;
      if (!_parkTerminalReplay()) {
        prior.deliveryState = 'interrupted';
        prior.harnessError = _reboundHarnessMessage;
        _setSessionError(replay.owner, _reboundHarnessMessage);
      }
      _forgetReplay();
      _persistSafely();
      scheduleMicrotask(_resumeDeferredNamedHarnessTurn);
      return;
    }
    final projection = OxChatMessage(
      id: prior.id,
      replyRules: prior.replyRules,
      isUser: false,
      text: '',
      turnId: prior.turnId,
      inputSource: prior.inputSource,
      backend: prior.backend,
      remoteOrigin: prior.remoteOrigin,
      remoteReceivedViaBackup: prior.remoteReceivedViaBackup,
      nativeSession: prior.nativeSession,
      model: prior.model,
      characterBookSources: prior.characterBookSources,
      timestampLabel: prior._timestampLabel,
      createdAtMs: prior.createdAtMs,
      deliveryState: 'streaming',
    );
    session._parkedTerminalReplay = null;
    session._terminalReplayTemporarilyDisconnected = false;
    session._terminalTurnDrain = null;
    prior.deliveryState = 'streaming';
    prior.harnessError = '';
    prior._terminalStop = null;
    _sessionErrors.remove(replay.owner);
    _trackReplay(replay, config);
    final token = ++_streamTokenCounter;
    _activeOperationToken = Object();
    _activeStreamToken = token;
    streamingSessionId = _harnessSessionId = replay.owner;
    _harnessReply = prior;
    phase = OxStreamPhase.reconnecting;
    _beginHarnessActivity(
      token, replay.agent, config, lastSyncedAtMs: replay.lastSyncedAtMs,
    );
    final handle = _harnessService.resume(
      config: config,
      replay: replay,
      stillOwned: () =>
          !_disposed &&
          _harnessReplay?.attempt == replay.attempt &&
          _activeStreamToken == token &&
          _matchesReplayOwner(replay),
      callbacks: _harnessCallbacks(
        replay.owner,
        replay.agent,
        config,
        token,
        projection,
        promptProfile: replay.promptProfile,
        operitPrompt: replay.operitPrompt,
        prior: prior,
      ),
    );
    _watchHarnessCall(handle);
    _syncAgentTaskActivity();
  }

  void _resumeDeferredNamedHarnessTurn() {
    if (_deferredNamedHarnessReplays.isEmpty ||
        _harnessReplay != null ||
        !_canResumeSavedHarnessTurn) {
      return;
    }
    _resumeSavedHarnessTurn();
    _notifySafely();
  }

  void _watchHarnessCall(OxHarnessTurnHandle handle) {
    _activeHarnessCall = handle;
    // 句柄可能已经结束（例如配置错误），结束后清掉引用。
    unawaited(
      handle.done.then((_) {
        if (identical(_activeHarnessCall, handle)) {
          _activeHarnessCall = null;
        }
        _resumeDeferredNamedHarnessTurn();
      }),
    );
  }

  /// 按「会话归属 + 连接指纹」保存的 Harness 上下文。
  ///
  /// 键同时包含 owner 与有效配置指纹：改 endpoint、token、cwd、model
  /// 或换 Agent 后自然读不到旧连接的数据，旧连接的迟到结果也写不回。
  final Map<String, Map<String, dynamic>> _harnessContexts =
      <String, Map<String, dynamic>>{};

  /// 上下文刷新序号，按「会话 + 指纹」递增：只有最后一次刷新能写入。
  final Map<String, int> _harnessContextSerial = <String, int>{};

  /// 当前会话在当前连接下的上下文键；无法解析配置时为 null。
  String? get _currentContextKey {
    final config = harnessConfigForSession(activeSession);
    return config == null ? null : _contextKeyFor(activeSessionId, config.binding);
  }

  /// 上下文缓存键：会话归属 + 连接指纹。
  static String _contextKeyFor(String owner, String binding) =>
      '$owner\u0000$binding';

  /// 当前会话在当前连接下的 Harness 上下文；没有时为 null。
  Map<String, dynamic>? get lastHarnessContext {
    final key = _currentContextKey;
    if (key == null) return null;
    return _harnessContexts[key];
  }

  String? get _localEstimateAgentId {
    final providers = _appProviders;
    final session = activeSession;
    if (_disposed || providers == null || session.usesDesktopSettings) return null;
    final agent = providers.activeAgentById(session.agentId);
    return agent == null || harnessConfigForSession(session) != null ? null : agent.id;
  }

  bool get hasOperitLocalContextEstimate {
    final agentId = _localEstimateAgentId;
    if (agentId == null) return false;
    try {
      return _appProviders?.operitPromptPipeline?.grants
              .forEstimate(agentId)
              .isNotEmpty ??
          false;
    } on Exception {
      return false;
    }
  }

  List<OxOperitEstimateTurn> _localEstimateHistory() => [
    for (final row in messages)
      if (row.isModelHistory &&
          row._activitySource == null &&
          !row.inputSource.isBackground &&
          row.deliveryState == 'sent' &&
          row.text.isNotEmpty)
        (
          kind: row.isLocalSummary
              ? 'SUMMARY'
              : row.isUser
              ? 'USER'
              : 'ASSISTANT',
          content: row.text,
        ),
  ];

  /// 将当前会话正文复制到本机估算回调。
  OxOperitPromptEstimate? startLocalContextEstimate() {
    final agentId = _localEstimateAgentId;
    final pipeline = _appProviders?.operitPromptPipeline;
    if (agentId == null || pipeline == null) return null;
    final grants = pipeline.grants.forEstimate(agentId);
    if (grants.isEmpty) return null;
    final session = activeSession;
    final revision = sessionSelectionRevision;
    final model = activeEffectiveModel;
    final history = _localEstimateHistory();
    return OxOperitPromptEstimate(
      pipeline: pipeline,
      grants: grants,
      agentId: agentId,
      sessionId: session.id,
      model: model,
      history: history,
      sourceIsCurrent: () =>
          revision == sessionSelectionRevision &&
          identical(session, activeSession) &&
          _localEstimateAgentId == agentId &&
          activeEffectiveModel == model &&
          listEquals(history, _localEstimateHistory()),
    );
  }

  /// 最近一次后端状态文本，供状态胶囊显示。
  String? _lastHarnessStatus;

  /// 最近一次后端状态。
  String? get lastHarnessStatus => _lastHarnessStatus;

  bool get isHarnessReconnecting =>
      _harnessSessionId != null && phase == OxStreamPhase.reconnecting;

  String get harnessMemoryNotice =>
      messages.lastOrNull?.harnessMemoryNotice ?? '';

  /// 为重复会话名称自动追加递增编号（如「新会话」→「新会话 (2)」→「新会话 (3)」）。
  String _deduplicateSessionTitle(String base) {
    final existing = sessions.map((s) => s.title.trim()).toSet();
    if (!existing.contains(base)) return base;
    var n = 2;
    while (existing.contains('$base ($n)')) {
      n++;
    }
    return '$base ($n)';
  }

  /// 参考 Pi / OpenCode 的结构化上下文压缩提示词（用于调用上游模型提炼历史交接摘要）。
  static const String structuredCompactionSystemPrompt = '''
你正在执行长对话的结构化上下文压缩（Context Compaction）。请将较早的对话提炼为高信噪比的续接摘要，严格按以下六个章节输出，保留关键路径、参数、错误码与用户决策，不要编造未发生的信息：
### 1. 目标（Goal）
### 2. 约束与偏好（Constraints & Preferences）
### 3. 已完成进展（Progress）
### 4. 关键决策与上下文（Key Decisions & Critical Context）
### 5. 涉及工具与文件（Tool & File Operations）
### 6. 下一步（Next Steps）
''';

  /// 构造结构化交接摘要文本（离线/确定性提取，严格遵循 Goal / Constraints / Progress / Decisions / Tools / Next Steps 结构）。
  String _buildStructuredCompactionSummary(List<OxChatMessage> older) {
    final userTurns = <String>[];
    final assistantTurns = <String>[];
    final toolOps = <String>[];
    final filePaths = <String>{};
    final pathRx = RegExp(r'(?:/[\w.\-]+){2,}|[\w.\-/]+\.(?:dart|kt|java|md|json|yaml|yml|ts|js|py|sh)');

    for (final m in older) {
      if (!m.isModelHistory) continue;
      final clean = m.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty) {
        final head = clean.characters.take(140).toString();
        final preview = head.length < clean.length ? '$head…' : clean;
        if (m.isUser) {
          userTurns.add(preview);
        } else {
          assistantTurns.add(preview);
        }
        for (final match in pathRx.allMatches(m.text)) {
          final p = match.group(0);
          if (p != null && p.length <= 80) filePaths.add(p);
        }
      }
      for (final tc in m.toolChain) {
        final status = tc.resolvedOutcome.label;
        toolOps.add('${tc.toolName}（$status）');
      }
    }

    final buf = StringBuffer('【结构化上下文压缩摘要 · 共收拢 ${older.length} 条历史消息】\n\n');
    buf.writeln('### 1. 目标（Goal）');
    if (userTurns.isNotEmpty) {
      buf.writeln('- ${userTurns.first}');
    } else {
      buf.writeln('- 继续当前会话任务');
    }
    buf.writeln();
    buf.writeln('### 2. 约束与偏好（Constraints & Preferences）');
    if (userTurns.length > 1) {
      for (final t in userTurns.skip(1).take(3)) {
        buf.writeln('- $t');
      }
    } else {
      buf.writeln('- 沿用既定会话要求');
    }
    buf.writeln();
    buf.writeln('### 3. 已完成进展（Progress）');
    if (assistantTurns.isNotEmpty) {
      for (final a in assistantTurns.take(3)) {
        buf.writeln('- $a');
      }
    } else {
      buf.writeln('- 暂无已记录回复');
    }
    buf.writeln();
    buf.writeln('### 4. 关键决策与上下文（Key Decisions & Critical Context）');
    if (assistantTurns.length > 1) {
      buf.writeln('- 最新阶段结论：${assistantTurns.last}');
    } else {
      buf.writeln('- 保留后续最近原文以维持精确上下文');
    }
    if (toolOps.isNotEmpty || filePaths.isNotEmpty) {
      buf.writeln();
      buf.writeln('### 5. 涉及工具与文件（Tool & File Operations）');
      if (toolOps.isNotEmpty) {
        buf.writeln('- 工具调用：${toolOps.take(8).join('、')}');
      }
      if (filePaths.isNotEmpty) {
        buf.writeln('- 关联路径：${filePaths.take(8).join('、')}');
      }
    }
    buf.writeln();
    buf.writeln('### 6. 下一步（Next Steps）');
    buf.writeln('- 基于以上摘要与下方保留的最近原文继续推进当前工作。');
    return buf.toString().trim();
  }

  /// 参考 Pi / OpenCode 的结构化上下文压缩：将早于最近 [keepRecent] 条的历史归档为结构化交接摘要块。
  ({bool ok, String message, int removedCount}) compactLocalSessionHistory({
    int? keepRecent,
  }) {
    try {
      final (session, rows, keep, summaryTokenBudget) =
          _localCompactionTarget(keepRecent);
      return _compactRows(
        session,
        _prepareCompaction(session, rows, keep, summaryTokenBudget),
      );
    } on FormatException catch (error) {
      return (ok: false, message: error.message, removedCount: 0);
    }
  }

  /// 查询当前会话的 Harness 上下文。
  ///
  /// 使用该会话绑定的 Agent 的有效配置与精确归属查询，结果与当前真实
  /// 会话对应。未配置桥接或没有会话时返回可操作提示。
  Future<OxHarnessContextResult> refreshHarnessContext() async {
    final providersState = _appProviders;
    if (providersState == null) {
      return const OxHarnessContextResult(ok: false, message: '全局状态容器未初始化');
    }
    final agent = providersState.activeAgentById(activeSession.agentId);
    if (agent == null) {
      return const OxHarnessContextResult(ok: false, message: '请先恢复此会话的 Agent。');
    }
    final config = harnessConfigForSession(activeSession);
    if (config == null) {
      return const OxHarnessContextResult(
        ok: false,
        message: '当前会话通过 API 直连模型，上下文由本机直接管理与压缩',
      );
    }
    if (!config.isConfigured) {
      return const OxHarnessContextResult(
        ok: false,
        message: 'Harness 桥接地址未配置',
      );
    }
    final owner = activeSessionId;
    // 缓存键含连接指纹：换配置后旧数据自然失效，迟到结果也写不回。
    final key = _contextKeyFor(owner, config.binding);
    final serial = (_harnessContextSerial[key] ?? 0) + 1;
    _harnessContextSerial[key] = serial;
    final result = await _harnessService.context(config, owner);
    // 只有最后一次刷新、且键仍是当前连接时才写入。
    if (result.ok && _harnessContextSerial[key] == serial) {
      _harnessContexts[key] = result.context;
      if (owner == activeSessionId && !_disposed) notifyListeners();
    }
    return result;
  }

  /// 该会话的后端是否建议压缩上下文。
  bool get harnessShouldCompact {
    final config = harnessConfigForSession(activeSession);
    if (config == null || !config.isConfigured) return false;
    return _harnessService.shouldCompact(config, activeSessionId);
  }

  bool get canRunHarnessCompact {
    final config = harnessConfigForSession(activeSession);
    return config == null ||
        config.harness != oxKiroHarnessBackend ||
        _harnessService.capabilityOf(config).compact == 'harness';
  }

  /// 运行后端原生 compact。
  ///
  /// 用户操作到达当前会话对应的桥接会话；进行中、完成与失败都由真实
  /// 结果驱动。与发送互斥：本轮进行中不允许 compact，避免同一会话上
  /// 两个请求交错。
  Future<String> runHarnessCompact() async {
    final providersState = _appProviders;
    if (providersState == null) return '全局状态容器未初始化';
    if (activeSession.usesDesktopSettings && _terminalTarget(activeSession) == null) {
      return activeSession.usesUbuntuNativeSession
          ? '请恢复接入时的 Agent 和本机 Ubuntu 连接。'
          : '请恢复接入电脑会话时的 Agent 和 Host 配置。';
    }
    if (activeSession._parkedTerminalReplay != null) return _terminalReplayPendingMessage;
    // 发送进行中不允许压缩（含准备阶段）。
    if (_desktopSaving) return '正在保存电脑消息，请稍后压缩';
    if (_activeOperationToken != null) return '本轮仍在进行，请等待结束或先停止';
    // 已经有一次压缩在跑：不重复触发。用令牌判断，同一会话上的
    // 先后两次压缩能被区分。
    if (_activeCompactToken != null) return '正在压缩上下文，请等待完成';
    final agent = providersState.activeAgentById(activeSession.agentId);
    if (agent == null) return '请先恢复此会话的 Agent。';
    final config = harnessConfigForSession(activeSession);
    if (config == null) {
      return '当前助手使用本地模型，无需远端上下文压缩';
    }
    if (!canRunHarnessCompact) return '主机未确认支持 Kiro CLI 上下文压缩。';
    if (!config.isConfigured) {
      // 未配置桥接地址：与原生 `OxHarnessAdapter.requestCompact` 一致，
      // 有 compact 模板时走模板路径，否则报「未配置」。
      //
      // 原生模板路径只在 oxlinux 容器场景真正执行（`runPersistent`）；
      // 其余后端返回 `transport-not-connected`。Flutter 侧目前没有
      // 「容器内一次性执行并捕获输出」的能力（只有 PTY 会话），
      // 所以这里如实报告能力缺失，不假装执行成功。
      if (config.hasCompactCommand) {
        // 与原生 `OxHarnessAdapter.requestCompact` 一致：模板路径只在
        // 容器场景真正执行（原生走 `OxContainerManager.runPersistent`）。
        // Flutter 侧通过容器通道执行同一条命令。
        final session = await _harnessService.nativeSessionOf(
          activeSessionId,
          config,
        );
        final command = config.resolveCompactCommand(session: session);
        final container = providersState.containerService;
        // 先刷新一次：状态可能是上次启动时的旧值。
        await container.refresh();
        if (!container.state.usable) {
          return '已配置 compact 模板，但容器未就绪（${container.state.label}），'
              '无法运行：$command';
        }
        final output = await container.runCommand(command);
        if (output == null) {
          return '已配置 compact 模板，但容器命令通道不可用，无法运行：$command';
        }
        return '容器 compact 完成：$output';
      }
      return 'Harness 桥接地址未配置';
    }
    final owner = activeSessionId;
    final token = Object();
    _activeCompactToken = token;
    _activeCompactOwner = owner;
    try {
      final result = await _harnessService.compact(config, owner);
      // 结果只回写到发起时的会话：切页或换配置后不覆盖新会话的状态。
      if (owner == activeSessionId && identical(_activeCompactToken, token)) {
        lastErrorMessage = result.contains('失败') ? result : null;
        if (!_disposed) notifyListeners();
      }
      return result;
    } finally {
      // 只释放自己持有的令牌：旧操作的收尾不会清掉新操作的状态。
      if (identical(_activeCompactToken, token)) {
        _activeCompactToken = null;
        _activeCompactOwner = null;
      }
    }
  }

  /// 取当前这条工具调用事件自己的标识。
  ///
  /// 事件在回调前已入列，因此最后一条 `tool_call` 就是本次调用。只读它
  /// 自己的 `id`，不向历史结果借标识。
  String _currentToolCallId(OxChatMessage reply, String name) {
    final events = reply.harnessEvents;
    for (var i = events.length - 1; i >= 0; i--) {
      final event = events[i];
      if (event['type'] != 'tool_call') continue;
      if (event['name']?.toString() != name) continue;
      return event['id']?.toString() ?? '';
    }
    return '';
  }

  Map<String, dynamic>? _currentToolResult(OxChatMessage reply, String name) {
    final event = reply.harnessEvents.lastOrNull;
    return event?['type'] == 'tool_result' && event?['name'] == name ? event : null;
  }

  /// 结束未完成的轮次，保留已收到的内容。
  ///
  /// 传入 [operation] 时只在该操作仍持有时生效：旧操作的失败不会覆盖
  /// 后来者的状态。
  void _failHarnessTurn(
    String sessionId,
    OxChatMessage reply,
    String message,
    int reqToken, {
    Object? operation,
    (String, String)? attachmentOwner,
    bool interrupted = false,
    bool hostInterrupted = false,
  }) {
    if (operation != null && !identical(_activeOperationToken, operation)) {
      return;
    }
    if (reply.deliveryState != 'streaming') return;
    final replay = _harnessReplay, replayConfig = _replayConfig;
    final terminalReplay = replay?.owner == sessionId &&
        OxHarnessTerminalPreview.isTerminalOwner(sessionId);
    reply.deliveryState = !reply._terminalRetryReady &&
            (interrupted || terminalReplay || hostInterrupted)
        ? 'interrupted'
        : 'failed';
    reply._hostTurnInterrupted = hostInterrupted;
    if (replay != null || hostInterrupted) reply.harnessError = message;
    reply._closePendingToolResults();
    if (reply.text.isEmpty && !terminalReplay && !hostInterrupted) {
      reply.text = message;
    }
    _setSessionError(sessionId, message,
      userMessageId: terminalReplay || hostInterrupted ? null : reply.turnId,
      attachmentOwner: attachmentOwner,
    );
    if (terminalReplay && !hostInterrupted) _forgetReplay(invalidate: true);
    if (operation != null) {
      _releaseOperation(operation);
    } else {
      _clearHarnessTurn(reqToken);
    }
    final saved = _persistSafely();
    _dirtyHarnessTerminal = !saved;
    if (hostInterrupted && saved && replay != null && replayConfig != null) {
      _forgetFinishedWatch((replay.owner, replay.reply));
      unawaited(_invalidateReplay(
        replayConfig,
        replay,
        interruptedNative: reply.nativeSession,
      ));
    }
    notifyListeners();
  }

  /// 这一轮是否仍归当前操作所有：令牌匹配、未取消、会话未变。
  bool _ownsOperation(Object operation, String sessionId) {
    if (!identical(_activeOperationToken, operation)) return false;
    if (_harnessSessionId != sessionId) return false;
    if (_activeHarnessCall?.isCancelled == true) return false;
    return true;
  }

  /// 只释放自己持有的操作令牌，不清理后来者的状态。
  void _releaseOperation(Object operation) {
    if (!identical(_activeOperationToken, operation)) return;
    _activeOperationToken = null;
    if (_activeHarnessCall == null) {
      _harnessSessionId = null;
      _harnessReply = null;
      streamingSessionId = null;
      phase = OxStreamPhase.idle;
    }
  }

  bool _chatCheckpointFailed = false;

  /// 安全持久化：写盘失败不向上抛，返回是否成功。
  ///
  /// 首轮写盘失败时如果直接抛出，本轮的所有权与运行态都来不及收尾。
  /// 这里把失败转成返回值，由调用方决定如何结束本轮。
  bool _persistSafely() {
    try {
      _persistNow();
      _chatCheckpointFailed = false;
      return true;
    } catch (_) {
      _chatCheckpointFailed = true;
      return false;
    }
  }

  /// 本轮在进入网络请求之前失败时的统一收尾。
  ///
  /// 覆盖首次写盘失败、附件准备异常与请求服务抛出：释放自己的令牌、
  /// 把回复标为失败、恢复运行态，并保留可编辑输入与附件。
  void _abortOperation({
    required Object operation,
    required int reqToken,
    required OxChatMessage reply,
    required String message,
    required String sessionId,
    List<OxChatAttachment>? restoreAttachments,
  }) {
    if (!identical(_activeOperationToken, operation)) return;
    if (reply.deliveryState == 'streaming') {
      reply.deliveryState = 'failed';
    }
    if (reply.text.isEmpty) reply.text = message;
    _setSessionError(sessionId, message);
    // 附件与草稿保留：失败后用户可直接重发。
    if (restoreAttachments != null && restoreAttachments.isNotEmpty) {
      final pending = _pendingAttachments[sessionId] ?? const <OxChatAttachment>[];
      _pendingAttachments[sessionId] = [
        for (final file in restoreAttachments)
          if (!pending.any((p) => p.id == file.id || (file.hasLocalFile && p.path == file.path))) file,
        ...pending,
      ];
    }
    if (_activeStreamToken == reqToken) {
      _activeStreamToken = null;
      streamingSessionId = null;
      _streamingTarget = null;
      phase = OxStreamPhase.idle;
    }
    _harnessReply = null;
    _harnessSessionId = null;
    _activeHarnessCall = null;
    _activeOperationToken = null;
    // 存储可能仍不可写：这里不再无条件写盘，避免递归失败。
    notifyListeners();
  }

  void _cancelContainerReplySave() {
    _containerReplySave?.cancel();
    _containerReplySave = null;
  }

  /// 清掉当前 Harness 轮次的运行时引用。
  void _clearHarnessTurn(int reqToken) {
    _cancelContainerReplySave();
    _forgetReplay();
    _harnessActivityRun = null;
    if (_activeStreamToken == reqToken) {
      _activeStreamToken = null;
      streamingSessionId = null;
      phase = OxStreamPhase.idle;
    }
    _activeHarnessCall = null;
    _harnessSessionId = null;
    if (_harnessReply case final reply?) {
      _closeHarnessApproval(reply, OxApprovalStatus.timeout);
    }
    _harnessReply = null;
    _activeOperationToken = null;
  }

  static String _describeHarnessError(Object error) {
    if (error is OxHarnessException) return error.message;
    return error.toString();
  }

  /// 发起真实 SSE 流式请求，晚回或切会话后的增量按原 sessionId 归档。
  Future<bool> sendLiveSse({
    OxChatComposerTurn? composer,
    OxChatPlanImplementation? planImplementation,
    OxChatPlanClarificationSubmission? planClarification,
    OxChatInputSource inputSource = OxChatInputSource.chat,
    OxChatSessionMeta? target,
    String chatFeedback = '',
    OxChatTaskRef? workflow,
    OxPetBinding? pet,
    void Function(OxChatMessage reply, Object operation)? onReplyBound,
    bool Function()? inputIsCurrent,
    String? assistantRequestId,
    OxReplyRules? rules,
    bool? suppliedCaption,
    OxChatMessage? retryUser,
    required Uri endpoint,
    required Map<String, String> headers,
    required String prompt,
    String? model,
    List<Map<String, Object?>>? historyMessages,
    String Function(OxAgentSummary)? systemPrompt,
    OxTurnPromptBuilder? turnPrompt,
    OxProviderProtocol protocol = OxProviderRegistry.openAi,
    OxProviderRequestOptions? requestOptions,
    int? timeoutSec,
    bool supportsImages = true,
    OxProviderConfig? imageRecipient,
    bool consumePending = false,
    List<OxChatAttachment> userAttachments = const <OxChatAttachment>[],
  }) async {
    final originSession = target ?? activeSession;
    if ((inputSource == OxChatInputSource.planClarification) !=
        (planClarification != null)) {
      return false;
    }
    if (originSession.usesDesktopSettings) {
      _setSessionError(originSession.id, originSession.usesUbuntuNativeSession
          ? '请通过原 Ubuntu CLI 发送此会话的消息。'
          : '电脑会话通过原 Harness 发送。');
      _notifySafely();
      return false;
    }
    if (inputSource == OxChatInputSource.desktopPet &&
        pet?._ownsSession(originSession) != true) {
      return false;
    }
    final trimmed = prompt.trim();
    if (trimmed.isEmpty && userAttachments.isEmpty) return false;
    if (retryUser != null &&
        (!retryUser.isUser || !retryUser.isModelHistory ||
            !messagesOf(originSession.id).contains(retryUser))) {
      return false;
    }
    final providers = _appProviders;
    if (rules == null && providers != null) {
      try {
        rules = providers.waifuStore.resolve(
          originSession.agentId,
          providers.replyMode,
        );
      } on Exception catch (error) {
        _setSessionError(originSession.id,'无法读取本轮切句规则，请到 Agent 的「切句规则」检查 waifu.md。$error');
        _notifySafely();
        return false;
      }
    }
    if (_desktopSaving) {
      _setSessionError(originSession.id, '正在保存电脑消息，请稍后发送。');
      _notifySafely();
      return false;
    }
    if (_appProviders?.isArchivingAgent(originSession.agentId) == true) {
      _setSessionError(originSession.id, '此 Agent 正在归档，请稍后再试。');
      _notifySafely();
      return false;
    }
    // 直接调用本入口时同样遵守并发语义：与上层分流前的校验一致。
    if (_activeOperationToken != null) {
      _setSessionError(originSession.id,'上一轮仍在进行，请等待结束或先停止。');
      _notifySafely();
      return false;
    }
    if (_activeCompactToken != null) {
      _setSessionError(originSession.id,'正在压缩上下文，请等待完成。');
      _notifySafely();
      return false;
    }
    final originSessionId = originSession.id;
    final draftAtSend = _drafts[originSessionId];
    if (!_composerCurrent(composer, originSession)) {
      _setSessionError(originSessionId, '引用草稿已更改，请核对后再发送。');
      _notifySafely();
      return false;
    }
    if (inputIsCurrent == null) _sessionErrors.remove(originSessionId);
    final toolContext = (
      agentId: originSession.agentId,
      sessionId: originSessionId,
    );
    final reqToken = ++_streamTokenCounter;
    // 操作令牌在第一处异步等待之前持有：准备、请求、接收、持久化与
    // 结束全过程都由它标识。停止时按令牌取消，准备阶段也立即生效。
    final operation = Object();
    _activeOperationToken = operation;
    _archiveTurnOwner = (operation: operation, session: originSessionId);
    final selected = List<OxChatAttachment>.of(userAttachments);
    final originAgent = originSession.agentId;
    final revision = sessionSelectionRevision;
    final presentChatEffect = inputSource == OxChatInputSource.chat && retryUser == null
        ? _presentChatEffectFor(toolContext, revision)
        : null;
    bool active() => !_disposed && identical(_activeOperationToken, operation);
    final rows = [
      ...?historyMessages,
      if (historyMessages == null || historyMessages.isEmpty ||
          selected.isNotEmpty && historyMessages.last['role'] != 'user')
        {'role': 'user', 'content': trimmed},
    ];
    late final List<Map<String, dynamic>> initialMessages;
    var currentAttachmentText = '';
    var verified = selected;
    if (selected.isNotEmpty || rows.any((row) => row['_attachments'] is List)) {
      if (selected.isNotEmpty) _prepareSend(operation, originSessionId);
      try {
        final prepared = await _ApiAttachments(supportsImages, protocol.id)
            .prepareMessages(
              rows,
              selected,
              retry: retryUser != null,
              active: () => active() && inputIsCurrent?.call() != false,
            );
        initialMessages = prepared.messages;
        currentAttachmentText = prepared.currentAttachmentText;
        verified = prepared.verified;
        if (!active()) return false;
        if (!sessions.contains(originSession) ||
            originSession.agentId != originAgent ||
            selected.isNotEmpty && (sessionSelectionRevision != revision ||
                activeSessionId != originSessionId ||
                (_appProviders != null && _appProviders.activeAgentById(originAgent) == null))) {
          _releaseOperation(operation);
          return false;
        }
        if (!_composerCurrent(composer, originSession) ||
            consumePending && !listEquals(_pendingAttachments[originSessionId], selected) ||
            inputSource == OxChatInputSource.chat && retryUser == null &&
            onReplyBound == null && _drafts[originSessionId] != draftAtSend) {
          throw const FormatException('待发送内容已更改，请重新发送。');
        }
      } on FormatException catch (error) {
        if (active()) {
          final reportFailure = inputIsCurrent?.call() != false;
          _releaseOperation(operation);
          if (reportFailure) _setSessionError(originSessionId, error.message);
          _notifySafely();
        }
        return false;
      } finally {
        _endSendPreparation(operation);
      }
    } else {
      initialMessages = [for (final row in rows) _apiMessage(row, '', const [])];
    }
    if ((planImplementation != null && !planImplementation.isCurrent(this)) ||
        (planClarification != null &&
            (!planClarification._handoff.isCurrent(this) ||
                planClarification._payload != trimmed))) {
      _setSessionError(originSessionId, '会话或计划已更改，请重新确认。');
      _releaseOperation(operation);
      _notifySafely();
      return false;
    }
    if (inputIsCurrent?.call() == false) {
      _releaseOperation(operation);
      _notifySafely();
      return false;
    }
    if (inputIsCurrent != null) _sessionErrors.remove(originSessionId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = _sessionMessages.putIfAbsent(
      originSessionId,
      () => <OxChatMessage>[],
    );
    final userMsg =
        retryUser ??
        OxChatMessage(
          id: workflow?.turn ?? 'u_$now',
          isUser: true,
          text: trimmed,
          rawMarkdown: trimmed,
          sentQuote: composer?.sentQuote,
          inputSource: inputSource,
          model: model?.trim() ?? '',
          attachments: verified,
        );
    if (retryUser == null) {
      userMsg._deliveredChatFeedback = chatFeedback;
      if (userAttachments.isNotEmpty) userMsg._suppliedAttachmentCaption = suppliedCaption ?? trimmed.isNotEmpty;
      _enrollDreamingTurn(originSession.agentId, userMsg);
      _appendUserMessage(list, userMsg);
    }
    final sourceMessageDigest = !userMsg.inputSource.isBackground &&
            !userMsg.fromTranscript &&
            oxHasAuthoredPrompt(
              trimmed,
              hasAttachments: userMsg.attachments.isNotEmpty,
              suppliedCaption: userMsg._suppliedAttachmentCaption,
            )
        ? OxMemoryRecord.digestSourceMessage(trimmed)
        : '';
    final reply = OxChatMessage(
      id: workflow?.message ?? 'a_${now + 1}',
      isUser: false,
      text: '',
      model: model?.trim() ?? '',
      deliveryState: 'streaming',
      turnId: userMsg.id,
      replyRules:
          rules?.mode == 'off' ||
              requestOptions?.requestsStructuredOutput == true
          ? null
          : rules,
    );
    if (verified.isNotEmpty) {
      reply._providerAttachmentProgress = (sentBytes: 0, totalBytes: 0);
    }
    reply._apiActivityOwner = toolContext;
    reply._markAgentTaskStage(null);
    list.add(reply);
    if (!consumePending && onReplyBound == null && inputSource == OxChatInputSource.chat) _drafts.remove(originSessionId);
    final originIdx = sessions.indexWhere((s) => s.id == originSessionId);
    if (originIdx >= 0) {
      sessions[originIdx].updatedAt = DateTime.now().toUtc().toIso8601String();
      _maybeAutoTitleSession(sessions[originIdx], trimmed);
    }
    _activeStreamToken = reqToken;
    _clearContentBlockBuffers();
    streamingSessionId = originSessionId;
    // 记录本轮回复，取消时据此把状态改为中断。
    _streamingTarget = reply;
    phase = OxStreamPhase.streaming;
    onReplyBound?.call(reply, operation);
    if (onReplyBound != null && !active()) {
      _cancelledOperations.remove(operation);
      return false;
    }
    // 聊天记录和本次消费的引用一并落盘。
    String? planError;
    var persistedPlanTurn = false;
    bool commitTurn() {
      if (planImplementation == null) {
        return _commitComposer(consumePending ? null : composer);
      }
      try {
        return planImplementation._target._plan.disableForImplementation(
          () => persistedPlanTurn = _persistSafely(),
        );
      } on FormatException catch (error) {
        planError = error.message;
      } on Exception {
        planError = '无法关闭计划提示，实施指令未发送。';
      }
      return false;
    }

    if (!commitTurn()) {
      if (composer != null || planImplementation != null || planClarification != null) {
        list.remove(reply);
        list.remove(userMsg);
        if (draftAtSend != null) _drafts.putIfAbsent(originSessionId, () => draftAtSend);
      } else if (consumePending) {
        userMsg.deliveryState = 'failed';
      }
      _abortOperation(
        operation: operation,
        reqToken: reqToken,
        reply: reply,
        message: planError ?? '本地存储暂时不可写，本轮未发送。存储恢复后可直接重发。',
        sessionId: originSessionId,
        restoreAttachments: userAttachments,
      );
      if (persistedPlanTurn) _persistSafely();
      return false;
    }
    if (!consumePending) composer?.onAccepted();
    if (retryUser == null && !inputSource.isBackground && planClarification == null) {
      onHumanTurnAccepted?.call((agent: originSession.agentId, session: originSessionId));
    }
    _expirePendingApprovalsForSession(originSessionId);
    _notifySafely();

    final currentInputText =
        (retryUser?._suppliedAttachmentCaption ?? suppliedCaption) == false
        ? ''
        : chatFeedback.isNotEmpty ? trimmed
        : rows.last['content']?.toString() ?? '';
    await _runSseLoopWithLifecycle(
      reply: reply,
      endpoint: endpoint,
      headers: headers,
      model: model,
      protocol: protocol,
      requestOptions: requestOptions,
      timeoutSec: timeoutSec,
      conversation: _SseConversation(
        messages: initialMessages,
        imageRecipient: imageRecipient,
        retrySelectionRevision: revision,
        systemPrompt: systemPrompt,
        turnPrompt: turnPrompt,
        inputSource: userMsg.inputSource,
        assistantRequestId: assistantRequestId,
        pet: pet,
        sourceMessageDigest: sourceMessageDigest,
        presentChatEffect: presentChatEffect,
        planClarification: planClarification == null
            ? null
            : (
                send: planClarification,
                check: () => planClarification._checkCurrent(this, userMsg, reply),
              ),
        currentInput: (
          text: currentInputText,
          withAttachments: (text) =>
              _apiTextWithAttachments(text, currentAttachmentText),
        ),
      ),
      toolContext: toolContext,
      operation: operation,
      reqToken: reqToken,
    );
    if (planClarification != null && !planClarification._written) {
      final removedReply = list.remove(reply);
      final removedUser = list.remove(userMsg);
      if (removedReply || removedUser) {
        _persistSafely();
        _notifySafely();
      }
      return false;
    }
    if (consumePending && list.contains(userMsg) && sessions.contains(originSession)) {
      if (reply.deliveryState == 'failed' || reply.deliveryState == 'interrupted') {
        userMsg.deliveryState = 'failed';
        _persistSafely();
        _notifySafely();
        return false;
      }
      final pending = _pendingAttachments[originSessionId];
      if (pending != null) {
        final remaining = pending.where((file) => !selected.contains(file)).toList();
        if (remaining.isEmpty) {
          _pendingAttachments.remove(originSessionId);
        } else {
          _pendingAttachments[originSessionId] = remaining;
        }
      }
      final currentComposer = _composerCurrent(composer, originSession);
      final consumedDraft = currentComposer && _drafts[originSessionId] == draftAtSend
          ? _drafts.remove(originSessionId)
          : null;
      if (!_commitComposer(currentComposer ? composer : null)) {
        if (pending != null) _pendingAttachments[originSessionId] = pending;
        if (consumedDraft != null) {
          _drafts.putIfAbsent(originSessionId, () => consumedDraft);
        }
        _setSessionError(originSessionId, '回复已收到，草稿状态保存失败。');
        _notifySafely();
        return false;
      }
      if (currentComposer) composer?.onAccepted();
      _notifySafely();
    }
    return true;
  }

  /// 统一驱动 SSE 模型请求、多轮工具执行与异常/取消收尾。
  Future<void> _runSseLoopWithLifecycle({
    required OxChatMessage reply,
    required Uri endpoint,
    required Map<String, String> headers,
    required String? model,
    required OxProviderProtocol protocol,
    required OxProviderRequestOptions? requestOptions,
    required int? timeoutSec,
    required _SseConversation conversation,
    required OxToolContext toolContext,
    required Object operation,
    required int reqToken,
    int initialRoundDepth = 0,
    bool skipInitialRequest = false,
    List<_RoundToolCall>? resumedRoundCalls,
    List<OxToolExecutionResult>? resumedRoundResults,
    int resumedStartIndex = 0,
    bool resumedFirstConfirmed = false,
    String resumedAssistantText = '',
    List<Map<String, dynamic>>? resumedContentBlocks,
  }) async {
    final sessionId = toolContext.sessionId;
    try {
      await _runSseLoop(
        reply: reply,
        endpoint: endpoint,
        headers: headers,
        model: model,
        protocol: protocol,
        requestOptions: requestOptions,
        timeoutSec: timeoutSec,
        conversation: conversation,
        toolContext: toolContext,
        operation: operation,
        reqToken: reqToken,
        initialRoundDepth: initialRoundDepth,
        skipInitialRequest: skipInitialRequest,
        resumedRoundCalls: resumedRoundCalls,
        resumedRoundResults: resumedRoundResults,
        resumedStartIndex: resumedStartIndex,
        resumedFirstConfirmed: resumedFirstConfirmed,
        resumedAssistantText: resumedAssistantText,
        resumedContentBlocks: resumedContentBlocks,
      );
    } catch (error) {
      if (_ownsSseOperation(
        operation: operation,
        reqToken: reqToken,
        sessionId: sessionId,
        reply: reply,
      )) {
        _finishSseError(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
          error: '请求失败：$error',
        );
      }
    } finally {
      // 兜底释放只在「本轮仍持有所有权且未转入审批挂起/终态」时生效。
      if (_ownsSseOperation(
        operation: operation,
        reqToken: reqToken,
        sessionId: sessionId,
        reply: reply,
      )) {
        _finishSseSuccess(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
        );
      }
      _cancelledOperations.remove(operation);
    }
  }

  /// 执行 SSE 多轮工具循环，直到返回最终正文、需要审批、达到预算或发生停止/错误。
  Future<void> _runSseLoop({
    required OxChatMessage reply,
    required Uri endpoint,
    required Map<String, String> headers,
    required String? model,
    required OxProviderProtocol protocol,
    required OxProviderRequestOptions? requestOptions,
    required int? timeoutSec,
    required _SseConversation conversation,
    required OxToolContext toolContext,
    required Object operation,
    required int reqToken,
    int initialRoundDepth = 0,
    bool skipInitialRequest = false,
    List<_RoundToolCall>? resumedRoundCalls,
    List<OxToolExecutionResult>? resumedRoundResults,
    int resumedStartIndex = 0,
    bool resumedFirstConfirmed = false,
    String resumedAssistantText = '',
    List<Map<String, dynamic>>? resumedContentBlocks,
  }) async {
    final sessionId = toolContext.sessionId;
    var depth = initialRoundDepth;
    final messages = conversation.messages;
    var skipRequest = skipInitialRequest;
    var firstConfirmed = resumedFirstConfirmed;

    void checkResponsesSearchProvider() {
      final providers = _appProviders;
      final recipient = conversation.imageRecipient;
      final owner = providers?.activeAgentById(toolContext.agentId);
      final current = owner == null || providers == null
          ? null
          : _apiProviderForOwner(providers, owner, sessionId);
      if (recipient == null || owner == null || !owner.allowsAppToolCalls ||
          !recipient.hasSameChatDestination(current) ||
          current?.capabilitiesForModel(model).supportsTools != true ||
          !OxResponsesToolSearchPlan.enabledFor(
            model ?? '', current?.toRequestOptions(agent: owner, model: model),
          )) {
        throw OxResponsesToolSearchTurn.authorizationChanged;
      }
    }

    void checkRetainedResponsesContext() {
      for (final check in conversation.responsesMemoryChecks) {
        check();
      }
      if (_revokedSkillReads(_appProviders, toolContext, conversation).isNotEmpty) {
        throw const FormatException(_SkillToolRead.unavailable);
      }
      if (_revokedWorkspaceReads(_appProviders, toolContext, conversation).isNotEmpty) {
        throw const FormatException(OxWorkspaceDocumentTools.unavailable);
      }
      conversation.checkInputAuthorization?.call();
      checkResponsesSearchProvider();
    }

    while (true) {
      if (!_ownsSseOperation(
        operation: operation,
        reqToken: reqToken,
        sessionId: sessionId,
        reply: reply,
      )) {
        return;
      }

      late final List<_RoundToolCall> roundCalls;
      late final List<OxToolExecutionResult> roundResults;
      late final int startIndex;
      late final String roundAssistantText;
      late final List<Map<String, dynamic>> roundContentBlocks;

      if (skipRequest) {
        if (conversation.responsesToolSearch != null) {
          checkRetainedResponsesContext();
        }
        skipRequest = false;
        roundCalls = resumedRoundCalls ?? const <_RoundToolCall>[];
        roundResults = List<OxToolExecutionResult>.of(
          resumedRoundResults ?? const <OxToolExecutionResult>[],
        );
        startIndex = resumedStartIndex;
        roundAssistantText = resumedAssistantText;
        roundContentBlocks = List<Map<String, dynamic>>.of(
          resumedContentBlocks ?? const <Map<String, dynamic>>[],
        );
      } else {
        if (reply._markAgentTaskStage(null)) _notifySafely();
        _clearContentBlockBuffers();
        final roundStartTraceIndex = reply.toolChain.length;
        final beforeText = reply.text;
        reply.text = '';
        var streamDone = false;
        OxStreamCompletion? protocolEnd;
        var streamFailed = false;

        final providers = _appProviders;
        final workflow = conversation.inputSource == OxChatInputSource.workflow;
        final group = conversation.inputSource == OxChatInputSource.group;
        while (!group && !conversation.inputSource.isBackground && providers != null &&
            (providers.operitChatTools?.hasLegacyPackages ?? false)) {
          final agent = providers.activeAgentById(toolContext.agentId);
          final preparation = agent == null || !agent.allowsAppToolCalls
              ? null
              : providers.operitChatTools?.prepareDeclarations(
                  agent.disabledTools,
                );
          if (preparation == null) break;
          await preparation;
          if (!_ownsSseOperation(
            operation: operation,
            reqToken: reqToken,
            sessionId: sessionId,
            reply: reply,
          )) {
            return;
          }
        }
        final mcpPreparation = group || conversation.inputSource.isBackground
            ? null
            : providers?.prepareMcpTools(toolContext.agentId);
        if (mcpPreparation != null) {
          await mcpPreparation;
          if (!_ownsSseOperation(operation: operation, reqToken: reqToken, sessionId: sessionId, reply: reply)) return;
        }
        if (depth == 0 && !group && !conversation.inputSource.isBackground && providers != null) {
          await providers.deviceUsage.prepare();
          if (!_ownsSseOperation(operation: operation, reqToken: reqToken, sessionId: sessionId, reply: reply)) return;
          final scope = providers.diaryShareScope(
            toolContext.agentId, sessionId, modelOverride: model ?? '',
          );
          final owner = providers.activeAgentById(toolContext.agentId);
          if (scope != null &&
              owner != null &&
              conversation.imageRecipient?.hasSameChatDestination(
                providers.resolveProviderForAgent(owner),
              ) == true) {
            try {
              if (await providers.agentDiaryStore.hasSharedEntries(scope)) {
                conversation.diaryShareScope = scope;
              }
            } on OxAgentDiaryException {
              // 会话可继续发送，日记存储恢复后重新读取分享范围。
            }
            if (!_ownsSseOperation(operation: operation, reqToken: reqToken, sessionId: sessionId, reply: reply)) return;
          }
        }
        final checkInputAuthorization = conversation.checkInputAuthorization;
        checkInputAuthorization?.call();
        final clarification = depth == 0 ? conversation.planClarification : null;
        clarification?.check();
        final renderPrompt = conversation.systemPrompt;
        final agent = providers?.activeAgentById(toolContext.agentId);
        if ((renderPrompt != null || conversation.turnPrompt != null) &&
            (agent == null ||
                !sessions.any((s) => s.id == sessionId && s.agentId == agent.id))) {
          _finishSseError(
            operation: operation,
            reqToken: reqToken,
            sessionId: sessionId,
            reply: reply,
            error: '此会话的 Agent 已变更或不可用，请重新选择 Agent。',
          );
          return;
        }
        final inputSource = conversation.inputSource;
        final promptSource = depth == 0
            ? switch (inputSource) {
                OxChatInputSource.planImplementation ||
                OxChatInputSource.planClarification ||
                OxChatInputSource.group => 'chat',
                _ => inputSource.name,
              }
            : 'tool';
        final pipeline = group || inputSource.isBackground || agent == null
            ? null : providers?.operitPromptPipeline;
        final authorization = agent == null
            ? null : pipeline?.captureAuthorization(agent.id, sessionId);
        final excludedTools = <String>{
          ...?authorization?.plan?.excludedTools,
          if (inputSource.isBackground) ...{OxAgentIdentityTool.read, OxAgentIdentityTool.update},
          if (conversation.diaryShareScope == null) OxAgentDiaryTool.readName,
          if (group || inputSource.isBackground) OxAgentDiaryTool.visibilityName,
          if (conversation.presentChatEffect == null &&
              providers?.toolRegistry.byName(OxChatEffectTool.name)?.source ==
                  OxToolSource.builtin)
            OxChatEffectTool.name,
        };
        bool Function(OxAgentSummary)? recallAuthorized;
        OxProfileDelivery? prepareTurnPrompt(List<Map<String, dynamic>> history) {
          recallAuthorized = null;
          if (agent == null) return null;
          return conversation.turnPrompt?.call(
            agent,
            promptSource,
            history,
            excludedTools: excludedTools,
            onRecallAuthorization: (check) => recallAuthorized = check,
          );
        }
        final revokedSkills = _revokedSkillReads(
          providers,
          toolContext,
          conversation,
        ).toList(growable: false);
        if (revokedSkills.isNotEmpty && conversation.responsesToolSearch != null) {
          throw OxResponsesToolSearchTurn.authorizationChanged;
        }
        for (final read in revokedSkills) {
          if (read.message case final message?) {
            message['is_error'] = true;
            message['content'] = _SkillToolRead.unavailable;
            message[OxOperitPromptHistory.privateToolResultSummaryKey] =
                _SkillToolRead.unavailable;
          }
        }
        final revokedWorkspace = _revokedWorkspaceReads(
          providers,
          toolContext,
          conversation,
        ).toList(growable: false);
        if (revokedWorkspace.isNotEmpty && conversation.responsesToolSearch != null) {
          throw const FormatException(OxWorkspaceDocumentTools.unavailable);
        }
        for (final read in revokedWorkspace) {
          if (read.message case final message?) {
            message['is_error'] = true;
            message['content'] = OxWorkspaceDocumentTools.unavailable;
            message[OxOperitPromptHistory.privateToolResultSummaryKey] =
                OxWorkspaceDocumentTools.unavailable;
          }
        }
        var prepared = prepareTurnPrompt(messages);
        final prompt = agent == null || prepared != null
            ? null
            : renderPrompt?.call(agent);
        final supportsToolCalls = prepared?.supportsToolCalls ?? true;
        final registeredTools = <String, OxToolSpec>{
          if (supportsToolCalls && agent != null && agent.allowsAppToolCalls)
            for (final tool in providers!.toolsForAgent(agent, sessionId: toolContext.sessionId,
                webProviderId: conversation.imageRecipient?.id))
              if ((!workflow || tool.availableToWorkflow) &&
                  (conversation.pet == null || tool.availableToDesktopPet) &&
                  (!group || tool.availableToGroupChat) &&
                  (!inputSource.isBackground ||
                      tool.name != OxAgentIdentityTool.read && tool.name != OxAgentIdentityTool.update) &&
                  (tool.name != OxAgentDiaryTool.readName ||
                      tool.source != OxToolSource.builtin ||
                      conversation.diaryShareScope != null) &&
                  (tool.name != OxChatEffectTool.name ||
                      tool.source != OxToolSource.builtin ||
                      conversation.presentChatEffect != null) &&
                  (conversation.supportsUserQuestions ||
                      (!providers.toolExecutor.requiresUserAnswers(tool) &&
                          (tool.source != OxToolSource.builtin ||
                              !_interactiveChatTools.contains(tool.name)))))
                tool.name: tool,
        };
        var unsupportedToolCall = false;
        List<Map<String, dynamic>> placePrompt(List<Map<String, dynamic>> history) =>
            prepared?.messages ?? [
          if (prompt != null && prompt.isNotEmpty) {'role': 'system', 'content': prompt},
          ...history,
        ];
        final originalMessages = placePrompt(messages);
        var placedMessages = originalMessages;
        final memoryRecipient = agent == null
            ? null
            : conversation.imageRecipient ??
                (providers == null ? null : _apiProviderForOwner(providers, agent, sessionId));
        final declarations = _toolDeclarations(registeredTools.values);
        bool ownsTurn() =>
            _ownsSseOperation(operation: operation, reqToken: reqToken, sessionId: sessionId, reply: reply) &&
            sessions.any((s) => s.id == sessionId && s.agentId == toolContext.agentId) &&
            providers?.activeAgentById(toolContext.agentId) != null;
        final preprocessing = agent == null ? null : pipeline?.prepare(
          agentId: agent.id, sessionId: sessionId, model: model ?? '',
          messages: originalMessages, tools: declarations, ownsTurn: ownsTurn,
          authorization: authorization,
          chatHistory: messages,
          currentInput: conversation.currentInput,
          separateCurrentInput: depth == 0,
          prepareHistory: (history) {
            prepared = prepareTurnPrompt(history);
            return placedMessages = placePrompt(history);
          },
          recordReceipt: depth == 0,
          onTextReplaced: (origins, updated, before) {
            prepared?.corePlacement?.textReplaced(origins, updated, before);
            prepared?.recallPlacement?.textReplaced(origins, updated, before);
          },
        );
        final adjusted = preprocessing == null ? null : await preprocessing;
        clarification?.send._checkPrompt(adjusted?.receipt);
        final outgoingTools = adjusted?.tools?.declarations ?? declarations;
        final offeredTools = adjusted?.tools == null
            ? registeredTools
            : {
                for (final name
                    in outgoingTools.map(OxOperitToolPrompt.nameOf).whereType<String>())
                  name: registeredTools[name]!,
              };
        final toolSearch = protocol is OxAnthropicProtocol
            ? OxAnthropicToolSearch.plan(model ?? '', outgoingTools, requestOptions)
            : null;
        const toolSearchChanged = FormatException('工具搜索授权已更改，请重新发送。');
        if (conversation.hasToolSearchHistory &&
            (toolSearch == null ||
                conversation.toolSearchReferences.entries.any(
                  (entry) =>
                      offeredTools[entry.key]?.registration != entry.value,
                ))) {
          throw toolSearchChanged;
        }
        void checkOfferedTools() {
          final currentAgent = providers!.activeAgentById(toolContext.agentId)!;
          final currentTools = currentAgent.allowsAppToolCalls
              ? providers.toolsForAgent(currentAgent, sessionId: toolContext.sessionId,
                  webProviderId: conversation.imageRecipient?.id)
              : const <OxToolSpec>[];
          final active = {for (final tool in currentTools) tool.name: tool};
          if (offeredTools.entries.any(
            (entry) => active[entry.key]?.registration != entry.value.registration,
          )) {
            throw const FormatException('工具授权已更改，请重新发送');
          }
        }
        void checkToolSearchAuthorization(OxAnthropicToolSearchPlan plan) {
          if (!ownsTurn()) throw toolSearchChanged;
          final recipient = conversation.imageRecipient;
          if (recipient != null) {
            final currentAgent = providers!.activeAgentById(toolContext.agentId)!;
            final current = _apiProviderForOwner(providers, currentAgent, sessionId);
            final live = current == null
                ? null
                : OxAnthropicToolSearch.plan(
                    model ?? '',
                    outgoingTools,
                    current.toRequestOptions(agent: currentAgent, model: model),
                  );
            if (!recipient.hasSameChatDestination(current) ||
                current?.capabilitiesForModel(model).supportsTools != true ||
                live == null ||
                !setEquals(plan.deferred, live.deferred)) {
              throw toolSearchChanged;
            }
          }
          checkOfferedTools();
        }
        final requestPrompt = prepared;
        final requestRecallAuthorized = recallAuthorized;
        final corePlacement = requestPrompt?.corePlacement;
        final recallPlacement = requestPrompt?.recallPlacement;
        final memoryRecords = [
          ...?corePlacement?.selection.records,
          ...?recallPlacement?.records,
        ];
        void checkPromptMemories() {
          if (memoryRecords.isEmpty || providers == null) return;
          _verifyTurnMemories(
            providers: providers,
            owner: toolContext.agentId,
            sessionId: sessionId,
            recipient: memoryRecipient,
            selected: memoryRecords,
            hasRecall: recallPlacement != null,
            recallAuthorized: requestRecallAuthorized,
          );
        }
        if (adjusted != null) {
          if (!ownsTurn()) return;
          adjusted.checkCurrent();
          // 插件运行期间用户可能撤回工具授权，发送前再取一次当前可用工具。
          checkOfferedTools();
        }
        if (requestPrompt != null &&
            requestPrompt.characterBookSources.isNotEmpty &&
            adjusted != null) {
          final current = providers?.activeAgentById(toolContext.agentId);
          if (current?.characterBookEnabled != true ||
              current?.characterCardJson != agent?.characterCardJson) {
            throw const FormatException('角色书设置已更改，请重新发送。');
          }
        }
        final outgoing = adjusted?.messages ?? originalMessages;
        if (conversation.userQuestionResults.isNotEmpty && messages.any(
          (message) => message.containsKey(OxOperitPromptHistory.privateToolResultSummaryKey) &&
              !outgoing.any((candidate) => identical(message, candidate)),
        )) {
          throw const FormatException('对话预处理移除了本轮答复。');
        }
        final frames = conversation.toolFrames.values.where((frame) =>
          outgoing.any((m) => m['role'] == 'tool' && m['tool_call_id'] == frame.callId),
        ).toList(growable: false);
        final firstInteractive =
            depth == 0 && !conversation.inputSource.isBackground;
        final coreReceipt = firstInteractive && requestPrompt != null
            ? corePlacement?.receipt(toolContext.agentId, placedMessages, outgoing) ??
                OxCoreMemoryReceipt(toolContext.agentId, const [])
            : null;
        final recallReceipt = firstInteractive
            ? recallPlacement?.receipt(
                toolContext.agentId,
                placedMessages,
                outgoing,
              )
            : null;
        final requestBody = protocol.buildRequestBody(
          model: model ?? '',
          messages: frames.isEmpty ? outgoing : [
            ...outgoing,
            for (final frame in frames) {
              'role': 'user',
              'content': frame.tool == OxAgentIdentityTool.read
                  ? '这是你当前的头像，来自工具调用 ${frame.callId}。'
                  : '手机副屏画面，来自工具调用 ${frame.callId}。',
              'images': [{'mime': frame.image.mime, 'data': base64Encode(frame.image.bytes)}],
            },
          ],
          tools: outgoingTools,
          stream: true,
          options: requestOptions,
        );
        // 副屏只发送当前获准的画面，后续请求使用应用当前组装的历史。
        if (frames.isNotEmpty) {
          conversation.responsesToolSearch = null;
          conversation.responsesMemoryChecks.clear();
        }
        final responsesPlan = protocol.id == 'openai-responses' &&
                frames.isEmpty &&
                (depth == 0 || conversation.responsesToolSearch != null) &&
                conversation.imageRecipient?.capabilitiesForModel(model).supportsTools == true &&
                OxResponsesToolSearchPlan.enabledFor(model ?? '', requestOptions)
            ? OxResponsesToolSearchPlan.fromRequest(requestBody, offeredTools)
            : null;
        if (responsesPlan != null && conversation.responsesToolSearch == null) {
          conversation.responsesToolSearch = OxResponsesToolSearchTurn(responsesPlan);
        }
        final responsesTurn = conversation.responsesToolSearch;
        if (responsesTurn != null && responsesPlan == null) {
          throw OxResponsesToolSearchTurn.authorizationChanged;
        }
        final responsesRound = responsesTurn?.prepare(requestBody, responsesPlan!);
        final sentPromptSnapshot = depth == 0
            ? OxSentPromptSnapshot.fromRequestBody(
                protocol: protocol.id,
                model: model ?? '',
                requestBody: requestBody,
              )
            : null;
        void checkResponsesSearchAuthorization() {
          if (!ownsTurn()) throw OxResponsesToolSearchTurn.authorizationChanged;
          checkRetainedResponsesContext();
          adjusted?.checkCurrent();
          checkOfferedTools();
        }
        final priorInput = reply.inputTokens;
        final priorOutput = reply.outputTokens;
        var roundUsage = const OxProviderUsage();
        var roundOpen = true;
        bool accepts(String owner) =>
            roundOpen &&
            owner == sessionId &&
            _ownsSseOperation(
              operation: operation,
              reqToken: reqToken,
              sessionId: sessionId,
              reply: reply,
            );
        if (requestPrompt != null && requestPrompt.characterBookSources.isNotEmpty) {
          reply.characterBookSources = {
            ...reply.characterBookSources,
            ...requestPrompt.characterBookSources,
          }.toList();
        }
        reply._beginRequest();
        final thinkSplitters = <int, _InlineThinkTagSplitter>{};
        await _streamService.streamWithProtocol(
          protocol: protocol,
          timeoutSec: timeoutSec,
          maxRetries: depth == 0 &&
                  activeSessionId == sessionId &&
                  conversation.retrySelectionRevision == sessionSelectionRevision
              ? conversation.imageRecipient?.maxRetries ?? 0
              : 0,
          endpoint: endpoint,
          headers: headers,
          body: requestBody,
          sessionId: sessionId,
          onRequestBodyProgress:
              depth != 0 || reply._providerAttachmentProgress == null
              ? null
              : (sentBytes, totalBytes) {
                  if (!accepts(sessionId)) return;
                  final previous = reply._providerAttachmentProgress;
                  if (previous != null &&
                      previous.totalBytes == totalBytes &&
                      sentBytes < totalBytes &&
                      sentBytes - previous.sentBytes < totalBytes ~/ 100) {
                    return;
                  }
                  reply._providerAttachmentProgress = (
                    sentBytes: sentBytes,
                    totalBytes: totalBytes,
                  );
                  _notifySafely();
                },
          beforeRequestWrite: frames.isEmpty && adjusted == null &&
                  toolSearch == null &&
                  responsesRound == null &&
                  checkInputAuthorization == null &&
                  clarification == null &&
                  conversation.memoryToolResults.isEmpty &&
                  conversation.skillReads.isEmpty &&
                  conversation.workspaceReads.isEmpty &&
                  conversation.userQuestionResults.isEmpty &&
                  conversation.mcpConnectionResults.isEmpty &&
                  conversation.mcpListedConnections.isEmpty &&
                  conversation.credentialGrants.isEmpty &&
                  conversation.deviceUsageReads.isEmpty &&
                  conversation.agentActivityResults.isEmpty &&
                  conversation.sharedDiaryReads.isEmpty &&
                  conversation.readingPages.isEmpty &&
                  (memoryRecords.isEmpty || providers == null)
              ? null
              : () async {
                  for (final frame in frames) {
                    final allowed = await frame.image.stillAuthorized().timeout(
                      const Duration(seconds: 3), onTimeout: () => false,
                    );
                    final current = providers?.activeAgentById(toolContext.agentId);
                    if (!allowed || !ownsTurn() || providers == null || current == null ||
                        conversation.imageRecipient?.hasSameChatDestination(
                          _apiProviderForOwner(providers, current, sessionId),
                        ) != true ||
                        !providers.toolsForAgent(current, sessionId: toolContext.sessionId).any((tool) =>
                          tool.source == OxToolSource.builtin && tool.name == frame.tool,
                        )) {
                      throw FormatException(frame.tool == OxAgentIdentityTool.read
                          ? '本人头像或授权已变化，图片未发送。'
                          : '手机副屏授权已变化，画面未发送。');
                    }
                  }
                  if (conversation.deviceUsageReads.isNotEmpty) {
                    const changed = FormatException('设备使用分享已更改，本轮时长未发送。');
                    if (providers == null || !ownsTurn()) throw changed;
                    try {
                      await providers.deviceUsage.checkSystemPermission();
                    } on OxDeviceUsageException {
                      throw changed;
                    }
                    final current = providers.activeAgentById(toolContext.agentId);
                    if (!ownsTurn() ||
                        current == null ||
                        !current.allowsAppToolCalls ||
                        providers.agentUsesHarness(current) ||
                        conversation.imageRecipient?.hasSameChatDestination(
                          _apiProviderForOwner(providers, current, sessionId),
                        ) != true ||
                        !providers.toolsForAgent(current, sessionId: toolContext.sessionId).any((tool) =>
                          tool.source == OxToolSource.builtin && tool.name == oxDeviceUsageToolName,
                        ) ||
                        conversation.deviceUsageReads.any((read) =>
                          read.agentId != current.id || !providers.deviceUsage.canShare(read),
                        )) {
                      throw changed;
                    }
                  }
                  adjusted?.checkCurrent();
                  if (adjusted?.tools != null) checkOfferedTools();
                  if (checkInputAuthorization != null) {
                    if (!ownsTurn()) {
                      throw const FormatException('本轮对话已结束');
                    }
                    checkInputAuthorization();
                  }
                  checkPromptMemories();
                  if (conversation.memoryToolResults.isNotEmpty) {
                    if (providers == null || !ownsTurn()) {
                      throw const FormatException(
                        '记忆工具所属的会话或 Agent 已更改，请重新发送。',
                      );
                    }
                    _verifyMemoryToolResults(
                      providers: providers,
                      owner: toolContext.agentId,
                      sessionId: sessionId,
                      recipient: conversation.imageRecipient,
                      results: conversation.memoryToolResults,
                    );
                  }
                  if (conversation.userQuestionResults.isNotEmpty) {
                    if (providers == null || !ownsTurn()) {
                      throw const FormatException('本轮对话已结束。');
                    }
                    _checkUserQuestionResults(
                      providers: providers,
                      owner: toolContext,
                      conversation: conversation,
                      model: model,
                    );
                  }
                  if (conversation.mcpConnectionResults.isNotEmpty ||
                      conversation.mcpListedConnections.isNotEmpty) {
                    if (providers == null || !ownsTurn()) {
                      throw const FormatException('MCP 提议所属的会话已结束。');
                    }
                    _checkMcpConnectionResults(
                      providers: providers,
                      owner: toolContext,
                      conversation: conversation,
                      model: model,
                    );
                  }
                  if (conversation.agentActivityResults.isNotEmpty) {
                    const changed = FormatException('个人空间的访问权限已更改，请重新发送。');
                    if (providers == null || !ownsTurn()) throw changed;
                    final current = providers.activeAgentById(toolContext.agentId);
                    if (current == null ||
                        !current.allowsAppToolCalls ||
                        providers.agentUsesHarness(current) ||
                        conversation.imageRecipient?.hasSameChatDestination(
                          _apiProviderForOwner(providers, current, sessionId),
                        ) != true) {
                      throw changed;
                    }
                    final active = providers.toolsForAgent(current, sessionId: toolContext.sessionId)
                        .map((tool) => tool.registration).toSet();
                    for (final result in conversation.agentActivityResults) {
                      if (!active.contains(result.registration) ||
                          (!result.confirmed && providers.toolNeedsConfirmation(toolContext.agentId,
                            result.registration.name, sessionId: toolContext.sessionId,
                          ))) {
                        throw changed;
                      }
                      if (result.artifacts.any((link) => !OxAgentActivityTool.canShare(
                            providers.workspaceStore, current.id, link,
                          ))) {
                        throw const FormatException('个人空间中的作品已更改，请重新发送。');
                      }
                    }
                  }
                  if (conversation.sharedDiaryReads.isNotEmpty) {
                    const changed = FormatException('日记分享已更改，请重新发送。');
                    if (providers == null || !ownsTurn()) throw changed;
                    final live = providers.diaryShareScope(
                      toolContext.agentId, sessionId, modelOverride: model ?? '',
                    );
                    if (live == null || live != conversation.diaryShareScope) throw changed;
                    final needsConfirmation = providers.toolNeedsConfirmation(toolContext.agentId,
                      OxAgentDiaryTool.readName, sessionId: toolContext.sessionId,
                    );
                    for (final read in conversation.sharedDiaryReads) {
                      if ((needsConfirmation && !read.confirmed) ||
                          read.entries.any((entry) => !providers.agentDiaryStore.stillShared(entry))) {
                        throw changed;
                      }
                    }
                  }
                  if (conversation.readingPages.isNotEmpty) {
                    const changed = FormatException('阅读授权已更改，请重新发送。');
                    if (providers == null || !ownsTurn()) throw changed;
                    final current = providers.activeAgentById(toolContext.agentId);
                    if (current == null ||
                        !current.allowsAppToolCalls ||
                        providers.agentUsesHarness(current) ||
                        conversation.imageRecipient?.hasSameChatDestination(
                          _apiProviderForOwner(providers, current, sessionId),
                        ) != true ||
                        !providers.toolsForAgent(current, sessionId: toolContext.sessionId).any((tool) =>
                          tool.source == OxToolSource.builtin && tool.name == OxAgentReadingTool.name)) {
                      throw changed;
                    }
                    final ask = providers.toolNeedsConfirmation(toolContext.agentId, OxAgentReadingTool.name, sessionId: toolContext.sessionId);
                    for (final read in conversation.readingPages) {
                      if (ask && !read.confirmed) throw changed;
                      if (!providers.agentReading.stillReadable(read.page)) {
                        throw const FormatException('阅读资料已更新或移出，请查看阅读资料。');
                      }
                    }
                  }
                  clarification?.check();
                  if (conversation.credentialGrants.isNotEmpty) {
                    if (providers == null || !ownsTurn()) {
                      throw const FormatException('授权请求所属的会话已结束。');
                    }
                    _checkCredentialGrants(providers, conversation.credentialGrants);
                  }
                  if (conversation.readingPages.lastOrNull?.page.item
                      case final reading?) {
                    providers?.agentPresence.beginReading(operation, reading, task: (
                      agent: reading.agentId,
                      session: sessionId,
                      message: reply.id,
                      turn: reply.turnId,
                    ));
                  }
                  if (conversation.skillReads.isNotEmpty &&
                      (!ownsTurn() ||
                          _revokedSkillReads(
                            providers,
                            toolContext,
                            conversation,
                          ).isNotEmpty)) {
                    throw const FormatException(_SkillToolRead.unavailable);
                  }
                  if (conversation.workspaceReads.isNotEmpty &&
                      (!ownsTurn() ||
                          _revokedWorkspaceReads(
                            providers, toolContext, conversation,
                          ).isNotEmpty)) {
                    throw const FormatException(OxWorkspaceDocumentTools.unavailable);
                  }
                  if (toolSearch != null) checkToolSearchAuthorization(toolSearch);
                  if (responsesRound != null) checkResponsesSearchAuthorization();
                },
          onRequestSent: depth != 0
              ? null
              : (parameters) {
                  if (!accepts(sessionId)) return;
                  reply._firstRequest = parameters;
                  reply._sentPromptSnapshot = sentPromptSnapshot;
                  reply._firstCoreMemory = coreReceipt;
                  reply._firstRecallMemory = recallReceipt;
                  reply._firstOperitPrompt = adjusted?.receipt;
                  if (adjusted?.processedInput case final input?) {
                    // 同轮工具续接沿用已发送的正文。
                    messages[messages.length - 1] = input.message;
                    conversation.checkInputAuthorization = input.checkAuthorization;
                  }
                  final profile = requestPrompt?.profileReceipt;
                  reply._firstPromptProfile =
                      listEquals(placedMessages, outgoing)
                      ? profile
                      : profile?.withoutVerifiedPlacements();
                  if (clarification != null) {
                    clarification.send._markWritten();
                    onHumanTurnAccepted?.call((agent: toolContext.agentId, session: sessionId));
                  }
                  _persistSafely();
                  _notifySafely();
                },
          onProtocolEnd: (result) {
            if (accepts(sessionId)) protocolEnd = result;
          },
          onResponseBoundary: responsesRound == null
              ? null
              : (owner, boundary) {
                  if (accepts(owner)) responsesRound.observe(boundary);
                },
          onUsage: (owner, update) {
            if (!accepts(owner)) return;
            roundUsage = roundUsage.updated(update);
            if (roundUsage.inputTokens case final amount?) {
              reply.inputTokens = priorInput + amount;
              reply._reportedInput = true;
            }
            if (roundUsage.outputTokens case final amount?) {
              reply.outputTokens = priorOutput + amount;
              reply._reportedOutput = true;
            }
          },
          onDelta: (targetSid, delta) {
            if (!accepts(targetSid) || delta.isEmpty) return;
            final thinkSplitter = thinkSplitters.putIfAbsent(
              depth,
              () => _InlineThinkTagSplitter(),
            );
            final parts = thinkSplitter.add(delta);
            if (parts.thinking.isNotEmpty) {
              final firstThink =
                  reply.thinkingText.isEmpty || reply._receivingThought != true;
              reply._providerAttachmentProgress = null;
              reply._receivingThought = true;
              final thinkChanged = reply._markAgentTaskStage(
                OxAgentTaskStage.thinking,
              );
              reply.thinkingText += parts.thinking;
              if (parts.text.isEmpty) {
                if (thinkChanged || firstThink) {
                  _notifySafely();
                } else {
                  _queueStreamPaint();
                }
                return;
              }
            }
            if (parts.text.isEmpty) return;
            final first = reply.text.isEmpty || reply._receivingThought == true;
            reply._providerAttachmentProgress = null;
            reply._receivingThought = false;
            final changed = reply._markAgentTaskStage(OxAgentTaskStage.responding);
            reply._appendReplyText(parts.text);
            reply.rawMarkdown = reply.text;
            reply.branches = <String>[reply.text];
            if (changed || first) {
              _notifySafely();
            } else {
              _queueStreamPaint();
            }
          },
          onThinking: (targetSid, delta) {
            if (!accepts(targetSid)) {
              return;
            }
            if (delta.isEmpty) return;
            final first = reply.thinkingText.isEmpty || reply._receivingThought != true;
            reply._providerAttachmentProgress = null;
            reply._receivingThought = true;
            final changed = reply._markAgentTaskStage(OxAgentTaskStage.thinking);
            reply.thinkingText += delta;
            if (changed || first) {
              _notifySafely();
            } else {
              _queueStreamPaint();
            }
          },
          onToolCall: (targetSid, delta) {
            if (!accepts(targetSid) || responsesRound != null) {
              return;
            }
            // Anthropic 用 input_json_delta 同时传输端侧和服务端工具的参数。
            if (delta.hasExplicitIndex &&
                _indexedContentBlocks[delta.index]?.serverBlock != null) {
              return;
            }
            reply._providerAttachmentProgress = null;
            reply._receivingThought = false;
            if (!supportsToolCalls) {
              unsupportedToolCall = true;
              return;
            }
            reply._markAgentTaskStage(null);
            _applyToolCallDelta(reply, delta, roundDepth: depth, offeredTools: offeredTools);
            _notifySafely();
          },
          onContentBlock: (targetSid, delta) {
            if (!accepts(targetSid)) {
              return;
            }
            _applyContentBlockDelta(delta);
          },
          onDone: (targetSid) {
            if (!accepts(targetSid)) return;
            final flushed = thinkSplitters[depth]?.flush();
            if (flushed != null) {
              if (flushed.thinking.isNotEmpty) {
                reply.thinkingText += flushed.thinking;
              }
              if (flushed.text.isNotEmpty) {
                reply._appendReplyText(flushed.text);
                reply.rawMarkdown = reply.text;
                reply.branches = <String>[reply.text];
              }
            }
            roundOpen = false;
            reply._endRequest();
            streamDone = true;
          },
          onError: (targetSid, err) {
            if (!accepts(targetSid)) return;
            final flushed = thinkSplitters[depth]?.flush();
            if (flushed != null) {
              if (flushed.thinking.isNotEmpty) {
                reply.thinkingText += flushed.thinking;
              }
              if (flushed.text.isNotEmpty) {
                reply._appendReplyText(flushed.text);
                reply.rawMarkdown = reply.text;
                reply.branches = <String>[reply.text];
              }
            }
            roundOpen = false;
            reply._endRequest();
            streamFailed = true;
            if (reply.text.isEmpty && beforeText.isNotEmpty) {
              reply.text = beforeText;
            }
            _finishSseError(
              operation: operation,
              reqToken: reqToken,
              sessionId: sessionId,
              reply: reply,
              error: err,
            );
          },
        );

        roundOpen = false;
        reply._endRequest();
        if (streamFailed) return;
        if (!_ownsSseOperation(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
        )) {
          return;
        }
        final end = streamDone ? protocolEnd : OxStreamCompletion.interrupted;
        if (end == OxStreamCompletion.interrupted ||
            end == OxStreamCompletion.limited ||
            end == OxStreamCompletion.rejected) {
          if (reply.text.isEmpty && beforeText.isNotEmpty) reply.text = beforeText;
          reply._providerEnd = end;
          _finishSseError(
            operation: operation,
            reqToken: reqToken,
            sessionId: sessionId,
            reply: reply,
            error: reply.providerEndLabel!,
          );
          return;
        }

        if (unsupportedToolCall) {
          _finishSseError(
            operation: operation,
            reqToken: reqToken,
            sessionId: sessionId,
            reply: reply,
            error: '当前配置与模型不支持工具调用，已停止此轮。',
          );
          return;
        }
        if (responsesRound != null) {
          checkResponsesSearchAuthorization();
          final calls = responsesTurn!.complete(responsesRound, responsesPlan!);
          if (responsesTurn.hasPendingResults && memoryRecords.isNotEmpty) {
            checkPromptMemories();
            conversation.responsesMemoryChecks.add(checkPromptMemories);
          }
          for (final call in calls) {
            _applyToolCallDelta(
              reply,
              OxStreamToolCallDelta.fromProtocolDelta(call),
              roundDepth: depth,
              offeredTools: offeredTools,
            );
          }
          if (calls.isNotEmpty) _notifySafely();
        }
        final replayIds = {
          for (final slot in _toolCallSlots.values)
            if (slot.hasProviderCallId) slot.traceIndex: slot.callId,
        };
        final searchBlocks = <_MutableContentBlock, Map<String, dynamic>>{
          if (toolSearch != null)
            for (final block in _orderedContentBlocks())
              if (block.serverBlock case final server?)
                block: OxAnthropicToolSearch.completeBlock(server, block.arguments),
        };
        if (toolSearch != null && searchBlocks.isNotEmpty) {
          final discovered = OxAnthropicToolSearch.discoveredNames(
            searchBlocks.values,
            toolSearch.names,
          );
          conversation.hasToolSearchHistory = true;
          for (final name in discovered) {
            conversation.toolSearchReferences[name] = offeredTools[name]!.registration;
          }
        }
        OxToolRegistration? registrationFor(String name) {
          final registration = offeredTools[name]?.registration;
          if (toolSearch?.deferred.contains(name) == true &&
              conversation.toolSearchReferences[name] != registration) {
            return null;
          }
          return registration;
        }
        roundCalls = <_RoundToolCall>[
          for (var i = roundStartTraceIndex; i < reply.toolChain.length; i++)
            _RoundToolCall(
              traceIndex: i,
              trace: reply.toolChain[i],
              registration: registrationFor(reply.toolChain[i].toolName),
              replayId: replayIds[i],
              chatEffect: registrationFor(OxChatEffectTool.name),
            ),
        ];
        roundContentBlocks = _finalizeRoundContentBlocks(roundCalls, searchBlocks);
        if (roundCalls.isEmpty) {
          if (responsesTurn?.hasPendingResults == true) {
            depth += 1;
            continue;
          }
          if (_hasSignedBlocks(roundContentBlocks)) {
            reply.replayContentBlocks
              ..clear()
              ..addAll(
                roundContentBlocks.where(
                  (block) => !OxAnthropicToolSearch.isSearchBlock(block) &&
                      (block['type'] != 'tool_use' ||
                          block['name'] != OxChatEffectTool.name),
                ),
              );
          }
          _finishSseSuccess(
            operation: operation,
            reqToken: reqToken,
            sessionId: sessionId,
            reply: reply,
            finalBody: true,
            owner: protocolEnd == OxStreamCompletion.completed ? toolContext.agentId : null,
          );
          return;
        }

        roundAssistantText = reply.text;
        roundResults = <OxToolExecutionResult>[];
        startIndex = 0;
        firstConfirmed = false;
      }

      final providers = _appProviders;
      if (providers == null) {
        _finishSseError(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
          error: '全局状态容器未初始化，无法执行工具。',
        );
        return;
      }

      for (var i = startIndex; i < roundCalls.length; i++) {
        if (!_ownsSseOperation(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
        )) {
          return;
        }
        final entry = roundCalls[i];
        final confirmed = firstConfirmed && i == startIndex;
        final timer = Stopwatch()..start();
        bool ownsExecution() => _ownsSseOperation(
          operation: operation,
          reqToken: reqToken,
          sessionId: sessionId,
          reply: reply,
        ) && sessions.any((s) => s.id == sessionId && s.agentId == toolContext.agentId);
        final diaryShare = conversation.diaryShareScope;
        OxSkillEntry? skillRead;
        List<OxWorkspaceToolSource>? workspaceRead;
        final result = await _executeSingleToolCall(
          providers,
          entry,
          context: toolContext,
          reply: reply,
          sourceMessageDigest: conversation.sourceMessageDigest,
          webProviderId: conversation.imageRecipient?.id,
          ownsExecution: () {
            if (!ownsExecution()) return false;
            if (entry.registration?.source == OxToolSource.builtin.name &&
                OxProviderWebTool.names.contains(entry.trace.toolName)) {
              final owner = providers.activeAgentById(toolContext.agentId);
              final before = conversation.imageRecipient;
              final now = owner == null ? null : _apiProviderForOwner(
                providers, owner, toolContext.sessionId,
              );
              if (before == null || !before.hasSameChatDestination(now) ||
                  before.web != now?.web || before.braveSearchKey != now?.braveSearchKey) return false;
            }
            if (!conversation.mcpElicitationCatalogs.containsKey(entry.registration)) {
              return true;
            }
            try {
              _checkUserQuestionRecipient(
                providers: providers,
                owner: toolContext,
                recipient: conversation.imageRecipient!,
                model: model,
              );
              return true;
            } on FormatException {
              return false;
            }
          },
          confirmed: confirmed,
          workflow: conversation.inputSource == OxChatInputSource.workflow,
          assistantRequestId: conversation.assistantRequestId,
          enableLifecycle: !conversation.inputSource.isBackground,
          onStarted: () {
            if (ownsExecution() &&
                reply._markAgentTaskStage(OxAgentTaskStage.tool)) {
              _notifySafely();
            }
          },
          supportsToolImages: conversation.imageRecipient?.capabilitiesForModel(model).supportsVision == true,
          presentChatEffect: conversation.presentChatEffect,
          requestUserAnswers: conversation.supportsUserQuestions
              ? (questions, checkCurrent) {
                  providers.agentPresence.end(operation);
                  return _requestUserQuestion(
                    questions: questions,
                    callId: entry.trace.callId,
                    owner: toolContext,
                    reply: reply,
                    recipient: conversation.imageRecipient!,
                    model: model,
                    checkCurrent: checkCurrent,
                  );
                }
              : null,
          requestMcpConnection: conversation.supportsUserQuestions
              ? (request, checkCurrent) {
                  conversation.userQuestionResults.add((
                    registration: entry.registration!,
                    confirmed: confirmed,
                  ));
                  if (request.action == OxMcpConnectAction.connect) {
                    providers.agentPresence.end(operation);
                  }
                  return _requestMcpConnection(
                    request: request,
                    entry: entry,
                    owner: toolContext,
                    reply: reply,
                    recipient: conversation.imageRecipient!,
                    model: model,
                    confirmed: confirmed,
                    checkCurrent: checkCurrent,
                    recordReady: conversation.mcpConnectionResults.add,
                    recordListed: conversation.mcpListedConnections.addAll,
                  );
                }
              : null,
          requestCredential: conversation.supportsUserQuestions
              ? (purpose, checkCurrent) {
                  conversation.userQuestionResults.add((
                    registration: entry.registration!,
                    confirmed: confirmed,
                  ));
                  providers.agentPresence.end(operation);
                  return _requestCredential(
                    purpose: purpose,
                    owner: toolContext,
                    reply: reply,
                    entry: entry,
                    recipient: conversation.imageRecipient!,
                    model: model,
                    checkCurrent: checkCurrent,
                    recordGrant: conversation.credentialGrants.add,
                  );
                }
              : null,
          onMcpElicitation: conversation.supportsUserQuestions
              ? (request, checkCurrent) {
                  checkCurrent();
                  final registration = entry.registration!;
                  final catalog = providers.mcpChatTools.catalog(registration.server);
                  if (catalog == null) {
                    throw const FormatException('发起补问的 MCP 连接已更改。');
                  }
                  if (!conversation.mcpElicitationCatalogs.containsKey(registration)) {
                    conversation.mcpElicitationCatalogs[registration] = catalog;
                    conversation.userQuestionResults.add((
                      registration: registration,
                      confirmed: confirmed,
                    ));
                  }
                  providers.agentPresence.end(operation);
                  return _requestMcpElicitation(
                    request: request,
                    owner: toolContext,
                    reply: reply,
                    entry: entry,
                    checkCurrent: checkCurrent,
                  );
                }
              : null,
          onDeviceUsageRead: conversation.imageRecipient != null && !conversation.inputSource.isBackground
              ? conversation.deviceUsageReads.add
              : null,
          sharedDiary: diaryShare == null ? null : (
            scope: diaryShare,
            record: (entries) => conversation.sharedDiaryReads.add((
              entries: entries, confirmed: confirmed,
            )),
          ),
          onReadingPage: conversation.imageRecipient == null
              ? null
              : (page) => conversation.readingPages.add((page: page, confirmed: confirmed)),
          onSkillRead: (skill) => skillRead = skill,
          onWorkspaceRead: (sources) => workspaceRead = sources,
          pet: conversation.pet,
        );

        timer.stop();
        // 工具 await 后复核操作所有权、会话归属与取消状态。
        if (!ownsExecution()) {
          entry.lifecycle?.cancel('工具调用已取消。');
          return;
        }

        if (result.needsConfirmation) {
          _updateToolTraceOutcome(reply, entry.traceIndex, result);
          _pauseForToolApproval(
            operation: operation,
            reqToken: reqToken,
            toolContext: toolContext,
            reply: reply,
            endpoint: endpoint,
            headers: headers,
            model: model,
            protocol: protocol,
            requestOptions: requestOptions,
            timeoutSec: timeoutSec,
            conversation: conversation,
            roundCalls: roundCalls,
            roundResults: roundResults,
            pendingIndex: i,
            roundAssistantText: roundAssistantText,
            roundContentBlocks: roundContentBlocks,
            roundDepth: depth,
          );
          return;
        }

        final trace = reply.toolChain.elementAtOrNull(entry.traceIndex);
        final mcp = trace?.mcpConnection;
        final credential = trace?.credentialRequest;
        final credentialOutcome = switch (credential?.status) {
          OxChatCredentialRequestStatus.expired => OxToolCallOutcome.timeout,
          OxChatCredentialRequestStatus.cancelled => OxToolCallOutcome.cancelled,
          OxChatCredentialRequestStatus.failed => OxToolCallOutcome.failed,
          _ => null,
        };
        _updateToolTraceOutcome(
          reply,
          entry.traceIndex,
          result,
          explicitOutcome: result.userQuestionOutcome?.wasCancelled == true
              ? OxToolCallOutcome.cancelled
              : credentialOutcome ?? switch (mcp?.status) {
                OxChatMcpConnectionStatus.cancelled => OxToolCallOutcome.cancelled,
                OxChatMcpConnectionStatus.expired => OxToolCallOutcome.timeout,
                OxChatMcpConnectionStatus.failed => OxToolCallOutcome.failed,
                OxChatMcpConnectionStatus.revoked || OxChatMcpConnectionStatus.disabled =>
                  OxToolCallOutcome.denied,
                _ => null,
              },
          durationMs: result.denied ? null : timer.elapsedMilliseconds,
        );
        final userQuestionOutcome = result.userQuestionOutcome;
        if (userQuestionOutcome?.hasAnswer == true) {
          conversation.userQuestionResults.add((registration: entry.registration!, confirmed: confirmed));
        }
        if (result.memorySources case final sources?) {
          if (result.toolName == 'memory_add') {
            _persistSafely();
          } else {
            conversation.memoryToolResults.add((
              sources: sources,
              registration: entry.registration!,
              confirmed: confirmed,
            ));
          }
        }
        if (skillRead case final read? when result.ok) {
          conversation.skillReads[result] = _SkillToolRead(
            read,
            entry.registration!,
            confirmed: confirmed,
            chatEffect: entry.chatEffect,
          );
        }
        if (workspaceRead case final sources? when result.ok) {
          conversation.workspaceReads[result] = _WorkspaceToolRead(
            List.unmodifiable(sources), entry.registration!, confirmed: confirmed,
          );
        }
        if (result.workspaceArtifact != null) _persistSafely();
        if (entry.registration case final registration?
            when result.ok && registration.source == OxToolSource.builtin.name &&
                _agentActivityTools.contains(registration.name)) {
          conversation.agentActivityResults.add((
            registration: registration,
            confirmed: confirmed,
            artifacts: switch (result.workspaceArtifact) {
              final link? => [link],
              null => OxAgentActivityTool.linksInRead(result.output).toList(growable: false),
            },
          ));
        }
        final output = result.toolName == OxAgentAccountsTool.name ||
                result.toolName == oxDeviceUsageToolName ||
                result.toolName == OxScheduleReminderTool.name ||
                result.toolName == OxScheduleFollowUpTool.name ||
                result.toolName == OxAgentDiaryTool.readName ||
                result.toolName == OxAgentDiaryTool.visibilityName ||
                result.toolName == OxAgentReadingTool.name ||
                result.toolName == OxSkillReadTool.name ||
                OxWorkspaceDocumentTools.readNames.contains(result.toolName) ||
                _agentActivityTools.contains(result.toolName)
            ? result.traceOutput
            : OxProviderWebTool.savedSummary(result.toolName, result.output) ?? result.output;
        entry.lifecycle?.finish(
          success: result.ok,
          output: result.ok
              ? userQuestionOutcome?.label ?? credential?.status.label ?? output
              : null,
          error: result.ok ? null : result.error,
        );
        roundResults.add(result);
        _notifySafely();
      }
      firstConfirmed = false;

      // 构造下一轮规范化对话历史，携带按 index/到达顺序拼装的完整签名区块。
      messages.add(<String, dynamic>{
        'role': 'assistant',
        'content': roundAssistantText,
        if (roundContentBlocks.isNotEmpty) 'content_blocks': roundContentBlocks,
        'tool_calls': <Map<String, dynamic>>[
          for (final entry in roundCalls)
            <String, dynamic>{
              'id': entry.trace.callId,
              'type': 'function',
              'function': <String, dynamic>{
                'name': entry.trace.toolName,
                'arguments': entry.trace._arguments.isEmpty
                    ? '{}'
                    : entry.trace._arguments,
              },
            },
        ],
      });
      conversation.toolFrames.clear();
      for (final r in roundResults) {
        if (r.toolName == OxPhoneDisplayTools.spec.name ||
            r.toolName == OxAgentIdentityTool.read) {
          final image = r.image;
          if (image == null) {
            conversation.toolFrames.remove(r.toolName);
          } else {
            conversation.toolFrames[r.toolName] = (tool: r.toolName, callId: r.callId, image: image);
          }
        }
        final message = <String, dynamic>{
          'role': 'tool',
          'tool_call_id': r.callId,
          'name': r.toolName,
          'is_error': !r.ok,
          'content': r.ok ? r.output : r.error,
          if (r.userQuestionOutcome?.hasAnswer == true)
            OxOperitPromptHistory.privateToolResultSummaryKey: r.userQuestionOutcome!.label
          else if (r.toolName == OxCredentialRequestTool.name)
            OxOperitPromptHistory.privateToolResultSummaryKey: '已处理凭据请求'
          else if (OxProviderWebTool.savedSummary(r.toolName, r.output) case final summary?)
            OxOperitPromptHistory.privateToolResultSummaryKey: summary
          else if ((r.toolName == OxAgentAccountsTool.name ||
                  r.toolName == oxDeviceUsageToolName ||
                  r.toolName == OxScheduleReminderTool.name ||
                  r.toolName == OxScheduleFollowUpTool.name ||
                  r.toolName == OxAgentDiaryTool.readName ||
                  r.toolName == OxAgentDiaryTool.visibilityName ||
                  r.toolName == OxAgentReadingTool.name ||
                  r.toolName == OxSkillReadTool.name ||
                  OxWorkspaceDocumentTools.readNames.contains(r.toolName) ||
                  _agentActivityTools.contains(r.toolName)) &&
              r.traceOutput != null)
            OxOperitPromptHistory.privateToolResultSummaryKey: r.traceOutput,
        };
        messages.add(message);
        final skillRead = conversation.skillReads[r];
        if (skillRead != null) skillRead.message = message;
        final workspaceRead = conversation.workspaceReads[r];
        if (workspaceRead != null) workspaceRead.message = message;
      }
      depth += 1;
    }
  }

  /// 校验 SSE 操作所有权、会话归属、未取消与消息流式状态。
  bool _ownsSseOperation({
    required Object operation,
    required int reqToken,
    required String sessionId,
    required OxChatMessage reply,
  }) {
    if (_disposed) return false;
    if (_cancelledOperations.contains(operation)) return false;
    if (!identical(_activeOperationToken, operation)) return false;
    if (_activeStreamToken != reqToken) return false;
    if (streamingSessionId != sessionId) return false;
    if (reply.deliveryState != 'streaming') return false;
    final sessionList = _sessionMessages[sessionId];
    if (sessionList == null || !sessionList.contains(reply)) return false;
    return true;
  }

  void _enrollDreamingTurn(String owner, OxChatMessage question) {
    if (question.inputSource.isBackground || question.inputSource == OxChatInputSource.group) return;
    final epoch = _appProviders?.memoryStore.dreamingRegistration(owner);
    if (epoch != null) question._dreamingRegistration = (owner, epoch);
  }

  void _recordDreamingCompletion(String sessionId, String owner, OxChatMessage reply) {
    final epoch = _appProviders?.memoryStore.dreamingRegistration(owner);
    if (epoch == null || (reply.rawMarkdown.isEmpty && reply.text.isEmpty)) return;
    final question = messagesOf(sessionId).where((row) => row.isUser && row.id == reply.turnId).firstOrNull;
    if (question == null || (question.text.trim().isEmpty && question.attachments.isEmpty)) return;
    final (origin, id) = question._activitySource ?? (sessionId, question.id);
    if (!sessions.any((s) => s.id == origin && s.agentId == owner) ||
        !sessions.any((s) => s.id == sessionId && s.agentId == owner)) {
      return;
    }
    final original = messagesOf(origin).where((r) => r.isUser && r.id == id).firstOrNull;
    if (original == null || original.text != question.text ||
        original._dreamingRegistration != (owner, epoch)) {
      return;
    }
    original._dreamingCompletion ??= (owner, epoch);
  }

  void _finishSseSuccess({
    bool finalBody = false,
    String? owner,
    required Object operation,
    required int reqToken,
    required String sessionId,
    required OxChatMessage reply,
  }) {
    if (reply.deliveryState == 'streaming') {
      if (finalBody) {
        if (owner != null) _recordDreamingCompletion(sessionId, owner, reply);
        _completeReplyBody(reply);
      }
      reply.deliveryState = 'sent';
    }
    _clearSseTokens(operation: operation, reqToken: reqToken);
    _persistSafely();
    _notifySafely();
  }

  void _finishSseError({
    required Object operation,
    required int reqToken,
    required String sessionId,
    required OxChatMessage reply,
    required String error,
  }) {
    reply._endRequest();
    final end = reply._providerEnd;
    reply.deliveryState = end == OxStreamCompletion.interrupted ||
            end == OxStreamCompletion.limited
        ? 'interrupted'
        : 'failed';
    reply._closePendingToolResults();
    if (reply.text.isEmpty && end == null) {
      reply.text = error;
    }
    final isActiveSession = activeSessionId == sessionId;
    if (_activeStreamToken == reqToken) {
      _activeStreamToken = null;
      streamingSessionId = null;
      _streamingTarget = null;
      phase = isActiveSession ? OxStreamPhase.error : OxStreamPhase.idle;
      _setSessionError(sessionId, error, userMessageId: reply.turnId);
    }
    _clearContentBlockBuffers();
    if (identical(_activeOperationToken, operation)) {
      _activeOperationToken = null;
    }
    _appProviders?.agentPresence.end(operation);
    _persistSafely();
    _notifySafely();
  }

  void _clearSseTokens({required Object operation, required int reqToken}) {
    if (_activeStreamToken == reqToken) {
      _activeStreamToken = null;
      streamingSessionId = null;
      _streamingTarget = null;
      phase = OxStreamPhase.idle;
    }
    _clearContentBlockBuffers();
    if (identical(_activeOperationToken, operation)) {
      _activeOperationToken = null;
    }
    _appProviders?.agentPresence.end(operation);
  }

  void _pauseForToolApproval({
    required Object operation,
    required int reqToken,
    required OxToolContext toolContext,
    required OxChatMessage reply,
    required Uri endpoint,
    required Map<String, String> headers,
    required String? model,
    required OxProviderProtocol protocol,
    required OxProviderRequestOptions? requestOptions,
    required int? timeoutSec,
    required _SseConversation conversation,
    required List<_RoundToolCall> roundCalls,
    required List<OxToolExecutionResult> roundResults,
    required int pendingIndex,
    required String roundAssistantText,
    required List<Map<String, dynamic>> roundContentBlocks,
    required int roundDepth,
  }) {
    reply.approvalStatus = OxApprovalStatus.pending;
    reply.deliveryState = 'sent';
    _pendingApprovals[reply.id] = _PendingToolApproval(
      toolContext: toolContext,
      reply: reply,
      endpoint: endpoint,
      headers: headers,
      model: model,
      protocol: protocol,
      requestOptions: requestOptions,
      timeoutSec: timeoutSec,
      conversation: conversation,
      roundCalls: List<_RoundToolCall>.of(roundCalls),
      roundResults: List<OxToolExecutionResult>.of(roundResults),
      pendingIndex: pendingIndex,
      roundAssistantText: roundAssistantText,
      roundContentBlocks: List<Map<String, dynamic>>.of(roundContentBlocks),
      roundDepth: roundDepth,
    );
    _clearSseTokens(operation: operation, reqToken: reqToken);
    _persistSafely();
    _notifySafely();
  }

  void _expirePendingApprovalsForSession(String sessionId, {String? onlyReply}) {
    final keys = _pendingApprovals.entries
        .where((e) => e.value.sessionId == sessionId && (onlyReply == null || e.key == onlyReply))
        .map((e) => e.key)
        .toList();
    for (final key in keys) {
      final pending = _pendingApprovals.remove(key);
      if (pending == null) continue;
      _updatePetApproval(pending, OxPetDeliveryStatus.unconfirmed, '审批已过期');
      pending.conversation.pet?.onRevoked = null;
      final reply = pending.reply;
      if (reply.approvalStatus == OxApprovalStatus.pending) {
        reply.approvalStatus = OxApprovalStatus.timeout;
      }
      if (pending.pendingIndex >= 0 &&
          pending.pendingIndex < pending.roundCalls.length) {
        final pendingEntry = pending.roundCalls[pending.pendingIndex];
        pendingEntry.lifecycle?.cancel('审批已过期', awaitingApproval: true);
        if (reply.toolChain.length > pendingEntry.traceIndex &&
            reply.toolChain[pendingEntry.traceIndex].resolvedOutcome ==
                OxToolCallOutcome.pending) {
          _updateToolTraceOutcome(
            reply,
            pendingEntry.traceIndex,
            OxToolExecutionResult(
              callId: pendingEntry.trace.callId,
              toolName: pendingEntry.trace.toolName,
              ok: false,
              error: '审批已过期',
            ),
            explicitOutcome: OxToolCallOutcome.timeout,
          );
        }
      }
      if (reply._boundToVoice) {
        reply.deliveryState = 'interrupted';
        _markInFlightToolsCancelled(reply);
      }
    }
  }

  Timer? _streamPaint;
  final _layoutRevision = ValueNotifier(0);
  final _replyRevision = ValueNotifier(0);

  /// 会话结构、工具状态和输入区域的刷新信号。
  Listenable get layoutChanges => _layoutRevision;

  /// 同一条回复中继续到达的正文和思考文本。
  Listenable get replyDeltas => _replyRevision;

  void _queueStreamPaint() {
    if (_disposed) return;
    _streamPaint ??= Timer(const Duration(milliseconds: 12), () {
      _streamPaint = null;
      if (!_disposed) _publishChanges(replyDelta: true);
    });
  }

  void _notifySafely() {
    _streamPaint?.cancel();
    _streamPaint = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void notifyListeners() => _publishChanges();

  void _publishChanges({bool replyDelta = false}) {
    _syncAgentTaskActivity();
    _syncAgentRequests();
    final revision = replyDelta ? _replyRevision : _layoutRevision;
    revision.value++;
    super.notifyListeners();
  }

  void _syncAgentRequests() {
    if (!_disposed) {
      _appProviders?.agentPresence.updateRequests(this, _agentRequests());
    }
  }

  List<OxAgentRequest> _agentRequests() {
    if (_pendingUserQuestion == null &&
        _pendingMcpConnection == null &&
        _pendingCredentialRequest == null &&
        _pendingMcpElicitation == null &&
        _pendingApprovals.isEmpty &&
        _harnessApproval == null) {
      return const [];
    }
    final requests = <OxAgentRequest>[];

    String? mcpName(String? id, String agentId) {
      if (id == null) return null;
      final config = OxChatMcpConnections._mcpConfig(_appProviders, id);
      if (config == null ||
          !config.approved ||
          !config.agentIds.contains(agentId)) {
        return null;
      }
      final name = config.name.trim();
      return name.isEmpty ? null : name;
    }

    void add(
      OxAgentRequestKind kind,
      OxChatSessionMeta? session,
      OxChatMessage reply, {
      required String agentId,
      String? subject,
    }) {
      if (session == null ||
          session.agentId != agentId ||
          reply.turnId.isEmpty) {
        return;
      }
      final messages = _sessionMessages[session.id];
      if (_appProviders?.activeAgentById(agentId) == null ||
          messages == null ||
          !messages.reversed.any((message) => identical(message, reply))) {
        return;
      }
      requests.add((
        kind: kind,
        task: (
          agent: agentId,
          session: session.id,
          message: reply.id,
          turn: reply.turnId,
        ),
        sessionTitle: session.title,
        subject: subject,
      ));
    }

    if (_pendingUserQuestion case final pending?) {
      final questions = pending.questions.questions;
      final question = questions.singleOrNull;
      final header = question?.header.trim();
      add(
        questions.any((question) => question.allowFreeText)
            ? OxAgentRequestKind.answer
            : OxAgentRequestKind.selection,
        sessions.where((row) => row.id == pending.sessionId).firstOrNull,
        pending._reply,
        agentId: pending.agentId,
        subject: header == '' || header == question?.question.trim()
            ? null
            : header,
      );
    }
    if (_pendingMcpElicitation case final pending? when !pending.presenting) {
      add(
        pending.request.mode == OxMcpElicitationMode.form
            ? OxAgentRequestKind.answer
            : OxAgentRequestKind.credential,
        sessions.where((row) => row.id == pending.sessionId).firstOrNull,
        pending._reply,
        agentId: pending.agentId,
        subject: mcpName(pending._entry.registration?.server, pending.agentId),
      );
    }
    if (_pendingMcpConnection case final pending?
        when pending._selectionRevision == null) {
      add(
        OxAgentRequestKind.connection,
        sessions.where((row) => row.id == pending.sessionId).firstOrNull,
        pending._reply,
        agentId: pending.agentId,
        subject:
            mcpName(pending.connection?.id, pending.agentId) ??
            pending.preset?.label,
      );
    }
    if (_pendingCredentialRequest case final pending?
        when pending._selectionRevision == null) {
      add(
        OxAgentRequestKind.credential,
        sessions.where((row) => row.id == pending.sessionId).firstOrNull,
        pending._reply,
        agentId: pending.agentId,
        subject: OxCredentialRequestTool.serviceLabel,
      );
    }
    for (final pending in _pendingApprovals.values) {
      if (pending.reply.approvalStatus != OxApprovalStatus.pending) continue;
      add(
        OxAgentRequestKind.approval,
        sessions.where((row) => row.id == pending.sessionId).firstOrNull,
        pending.reply,
        agentId: pending.toolContext.agentId,
      );
    }
    final remote = _harnessApproval;
    final reply = _harnessReply;
    if (phase != OxStreamPhase.reconnecting &&
        remote != null &&
        reply != null &&
        remote.messageId == reply.id &&
        reply.approvalStatus == OxApprovalStatus.pending) {
      final session = sessions
          .where((row) => row.id == _harnessSessionId)
          .firstOrNull;
      if (session != null) {
        add(
          OxAgentRequestKind.approval,
          session,
          reply,
          agentId: session.agentId,
        );
      }
    }
    return requests;
  }

  /// 把一条工具调用增量归入回复的工具链。
  ///
  /// 带显式槽位索引的协议按 `index` 拼装分片；不带显式索引的协议按调用 ID
  /// 配对或分配独立负索引槽位，并在服务端缺省调用 ID 时生成轮次内唯一标识。
  void _applyToolCallDelta(
    OxChatMessage reply,
    OxStreamToolCallDelta delta, {
    required Map<String, OxToolSpec> offeredTools,
    required int roundDepth,
  }) {
    late final _ToolCallSlot slot;
    if (delta.hasExplicitIndex) {
      final existingAtSlot = _toolCallSlots[delta.index];
      if (existingAtSlot != null &&
          existingAtSlot.callId.isNotEmpty &&
          delta.id.isNotEmpty &&
          existingAtSlot.callId != delta.id) {
        _autoToolSlotSeq -= 1;
        slot = _toolCallSlots.putIfAbsent(
          _autoToolSlotSeq,
          () => _ToolCallSlot(),
        );
      } else {
        slot = _toolCallSlots.putIfAbsent(delta.index, () => _ToolCallSlot());
      }
    } else if (delta.id.isNotEmpty) {
      _ToolCallSlot? matched;
      for (final candidate in _toolCallSlots.values) {
        if (candidate.callId == delta.id) {
          matched = candidate;
          break;
        }
      }
      if (matched != null) {
        slot = matched;
      } else {
        _autoToolSlotSeq -= 1;
        slot = _toolCallSlots.putIfAbsent(
          _autoToolSlotSeq,
          () => _ToolCallSlot(),
        );
      }
    } else {
      _autoToolSlotSeq -= 1;
      slot = _toolCallSlots.putIfAbsent(
        _autoToolSlotSeq,
        () => _ToolCallSlot(),
      );
    }

    if (delta.id.isNotEmpty) {
      slot.callId = delta.id;
      slot.hasProviderCallId = true;
    }
    if (delta.name.isNotEmpty) slot.name = delta.name;
    final mcpLabel = offeredTools[slot.name]?.mcpLabel ?? '';

    if (slot.traceIndex < 0) {
      final placeholder = slot.callId.isNotEmpty
          ? slot.callId
          : (delta.hasExplicitIndex
                ? 'call-index-${delta.index}'
                : 'call-r$roundDepth-${reply.toolChain.length + 1}');
      if (!delta.hasExplicitIndex && slot.callId.isEmpty) {
        slot.callId = placeholder;
      }
      reply.toolChain.add(
        OxToolCallTrace(
          id: 'tc_${reply.toolChain.length}_${DateTime.now().microsecondsSinceEpoch}',
          toolName: slot.name.isEmpty ? 'tool' : slot.name,
          mcpLabel: mcpLabel,
          argsSummary: delta.arguments,
          outputSummary: '',
          durationMs: 0,
          success: false,
          callId: placeholder,
          outcome: OxToolCallOutcome.pending,
          nameResolved: slot.name.isNotEmpty,
        ),
      );
      slot.traceIndex = reply.toolChain.length - 1;
      return;
    }

    final existing = reply.toolChain[slot.traceIndex];
    final nextArgs = delta.replaceArguments
        ? delta.arguments
        : '${existing._arguments}${delta.arguments}';
    reply.toolChain[slot.traceIndex] = OxToolCallTrace(
      id: existing.id,
      toolName: slot.name.isEmpty ? existing.toolName : slot.name,
      mcpLabel: mcpLabel,
      argsSummary: nextArgs,
      outputSummary: existing.outputSummary,
      durationMs: existing.durationMs,
      success: existing.success,
      callId: slot.callId.isNotEmpty ? slot.callId : existing.callId,
      isError: existing.isError,
      outcome: existing.outcome,
      nameResolved: slot.name.isNotEmpty,
    );
  }

  /// 本轮工具调用的组装记录：index → 身份与位置。
  final Map<int, _ToolCallSlot> _toolCallSlots = <int, _ToolCallSlot>{};
  int _autoToolSlotSeq = 0;

  /// 本轮内容块的按 `index` 组装表（用于 Anthropic 等显式块索引流）。
  final Map<int, _MutableContentBlock> _indexedContentBlocks =
      <int, _MutableContentBlock>{};

  /// 本轮内容块的顺序到达组装表（用于 Gemini 等按分片到达顺序合并的流）。
  final List<_MutableContentBlock> _sequentialContentBlocks =
      <_MutableContentBlock>[];

  void _clearContentBlockBuffers() {
    _toolCallSlots.clear();
    _autoToolSlotSeq = 0;
    _indexedContentBlocks.clear();
    _sequentialContentBlocks.clear();
  }

  /// 按协议流式规则累积内容块（含 Anthropic `thinking`+`signature` 与 Gemini `thoughtSignature`）。
  void _applyContentBlockDelta(OxProviderContentBlockDelta delta) {
    if (delta.hasExplicitIndex) {
      final slot = _indexedContentBlocks.putIfAbsent(
        delta.index,
        () => _MutableContentBlock(index: delta.index, type: delta.type),
      );
      if (delta.serverBlock != null) slot.serverBlock = delta.serverBlock;
      if (slot.type.isEmpty && delta.type.isNotEmpty) {
        slot.type = delta.type;
      }
      if (delta.text.isNotEmpty) slot.text += delta.text;
      if (delta.thinking.isNotEmpty) slot.thinking += delta.thinking;
      if (delta.signature.isNotEmpty) slot.signature += delta.signature;
      if (delta.data.isNotEmpty) slot.data += delta.data;
      if (delta.id.isNotEmpty) slot.id = delta.id;
      if (delta.hasExplicitId) slot.hasExplicitId = true;
      if (delta.name.isNotEmpty) slot.name = delta.name;


      if (delta.hasTextField) slot.hasTextField = true;
      if (delta.replaceArguments) {
        slot.arguments = delta.arguments;
      } else if (delta.arguments.isNotEmpty) {
        slot.arguments += delta.arguments;
      }
      return;
    }

    if (delta.type == 'thinking') {
      if (_sequentialContentBlocks.isNotEmpty &&
          _sequentialContentBlocks.last.type == 'thinking' &&
          _sequentialContentBlocks.last.signature.isEmpty) {
        final last = _sequentialContentBlocks.last;
        last.thinking += delta.thinking;
        last.signature += delta.signature;
        if (delta.hasTextField) last.hasTextField = true;
        return;
      }
    } else if (delta.type == 'text') {
      if (_sequentialContentBlocks.isNotEmpty &&
          _sequentialContentBlocks.last.type == 'text' &&
          _sequentialContentBlocks.last.signature.isEmpty) {
        final last = _sequentialContentBlocks.last;
        last.text += delta.text;
        last.signature += delta.signature;
        if (delta.hasTextField) last.hasTextField = true;
        return;
      }
    } else if (delta.type == 'tool_use' && delta.id.isNotEmpty) {
      for (final existing in _sequentialContentBlocks) {
        if (existing.type == 'tool_use' && existing.id == delta.id) {
          if (delta.name.isNotEmpty) existing.name = delta.name;
          if (delta.hasExplicitId) existing.hasExplicitId = true;
          if (delta.signature.isNotEmpty) existing.signature = delta.signature;
          if (delta.replaceArguments) {
            existing.arguments = delta.arguments;
          } else if (delta.arguments.isNotEmpty) {
            existing.arguments += delta.arguments;
          }
          return;
        }
      }
    }

    _sequentialContentBlocks.add(
      _MutableContentBlock(
        index: _sequentialContentBlocks.length,
        type: delta.type,
        text: delta.text,
        thinking: delta.thinking,
        signature: delta.signature,
        data: delta.data,
        id: delta.id,
        hasExplicitId: delta.hasExplicitId,
        name: delta.name,
        arguments: delta.arguments,
        hasTextField: delta.hasTextField,
      ),
    );
  }

  Iterable<_MutableContentBlock> _orderedContentBlocks() sync* {
    final sortedKeys = _indexedContentBlocks.keys.toList()..sort();
    for (final key in sortedKeys) {
      yield _indexedContentBlocks[key]!;
    }
    yield* _sequentialContentBlocks;
  }

  /// 按升序 `index` 与到达顺序生成当前轮次的完整内容块列表，用于续轮原样回放。
  List<Map<String, dynamic>> _finalizeRoundContentBlocks(
    List<_RoundToolCall> roundCalls,
    Map<_MutableContentBlock, Map<String, dynamic>> searchBlocks,
  ) {
    final out = <Map<String, dynamic>>[];
    var toolCursor = 0;
    for (final b in _orderedContentBlocks()) {
      if (searchBlocks[b] case final search?) {
        out.add(search);
      } else if (b.type == 'tool_use') {
        final matchedCall = toolCursor < roundCalls.length
            ? roundCalls[toolCursor].trace
            : null;
        toolCursor += 1;
        final resolvedId = b.id.isNotEmpty ? b.id : (matchedCall?.callId ?? '');
        final resolvedName = b.name.isNotEmpty
            ? b.name
            : (matchedCall?.toolName ?? '');
        final resolvedArgs = b.arguments.isNotEmpty
            ? b.arguments
            : ((matchedCall != null && matchedCall._arguments.isNotEmpty)
                  ? matchedCall._arguments
                  : '{}');
        out.add(<String, dynamic>{
          'type': 'tool_use',
          'id': resolvedId,
          'has_explicit_id': b.hasExplicitId,
          'name': resolvedName,
          'arguments': resolvedArgs,
          if (b.signature.isNotEmpty) 'signature': b.signature,
        });
      } else if (b.type == 'thinking') {
        out.add(<String, dynamic>{
          'type': 'thinking',
          'thinking': b.thinking,
          'signature': b.signature,
          if (b.hasTextField) 'has_text_field': true,
        });
      } else if (b.type == 'redacted_thinking') {
        out.add(<String, dynamic>{'type': 'redacted_thinking', 'data': b.data});
      } else if (b.type == 'text') {
        out.add(<String, dynamic>{
          'type': 'text',
          'text': b.text,
          if (b.signature.isNotEmpty) 'signature': b.signature,
          if (b.hasTextField) 'has_text_field': true,
        });
      }
    }
    return out;
  }

  static bool _hasSignedBlocks(List<Map<String, dynamic>> blocks) {
    for (final b in blocks) {
      final sig = b['signature']?.toString() ?? '';
      if (sig.isNotEmpty) return true;
      if (b['type'] == 'redacted_thinking' &&
          (b['data']?.toString() ?? '').isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// 已启用工具的声明，供请求体 `tools` 字段使用。
  ///
  /// 携带工具在注册表中的完整参数 Schema（含 `properties` 与 `required`）；
  /// 没有可用工具时返回空列表，调用方据此不发 `tools` 字段。
  List<Map<String, dynamic>> _toolDeclarations(Iterable<OxToolSpec> tools) {
    final ordered = tools.toList()..sort((a, b) => a.name.compareTo(b.name));
    return <Map<String, dynamic>>[
      for (final t in ordered)
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': t.name,
            if (t.description.isNotEmpty) 'description': t.description,
            'parameters': t.toParametersSchema(),
          },
        },
    ];
  }

  Future<OxToolExecutionResult> _executeSingleToolCall(
    OxAppProviders providers,
    _RoundToolCall entry, {
    required OxToolContext context,
    required OxChatMessage reply,
    required String sourceMessageDigest,
    String? webProviderId,
    required bool Function() ownsExecution,
    bool confirmed = false,
    required bool workflow,
    required bool enableLifecycle,
    String? assistantRequestId,
    required VoidCallback onStarted,
    required bool supportsToolImages,
    Future<OxUserQuestionnaireResponse> Function(
      OxUserQuestionnaire questions,
      void Function() checkCurrent,
    )? requestUserAnswers,
    OxRequestMcpConnection? requestMcpConnection,
    OxRequestCredential? requestCredential,
    OxMcpElicitationHandler? onMcpElicitation,
    void Function(OxDeviceUsageRead)? onDeviceUsageRead,
    OxSharedDiaryToolAccess? sharedDiary,
    void Function(OxAgentReadingPage)? onReadingPage,
    OxChatEffectPresenter? presentChatEffect,
    required void Function(OxSkillEntry) onSkillRead,
    required void Function(List<OxWorkspaceToolSource>) onWorkspaceRead,
    required OxPetBinding? pet,
  }) async {
    final trace = entry.trace;
    OxToolExecutionResult denied(String reason) {
      entry.lifecycle?.permission(false, reason: reason);
      return OxToolExecutionResult(
        callId: trace.callId, toolName: trace.toolName, ok: false,
        error: reason, deniedReason: reason,
      );
    }

    if (providers.activeAgentById(context.agentId) == null) {
      return denied('发起调用的 Agent 已不可用');
    }
    final spec = providers.toolRegistry.byName(trace.toolName);
    if (spec == null) {
      if (entry.declared) return denied('本轮请求中的工具已移除');
      return OxToolExecutionResult(
        callId: trace.callId,
        toolName: trace.toolName,
        ok: false,
        error: '工具未登记：${trace.toolName}',
      );
    }
    if (workflow && !spec.availableToWorkflow) {
      return denied('此工具不在工作流允许使用的本地工具范围内。');
    }
    if (!entry.declared) {
      return denied(
        providers.toolRegistry.denyReason(trace.toolName) ??
            providers.toolExecutor.agentDenyReason?.call(trace.toolName, context) ??
            '此工具未列入本轮请求',
      );
    }
    if (spec.registration != entry.registration) {
      return denied('本轮请求中的工具已移除或更改');
    }
    final parsed = _parseToolArguments(trace._arguments);
    if (parsed.error != null || parsed.args == null) {
      return OxToolExecutionResult(
        callId: trace.callId,
        toolName: trace.toolName,
        ok: false,
        error: trace._hasPrivateArguments ? '工具参数格式无效。' : parsed.error ?? '工具参数无效',
      );
    }
    var arguments = parsed.args!;
    final schedulesReminder = spec.source == OxToolSource.builtin &&
        spec.name == OxScheduleReminderTool.name;
    final schedulesFollowUp = spec.source == OxToolSource.builtin &&
        spec.name == OxScheduleFollowUpTool.name;
    if (schedulesReminder) {
      try {
        final request = OxScheduleReminderTool.parse(arguments);
        if (!confirmed) request.scheduledAt(DateTime.now());
      } on FormatException catch (error) {
        return OxToolExecutionResult(
          callId: trace.callId,
          toolName: trace.toolName,
          ok: false,
          error: error.message,
        );
      }
    }
    if (schedulesFollowUp) {
      try {
        OxScheduleFollowUpTool.parse(arguments);
      } on FormatException catch (error) {
        return OxToolExecutionResult(
          callId: trace.callId,
          toolName: trace.toolName,
          ok: false,
          error: error.message,
        );
      }
    }
    final usesIdentity = spec.source == OxToolSource.builtin &&
        (spec.name == OxAgentIdentityTool.read || spec.name == OxAgentIdentityTool.update);
    final identityImages = !usesIdentity ? null : [
      for (final message in messagesOf(context.sessionId))
        if (message.isUser && message.id == reply.turnId)
          for (final file in message.attachments)
            if (file.kind == OxAttachmentKind.image)
              (path: file.path, bytes: file.bytes, sha256: file.sha256),
    ];
    if (identityImages != null && spec.name == OxAgentIdentityTool.update) {
      try {
        final change = OxAgentIdentityTool.parseUpdate(arguments);
        if ((change.imageIndex ?? 0) > identityImages.length) {
          throw const FormatException('本轮用户消息中没有这张图片。');
        }
      } on FormatException catch (error) {
        return OxToolExecutionResult(
          callId: trace.callId, toolName: trace.toolName, ok: false, error: error.message,
        );
      }
    }
    if (spec.source == OxToolSource.builtin && spec.name == OxPhoneDisplayTools.spec.name &&
        !supportsToolImages && (arguments['action'] == 'view' || arguments['observe_after'] == true)) {
      return OxToolExecutionResult(
        callId: trace.callId,
        toolName: trace.toolName,
        ok: false,
        error: arguments['action'] == 'view'
            ? '当前模型未启用视觉，无法接收副屏画面。'
            : '当前模型未启用视觉。可省略 observe_after 执行副屏动作。',
      );
    }
    if (pet != null) {
      if (!pet.active || pet.agentId != context.agentId || !spec.availableToDesktopPet ||
          (arguments.containsKey('id') && arguments['id'] != pet.appId)) {
        const reason = '这次互动只能更新当前绑定的陪伴形象。';
        return OxToolExecutionResult(callId: trace.callId, toolName: trace.toolName,
            ok: false, error: reason, deniedReason: reason);
      }
      arguments = {...arguments, 'id': pet.appId};
    }
    if (enableLifecycle && !entry.lifecycleInitialized) {
      entry.lifecycleInitialized = true;
      bool ownsCall() => !_disposed &&
          identical(_appProviders, providers) &&
          providers.activeAgentById(context.agentId) != null &&
          sessions.any((s) => s.id == context.sessionId && s.agentId == context.agentId) &&
          _sessionMessages[context.sessionId]?.contains(reply) == true &&
          entry.traceIndex < reply.toolChain.length &&
          reply.toolChain[entry.traceIndex].id == trace.id &&
          reply.toolChain[entry.traceIndex].callId == trace.callId;

      try {
        entry.lifecycle = providers.operitToolLifecycle?.begin(
          agentId: context.agentId,
          sessionId: context.sessionId,
          callId: trace.callId,
          tool: spec,
          arguments: trace._hasPrivateArguments ? const {} : arguments,
          ownsCall: ownsCall,
          record: (receipt) {
            if (!ownsCall()) return;
            final current = reply.toolChain[entry.traceIndex];
            final receipts = [...current.operitHooks, receipt]
              ..sort((a, b) {
                final stage = a.stage.index.compareTo(b.stage.index);
                if (stage != 0) return stage;
                final package = a.packageId.compareTo(b.packageId);
                return package == 0 ? a.hookId.compareTo(b.hookId) : package;
              });
            reply.toolChain[entry.traceIndex] = current.copyWith(
              operitHooks: List.unmodifiable(receipts),
            );
            _persistSafely();
            _notifySafely();
          },
        );
      } on Exception {
        return denied('无法读取工具生命周期授权，请重新发送。');
      }
    }
    final lifecycle = entry.lifecycle;
    if (lifecycle != null) _activeOperitToolHook = lifecycle;
    final linuxRun = spec.source == OxToolSource.operit && defaultTargetPlatform == TargetPlatform.linux
        ? OxOperitLinuxTrial() : null;
    if (linuxRun != null) _activeOperitRun = linuxRun;
    final usesDesktopControl = spec.source == OxToolSource.builtin &&
        const {OxBrowserTool.name, OxDesktopWindowTool.name}.contains(spec.name);
    final canCancel = usesDesktopControl || spec.source == OxToolSource.mcp ||
        (spec.source == OxToolSource.builtin &&
            (spec.name == OxPhoneDisplayTools.spec.name ||
                spec.name == 'shell_exec' ||
                OxProviderWebTool.names.contains(spec.name) ||
                spec.name == OxDeepSeekOcrTool.name));
    final toolCancellation = canCancel ? OxToolCancellation() : null;
    if (toolCancellation != null) {
      _activeCancellableToolCall = (reply: reply, cancellation: toolCancellation);
    }
    final replayId = entry.replayId;
    final memoryWrite =
        spec.source == OxToolSource.builtin && spec.name == 'memory_add';
    final publishesArtifact =
        spec.source == OxToolSource.builtin && spec.name == OxWorkspacePublish.name;
    final writesDiary =
        spec.source == OxToolSource.builtin &&
        (spec.name == OxAgentDiaryTool.name || spec.name == OxAgentDiaryTool.visibilityName);
    final readsDiary =
        spec.source == OxToolSource.builtin && spec.name == OxAgentDiaryTool.readName;
    final usesReading =
        spec.source == OxToolSource.builtin && spec.name == OxAgentReadingTool.name;
    final readsSkill =
        spec.source == OxToolSource.builtin && spec.name == OxSkillReadTool.name;
    final readsWorkspace = spec.source == OxToolSource.builtin &&
        OxWorkspaceDocumentTools.readNames.contains(spec.name);
    final usesAccount =
        spec.source == OxToolSource.builtin && spec.name == OxAgentAccountsTool.name;
    final readsDeviceUsage =
        spec.source == OxToolSource.builtin && spec.name == oxDeviceUsageToolName;
    final usesAgentActivity =
        spec.source == OxToolSource.builtin && _agentActivityTools.contains(spec.name);
    final usesMcpConnection =
        spec.source == OxToolSource.builtin && spec.name == OxMcpConnectTool.name;
    final needsCredential =
        spec.source == OxToolSource.builtin && spec.name == OxCredentialRequestTool.name;
    final usesChatEffect =
        spec.source == OxToolSource.builtin && spec.name == OxChatEffectTool.name;
    final previousWrites = <OxMemoryToolSources>[
      if (memoryWrite && replayId != null)
        for (final message in messagesOf(context.sessionId))
          if (!message.isUser && message.turnId == reply.turnId)
            for (final step in message.toolChain)
              if (step.memorySources case final sources?
                  when step.callId == replayId &&
                      step.toolName == 'memory_add' &&
                      step.mcpLabel.isEmpty &&
                      step.resolvedOutcome == OxToolCallOutcome.success)
                sources,
    ];
    try {
      return await providers.toolExecutor.execute(
        callId: trace.callId,
        toolName: trace.toolName,
        arguments: arguments,
        confirmed: confirmed,
        context: context,
        chatInvocation: OxProviderWebTool.names.contains(spec.name) || spec.name == OxDeepSeekOcrTool.name || usesIdentity || memoryWrite || publishesArtifact || writesDiary ||
                readsDiary || usesReading || readsSkill || readsWorkspace || usesAccount || readsDeviceUsage ||
                schedulesReminder || schedulesFollowUp || usesAgentActivity ||
                usesMcpConnection || needsCredential || usesChatEffect || usesDesktopControl ||
                spec.source == OxToolSource.builtin && spec.name == OxAgentContactTool.name ||
                assistantRequestId != null
            ? OxChatToolInvocation(
                turnId: reply.turnId,
                messageId: reply.id,
                callId: trace.callId,
                sourceMessageDigest: sourceMessageDigest,
                replayId: replayId,
                previousWrites: previousWrites,
                workflow: workflow,
                assistantRequestId: assistantRequestId,
                identityImages: identityImages,
                supportsToolImages: supportsToolImages,
                webProviderId: webProviderId,
                onDeviceUsageRead: readsDeviceUsage ? onDeviceUsageRead : null,
                sharedDiary: readsDiary ? sharedDiary : null,
                onReadingPage: usesReading ? onReadingPage : null,
                onSkillRead: readsSkill ? onSkillRead : null,
                onWorkspaceRead: readsWorkspace ? onWorkspaceRead : null,
                canDescribeChatEffect: readsSkill
                    ? () => _canDescribeChatEffect(providers, context, entry.chatEffect)
                    : null,
                requestMcpConnection: usesMcpConnection ? requestMcpConnection : null,
                requestCredential: needsCredential ? requestCredential : null,
                presentChatEffect: usesChatEffect ? presentChatEffect : null,
              )
            : null,
        linuxOperitRun: linuxRun,
        expectedRegistration: entry.registration,
        ownsCall: ownsExecution,
        cancellation: toolCancellation,
        lifecycle: lifecycle,
        requestUserAnswers: requestUserAnswers,
        onMcpElicitation: onMcpElicitation,
        onStarted: onStarted,
      );
    } catch (_) {
      lifecycle?.finish(success: false, error: '工具执行失败。', threw: true);
      rethrow;
    } finally {
      if (identical(_activeOperitRun, linuxRun)) _activeOperitRun = null;
      if (identical(_activeOperitToolHook, lifecycle)) _activeOperitToolHook = null;
      if (toolCancellation != null &&
          identical(_activeCancellableToolCall?.cancellation, toolCancellation)) {
        _activeCancellableToolCall = null;
      }
      if (_pendingMcpElicitation case final pending?
          when identical(pending._reply, reply) && identical(pending._entry, entry)) {
        _finishMcpElicitation(pending, OxChatMcpElicitationStatus.expired);
      }
    }
  }

  void _updateToolTraceOutcome(
    OxChatMessage reply,
    int traceIndex,
    OxToolExecutionResult r, {
    OxToolCallOutcome? explicitOutcome,
    int? durationMs,
  }) {
    if (traceIndex < 0 || traceIndex >= reply.toolChain.length) return;
    final old = reply.toolChain[traceIndex];
    final credentialSummary = r.ok ? old.credentialRequest?.status.label : null;
    final outcome =
        explicitOutcome ??
        (r.ok
            ? OxToolCallOutcome.success
            : (r.needsConfirmation
                  ? OxToolCallOutcome.pending
                  : (r.denied
                        ? OxToolCallOutcome.denied
                        : OxToolCallOutcome.failed)));
    reply.toolChain[traceIndex] = old.copyWith(
      memorySources: r.memorySources,
      workspaceArtifact: r.workspaceArtifact,
      followUpRuleId: r.followUpRuleId,
      argsSummary: old._hasPrivateArguments
          ? (r.needsConfirmation &&
                    (old.toolName == OxScheduleReminderTool.name ||
                        old.toolName == OxScheduleFollowUpTool.name) ? null : '')
          : r.workspaceArtifact == null
          ? null
          : jsonEncode({'name': r.workspaceArtifact!.path}),
      durationMs: outcome == OxToolCallOutcome.denied ? 0 : durationMs,
      outputSummary: r.needsConfirmation ? '' :
          old.toolName == OxMcpConnectTool.name && old.mcpLabel.isEmpty && r.ok
              ? _mcpProposalSummary(old.mcpConnection?.status)
              : (credentialSummary ?? r.traceOutput ?? (r.ok ? r.output : r.error)),
      success: r.ok,
      isError: outcome.isFailure,
      outcome: outcome,
    );
  }

  /// 解析工具参数 JSON 字符串，仅接受空串或合法 JSON 对象；
  /// 损坏 JSON 与非对象参数保留错误，不得转为空 Map 放行。
  ({Map<String, dynamic>? args, String? error}) _parseToolArguments(
    String raw,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (args: const <String, dynamic>{}, error: null);
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        return (args: decoded, error: null);
      }
      if (decoded is Map) {
        return (args: Map<String, dynamic>.from(decoded), error: null);
      }
      return (args: null, error: '工具参数必须是 JSON 对象，实际为 ${decoded.runtimeType}');
    } catch (e) {
      return (args: null, error: '工具参数 JSON 解析失败：$e');
    }
  }

  /// 停止当前轮次。
  ///
  /// SSE、图片生成和 Harness 共用取消入口。Harness 的取消句柄在建立连接之前就已
  /// 登记，因此建会话、等待响应头、正文空闲、持续正文与附件上传期间都能
  /// 立即停止。已收到的正文保留，本轮标记为中断。
  void stopStream() {
    if (_activeCompactToken case OxOperitSummaryRun run) {
      run.cancel();
      return;
    }
    _stopStream();
  }

  void _stopStream({
    OxChatMessage? onlyReply,
    bool preserveTerminalReplay = true,
  }) {
    _clearUserQuestion(onlyReply: onlyReply);
    _clearMcpConnection(onlyReply: onlyReply);
    _clearCredentialRequest(onlyReply: onlyReply);
    _clearMcpElicitation(onlyReply: onlyReply);
    final streamReply =
        onlyReply == null || identical(_streamingTarget, onlyReply)
        ? _streamingTarget
        : null;
    final harnessReply =
        onlyReply == null || identical(_harnessReply, onlyReply)
        ? _harnessReply
        : null;
    if (onlyReply == null || harnessReply != null) {
      _activeHarnessPrompt?.cancel();
    }
    _activeOperitRun?.cancel();
    if (onlyReply == null || streamReply != null) {
      _activeOperitToolHook?.cancel('工具调用已取消。');
    }
    final toolCall = _activeCancellableToolCall;
    if (toolCall != null && (onlyReply == null || identical(toolCall.reply, onlyReply))) {
      _activeCancellableToolCall = null;
      toolCall.cancellation.cancel();
    }
    _cancelContainerReplySave();
    streamReply?._endRequest();
    final harnessCall = _activeHarnessCall;
    final terminal = preserveTerminalReplay && harnessCall != null && harnessReply != null
        ? sessions.where((session) =>
            session.id == _harnessSessionId && session.usesDesktopSettings &&
            !session.usesUbuntuNativeSession).firstOrNull
        : null;
    final replay = _harnessReplay;
    final replayConfig = _replayConfig;
    final parked = terminal != null && _parkTerminalReplay(stopping: true);
    _forgetReplay(invalidate: !parked);
    _harnessActivityRun = null;
    _streamTimer?.cancel();
    final imageCall = _activeImageGeneration;
    _activeImageGeneration = null;
    // Harness 轮次：取消句柄会断开当前阶段的连接。
    // 准备阶段还没有句柄，因此同时清掉操作令牌——准备中的每个 await
    // 返回后会发现令牌已不属于自己，不会再发起请求。
    _activeHarnessCall = null;
    final cancelled = _activeOperationToken;
    if (cancelled != null && _harnessReply == null) {
      _cancelledOperations.add(cancelled);
    }
    _activeOperationToken = null;
    if (cancelled != null) _appProviders?.agentPresence.end(cancelled);
    _sendPreparation = null;
    // 压缩不在这里释放：远端压缩没有取消能力，仍在执行时必须保留
    // 进行中状态与互斥，否则第二次压缩会被放行。
    if (harnessReply != null && harnessReply.deliveryState == 'streaming') {
      harnessReply.deliveryState = 'interrupted';
      _closeHarnessApproval(harnessReply, null);
      if (terminal == null) {
        _markInFlightToolsCancelled(harnessReply);
      } else {
        harnessReply._closePendingToolResults();
      }
    }
    _harnessReply = null;
    _harnessSessionId = null;

    _activeStreamToken = null;
    if (streamReply != null) {
      streamReply.deliveryState = 'interrupted';
      if (streamReply.isImageGenerationReply) {
        streamReply._imageGenerationError = '图片生成已停止。';
      }
      _markInFlightToolsCancelled(streamReply);
    }
    if (onlyReply == null && streamingSessionId != null) {
      final list = _sessionMessages[streamingSessionId!];
      if (list != null &&
          list.isNotEmpty &&
          list.last.deliveryState == 'streaming') {
        list.last.deliveryState = 'interrupted';
        _markInFlightToolsCancelled(list.last);
      }
    }
    streamingSessionId = null;
    phase = OxStreamPhase.idle;
    _streamingTarget = null;
    _clearContentBlockBuffers();
    // 先结束本轮所有权，再断开连接；断流引发的同步收尾只读取已取消状态。
    _streamService.stop();
    imageCall?.cancel();
    if (terminal == null) {
      harnessCall?.cancel();
    } else {
      harnessReply!._terminalStop = _TerminalStopState.confirming;
      final stopped = _settleTerminalStop(
        terminal, harnessReply, harnessCall!, parked ? replay : null,
        replayConfig,
      );
      if (parked) terminal._terminalTurnDrain = stopped;
      unawaited(stopped);
    }
    // 停止时存储可能也不可写：写盘失败不应让停止本身抛出。
    final saved = _persistSafely();
    if (replay != null || terminal != null) _dirtyHarnessTerminal = !saved;
    _notifySafely();
  }

  Future<void> _settleTerminalStop(
    OxChatSessionMeta session,
    OxChatMessage reply,
    OxHarnessTurnHandle handle,
    OxHarnessReplay? replay,
    OxHarnessConnectionConfig? config,
  ) async {
    final result = await handle.stopWithReceipt();
    if (_disposed ||
        !sessions.contains(session) ||
        _sessionMessages[session.id]?.contains(reply) != true ||
        !reply.waitingForTerminalStop ||
        (replay != null && !identical(session._parkedTerminalReplay, replay))) {
      return;
    }
    reply._terminalStop = switch (result) {
      OxHarnessStopResult.accepted => _TerminalStopState.accepted,
      OxHarnessStopResult.alreadyFinished => _TerminalStopState.alreadyFinished,
      OxHarnessStopResult.interrupted => null,
      OxHarnessStopResult.notSubmitted => _TerminalStopState.beforeSubmit,
      OxHarnessStopResult.unconfirmed => _TerminalStopState.unconfirmed,
    };
    final interrupted = result == OxHarnessStopResult.interrupted;
    final discard = replay != null &&
        (result == OxHarnessStopResult.accepted ||
            result == OxHarnessStopResult.notSubmitted ||
            interrupted);
    if (discard) _discardParkedTerminalReplay(session);
    if (interrupted) {
      reply._hostTurnInterrupted = true;
      reply.harnessError = const OxHarnessTurnInterruptedException().message;
      _setSessionError(session.id, reply.harnessError);
    }
    final saved = _persistSafely();
    _dirtyHarnessTerminal = !saved;
    _notifySafely();
    if (discard && saved && config != null) {
      await _invalidateReplay(
        config,
        replay,
        interruptedNative: interrupted ? reply.nativeSession : null,
      );
    }
  }

  void _markInFlightToolsCancelled(OxChatMessage reply) {
    for (var i = 0; i < reply.toolChain.length; i++) {
      final trace = reply.toolChain[i];
      if (trace.resolvedOutcome == OxToolCallOutcome.pending &&
          trace.outputSummary.isEmpty) {
        reply.toolChain[i] = trace.copyWith(
          outputSummary: '已取消',
          success: false,
          isError: true,
          outcome: OxToolCallOutcome.cancelled,
        );
      }
    }
  }

  void _closeHarnessApproval(OxChatMessage reply, OxApprovalStatus? status) {
    if (_harnessApproval?.messageId != reply.id) return;
    _harnessApproval = null;
    reply.approvalStatus = status;
  }

  Future<void> _submitHarnessApproval(
    _HarnessPendingApproval approval,
    OxApprovalStatus status,
  ) async {
    if (approval.submitting) return;
    approval.submitting = true;
    approval.error = null;
    _notifySafely();
    try {
      await approval.submit(status == OxApprovalStatus.approved);
      if (!identical(_harnessApproval, approval)) return;
      if (_harnessReply case final reply?) {
        _closeHarnessApproval(reply, status);
        _persistSafely();
      }
    } catch (error) {
      approval.error = error is OxHarnessException
          ? error.message
          : '暂未收到审批回执，请重试。';
    } finally {
      approval.submitting = false;
      _notifySafely();
    }
  }

  void resolveApproval(String msgId, OxApprovalStatus status, {String? sessionId}) {
    final owner = sessionId == null
        ? activeSession
        : sessions.where((session) => session.id == sessionId).firstOrNull;
    if (owner == null) return;
    final list = _sessionMessages[owner.id];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == msgId);
    if (idx == -1) return;
    final msg = list[idx];
    if (msg.approvalStatus != OxApprovalStatus.pending) return;
    if (status == OxApprovalStatus.pending) return;

    final harnessApproval = _harnessApproval;
    if (harnessApproval?.messageId == msgId && _harnessSessionId == owner.id) {
      if (status == OxApprovalStatus.approved || status == OxApprovalStatus.rejected) {
        unawaited(_submitHarnessApproval(harnessApproval!, status));
      }
      return;
    }

    final pending = _pendingApprovals[msgId];
    if (pending == null) {
      if (msg.toolChain.any(
        (t) => t.resolvedOutcome == OxToolCallOutcome.pending,
      )) {
        final isRejected = status == OxApprovalStatus.rejected;
        msg.approvalStatus = isRejected
            ? OxApprovalStatus.rejected
            : OxApprovalStatus.timeout;
        for (var i = 0; i < msg.toolChain.length; i++) {
          final t = msg.toolChain[i];
          if (t.resolvedOutcome == OxToolCallOutcome.pending) {
            msg.toolChain[i] = t.copyWith(
              outputSummary: isRejected ? '用户拒绝执行' : '审批已过期',
              success: false,
              isError: true,
              outcome: isRejected
                  ? OxToolCallOutcome.rejected
                  : OxToolCallOutcome.timeout,
            );
          }
        }
        if (!isRejected) {
          lastErrorMessage = '该审批已过期，无法继续执行。';
        }
      } else {
        msg.approvalStatus = status;
      }
      _persistSafely();
      _notifySafely();
      return;
    }

    final hasNewerUserTurn = list.skip(idx + 1).any((m) => m.isUser);
    if (pending.conversation.pet?.active == false || pending.sessionId != owner.id ||
        pending.toolContext.agentId != owner.agentId ||
        _appProviders?.activeAgentById(pending.toolContext.agentId) == null ||
        hasNewerUserTurn) {
      _pendingApprovals.remove(msgId);
      final isRejected = status == OxApprovalStatus.rejected;
      msg.approvalStatus = isRejected
          ? OxApprovalStatus.rejected
          : OxApprovalStatus.timeout;
      if (pending.pendingIndex >= 0 &&
          pending.pendingIndex < pending.roundCalls.length) {
        final pendingEntry = pending.roundCalls[pending.pendingIndex];
        pendingEntry.lifecycle?.cancel(
          isRejected ? '用户拒绝执行' : '审批已过期',
          awaitingApproval: true,
        );
        if (msg.toolChain.length > pendingEntry.traceIndex &&
            msg.toolChain[pendingEntry.traceIndex].resolvedOutcome ==
                OxToolCallOutcome.pending) {
          _updateToolTraceOutcome(
            msg,
            pendingEntry.traceIndex,
            OxToolExecutionResult(
              callId: pendingEntry.trace.callId,
              toolName: pendingEntry.trace.toolName,
              ok: false,
              error: isRejected
                  ? '用户拒绝执行'
                  : '审批已过期',
            ),
            explicitOutcome: isRejected
                ? OxToolCallOutcome.rejected
                : OxToolCallOutcome.timeout,
          );
        }
      }
      if (!isRejected) {
        lastErrorMessage = '该审批已过期，无法继续执行。';
      }
      _persistSafely();
      _notifySafely();
      return;
    }

    if (_activeOperationToken != null || _activeCompactToken != null) {
      lastErrorMessage = _activeCompactToken != null
          ? '正在压缩上下文，请等待完成。'
          : '上一轮仍在进行，请等待结束或先停止。';
      _notifySafely();
      return;
    }

    _pendingApprovals.remove(msgId);
    msg.approvalStatus = status;
    unawaited(
      _resumeAfterApproval(
        pending,
        approved: status == OxApprovalStatus.approved,
      ),
    );
  }

  Future<void> _resumeAfterApproval(
    _PendingToolApproval pending, {
    required bool approved,
  }) async {
    final operation = Object();
    final reqToken = ++_streamTokenCounter;
    _activeOperationToken = operation;
    _activeStreamToken = reqToken;
    streamingSessionId = pending.sessionId;
    _streamingTarget = pending.reply;
    phase = OxStreamPhase.streaming;
    pending.reply.deliveryState = 'streaming';
    pending.reply._markAgentTaskStage(null);
    lastErrorMessage = null;

    var startIndex = pending.pendingIndex;
    var firstConfirmed = approved;
    final roundResults = List<OxToolExecutionResult>.of(pending.roundResults);

    if (!approved) {
      final rejectedEntry = pending.roundCalls[pending.pendingIndex];
      rejectedEntry.lifecycle?.cancel('用户拒绝执行', awaitingApproval: true);
      final rejectedResult = OxToolExecutionResult(
        callId: rejectedEntry.trace.callId,
        toolName: rejectedEntry.trace.toolName,
        ok: false,
        error: '用户拒绝执行',
        deniedReason: 'denied by user',
      );
      _updateToolTraceOutcome(
        pending.reply,
        rejectedEntry.traceIndex,
        rejectedResult,
        explicitOutcome: OxToolCallOutcome.rejected,
      );
      roundResults.add(rejectedResult);
      startIndex = pending.pendingIndex + 1;
      firstConfirmed = false;
    }

    _persistSafely();
    _notifySafely();

    final pet = pending.conversation.pet;
    _updatePetApproval(pending, OxPetDeliveryStatus.sending);
    final revoke = pet?.onRevoked;
    await _runSseLoopWithLifecycle(
      reply: pending.reply,
      endpoint: pending.endpoint,
      headers: pending.headers,
      model: pending.model,
      protocol: pending.protocol,
      requestOptions: pending.requestOptions,
      timeoutSec: pending.timeoutSec,
      conversation: pending.conversation,
      toolContext: pending.toolContext,
      operation: operation,
      reqToken: reqToken,
      initialRoundDepth: pending.roundDepth,
      skipInitialRequest: true,
      resumedRoundCalls: pending.roundCalls,
      resumedRoundResults: roundResults,
      resumedStartIndex: startIndex,
      resumedFirstConfirmed: firstConfirmed,
      resumedAssistantText: pending.roundAssistantText,
      resumedContentBlocks: pending.roundContentBlocks,
    );
    if (pet != null && pet.active) {
      final waiting = _pendingApprovals.containsKey(pending.reply.id);
      _updatePetApproval(pending, waiting ? OxPetDeliveryStatus.awaitingApproval :
          pending.reply.deliveryState == 'sent' ? OxPetDeliveryStatus.delivered : OxPetDeliveryStatus.unconfirmed);
      _appProviders?.persistNow();
      _notifySafely();
    }
    if (pet != null && !_pendingApprovals.containsKey(pending.reply.id) && identical(pet.onRevoked, revoke)) {
      pet.onRevoked = null;
    }
  }

  bool canEditMessage(OxChatMessage message) {
    if (message.imageGenerationRequest != null ||
        message.deliveryState == 'streaming' ||
        message.awaitingSegmentCommit) {
      return false;
    }
    final live = _liveWatchReplay;
    final replay = live?.owner == activeSessionId ? live : activeSession._parkedTerminalReplay;
    return replay == null ||
        !activeSession.usesDesktopSettings ||
        (replay.user != message.id && replay.reply != message.id);
  }

  void editMessage(String msgId, String newText) {
    final message = messages.where((row) => row.id == msgId).firstOrNull;
    if (message == null || !canEditMessage(message) || newText == message.text) {
      return;
    }
    final revised = newText.trim();
    if (revised.isEmpty || revised == message.text) return;
    if (message.isCardGreeting) message._greetingLocked = true;
    if (_quoteDrafts[activeSessionId]?.message == msgId) {
      _setQuote(activeSessionId, null);
    }
    message.replySegments = const [];
    message.text = revised;
    message.rawMarkdown = revised;
    _persistNow();
    notifyListeners();
  }

  _ReplyFork? _forkFor(OxChatSessionMeta session, OxChatMessage reply) {
    final fork = session._fork;
    if (fork == null ||
        fork.agent != session.agentId ||
        reply.isUser ||
        reply.turnId != fork.question) {
      return null;
    }
    return fork;
  }

  /// 同一问题的不同版本保留各自的会话、工具记录与后续消息。
  /// 旧存档只有正文版本时，仍按原顺序展示。
  List<OxReplyVersion> replyVersions(String messageId) {
    final current = messages.where((m) => m.id == messageId).firstOrNull;
    return current == null ? const [] : versionsForReply(current);
  }

  List<OxReplyVersion> versionsForReply(OxChatMessage current) {
    if (current.isUser || current.isImageGenerationReply) return const [];
    final session = activeSession;
    final origin = _forkFor(session, current);
    final rootSession = origin?.sourceSession ?? session.id;
    final rootReply = origin?.sourceReply ?? current.id;
    final versions = <OxReplyVersion>[];
    void add(String owner, OxChatMessage row) {
      final legacy = row.branches.length > 1;
      final selectedIndex = legacy
          ? row.branchIndex.clamp(0, row.branches.length - 1)
          : 0;
      for (var i = 0; i < (legacy ? row.branches.length : 1); i++) {
        final selectedText = i == selectedIndex;
        versions.add((
          agentId: session.agentId,
          sessionId: owner,
          messageId: row.id,
          legacyIndex: i,
          deliveryState: row.deliveryState,
          text: selectedText ? row.text : row.branches[i],
          selected: owner == session.id && row.id == current.id && selectedText,
        ));
      }
    }

    if (origin == null) {
      add(session.id, current);
    } else if (sessions.any(
      (s) => s.id == rootSession && s.agentId == session.agentId,
    )) {
      final original = messagesOf(rootSession)
          .where((m) => m.id == rootReply && !m.isUser)
          .firstOrNull;
      if (original != null) add(rootSession, original);
    }
    for (final sibling in sessions.reversed) {
      final fork = sibling._fork;
      if (fork == null ||
          sibling.agentId != session.agentId ||
          fork.agent != session.agentId ||
          fork.sourceSession != rootSession ||
          fork.sourceReply != rootReply) {
        continue;
      }
      final reply = sibling.id == session.id && origin != null
          ? current
          : messagesOf(sibling.id)
                .where((m) => !m.isUser && m.turnId == fork.question)
                .lastOrNull;
      if (reply != null) add(sibling.id, reply);
    }
    return versions;
  }

  bool canResendTerminalReply(OxChatMessage reply) =>
      activeSession.usesDesktopSettings &&
      activeSession._parkedTerminalReplay == null &&
      identical(messages.lastOrNull, reply) &&
      (reply.deliveryState == 'interrupted' || reply.deliveryState == 'failed') &&
      reply._terminalRetryReady &&
      !reply.hostTurnInterrupted &&
      !reply.terminalWaitEnded &&
      reply.terminalStopLabel == null;

  Future<bool> regenerateMessage(String msgId) async {
    if (multiSelect) return false;
    final idx = messages.indexWhere(
      (m) => m.id == msgId && !m.isUser && m.isModelHistory,
    );
    if (idx < 0) return false;
    final source = activeSession;
    final target = messages[idx];
    bool reject(String reason) {
      _setSessionError(source.id, reason);
      _notifySafely();
      return false;
    }

    if (source._parkedTerminalReplay?.reply == msgId) {
      return reject(_terminalReplayPendingMessage);
    }
    if (_activeOperationToken != null ||
        _activeCompactToken != null ||
        target.deliveryState == 'streaming') {
      return reject('当前请求结束后可重新生成。');
    }
    final questionIndex = messages
        .take(idx)
        .toList()
        .lastIndexWhere(
          (m) => m.isUser && m.isModelHistory && (target.turnId.isEmpty || target.turnId == m.id),
        );
    if (questionIndex < 0) return reject('这条回复的原始提问已移除。');
    if (messages[questionIndex].inputSource == OxChatInputSource.desktopPet) {
      return reject('请打开陪伴并重新互动。');
    }
    if (messages[questionIndex].attachments.any(
      (a) => !a.hasLocalFile || !File(a.path).existsSync(),
    )) {
      return reject('原提问的附件已不可读取，请重新添加附件后发送。');
    }

    if (canResendTerminalReply(target)) {
      final question = messages[questionIndex];
      return _sendConfiguredMessage(question.text, retry: question);
    }

    final originalFork = _forkFor(source, target);
    final id = _allocateSessionId();
    final history = <OxChatMessage>[];
    final ids = <String, String>{};
    for (var i = 0; i <= questionIndex; i++) {
      final row = messages[i];
      final newId = '${id}_$i';
      final clone = OxChatMessage.fromJson({
        ...row.toJson(includeHarnessMemoryReceipt: false),
        'id': newId,
        'turnId': ids[row.turnId] ?? '',
      });
      clone._activitySource = row._activitySource ?? (source.id, row.id);
      ids[row.id] = newId;
      if (clone.approvalStatus == OxApprovalStatus.pending) {
        clone.approvalStatus = OxApprovalStatus.timeout;
      }
      clone._closePendingToolResults();
      history.add(clone);
    }
    final question = history.last;
    final rootSession = originalFork?.sourceSession ?? source.id;
    final rootTitle = sessions
        .where((s) => s.id == rootSession && s.agentId == source.agentId)
        .firstOrNull
        ?.title;
    final fork =
        OxChatSessionMeta(
            id: id,
            title: rootTitle ?? source.title,
            agentId: source.agentId,
            modelOverride: source.modelOverride,
            providerOverride: source.providerOverride,
            updatedAt: DateTime.now().toUtc().toIso8601String(),
          )
          .._projectBinding = source._projectBinding
          .._namedDesktopProfileHistory = source._protectsNamedDesktopHistory
          .._fork = _ReplyFork(
            source.agentId,
            rootSession,
            originalFork?.sourceReply ?? target.id,
            question.id,
          );
    sessions.insert(0, fork);
    _sessionMessages[id] = history;
    activeSessionId = id;
    _rememberBranchFamilySelection(fork);
    highlightedMessageId = null;
    _messageRevealQuery = null;
    _messageRevealPreferContext = false;
    multiSelect = false;
    selectedIds.clear();
    // 发送路径将分支、历史快照和新回复一并落盘。原对话的草稿、附件和工具授权留在原处。
    final sent = await _sendConfiguredMessage(question.text, retry: question);
    if (!sent && history.lastOrNull == question && sessions.contains(fork)) {
      final reason = _sessionErrors.remove(id)?.message ?? '无法为当前 Agent 生成回复。';
      sessions.remove(fork);
      _sessionMessages.remove(id);
      if (activeSessionId == id && sessions.contains(source)) {
        activeSessionId = source.id;
      }
      if (!sessions.any((s) => s.id == activeSessionId)) {
        activeSessionId = sessions.first.id;
      }
      if (sessions.contains(source)) _setSessionError(source.id, reason);
      _persistSafely();
      _notifySafely();
    }
    return sent;
  }

  bool selectReplyVersion(
    String owner,
    String messageId,
    OxReplyVersion version,
  ) {
    if (activeSessionId != owner || activeSession.agentId != version.agentId) {
      return false;
    }
    final available = replyVersions(messageId).any(
      (v) =>
          v.sessionId == version.sessionId &&
          v.messageId == version.messageId &&
          v.legacyIndex == version.legacyIndex,
    );
    if (!available) return false;
    switchSession(version.sessionId);
    final row = messages.firstWhere((m) => m.id == version.messageId);
    if (row.branches.length > 1 && row.branchIndex != version.legacyIndex) {
      row.branchIndex = version.legacyIndex;
      row.replySegments = const [];
      row.text = row.branches[version.legacyIndex];
      row.rawMarkdown = row.text;
      _persistNow();
    }
    revealMessage(row.id, preferContext: true);
    return true;
  }

  void selectBranch(String msgId, int index) {
    final versions = replyVersions(msgId);
    if (index < 0 || index >= versions.length) return;
    selectReplyVersion(activeSessionId, msgId, versions[index]);
  }

  /// A turn also belongs to its question, even while showing another chat.
  String? replyStoppedByDeleting(Set<String> ids) {
    final reply = _streamingTarget ?? _harnessReply;
    if (streamingSessionId == activeSessionId &&
        reply != null &&
        (ids.contains(reply.id) || ids.contains(reply.turnId))) {
      return reply.id;
    }
    for (final replay in [_liveWatchReplay, activeSession._parkedTerminalReplay]) {
      if (replay != null &&
          replay.owner == activeSessionId &&
          (ids.contains(replay.user) || ids.contains(replay.reply))) {
        return replay.reply;
      }
    }
    return null;
  }

  void _stopDeletedTurn(Set<String> ids) {
    final parked = activeSession._parkedTerminalReplay;
    if (parked != null && (ids.contains(parked.user) || ids.contains(parked.reply))) {
      _discardParkedTerminalReplay(activeSession);
    }
    // Invalidate request ownership before removing its target. A late frame
    // must not revive it or release a newer operation's send slot.
    if (replyStoppedByDeleting(ids) != null) {
      _stopStream(preserveTerminalReplay: false);
    }
  }

  void _discardParkedTerminalReplay(
    OxChatSessionMeta session, {
    bool endWaiting = false,
  }) {
    final replay = session._parkedTerminalReplay;
    if (replay == null) return;
    final reply = _savedReplayReply(replay);
    final previousError = reply?.harnessError;
    session._parkedTerminalReplay = null;
    if (reply != null) {
      reply.harnessError = '';
      if (endWaiting) reply._terminalWaitEnded = true;
    }
    if (endWaiting && !_persistDesktopChat()) {
      session._parkedTerminalReplay = replay;
      if (reply != null) {
        reply.harnessError = previousError!;
        reply._terminalWaitEnded = false;
      }
      throw const OxHarnessException('无法保存这条回复的等待状态，请重试。');
    }
    session._terminalTurnDrain = null;
    _forgetFinishedWatch((replay.owner, replay.reply));
    final error = _sessionErrors[session.id]?.message;
    if (error == previousError || error == _terminalReplayPendingMessage) {
      _sessionErrors.remove(session.id);
    }
  }

  void deleteMessage(String msgId) => _deleteMessages({msgId});

  void _deleteMessages(Set<String> ids, {bool batch = false}) {
    final session = activeSession;
    final rows = messages;
    _stopDeletedTurn(ids);
    rows.removeWhere((m) => ids.contains(m.id));
    if (identical(activeSession, session)) {
      selectedIds.removeAll(ids);
      if (batch) multiSelect = false;
    }
    _discardInvalidQuotes();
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

  void deleteSelected() => _deleteMessages(selectedIds.toSet(), batch: true);

  void highlightMessage(String? msgId) {
    highlightedMessageId = msgId;
    _messageRevealQuery = null;
    _messageRevealPreferContext = false;
    notifyListeners();
  }

  void revealMessage(
    String msgId, {
    String? query,
    bool preferContext = false,
  }) {
    if (!messages.any((message) => message.id == msgId)) return;
    final term = query?.trim();
    _messageRevealEpoch += 1;
    highlightedMessageId = msgId;
    _messageRevealQuery = term?.isNotEmpty == true ? term : null;
    _messageRevealPreferContext = preferContext;
    notifyListeners();
  }

  OxChatTranscript captureTranscript({bool selectedOnly = false}) =>
      OxChatTranscript(activeSession.title, [
        for (final message in messages)
          if (!selectedOnly || selectedIds.contains(message.id))
            (
              id: message.id, user: message.isUser, summary: message.isTranscriptSummary,
              authorId: message.cardGreeting?.agentId ?? '',
              author: message.cardGreeting?.name ?? message.sourceAuthorLabel ?? '',
              sourceAuthor: message.transcriptAuthor,
              timestampMs: message.createdAtMs,
              timestamp: message.timestampLabel,
              tokens: message.inputTokens + message.outputTokens,
              markdown: message.rawMarkdown, text: message.text,
            ),
      ]);

  String exportMessages(OxExportFormat format, {bool selectedOnly = false}) =>
      captureTranscript(selectedOnly: selectedOnly).chunks(format).join();

  @override
  void dispose() {
    _assistantReply?.dispose();
    _streamPaint?.cancel();
    _cancelChatFeedbackProbe();
    if (_activeCompactToken case OxOperitSummaryRun run) run.cancel();
    _activeHarnessPrompt?.cancel();
    _activeOperitRun?.cancel();
    _activeOperitToolHook?.cancel('工具调用已取消。');
    _activeCancellableToolCall?.cancellation.cancel();
    _activeCancellableToolCall = null;
    _clearUserQuestion();
    _clearMcpConnection();
    _clearCredentialRequest();
    _clearMcpElicitation();
    _nativeHistoryCall?.cancel();
    _disposed = true;
    _appProviders?.unbindChatMemory(this);
    for (final item in _finishedWatches.values) {
      item.timer.cancel();
    }
    _finishedWatches.clear();
    _watchCodes.clear();
    _appProviders?.removeListener(_checkPetAgents);
    _appProviders?.removeListener(_checkPendingUserQuestion);
    _appProviders?.removeListener(_checkPendingMcpConnection);
    _appProviders?.removeListener(_checkPendingCredentialRequest);
    _appProviders?.removeListener(_checkPendingMcpElicitation);
    _appProviders?.removeListener(_syncAgentTaskActivity);
    _appProviders?.removeListener(_syncAgentRequests);
    for (final pending in _pendingApprovals.values) {
      pending.conversation.pet?.onRevoked = null;
    }
    _streamTimer?.cancel();
    _streamService.stop();
    _activeImageGeneration?.cancel();
    _activeImageGeneration = null;
    if (_draftPersistTimer?.isActive == true ||
        _harnessReplay != null ||
        _containerReplySave != null ||
        _dirtyHarnessTerminal ||
        _uncommittedReplies.isNotEmpty) {
      checkpointActiveReply();
    }
    _draftPersistTimer?.cancel();
    _cancelContainerReplySave();
    if (_harnessReplay != null) {
      _activeHarnessCall?.detach();
    } else {
      _activeHarnessCall?.cancel();
    }
    _forgetReplay();
    _activeHarnessCall = null;
    _harnessApproval = null;
    _pendingApprovals.clear();
    _appProviders?.agentPresence.updateRequests(this, const []);
    _appProviders?.agentPresence.updateRemoteTasks(this, const []);
    _appProviders?.agentPresence.updateConversationTasks(this, const []);
    final cancelled = _activeOperationToken;
    if (cancelled != null) _cancelledOperations.add(cancelled);
    _activeOperationToken = null;
    if (cancelled != null) _appProviders?.agentPresence.end(cancelled);
    _activeCompactToken = null;
    _activeCompactOwner = null;
    _layoutRevision.dispose();
    _replyRevision.dispose();
    super.dispose();
  }
}

class _InlineThinkTagSplitter {
  static const _openTag = '<think>';
  static const _closeTag = '</think>';

  final _pending = StringBuffer();
  bool _inThink = false;
  bool _sawNonWhitespaceText = false;
  bool _stripLeadingAfterClose = false;
  bool _inFence = false;

  ({String thinking, String text}) add(String chunk) {
    _pending.write(chunk);
    return _drain(flushAll: false);
  }

  ({String thinking, String text}) flush() => _drain(flushAll: true);

  ({String thinking, String text}) _drain({required bool flushAll}) {
    final thinkOut = StringBuffer();
    final textOut = StringBuffer();
    var buf = _pending.toString();
    _pending.clear();

    while (buf.isNotEmpty) {
      if (_inThink) {
        final closeIdx = buf.indexOf(_closeTag);
        if (closeIdx >= 0) {
          if (closeIdx > 0) thinkOut.write(buf.substring(0, closeIdx));
          buf = buf.substring(closeIdx + _closeTag.length);
          _inThink = false;
          _stripLeadingAfterClose = true;
          continue;
        }
        if (!flushAll) {
          final hold = _partialSuffixLength(buf, _closeTag);
          if (hold > 0) {
            thinkOut.write(buf.substring(0, buf.length - hold));
            _pending.write(buf.substring(buf.length - hold));
            buf = '';
            break;
          }
        }
        thinkOut.write(buf);
        buf = '';
        break;
      }

      if (_stripLeadingAfterClose) {
        final trimmed = buf.replaceFirst(RegExp(r'^[\r\n\t ]+'), '');
        if (trimmed.isEmpty) {
          buf = '';
          break;
        }
        buf = trimmed;
        _stripLeadingAfterClose = false;
      }

      if (!_inFence) {
        final openIdx = buf.indexOf(_openTag);
        if (openIdx >= 0) {
          final before = buf.substring(0, openIdx);
          if (!_sawNonWhitespaceText && before.trim().isEmpty) {
            _inThink = true;
            buf = buf.substring(openIdx + _openTag.length);
            continue;
          }
          if (!_containsFenceToggle(before)) {
            if (before.isNotEmpty) {
              _trackFenceAndText(before);
              textOut.write(before);
            }
            _inThink = true;
            buf = buf.substring(openIdx + _openTag.length);
            continue;
          }
        }
        if (!flushAll) {
          final hold = _partialSuffixLength(buf, _openTag);
          if (hold > 0) {
            final safe = buf.substring(0, buf.length - hold);
            if (safe.isNotEmpty) {
              _trackFenceAndText(safe);
              textOut.write(safe);
            }
            _pending.write(buf.substring(buf.length - hold));
            buf = '';
            break;
          }
        }
      }

      _trackFenceAndText(buf);
      textOut.write(buf);
      buf = '';
    }

    return (thinking: thinkOut.toString(), text: textOut.toString());
  }

  void _trackFenceAndText(String value) {
    if (value.trim().isNotEmpty) _sawNonWhitespaceText = true;
    var index = 0;
    while (true) {
      final hit = value.indexOf('```', index);
      if (hit < 0) break;
      _inFence = !_inFence;
      index = hit + 3;
    }
  }

  bool _containsFenceToggle(String value) => value.contains('```');

  static int _partialSuffixLength(String input, String tag) {
    final max = input.length < tag.length - 1 ? input.length : tag.length - 1;
    for (var len = max; len >= 1; len--) {
      if (input.endsWith(tag.substring(0, len))) return len;
    }
    return 0;
  }
}
