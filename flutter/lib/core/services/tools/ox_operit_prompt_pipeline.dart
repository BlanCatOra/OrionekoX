import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_input.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_preview.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_prompt.dart';

typedef OxOperitHistoryPreparation = List<Map<String, dynamic>> Function(
  List<Map<String, dynamic>> chatHistory,
);

typedef OxOperitInputText = ({
  String text,
  String Function(String) withAttachments,
});

typedef OxOperitProcessedInput = ({
  Map<String, dynamic> message,
  void Function() checkAuthorization,
});

typedef OxOperitTurnAuthorization = ({
  String agentId,
  String sessionId,
  List<OxOperitPromptGrant> grants,
  OxOperitPlanSession? plan,
  OxOperitThinkingGuidanceSession? thinkingGuidance,
});

typedef OxOperitPreparedHostContext = ({
  String system,
  void Function() checkCurrent,
  OxOperitPromptReceipt receipt,
});

class OxOperitPreparedMessages {
  const OxOperitPreparedMessages(
    this.messages,
    this.checkCurrent,
    this.receipt, {
    this.processedInput,
    this.tools,
  });
  final List<Map<String, dynamic>> messages;
  final void Function() checkCurrent;
  final OxOperitPromptReceipt? receipt;
  final OxOperitProcessedInput? processedInput;
  final OxOperitToolPromptResult? tools;
}

class OxOperitPromptPipeline {
  const OxOperitPromptPipeline(this.grants, this.runner);
  final OxOperitPromptGrants grants;
  final OxOperitPromptRunner runner;

  OxOperitTurnAuthorization captureAuthorization(String agentId, String sessionId) {
    final authorized = grants.forChat(agentId);
    return (
      agentId: agentId,
      sessionId: sessionId,
      grants: authorized,
      plan: grants.planSession(sessionId, authorized),
      thinkingGuidance: grants.thinkingGuidanceSession(sessionId, authorized),
    );
  }

  /// 组合由 Ox 提供给 CLI 的系统上下文。CLI 自己管理历史和工具。
  Future<OxOperitPreparedHostContext>? prepareHostContext({
    required String agentId,
    required String sessionId,
    required String system,
    required bool Function() ownsTurn,
    required OxOperitPromptCancellation cancellation,
  }) {
    final enabled = grants
        .forAgent(agentId, family: OxOperitPromptFamily.compose)
        .where(
          (grant) => grant.hook != OxOperitPlanSession.composeHook ||
              runner.store.find(grant.packageKey)?.package.id !=
                  OxOperitPlanSession.packageId,
        )
        .toList();
    if (enabled.isEmpty) return null;
    return _prepare(
      enabled,
      sessionId,
      '',
      [if (system.isNotEmpty) {'role': 'system', 'content': system}],
      const [],
      ownsTurn,
      null,
      recordReceipt: true,
      rewrittenFrom: Expando(),
      cancellation: cancellation,
      thinkingGuidance: grants.thinkingGuidanceSession(sessionId, enabled),
      hostContext: true,
    ).then((prepared) => (
      system: prepared.messages.singleOrNull?['content'] as String? ?? '',
      checkCurrent: prepared.checkCurrent,
      receipt: prepared.receipt!,
    ));
  }

