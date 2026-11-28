enum OxOperitPromptFamily {
  input('输入处理', 'discoverInput', 'runInput', [
    'before_process',
    'after_process',
  ]),
  history('历史处理', 'discoverHistory', 'runHistory', [
    'before_prepare_history',
    'after_prepare_history',
  ]),
  compose('系统提示词组合', 'discoverCompose', 'runCompose', [
    'before_compose_system_prompt',
    'compose_system_prompt_sections',
    'after_compose_system_prompt',
  ]),
  toolCompose('工具提示词组合', 'discoverToolCompose', 'runToolCompose', [
    'filter_tool_call_tools',
  ]),
  finalize('发送前处理', 'discoverFinalize', 'runFinalize', [
    'before_finalize_prompt',
    'before_send_to_model',
  ]),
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
