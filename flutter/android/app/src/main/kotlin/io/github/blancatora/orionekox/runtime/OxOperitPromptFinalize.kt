package io.github.blancatora.orionekox.runtime

import org.json.JSONObject

/** 在当前包的 CommonJS 模块内收集实际注册的回调，每次执行都使用新的引擎。 */
internal object OxOperitPromptFinalize {
    fun script(entry: String, source: String, discover: Boolean): String = """
        await (async function () {
          ${OxOperitCommonJs.loader}
          const hooks = new Map();
          let collecting = false;
          const ignore = () => {};
          const registrations = Object.create(null);
          for (const name of [
            '_m', 'registerToolboxUiModule', 'registerUiRoute', 'registerNavigationEntry',
            'registerDesktopWidget', 'registerAppLifecycleHook', 'registerMessageProcessingPlugin',
            'registerXmlRenderPlugin', 'registerInputMenuTogglePlugin', 'registerChatInputHook',
            'registerChatViewHook', 'registerChatMessageHook', 'registerChatMessageMenuItem',
            'registerChatRuntimeHook', 'registerToolLifecycleHook', 'registerPromptInputHook',
            'registerPromptHistoryHook', 'registerPromptEstimateHistoryHook', 'registerSystemPromptComposeHook',
            'registerToolPromptComposeHook', 'registerPromptEstimateFinalizeHook', 'registerSummaryGenerateHook',
            'registerAiProvider'
          ]) registrations[name] = ignore;
          registrations.registerPromptFinalizeHook = spec => {
            if (!collecting) return;
            const id = typeof spec?.id === 'string' ? spec.id.trim() : '';
            if (!id || typeof spec.function !== 'function') throw new Error('Invalid finalize hook');
            if (!hooks.has(id)) hooks.set(id, spec.function);
          };
          globalThis.ToolPkg = Object.freeze(registrations);
          globalThis.console = Object.freeze({log: ignore, info: ignore, warn: ignore, error: ignore, debug: ignore});
          const readEnv = globalThis.__oxReadEnv;
          globalThis.getEnv = key => typeof key === 'string' ? readEnv(key) : '';
          const readEvent = globalThis.__oxFinalizeEvent;
          const main = load(${JSONObject.quote(entry)}, ${JSONObject.quote(source)}).exports;
          if (main && owns(main, 'registerToolPkg') && typeof main.registerToolPkg === 'function') {
            collecting = true;
            try { await main.registerToolPkg(); }
            finally { collecting = false; }
          }
          if ($discover) return stringify(Array.from(hooks.keys()).sort());
          const event = parse(readEvent());
          const handler = hooks.get(event.hookId);
          if (!handler) throw new Error('Unknown finalize hook');
          return stringify(await handler(event)) ?? 'null';
        })();
    """.trimIndent()
}