  /// 没有启用预处理的 Agent 直接使用原有发送路径。
  Future<OxOperitPreparedMessages>? prepare({
    required String agentId,
    required String sessionId,
    required String model,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    required bool Function() ownsTurn,
    List<Map<String, dynamic>>? chatHistory,
    OxOperitInputText? currentInput,
    OxOperitHistoryPreparation? prepareHistory,
    bool separateCurrentInput = false,
    bool recordReceipt = false,
    OxPromptTextReplacement? onTextReplaced,
    OxOperitPromptCancellation? cancellation,
    OxOperitTurnAuthorization? authorization,
  }) {
    final scope = authorization ?? captureAuthorization(agentId, sessionId);
    if (scope.agentId != agentId || scope.sessionId != sessionId) {
      throw const FormatException('对话预处理授权与当前会话不符。');
    }
    final enabled = _applicableGrants(
      scope.grants,
      hasCurrentInput:
          separateCurrentInput &&
          (chatHistory ?? messages).lastOrNull?['role'] == 'user',
      hasTools: tools.isNotEmpty,
    );
    if (enabled.isEmpty) return null;
    return _prepare(
      enabled,
      sessionId,
      model,
      messages,
      tools,
      ownsTurn,
      onTextReplaced,
      chatHistory: chatHistory,
      currentInput: currentInput,
      prepareHistory: prepareHistory,
      separateCurrentInput: separateCurrentInput,
      rewrittenFrom: recordReceipt ? Expando() : null,
      recordReceipt: recordReceipt,
      cancellation: cancellation,
      plan: scope.plan,
      thinkingGuidance: scope.thinkingGuidance,
    );
  }

  /// 用所选包的当前授权处理用户填写的样本。
  Future<OxOperitPromptPreview> preview({
    required String agentId,
    required OxInstalledOperitPackage installed,
    required OxOperitPromptSample sample,
    required String defaultModel,
    required bool Function() ownsPreview,
    required OxOperitPromptCancellation cancellation,
    bool planMode = false,
  }) async {
    bool current() => !cancellation.cancelled && ownsPreview();
    if (!current()) throw const FormatException('预处理试跑已取消。');
    runner.store.currentInstallation(installed);
    final enabled = grants
        .forInstallation(agentId, installed)
        .where((grant) => grant.family.isChatPrompt)
        .toList();
    if (enabled.isEmpty) {
      throw const FormatException('请先为所选 Agent 授权此工具包的预处理项。');
    }
    final planGrants = [
      if (planMode)
        for (final grant in enabled)
          if (OxOperitPlanSession.requiredHooks.contains(grant.hook)) grant,
    ];
    if (planMode &&
        !OxOperitPlanSession.canPreview(
          installed,
          planGrants.map((grant) => grant.hook),
        )) {
      throw const FormatException('请核对计划模式工具包和两项预处理授权。');
    }
    final rewrites = Expando<Map<String, dynamic>>();
    final prepared = await _prepare(
      _applicableGrants(
        enabled,
        hasCurrentInput: sample.messages.last['role'] == 'user',
        hasTools: sample.tools.isNotEmpty,
      ),
      'ox-preview',
      sample.model ?? defaultModel,
      sample.messages,
      sample.tools,
      current,
      null,
      separateCurrentInput: true,
      rewrittenFrom: rewrites,
      cancellation: cancellation,
      trialPlanGrants: planGrants,
    );
    prepared.checkCurrent();
    return OxOperitPromptPreview(
      sample.messages,
      prepared.messages,
      rewrites,
      tools: prepared.tools,
    );
  }

  static List<OxOperitPromptGrant> _applicableGrants(
    List<OxOperitPromptGrant> enabled, {
    required bool hasCurrentInput,
    required bool hasTools,
  }) => [
    for (final grant in enabled)
      if (grant.family.isChatPrompt &&
          (hasCurrentInput || grant.family != OxOperitPromptFamily.input) &&
          (hasTools || grant.family != OxOperitPromptFamily.toolCompose))
        grant,
  ];

