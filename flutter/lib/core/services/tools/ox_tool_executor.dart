import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import '../agents/ox_agent_presence.dart';
import '../agents/ox_agent_reading_store.dart';
import '../device_usage/ox_device_usage_sharing.dart';
import '../diary/ox_agent_diary_store.dart';
import '../attachments/ox_workspace_store.dart';
import '../ox_mcp_elicitation.dart';
import 'ox_agent_accounts_tool.dart';
import 'ox_agent_activity_tool.dart';
import 'ox_agent_diary_tool.dart';
import 'ox_agent_reading_tool.dart';
import 'ox_ask_user_question.dart';
import 'ox_chat_effect_tool.dart';
import 'ox_mcp_connect_tool.dart';
import 'ox_credential_request_tool.dart';
import 'ox_device_usage_tool.dart';
import 'ox_agent_contact_tool.dart';
import 'ox_schedule_reminder_tool.dart';
import 'ox_schedule_follow_up_tool.dart';
import 'ox_skill_read_tool.dart';
import 'ox_skill_store.dart';
import 'ox_local_tool_output.dart';
import 'ox_memory_tool_sources.dart';
import 'ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_lifecycle.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'ox_workspace_document_tools.dart';
import 'ox_workspace_publish.dart';

/// 发起工具调用的会话归属，由应用提供。
typedef OxToolContext = ({String agentId, String sessionId});

typedef OxSharedDiaryToolAccess = ({
  OxAgentDiaryShareScope scope,
  void Function(List<OxAgentDiarySharedEntry>) record,
});

/// API 对话提供的消息校验值、服务商调用标识和此前写入回执。
class OxChatToolInvocation {
  const OxChatToolInvocation({
    required this.turnId,
    required this.messageId,
    required this.callId,
    required this.sourceMessageDigest,
    required this.replayId,
    required this.previousWrites,
    required this.workflow,
    this.identityImages,
    this.supportsToolImages = false,
    this.webProviderId,
    this.onDeviceUsageRead,
    this.sharedDiary,
    this.onReadingPage,
    this.onSkillRead,
    this.onWorkspaceRead,
    this.canDescribeChatEffect,
    this.requestMcpConnection,
    this.requestCredential,
    this.presentChatEffect,
    this.assistantRequestId,
  });

  final String turnId;
  final String messageId;
  final String callId;
  final String sourceMessageDigest;
  final String? replayId;
  final Iterable<OxMemoryToolSources> previousWrites;
  final bool workflow;
  final String? webProviderId;
  /// 资料工具只可引用本轮用户消息中已经核验的图片。
  final List<({String path, int bytes, String sha256})>? identityImages;
  final bool supportsToolImages;
  final void Function(OxDeviceUsageRead)? onDeviceUsageRead;
  final OxSharedDiaryToolAccess? sharedDiary;
  final void Function(OxAgentReadingPage)? onReadingPage;
  final void Function(OxSkillEntry)? onSkillRead;
  final void Function(List<OxWorkspaceToolSource>)? onWorkspaceRead;
  final bool Function()? canDescribeChatEffect;
  final OxRequestMcpConnection? requestMcpConnection;
  final OxRequestCredential? requestCredential;
  final OxChatEffectPresenter? presentChatEffect;
  final String? assistantRequestId;
}

typedef OxOperitToolHandler = Future<String> Function(OxToolSpec spec, Map<String, dynamic> args,
    {OxOperitLinuxTrial? linuxRun, void Function()? checkCurrent});

typedef OxCancellableLocalToolHandler = Future<OxLocalToolOutput> Function(
  Map<String, dynamic> arguments,
  OxToolContext? context,
  OxToolCancellation? cancellation,
  void Function() checkCurrent,
  OxChatToolInvocation? invocation,
);

typedef OxInteractiveLocalToolHandler = Future<String> Function(
  Map<String, dynamic> arguments,
  OxToolContext context,
  OxRequestUserAnswers requestUserAnswers,
  void Function() checkCurrent,
);

