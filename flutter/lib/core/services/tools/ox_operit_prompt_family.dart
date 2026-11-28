enum OxOperitPromptFamily {
  history('历史处理', 'discoverHistory', 'runHistory', [
    'before_prepare_history',
    'after_prepare_history',
  ]),
  compose('系统提示词组合', 'discoverCompose', 'runCompose', [
    'before_compose_system_prompt',
    'compose_system_prompt_sections',
    'after_compose_system_prompt',
  ]),
  finalize('发送前处理', 'discoverFinalize', 'runFinalize', [
    'before_finalize_prompt',
    'before_send_to_model',
  ]);

  const OxOperitPromptFamily(
    this.label,
    this.discoverMethod,
    this.runMethod,
    this.stages,
  );

  final String label, discoverMethod, runMethod;
  final List<String> stages;
}

typedef OxOperitPromptHookId = ({OxOperitPromptFamily family, String id});
