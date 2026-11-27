package io.github.blancatora.orionekox.runtime

/** 在当前包的 CommonJS 模块内收集实际注册的回调，每次执行都使用新的引擎。 */
internal object OxOperitPromptFinalize {
    fun script(entry: String, source: String, discover: Boolean): String = """
        await (async function () {
          ${OxOperitCommonJs.registration(entry, source, "registerPromptFinalizeHook")}
          if ($discover) return stringify(Array.from(hooks.keys()).sort());
          const event = parse(readEvent());
          const handler = hooks.get(event.hookId);
          if (!handler) throw new Error('Unknown finalize hook');
          return stringify(await handler(event)) ?? 'null';
        })();
    """.trimIndent()
}