enum OxUserQuestionOutcome {
  answered,
  cancelled,
  cancelledAfterAnswer;

  bool get hasAnswer => this != cancelled;
  bool get wasCancelled => this != answered;
  String get label => wasCancelled ? '提问已取消' : '已提交答复';
}

class OxToolCancellation {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get cancelled => _cancelled;

  set onCancel(void Function()? callback) {
    if (_cancelled) {
      callback?.call();
    } else {
      _onCancel = callback;
    }
  }

  void cancel() {
    _cancelled = true;
    final callback = _onCancel;
    _onCancel = null;
    callback?.call();
  }
}

class _ToolAuthorizationChanged implements Exception {
  const _ToolAuthorizationChanged(this.reason);
  final String reason;
}

/// 处理器已经执行并返回诊断信息，原样保留在本次调用的错误结果中。
class OxToolExecutionError implements Exception {
  const OxToolExecutionError(this.message, {this.image});
  final String message;
  final OxToolImage? image;

  @override
  String toString() => message;
}

/// 一次工具调用的结果。
class OxToolExecutionResult {
  const OxToolExecutionResult({
    required this.callId,
    required this.toolName,
    required this.ok,
    this.output = '',
    this.traceOutput,
    this.followUpRuleId,
    this.memorySources,
    this.image,
    this.workspaceArtifact,
    this.error = '',
    this.deniedReason = '',
    this.needsConfirmation = false,
    this.userQuestionOutcome,
  });

  /// 后端给出的稳定调用标识，用于把调用与结果配对。
  final String callId;

  final String toolName;

  /// 是否成功执行并拿到结果。
  final bool ok;

  /// 结果正文（成功时）。
  final String output;

  /// 本地记录摘要。模型消费完整的结果或错误。
  final String? traceOutput;
  final String? followUpRuleId;
  final OxMemoryToolSources? memorySources;
  final OxToolImage? image;
  final OxWorkspaceArtifactLink? workspaceArtifact;

  /// 失败原因（失败时）。
  final String error;

  /// 被策略拒绝时的原因；空表示未被拒绝。
  final String deniedReason;

  /// 是否需要用户确认后才能执行。
  final bool needsConfirmation;

  final OxUserQuestionOutcome? userQuestionOutcome;

  bool get denied => deniedReason.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'callId': callId,
        'toolName': toolName,
        'ok': ok,
        if (output.isNotEmpty) 'output': output,
        if (error.isNotEmpty) 'error': error,
        if (deniedReason.isNotEmpty) 'deniedReason': deniedReason,
        if (needsConfirmation) 'needsConfirmation': true,
      };
}

/// 工具执行链：把模型给出的工具调用接到真实执行上。
///
/// 职责边界：
/// - 策略判定（拒绝 / 需确认）用 [OxToolRegistry]，不自己维护一份规则
/// - MCP 工具走 [OxMcpChatTools.call]，真实 JSON-RPC
/// - 内置工具走注册表里登记的处理器
///
/// 不执行未登记的工具，也不把「找不到处理器」当成成功。
// 构造参数用公开名（registry / mcpService）而非私有字段名，
// 便于调用方阅读；初始化在初始化列表里完成。
// ignore_for_file: prefer_initializing_formals
class OxToolExecutor {
  OxToolExecutor({
    required OxToolRegistry registry,
    OxMcpChatTools? mcpTools,
    OxOperitToolHandler? operitHandler,
    this.agentDenyReason,
    this.agentPresence,
    this.phoneSystemApproval,
    this.autoApproveTool,
    this.mcpToolApproval,
  })  : _registry = registry,
        _mcp = mcpTools,
        _operit = operitHandler;

  final bool Function(String agentId, OxToolSpec tool, {String? sessionId})? autoApproveTool;
  final OxToolRegistry _registry;
  final OxAgentPresence? agentPresence;
  final String? Function(String toolName, OxToolContext? context)? agentDenyReason;
  final OxToolPolicy Function(String agentId, OxPhoneSystemApproval approval, {String? sessionId})?
  phoneSystemApproval;
  final OxToolPolicy Function(String agentId, OxToolSpec tool, {String? sessionId})? mcpToolApproval;
  final OxMcpChatTools? _mcp;
  final OxOperitToolHandler? _operit;