  Future<OxOperitPreparedMessages> _prepare(
    List<OxOperitPromptGrant> enabled,
    String sessionId,
    String model,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
    bool Function() ownsTurn,
    OxPromptTextReplacement? onTextReplaced, {
    List<Map<String, dynamic>>? chatHistory,
    OxOperitInputText? currentInput,
    OxOperitHistoryPreparation? prepareHistory,
    bool separateCurrentInput = false,
    Expando<Map<String, dynamic>>? rewrittenFrom,
    bool recordReceipt = false,
    OxOperitPromptCancellation? cancellation,
    OxOperitPlanSession? plan,
    OxOperitThinkingGuidanceSession? thinkingGuidance,
    List<OxOperitPromptGrant> trialPlanGrants = const [],
    bool hostContext = false,
  }) async {
    final languageTag = runner.languageTag;
    // Operit 的双语提示词在中文以外的语言下使用英文。
    final useEnglish = !languageTag.toLowerCase().startsWith('zh');
    final modules = <String, OxOperitPromptModule>{};
    final installations = <String, OxInstalledOperitPackage>{};
    // 计划模式试跑在没有样本工具时仍需核对两项回调授权。
    final authorized = trialPlanGrants.isEmpty
        ? enabled
        : {...enabled, ...trialPlanGrants};
    bool seedsPlan(OxOperitPromptGrant grant) =>
        plan?.seeds(grant) == true || trialPlanGrants.contains(grant);

    void checkAuthorization(Iterable<OxOperitPromptGrant> snapshot) {
      if (snapshot.any((grant) => !grants.isCurrent(grant))) {
        throw const FormatException('对话预处理授权已更改，请重试。');
      }
      for (final key in snapshot.map((grant) => grant.packageKey).toSet()) {
        if (installations[key] case final installed?) {
          runner.ensureInstallationCurrent(installed);
        }
      }
    }

    void checkCurrent() {
      if (cancellation?.cancelled == true) {
        throw const FormatException('对话预处理已停止。');
      }
      if (!ownsTurn()) throw const FormatException('本轮对话已结束');
      checkAuthorization(authorized);
      plan?.checkCurrent();
      thinkingGuidance?.checkCurrent();
    }

    for (final grant in enabled) {
      if (modules.containsKey(grant.packageKey)) continue;
      checkCurrent();
      final installed = runner.store.find(grant.packageKey);
      if (installed == null ||
          installed.installation != grant.installation ||
          installed.sourceDigest != grant.sourceDigest) {
        throw const FormatException('预处理工具包已更改，请检查授权');
      }
      final module = await runner.open(installed);
      if (module == null) throw const FormatException('工具包缺少已启用的预处理入口');
      modules[grant.packageKey] = module;
      installations[grant.packageKey] = module.installed;
      checkCurrent();
    }
    final ordered = [...enabled]
      ..sort((a, b) {
        final families = a.family.index.compareTo(b.family.index);
        if (families != 0) return families;
        final ids = modules[a.packageKey]!.installed.package.id.compareTo(
          modules[b.packageKey]!.installed.package.id,
        );
        return ids != 0 ? ids : a.hookId.compareTo(b.hookId);
      });
    Future<Object?> runHook(
      OxOperitPromptGrant grant,
      Map<String, dynamic> event,
    ) async {
      checkCurrent();
      final result = await runner.run(
        modules[grant.packageKey]!,
        {
          ...event,
          'eventPayload': {
            ...event['eventPayload'] as Map<String, dynamic>,
            'useEnglish': useEnglish,
          },
        },
        family: grant.family,
        checkCurrent: checkCurrent,
        cancellation: cancellation,
        planPrompt: seedsPlan(grant),
        thinkingGuidanceEnabled: thinkingGuidance?.seeds(grant) == true
            ? thinkingGuidance!.enabled
            : null,
        languageTag: languageTag,
      );
      checkCurrent();
      return result;
    }

    const inputFamily = OxOperitPromptFamily.input;
    const historyFamily = OxOperitPromptFamily.history;
    const composeFamily = OxOperitPromptFamily.compose;
    const toolComposeFamily = OxOperitPromptFamily.toolCompose;
    const finalizeFamily = OxOperitPromptFamily.finalize;
    final processHistory = ordered.any(
      (grant) => grant.family == historyFamily,
    );
    final rawMessages = chatHistory ?? messages;
    final inputGrants = ordered
        .where((grant) => grant.family == inputFamily)
        .toList();
    OxOperitProcessedInput? processedInput;
    String? rawInput;
    if (inputGrants.isNotEmpty) {
      final current = rawMessages.last;
      rawInput =
          currentInput?.text ??
          OxOperitPromptHistory.textContent(current['content']);
      final input = OxOperitPromptInput(sessionId, rawInput);
      for (final stage in inputFamily.stages) {
        for (final grant in inputGrants) {
          input.apply(
            await runHook(
              grant,
              input.event(
                stage: stage,
                packageId: modules[grant.packageKey]!.installed.package.id,
                hookId: grant.hookId,
              ),
            ),
          );
        }
      }
      if (input.processedInput != rawInput) {
        final updated = OxOperitPromptHistory.replaceText(
          current,
          currentInput?.withAttachments(input.processedInput) ??
              input.processedInput,
        );
        if (!identical(updated, current)) {
          rewrittenFrom?[updated] = current;
          processedInput = (
            message: updated,
            checkAuthorization: () => checkAuthorization(inputGrants),
          );
        }
      }
    }
    final inputMessages = processedInput == null
        ? rawMessages
        : [...rawMessages.take(rawMessages.length - 1), processedInput.message];
    var history = processHistory
        ? OxOperitPromptHistory.beforePreparation(
            inputMessages,
            separateCurrentInput: separateCurrentInput,
            rawInput: rawInput,
            onTextReplaced: onTextReplaced,
            rewrittenFrom: rewrittenFrom,
          )
        : OxOperitPromptHistory(
            messages,
            onTextReplaced: onTextReplaced,
            rewrittenFrom: rewrittenFrom,
          );

    String? composedPrompt;
    String? planPrompt;
    final composeMetadata = <String, dynamic>{};
    OxOperitToolPromptResult? composedTools;
    Future<void> dispatch(
      OxOperitPromptFamily family,
      String stage, {
      bool beforePreparation = false,
    }) async {
      for (final grant in ordered.where((grant) => grant.family == family)) {
        final module = modules[grant.packageKey]!;
        final result = await runHook(
          grant,
          history.event(
            stage: stage,
            sessionId: sessionId,
            hookId: grant.hookId,
            packageId: module.installed.package.id,
            model: model,
            tools: composedTools?.declarations ?? tools,
            family: family,
            composedPrompt: composedPrompt,
            composeMetadata: composeMetadata,
            beforePreparation: beforePreparation,
          ),
        );
        if (family == composeFamily) {
          final previous = composedPrompt ?? history.systemPrompt;
          switch (result) {
            case String prompt:
              composedPrompt = prompt;
            case Map<String, dynamic> mutation:
              if (mutation['systemPrompt'] case String prompt
                  when prompt.trim().isNotEmpty) {
                composedPrompt = prompt;
              }
              if (mutation['metadata'] case Map<String, dynamic> extra) {
                composeMetadata.addAll(extra);
              }
          }
          if (composedPrompt case final String prompt
              when seedsPlan(grant) && prompt != previous) {
            final base = previous.trim();
            final added = prompt.startsWith(base)
                ? prompt.substring(base.length).trim()
                : prompt.trim();
            if (added.isNotEmpty) planPrompt = added;
          }
        } else if (family != historyFamily || result is Map || result is List) {
          history = history.apply(result, beforePreparation: beforePreparation);
        }
      }
    }

    if (processHistory || processedInput != null) {
      if (processHistory) {
        await dispatch(
          historyFamily,
          historyFamily.stages.first,
          beforePreparation: true,
        );
      }
      final candidates = processHistory
          ? history.messagesForPreparation
          : inputMessages;
      final prepared = listEquals(candidates, rawMessages)
          ? messages
          : prepareHistory?.call(candidates) ?? candidates;
      if (rewrittenFrom != null &&
          !identical(prepared, messages) &&
          prepareHistory != null) {
        // 重新排版会创建新的提示词消息。回执沿用内容与角色相同的原始消息标识。
        final firstRows = Set<Map<String, dynamic>>.identity()
          ..addAll(rawMessages);
        final newRows = Set<Map<String, dynamic>>.identity()
          ..addAll(candidates);
        final frames = messages
            .where((row) => !firstRows.contains(row))
            .toList();
        for (final row in prepared) {
          if (newRows.contains(row)) continue;
          final index = frames.indexWhere((frame) => mapEquals(frame, row));
          if (index >= 0) rewrittenFrom[row] = frames.removeAt(index);
        }
      }
      history = processHistory
          ? history.withPreparedMessages(prepared)
          : OxOperitPromptHistory(
              prepared,
              rawInput: rawInput,
              onTextReplaced: onTextReplaced,
              rewrittenFrom: rewrittenFrom,
            );
    }
    if (ordered.any((grant) => grant.family == composeFamily)) {
      for (final (index, stage) in composeFamily.stages.indexed) {
        if (index > 0) composedPrompt ??= history.systemPrompt;
        await dispatch(composeFamily, stage);
      }
      if (hostContext && composedPrompt?.trim().isEmpty == true) {
        composedPrompt = '';
      }
      if (composedPrompt != history.systemPrompt) {
        history = history.apply(
          {'systemPrompt': composedPrompt},
          allowEmptySystemPrompt: true,
          allowEmptyMessages: hostContext,
        );
      }
    }
    if (processHistory) {
      await dispatch(historyFamily, historyFamily.stages.last);
    }
    final toolHooks = ordered.where(
      (grant) => grant.family == toolComposeFamily,
    );
    if (toolHooks.isNotEmpty) {
      final toolPrompt = OxOperitToolPrompt(tools);
      for (final grant in toolHooks) {
        try {
          toolPrompt.apply(
            await runHook(
              grant,
              toolPrompt.event(
                sessionId: sessionId,
                packageId: modules[grant.packageKey]!.installed.package.id,
                hookId: grant.hookId,
              ),
            ),
          );
        } on Exception {
          // 继续使用已组合的声明。授权和安装发生变化时终止本轮。
          checkCurrent();
          if (seedsPlan(grant)) rethrow;
          toolPrompt.failed++;
        }
      }
      if (plan?.enabled == true || trialPlanGrants.isNotEmpty) {
        toolPrompt.exclude(OxOperitPlanSession.restrictedTools);
      }
      composedTools = toolPrompt.result;
    }
    if (ordered.any((grant) => grant.family == finalizeFamily)) {
      for (final stage in finalizeFamily.stages) {
        await dispatch(finalizeFamily, stage);
      }
    }
    final addedPlan = planPrompt;
    final receipt = recordReceipt
        ? OxOperitPromptReceipt(
            ordered.map((grant) {
              final package = modules[grant.packageKey]!.installed.package;
              return (
                packageId: package.id,
                packageName: package.name,
                version: package.version,
                hookId: grant.hookId,
                family: grant.family,
              );
            }),
            OxOperitPromptPreview(
              messages,
              history.messages,
              rewrittenFrom!,
            ).changes,
            tools: composedTools?.changes,
            toolCatalog: hostContext
                ? null
                : (
                    sent: (composedTools?.declarations ?? tools)
                        .map(OxOperitToolPrompt.nameOf)
                        .whereType<String>()
                        .toList(),
                    removed: composedTools?.removedNames ?? const [],
                  ),
            planModeFingerprint:
                addedPlan != null && history.systemPrompt.contains(addedPlan)
                ? plan?.requestFingerprint
                : null,
          )
        : null;
    return OxOperitPreparedMessages(
      history.messages,
      checkCurrent,
      receipt,
      processedInput: processedInput,
      tools: composedTools,
    );
  }
}
