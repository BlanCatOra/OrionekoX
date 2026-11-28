package io.github.blancatora.orionekox.runtime

import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.IOException
import java.util.concurrent.TimeUnit

class OxOperitPromptFinalizeTest {
    private val entry = "dist/main.js"
    private val source = """
        const nested = require('./hooks');
        exports.registerToolPkg = async () => {
          await Promise.resolve();
          ToolPkg.registerPromptFinalizeHook({id: 'zeta', function: nested});
          ToolPkg.registerInputMenuTogglePlugin({id: 'menu', function: () => true});
          ToolPkg.registerPromptEstimateFinalizeHook({id: 'estimate', function: nested});
          ToolPkg.registerPromptFinalizeHook({id: 'alpha', function: () => null});
          ToolPkg.registerSystemPromptComposeHook({id: 'alpha', function: nested});
        };
    """.trimIndent()

    // 本地 JVM 测试用 JS 运行时执行同一份 CommonJS 入口和注册代码。
    private fun evaluate(script: String, event: String = "{}"): String {
        val host = """
            globalThis.__oxReadModule = path => path === 'dist/hooks.js'
              ? 'module.exports = async e => [e.eventPayload.stage, getEnv("sample"), typeof Tools, typeof __oxWriteEnv];'
              : null;
            globalThis.__oxReadEnv = key => key === 'sample' ? '只读' : '';
            globalThis.__oxFinalizeEvent = () => ${JSONObject.quote(event)};
            process.stdout.write((${script.trim().removeSuffix(";")}));
        """.trimIndent()
        val process = try {
            ProcessBuilder("node", "--input-type=module").redirectErrorStream(true).start()
        } catch (_: IOException) {
            assumeTrue("跨平台 JVM 注册回归需要 Node.js", false)
            throw AssertionError()
        }
        try {
            process.outputStream.bufferedWriter().use { it.write(host) }
            check(process.waitFor(5, TimeUnit.SECONDS))
            val output = process.inputStream.bufferedReader().readText()
            assertEquals(output, 0, process.exitValue())
            return output
        } finally {
            process.destroyForcibly()
        }
    }

    @Test fun discoversOnlyActuallyRegisteredFinalizeCallbacksInOrder() {
        assertEquals("""["alpha","zeta"]""", evaluate(OxOperitPromptFinalize.script(entry, source, true)))
        val noRegistration = """exports.text = "registerPromptFinalizeHook";"""
        assertEquals("[]", evaluate(OxOperitPromptFinalize.script(entry, noRegistration, true)))
    }

    @Test fun invokesOnlyTheEventHookAndPreservesNullAndReadOnlyEnvironment() {
        val script = OxOperitPromptFinalize.script(entry, source, false)
        assertEquals("null", evaluate(script, """{"hookId":"alpha"}"""))
        assertEquals(
            """["before_send_to_model","只读","undefined","undefined"]""",
            evaluate(script, """{"hookId":"zeta","eventPayload":{"stage":"before_send_to_model"}}"""),
        )
    }

    @Test fun composeDispatchesOnlyItsOwnRegistryInQuickJs() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.function("__oxReadModule") { args ->
                    if (args.firstOrNull() == "dist/hooks.js")
                        "module.exports = async e => e.eventPayload.systemPrompt + ' / catalog';"
                    else null
                }
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") {
                    """{"hookId":"alpha","eventPayload":{"systemPrompt":"base"}}"""
                }
                assertEquals(
                    """["alpha"]""",
                    engine.evaluate<String>(OxOperitPromptFinalize.script(entry, source, true, compose = true)),
                )
                assertEquals(
                    """"base / catalog"""",
                    engine.evaluate<String>(OxOperitPromptFinalize.script(entry, source, false, compose = true)),
                )
                assertEquals(
                    "null",
                    engine.evaluate<String>(OxOperitPromptFinalize.script(entry, source, false)),
                )
            }
        }
    }
}
