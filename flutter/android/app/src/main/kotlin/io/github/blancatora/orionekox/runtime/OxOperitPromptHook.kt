package io.github.blancatora.orionekox.runtime

/** 在当前包的 CommonJS 模块内收集实际注册的回调，每次执行都使用新的引擎。 */
internal enum class OxOperitPromptHook(private val registration: String) {
    FINALIZE("registerPromptFinalizeHook"),
    COMPOSE("registerSystemPromptComposeHook"),
    TOOL_COMPOSE("registerToolPromptComposeHook"),
    HISTORY("registerPromptHistoryHook"),
    INPUT("registerPromptInputHook"),
    SUMMARY("registerSummaryGenerateHook"),
    ESTIMATE_HISTORY("registerPromptEstimateHistoryHook"),
    ESTIMATE_FINALIZE("registerPromptEstimateFinalizeHook"),
    TOOL_LIFECYCLE("registerToolLifecycleHook");

    fun script(
        entry: String,
        source: String,
        discover: Boolean,
        planPrompt: Boolean = false,
        languageTag: String? = null,
    ): String {
        val planHook = when (this) {
            COMPOSE -> "plan_mode_prompt"
            TOOL_COMPOSE -> "plan_mode_tool_prompt"
            ESTIMATE_FINALIZE -> "plan_mode_prompt_estimate_finalize"
            else -> null
        }
        require(!planPrompt || (!discover && planHook != null))
        val seedPlan = if (planPrompt) """
          const chatId = event.eventPayload?.chatId;
          if (event.toolPkgId !== 'com.operit.plan_mode_bundle' || event.hookId !== '$planHook' ||
              typeof chatId !== 'string' || !chatId) throw new Error('Invalid planning request');
          await ipc.call('plan_mode.enable', [chatId]);
          if (await ipc.call('plan_mode.is_enabled', [chatId]) !== true) {
            throw new Error('Planning state unavailable');
          }
        """.trimIndent() else ""
        return """
        await (async function () {
          ${OxOperitCommonJs.registration(entry, source, registration, languageTag = languageTag)}
          if ($discover) return stringify(Array.from(hooks.keys()).sort());
          const event = parse(readEvent());
          const handler = hooks.get(event.hookId);
          if (!handler) throw new Error('Unknown ToolPkg hook');
          $seedPlan
          return stringify(await handler(event)) ?? 'null';
        })();
        """.trimIndent()
    }
}
