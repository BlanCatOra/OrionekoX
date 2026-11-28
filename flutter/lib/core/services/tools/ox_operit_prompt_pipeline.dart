import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_preview.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';

typedef OxOperitHistoryPreparation = List<Map<String, dynamic>> Function(
  List<Map<String, dynamic>> chatHistory,
);

class OxOperitPreparedMessages {
  const OxOperitPreparedMessages(
    this.messages,
    this.checkCurrent,
    this.receipt,
  );
  final List<Map<String, dynamic>> messages;
  final void Function() checkCurrent;
  final OxOperitPromptReceipt? receipt;
}

class OxOperitPromptPipeline {
  const OxOperitPromptPipeline(this.grants, this.runner);
  final OxOperitPromptGrants grants;
  final OxOperitPromptRunner runner;

  /// 没有启用预处理的 Agent 直接使用原有发送路径。
  Future<OxOperitPreparedMessages>? prepare({
    required String agentId,
    required String sessionId,
    required String model,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    required bool Function() ownsTurn,
    List<Map<String, dynamic>>? chatHistory,
    OxOperitHistoryPreparation? prepareHistory,
    bool separateCurrentInput = false,
    bool recordReceipt = false,
    OxPromptTextReplacement? onTextReplaced,
    OxOperitPromptCancellation? cancellation,
  }) {
    final enabled = grants.forAgent(agentId);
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
      prepareHistory: prepareHistory,
      separateCurrentInput: separateCurrentInput,
      rewrittenFrom: recordReceipt ? Expando() : null,
      recordReceipt: recordReceipt,
      cancellation: cancellation,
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
  }) async {
    bool current() => !cancellation.cancelled && ownsPreview();
    if (!current()) throw const FormatException('预处理试跑已取消。');
    runner.store.currentInstallation(installed);
    final enabled = grants.forInstallation(agentId, installed);
    if (enabled.isEmpty) {
      throw const FormatException('请先为所选 Agent 授权此工具包的预处理项。');
    }
    final rewrites = Expando<Map<String, dynamic>>();
    final prepared = await _prepare(
      enabled,
      'ox-preview',
      sample.model ?? defaultModel,
      sample.messages,
      sample.tools,
      current,
      null,
      separateCurrentInput: true,
      rewrittenFrom: rewrites,
      cancellation: cancellation,
    );
    prepared.checkCurrent();
    return OxOperitPromptPreview(sample.messages, prepared.messages, rewrites);
  }

  Future<OxOperitPreparedMessages> _prepare(
    List<OxOperitPromptGrant> enabled,
    String sessionId,
    String model,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
    bool Function() ownsTurn,
    OxPromptTextReplacement? onTextReplaced, {
    List<Map<String, dynamic>>? chatHistory,
    OxOperitHistoryPreparation? prepareHistory,
    bool separateCurrentInput = false,
    Expando<Map<String, dynamic>>? rewrittenFrom,
    bool recordReceipt = false,
    OxOperitPromptCancellation? cancellation,
  }) async {
    final modules = <String, OxOperitPromptModule>{};
    void checkCurrent() {
      if (cancellation?.cancelled == true) {
        throw const FormatException('对话预处理已停止。');
      }
      if (!ownsTurn()) throw const FormatException('本轮对话已结束');
      if (enabled.any((grant) => !grants.isCurrent(grant))) {
        throw const FormatException('对话预处理授权已更改，请重试。');
      }
      for (final module in modules.values) {
        runner.ensureCurrent(module);
      }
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
    const historyFamily = OxOperitPromptFamily.history;
    const composeFamily = OxOperitPromptFamily.compose;
    const finalizeFamily = OxOperitPromptFamily.finalize;
    final processHistory = ordered.any(
      (grant) => grant.family == historyFamily,
    );
    final rawMessages = chatHistory ?? messages;
    var history = processHistory
        ? OxOperitPromptHistory.beforePreparation(
            rawMessages,
            separateCurrentInput: separateCurrentInput,
            onTextReplaced: onTextReplaced,
            rewrittenFrom: rewrittenFrom,
          )
        : OxOperitPromptHistory(
            messages,
            onTextReplaced: onTextReplaced,
            rewrittenFrom: rewrittenFrom,
          );

    String? composedPrompt;
    final composeMetadata = <String, dynamic>{};
    Future<void> dispatch(
      OxOperitPromptFamily family,
      String stage, {
      bool beforePreparation = false,
    }) async {
      for (final grant in ordered.where((grant) => grant.family == family)) {
        checkCurrent();
        final module = modules[grant.packageKey]!;
        final result = await runner.run(
          module,
          history.event(
            stage: stage,
            sessionId: sessionId,
            hookId: grant.hookId,
            packageId: module.installed.package.id,
            model: model,
            tools: tools,
            family: family,
            composedPrompt: composedPrompt,
            composeMetadata: composeMetadata,
            beforePreparation: beforePreparation,
          ),
          family: family,
          checkCurrent: checkCurrent,
          cancellation: cancellation,
        );
        checkCurrent();
        if (family == composeFamily) {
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
        } else if (family != historyFamily || result is Map || result is List) {
          history = history.apply(result, beforePreparation: beforePreparation);
        }
      }
    }

    if (processHistory) {
      await dispatch(
        historyFamily,
        historyFamily.stages.first,
        beforePreparation: true,
      );
      final candidates = history.messagesForPreparation;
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
      history = history.withPreparedMessages(prepared);
    }
    if (ordered.any((grant) => grant.family == composeFamily)) {
      for (final (index, stage) in composeFamily.stages.indexed) {
        if (index > 0) composedPrompt ??= history.systemPrompt;
        await dispatch(composeFamily, stage);
      }
      if (composedPrompt != history.systemPrompt) {
        history = history.apply({
          'systemPrompt': composedPrompt,
        }, allowEmptySystemPrompt: true);
      }
    }
    if (processHistory) {
      await dispatch(historyFamily, historyFamily.stages.last);
    }
    if (ordered.any((grant) => grant.family == finalizeFamily)) {
      for (final stage in finalizeFamily.stages) {
        await dispatch(finalizeFamily, stage);
      }
    }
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
          )
        : null;
    return OxOperitPreparedMessages(history.messages, checkCurrent, receipt);
  }
}