  /// 内置工具处理器：工具名 → 执行函数。
  final _handlers = <String, OxCancellableLocalToolHandler>{};
  final _interactiveHandlers = <String, OxInteractiveLocalToolHandler>{};

  bool hasBuiltinHandler(String name) =>
      _handlers.containsKey(name) || _interactiveHandlers.containsKey(name);

  bool requiresUserAnswers(OxToolSpec spec) =>
      spec.source == OxToolSource.builtin && _interactiveHandlers.containsKey(spec.name);

  /// 交互式工具由发起调用的聊天轮次提供答题入口。
  void registerInteractiveLocalHandler(
    String toolName,
    OxInteractiveLocalToolHandler handler,
  ) {
    _handlers.remove(toolName);
    _interactiveHandlers[toolName] = handler;
  }

  /// 登记一个内置工具处理器。
  void registerHandler(
    String toolName,
    Future<String> Function(Map<String, dynamic> args) handler,
  ) {
    registerContextHandler(toolName, (args, _) => handler(args));
  }

  void registerContextHandler(
    String toolName,
    Future<String> Function(Map<String, dynamic>, OxToolContext?) handler,
  ) {
    registerLocalHandler(toolName, (args, context) async =>
        (text: await handler(args, context), memorySources: null, image: null));
  }

  void registerLocalHandler(
    String toolName,
    Future<OxLocalToolOutput> Function(Map<String, dynamic>, OxToolContext?) handler,
  ) {
    registerCancellableLocalHandler(toolName, (args, context, _, _, _) => handler(args, context));
  }

  void registerCancellableLocalHandler(
    String toolName,
    OxCancellableLocalToolHandler handler,
  ) {
    _interactiveHandlers.remove(toolName);
    _handlers[toolName] = handler;
  }

  Future<List<Map<String, dynamic>>> listMcpTools({String? agentId}) async =>
      [for (final spec in _registry.tools)
        if (agentId != null && spec.source == OxToolSource.mcp && (_mcp?.available(spec, agentId) ?? false))
          spec.toJson()];

