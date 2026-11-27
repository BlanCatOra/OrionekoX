import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_history.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';

class OxOperitPreparedMessages {
  const OxOperitPreparedMessages(this.messages, this.checkCurrent);
  final List<Map<String, dynamic>> messages;
  final void Function() checkCurrent;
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
    OxPromptTextReplacement? onTextReplaced,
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
    );
  }

  Future<OxOperitPreparedMessages> _prepare(
    List<OxOperitPromptGrant> enabled,
    String sessionId,
    String model,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
    bool Function() ownsTurn,
    OxPromptTextReplacement? onTextReplaced,
  ) async {
    final modules = <String, OxOperitPromptModule>{};
    void checkCurrent() {
      if (!ownsTurn()) throw const FormatException('本轮对话已结束');
      if (enabled.any((grant) => !grants.isCurrent(grant))) {
        throw const FormatException('对话预处理授权已更改，请重新发送');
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
        final ids = modules[a.packageKey]!.installed.package.id.compareTo(
          modules[b.packageKey]!.installed.package.id,
        );
        return ids != 0 ? ids : a.hookId.compareTo(b.hookId);
      });
    var history = OxOperitPromptHistory(
      messages,
      onTextReplaced: onTextReplaced,
    );
    for (final stage in ['before_finalize_prompt', 'before_send_to_model']) {
      for (final grant in ordered) {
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
          ),
          checkCurrent: checkCurrent,
        );
        checkCurrent();
        history = history.apply(result);
      }
    }
    return OxOperitPreparedMessages(history.messages, checkCurrent);
  }
}
