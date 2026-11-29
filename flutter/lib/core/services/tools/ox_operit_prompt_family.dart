const _historyStages = ['before_prepare_history', 'after_prepare_history'];
const _finalizeStages = ['before_finalize_prompt', 'before_send_to_model'];

enum OxOperitPromptFamily {
  input('输入处理', 'discoverInput', 'runInput', [
    'before_process',
    'after_process',
  ]),
  history('历史处理', 'discoverHistory', 'runHistory', _historyStages),
  compose('系统提示词组合', 'discoverCompose', 'runCompose', [
    'before_compose_system_prompt',
    'compose_system_prompt_sections',
    'after_compose_system_prompt',
  ]),
  toolCompose('工具提示词组合', 'discoverToolCompose', 'runToolCompose', [
    'filter_tool_call_tools',
  ]),
  finalize('发送前处理', 'discoverFinalize', 'runFinalize', _finalizeStages),
  summary('摘要生成', 'discoverSummary', 'runSummary', [
    'before_prepare_summary_prompt',
    'before_send_to_model',
    'after_generate_summary',
  ]),
  estimateHistory(
    '估算历史',
    'discoverEstimateHistory',
    'runEstimateHistory',
    _historyStages,
  ),
  estimateFinalize(
    '估算提示词',
    'discoverEstimateFinalize',
    'runEstimateFinalize',
    _finalizeStages,
  ),
  toolLifecycle('工具调用生命周期', 'discoverToolLifecycle', 'runToolLifecycle', []);

  const OxOperitPromptFamily(
    this.label,
    this.discoverMethod,
    this.runMethod,
    this.stages,
  );

  final String label, discoverMethod, runMethod;
  final List<String> stages;
  bool get isPrompt => this != toolLifecycle;
  bool get isEstimate => this == estimateHistory || this == estimateFinalize;
  bool get isChatPrompt => isPrompt && this != summary && !isEstimate;
}

typedef OxOperitPromptHookId = ({OxOperitPromptFamily family, String id});

Map<String, dynamic> oxOperitPromptEvent({
  required String stage,
  required String packageId,
  required String hookId,
  required Map<String, dynamic> payload,
}) => {
  'event': stage,
  'eventName': stage,
  'toolPkgId': packageId,
  'hookId': hookId,
  'timestampMs': DateTime.now().millisecondsSinceEpoch,
  'eventPayload': {'stage': stage, ...payload},
};

Map<String, dynamic>? oxOperitReadPromptTurn(Map<String, dynamic> turn) {
  final kind = turn['kind'];
  if (kind is! String) return null;
  final name = kind.trim().toUpperCase();
  if (!const {
    'SYSTEM',
    'USER',
    'ASSISTANT',
    'TOOL_CALL',
    'TOOL_RESULT',
    'SUMMARY',
  }.contains(name)) {
    return null;
  }
  final tool = turn['toolName'], metadata = turn['metadata'];
  return {
    'kind': name,
    'content': turn['content'] is String ? turn['content'] : '',
    'toolName': tool is String && tool.trim().isNotEmpty ? tool : null,
    'metadata': metadata is Map<String, dynamic> ? metadata : const {},
  };
}