  /// 执行一次工具调用。
  ///
  /// 判定顺序有意义：
  /// 1. 工具未登记 → 直接失败，不猜测
  /// 2. 策略拒绝 → 返回拒绝原因，不执行
  /// 3. 需要确认且未获授权 → 返回待确认，不执行
  /// 4. 有内置处理器 → 走处理器
  /// 5. 否则走 MCP `tools/call`
  Future<OxToolExecutionResult> execute({
    required String callId,
    required String toolName,
    Map<String, dynamic> arguments = const <String, dynamic>{},
    bool confirmed = false,
    OxToolContext? context,
    OxChatToolInvocation? chatInvocation,
    OxOperitLinuxTrial? linuxOperitRun,
    OxToolRegistration? expectedRegistration,
    bool Function()? ownsCall,
    OxToolCancellation? cancellation,
    OxOperitToolInvocation? lifecycle,
    void Function()? onStarted,
    Future<OxUserQuestionnaireResponse> Function(
      OxUserQuestionnaire questions,
      void Function() checkCurrent,
    )? requestUserAnswers,
    OxMcpElicitationHandler? onMcpElicitation,
  }) async {
    OxToolExecutionResult denied(String reason, {bool checked = true}) {
      if (checked) lifecycle?.permission(false, reason: reason);
      return OxToolExecutionResult(
        callId: callId, toolName: toolName, ok: false, error: reason, deniedReason: reason,
      );
    }

    if (lifecycle != null) {
      final reason = await lifecycle.intercept();
      if (reason != null) return denied(reason, checked: false);
    }
    String? changedAuthorization() {
      if (cancellation?.cancelled == true || ownsCall?.call() == false) {
        return '本轮工具调用已结束';
      }
      try {
        lifecycle?.checkAuthorization();
      } on FormatException catch (e) {
        return e.message;
      }
      return null;
    }

    if (changedAuthorization() case final reason?) return denied(reason);
    final spec = _registry.byName(toolName);
    if (expectedRegistration != null && spec?.registration != expectedRegistration) {
      return denied('本轮请求中的工具已移除或更改');
    }
    if (spec == null) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: '工具未登记：$toolName',
      );
    }

    final deny = _registry.denyReason(toolName) ??
        agentDenyReason?.call(toolName, context);
    if (deny != null && deny.isNotEmpty) {
      return denied(deny);
    }

    if (spec.source == OxToolSource.mcp && (context == null || !(_mcp?.available(spec, context.agentId) ?? false))) {
      const reason = '此 Agent 没有可用的 MCP 连接';
      return denied(reason);
    }

    final interactive = spec.source == OxToolSource.builtin ? _interactiveHandlers[toolName] : null;
    if (interactive != null && (context == null || requestUserAnswers == null)) {
      return denied('当前入口无法接收结构化答复。');
    }
    final actionApproval = spec.source == OxToolSource.builtin &&
            spec.name == OxPhoneSystemTool.name && chatInvocation?.workflow != true
        ? OxPhoneSystemApproval.forAction(arguments['action'])
        : null;
    OxToolPolicy? readActionPolicy() {
      if (context == null) return null;
      if (spec.source == OxToolSource.mcp) {
        return mcpToolApproval?.call(context.agentId, spec, sessionId: context.sessionId);
      }
      if (actionApproval != null) {
        return phoneSystemApproval?.call(context.agentId, actionApproval, sessionId: context.sessionId);
      }
      if (spec.name == OxPhoneSystemTool.name || chatInvocation?.workflow == true) {
        return null;
      }
      return autoApproveTool?.call(context.agentId, spec, sessionId: context.sessionId) == true
          ? OxToolPolicy.auto
          : null;
    }
    final policyDenied = spec.source == OxToolSource.mcp
        ? '此 Agent 已停用该 MCP 工具。'
        : '此系统操作已设为「禁止」。';
    final actionPolicy = readActionPolicy();
    if (actionPolicy == OxToolPolicy.deny) {
      return denied(policyDenied);
    }
    if (!confirmed && actionPolicy != OxToolPolicy.auto &&
        _registry.needsConfirmation(toolName)) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        needsConfirmation: true,
        error: '需要用户确认后才能执行：$toolName',
      );
    }
    lifecycle?.permission(true);

    if (spec.source == OxToolSource.operit && _operit == null) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: 'Operit 工具执行环境未就绪',
      );
    }
    void checkCurrent({bool allowMissingTool = false}) {
      final live = _registry.byName(toolName);
      final removedAfterSend = live == null && allowMissingTool;
      final actionPolicy = readActionPolicy();
      final reason = changedAuthorization() ??
          (!removedAfterSend && live?.registration != spec.registration
              ? '本轮请求中的工具已移除或更改'
              : null) ??
          (removedAfterSend ? null : _registry.denyReason(toolName)) ??
          agentDenyReason?.call(toolName, context) ??
          (actionPolicy == OxToolPolicy.deny ? policyDenied : null) ??
          (!confirmed && actionPolicy != OxToolPolicy.auto && _registry.needsConfirmation(toolName)
              ? '工具授权已改为需要确认'
              : null);
      if (reason != null) throw _ToolAuthorizationChanged(reason);
    }
    final linuxRun = spec.source == OxToolSource.operit && defaultTargetPlatform == TargetPlatform.linux
        ? linuxOperitRun ?? OxOperitLinuxTrial() : linuxOperitRun;
    final handler = spec.source == OxToolSource.operit
        ? (
            Map<String, dynamic> args,
            OxToolContext? _,
            OxToolCancellation? _,
            void Function() _,
            OxChatToolInvocation? _,
          ) async => (
            text: await _operit!(spec, args, linuxRun: linuxRun, checkCurrent: checkCurrent),
            memorySources: null,
            image: null,
          )
        : _handlers[toolName];
    if ((handler != null || interactive != null) && spec.source != OxToolSource.mcp) {
      lifecycle?.started();
      final activityKind = spec.source == OxToolSource.builtin &&
              context != null && agentPresence != null
          ? switch (toolName) {
              OxWorkspacePublish.name => OxAgentActivityKind.publishing,
              OxAgentDiaryTool.name => OxAgentActivityKind.diary,
              'memory_add' => OxAgentActivityKind.memory,
              _ => null,
            }
          : null;
      final activity = activityKind == null ? null : Object();
      try {
        if (activity != null && activityKind != null && context != null) {
          checkCurrent();
          final invocation = chatInvocation;
          agentPresence!.beginActivity(
            activity,
            activityKind,
            agentId: context.agentId,
            task: invocation == null ? null : (
              agent: context.agentId,
              session: context.sessionId,
              turn: invocation.turnId,
              message: invocation.messageId,
            ),
          );
        }
        if (onStarted != null) {
          checkCurrent();
          onStarted();
        }
        OxUserQuestionOutcome? userQuestionOutcome;
        Future<OxUserQuestionnaireResponse> ask(OxUserQuestionnaire questions) async {
          checkCurrent();
          final response = await requestUserAnswers!(questions, checkCurrent);
          checkCurrent();
          userQuestionOutcome = response.answers != null
              ? OxUserQuestionOutcome.answered
              : (userQuestionOutcome?.hasAnswer == true
                    ? OxUserQuestionOutcome.cancelledAfterAnswer
                    : OxUserQuestionOutcome.cancelled);
          return response;
        }
        final out = interactive == null
            ? await handler!(arguments, context, cancellation, checkCurrent, chatInvocation)
            : (
                text: await interactive(arguments, context!, ask, checkCurrent),
                memorySources: null,
                image: null,
              );
        if (cancellation != null || interactive != null) checkCurrent();
        final artifact = spec.source == OxToolSource.builtin &&
                (toolName == OxWorkspacePublish.name || toolName == OxAgentActivityTool.shareName)
            ? OxWorkspaceArtifactLink.read(jsonDecode(out.text))
            : null;
        final diaryStatus =
            spec.source == OxToolSource.builtin && toolName == OxAgentDiaryTool.name
            ? (jsonDecode(out.text) as Map)['status']
            : null;
        final diaryRead = spec.source == OxToolSource.builtin &&
            toolName == OxAgentDiaryTool.readName
            ? (jsonDecode(out.text) as Map)['status']
            : null;
        final accountSummary =
            spec.source == OxToolSource.builtin && toolName == OxAgentAccountsTool.name
            ? OxAgentAccountsTool.traceSummary(out.text)
            : null;
        final diaryVisibility = spec.source == OxToolSource.builtin &&
                toolName == OxAgentDiaryTool.visibilityName
            ? switch ((jsonDecode(out.text) as Map)['status']) {
                'locked' => '已锁定日记',
                'unlocked' => '已公开日记',
                _ => '已查看日记目录',
              }
            : null;
        final usageRead = spec.source == OxToolSource.builtin && toolName == oxDeviceUsageToolName;
        final activityRead = spec.source == OxToolSource.builtin &&
            toolName == OxAgentActivityTool.name;
        final readingSummary = spec.source == OxToolSource.builtin &&
            toolName == OxAgentReadingTool.name
            ? OxAgentReadingTool.traceSummary(out.text)
            : null;
        final skillSummary = spec.source == OxToolSource.builtin &&
            toolName == OxSkillReadTool.name
            ? OxSkillReadTool.traceSummary(arguments['action'])
            : null;
        final workspaceSummary = spec.source == OxToolSource.builtin
            ? switch (toolName) {
                OxWorkspaceDocumentTools.searchName => '已检索工作区',
                'workspace_read' => '已处理工作区读取',
                _ => null,
              }
            : null;
        final reminderStatus = spec.source == OxToolSource.builtin &&
                toolName == OxScheduleReminderTool.name
            ? (jsonDecode(out.text) as Map)['status']
            : null;
        final followUp = spec.source == OxToolSource.builtin &&
                toolName == OxScheduleFollowUpTool.name
            ? jsonDecode(out.text) as Map
            : null;
        final followUpStatus = followUp?['status'];
        return OxToolExecutionResult(
          callId: callId,
          toolName: toolName,
          ok: true,
          output: out.text,
          memorySources: spec.source == OxToolSource.builtin ? out.memorySources : null,
          image: spec.source == OxToolSource.builtin ? out.image : null,
          workspaceArtifact: artifact,
          userQuestionOutcome: userQuestionOutcome,
          followUpRuleId: followUp?['id'] as String?,
          traceOutput: usageRead ? OxDeviceUsageTool.traceSummary
              : activityRead ? OxAgentActivityTool.traceSummary
              : diaryRead == 'read' || diaryRead == 'listed' ? OxAgentDiaryTool.readSummary
              : diaryRead == 'empty' ? '暂无可以读取的共享日记'
              : spec.source == OxToolSource.builtin && toolName == OxAgentContactTool.name
              ? OxAgentContactTool.summary(arguments['action'], out.text)
              : reminderStatus == 'scheduled' ? '已预约提醒'
              : reminderStatus == 'recorded' ? '提醒已有记录'
              : followUpStatus == 'scheduled' ? '已安排跟进'
              : followUpStatus == 'recorded' ? '跟进已有记录'
              : diaryVisibility ?? readingSummary ?? skillSummary ?? workspaceSummary ?? accountSummary ?? switch (diaryStatus) {
            'saved' => '已写入日记本',
            'removed' => '日记已移除',
            _ => artifact?.path ?? userQuestionOutcome?.label ?? out.image?.traceSummary ??
              (linuxRun?.usedConfiguration == true ? '已按授权传入包配置' : null),
          },
        );
      } on _ToolAuthorizationChanged catch (e) {
        lifecycle?.finish(success: false, error: e.reason, threw: true);
        return OxToolExecutionResult(callId: callId, toolName: toolName, ok: false,
            error: e.reason, deniedReason: e.reason);
      } catch (e) {
        final error = e is OxToolExecutionError ? e.message : '工具执行失败：$e';
        final image = e is OxToolExecutionError && spec.source == OxToolSource.builtin
            ? e.image : null;
        lifecycle?.finish(success: false, error: error, threw: true);
        return OxToolExecutionResult(
          callId: callId,
          toolName: toolName,
          ok: false,
          error: error,
          image: image,
          traceOutput: image?.traceSummary,
        );
      } finally {
        if (activity != null) agentPresence!.end(activity);
      }
    }

    if (spec.source != OxToolSource.mcp) {
      return OxToolExecutionResult(callId: callId, toolName: toolName, ok: false, error: '工具 $toolName 没有可用执行通道');
    }
    lifecycle?.started();
    final cancelled = cancellation == null ? null : Completer<void>();
    if (cancelled != null) cancellation!.onCancel = cancelled.complete;
    try {
      checkCurrent();
      onStarted?.call();
      final result = await _mcp!.call(
        spec,
        arguments,
        context!.agentId,
        onElicitation: onMcpElicitation,
        // 目录刷新可移除已发送调用的旧工具名。续问写入仍由 MCP 连接核对目录修订。
        checkCurrent: () => checkCurrent(allowMissingTool: true),
        cancelled: cancelled?.future,
      );
      return OxToolExecutionResult(callId: callId, toolName: toolName, ok: !result.isError,
        output: result.isError ? '' : result.content, error: result.isError ? 'MCP 工具报告错误：${result.content}' : '');
    } on _ToolAuthorizationChanged catch (e) {
      return denied(e.reason);
    } catch (e) {
      final error = 'MCP 调用失败：$e';
      lifecycle?.finish(success: false, error: error, threw: true);
      return OxToolExecutionResult(callId: callId, toolName: toolName, ok: false, error: error);
    } finally {
      cancellation?.onCancel = null;
    }
  }
}
