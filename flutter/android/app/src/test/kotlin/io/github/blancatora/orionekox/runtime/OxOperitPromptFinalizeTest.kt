package io.github.blancatora.orionekox.runtime

import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

class OxOperitPromptFinalizeTest {
    private val entry = "dist/main.js"
    private val source = """
        const nested = require('./hooks');
        exports.registerToolPkg = async () => {
          await Promise.resolve();
          ToolPkg.registerPromptFinalizeHook({id: 'zeta', function: nested});
          ToolPkg.registerInputMenuTogglePlugin({id: 'menu', function: () => true});
          ToolPkg.registerPromptEstimateFinalizeHook({id: 'estimate', function: nested});
          ToolPkg.registerSummaryGenerateHook({id: 'alpha', function: async e => {
            await Promise.resolve();
            const p = e.eventPayload;
            if (p.functionType !== 'SUMMARY') throw new Error('Unexpected function type');
            return p.stage === 'after_generate_summary' ? p.summaryResult + ' / reviewed' : p.summaryPrompt;
          }});
          ToolPkg.registerPromptFinalizeHook({id: 'alpha', function: () => null});
          ToolPkg.registerSystemPromptComposeHook({id: 'alpha', function: nested});
          ToolPkg.registerToolPromptComposeHook({id: 'alpha', function: async e => {
            await Promise.resolve();
            if (e.eventName !== 'filter_tool_call_tools') return null;
            const {availableTools} = e.eventPayload;
            return {availableTools: availableTools.filter(tool => tool.name === 'catalog')};
          }});
          ToolPkg.registerPromptHistoryHook({id: 'alpha', function: async e => {
            await Promise.resolve();
            const p = e.eventPayload;
            return p.stage === 'before_prepare_history' ? p.chatHistory : p.preparedHistory;
          }});
          ToolPkg.registerPromptEstimateHistoryHook({id: 'estimate-history', function: nested});
          ToolPkg.registerChatInputHook({id: 'composer', function: nested});
          ToolPkg.registerPromptInputHook({id: 'alpha', function: async e => {
            await Promise.resolve();
            const p = e.eventPayload;
            return p.stage === 'before_process'
              ? {processedInput: p.rawInput + ' / first', metadata: {ready: true}}
              : p.metadata.ready ? p.processedInput + ' / second' : null;
          }});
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
        assertEquals("""["alpha","zeta"]""", evaluate(OxOperitPromptHook.FINALIZE.script(entry, source, true)))
        val noRegistration = """exports.text = "registerPromptFinalizeHook";"""
        assertEquals("[]", evaluate(OxOperitPromptHook.FINALIZE.script(entry, noRegistration, true)))
    }

    @Test fun invokesOnlyTheEventHookAndPreservesNullAndReadOnlyEnvironment() {
        val script = OxOperitPromptHook.FINALIZE.script(entry, source, false)
        assertEquals("null", evaluate(script, """{"hookId":"alpha"}"""))
        assertEquals(
            """["before_send_to_model","只读","undefined","undefined"]""",
            evaluate(script, """{"hookId":"zeta","eventPayload":{"stage":"before_send_to_model"}}"""),
        )
    }

    @Test fun summaryRunsInItsOwnRegistry() {
        val hook = OxOperitPromptHook.SUMMARY
        assertEquals("""["alpha"]""", evaluate(hook.script(entry, source, true)))
        assertEquals(
            """"notes / reviewed"""",
            evaluate(
                hook.script(entry, source, false),
                """{"hookId":"alpha","eventPayload":{"stage":"after_generate_summary","functionType":"SUMMARY","summaryResult":"notes"}}""",
            ),
        )
    }

    @Test fun estimateCallbacksUseTheirOwnRegistries() {
        for ((hook, id, stage) in listOf(
            Triple(OxOperitPromptHook.ESTIMATE_HISTORY, "estimate-history", "before_prepare_history"),
            Triple(OxOperitPromptHook.ESTIMATE_FINALIZE, "estimate", "before_send_to_model"),
        )) {
            assertEquals("""["$id"]""", evaluate(hook.script(entry, source, true)))
            assertEquals(
                """["$stage","只读","undefined","undefined"]""",
                evaluate(
                    hook.script(entry, source, false),
                    """{"hookId":"$id","eventPayload":{"stage":"$stage"}}""",
                ),
            )
        }
    }

    @Test fun planEstimateReadsTheStateOfTheRequestedChat() {
        val source = """
            const sessions = new Set();
            ToolPkg.ipc.on('plan_mode.enable', ([chatId]) => sessions.add(chatId) && true);
            ToolPkg.ipc.on('plan_mode.is_enabled', ([chatId]) => sessions.has(chatId));
            exports.registerToolPkg = () => {
              ToolPkg.registerPromptEstimateFinalizeHook({
                id: 'plan_mode_prompt_estimate_finalize',
                async function(event) {
                  return {
                    current: await ToolPkg.ipc.call('plan_mode.is_enabled', [event.eventPayload.chatId]),
                    other: await ToolPkg.ipc.call('plan_mode.is_enabled', ['different-chat']),
                    tools: typeof Tools
                  };
                }
              });
            };
        """.trimIndent()
        val event = """{
          "hookId":"plan_mode_prompt_estimate_finalize", "toolPkgId":"com.operit.plan_mode_bundle",
          "eventPayload":{"stage":"before_send_to_model","chatId":"one"}
        }"""
        val hook = OxOperitPromptHook.ESTIMATE_FINALIZE
        assertEquals(
            """{"current":false,"other":false,"tools":"undefined"}""",
            evaluate(hook.script(entry, source, false), event),
        )
        assertEquals(
            """{"current":true,"other":false,"tools":"undefined"}""",
            evaluate(hook.script(entry, source, false, planPrompt = true), event),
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
                    engine.evaluate<String>(OxOperitPromptHook.COMPOSE.script(entry, source, true)),
                )
                assertEquals(
                    """"base / catalog"""",
                    engine.evaluate<String>(OxOperitPromptHook.COMPOSE.script(entry, source, false)),
                )
                assertEquals(
                    "null",
                    engine.evaluate<String>(OxOperitPromptHook.FINALIZE.script(entry, source, false)),
                )
            }
        }
    }

    @Test fun composeCanReadAppLanguageWhileLoadingAndRunningInQuickJs() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        val localized = """
            const language = getLang();
            exports.registerToolPkg = () => {
              ToolPkg.registerSystemPromptComposeHook({
                id: language,
                function: event => [getLang(), event.eventPayload.useEnglish, typeof Tools]
              });
            };
        """.trimIndent()
        val hook = OxOperitPromptHook.COMPOSE
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") {
                    """{"hookId":"en-US","eventPayload":{"useEnglish":true}}"""
                }
                assertEquals(
                    """["en-US"]""",
                    engine.evaluate<String>(hook.script(entry, localized, true, languageTag = "en-US")),
                )
                assertEquals(
                    """["en-US",true,"undefined"]""",
                    engine.evaluate<String>(hook.script(entry, localized, false, languageTag = "en-US")),
                )
            }
        }
    }

    @Test fun historyUsesItsOwnRegistryAndBothStagePayloadsInQuickJs() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                var stage = "before_prepare_history"
                engine.function("__oxReadModule") { "module.exports = () => null;" }
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") {
                    """{"hookId":"alpha","eventPayload":{"stage":"$stage","chatHistory":["raw"],"preparedHistory":["formatted"]}}"""
                }
                val hook = OxOperitPromptHook.HISTORY
                assertEquals("""["alpha"]""", engine.evaluate<String>(hook.script(entry, source, true)))
                val run = hook.script(entry, source, false)
                assertEquals("""["raw"]""", engine.evaluate<String>(run))
                stage = "after_prepare_history"
                assertEquals("""["formatted"]""", engine.evaluate<String>(run))
            }
        }
    }

    @Test fun nativeToolPromptFiltersOnlyItsOwnRegistryInQuickJs() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.function("__oxReadModule") { "module.exports = () => null;" }
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") {
                    """{"eventName":"filter_tool_call_tools","hookId":"alpha","eventPayload":{"availableTools":[{"name":"internal"},{"name":"catalog"}]}}"""
                }
                val hook = OxOperitPromptHook.TOOL_COMPOSE
                assertEquals("""["alpha"]""", engine.evaluate<String>(hook.script(entry, source, true)))
                assertEquals(
                    """{"availableTools":[{"name":"catalog"}]}""",
                    engine.evaluate<String>(hook.script(entry, source, false)),
                )
                assertEquals(
                    "null",
                    engine.evaluate<String>(OxOperitPromptHook.FINALIZE.script(entry, source, false)),
                )
            }
        }
    }

    @Test fun upstreamPlanModeUsesItsOwnHandlersInQuickJs() {
        val archive = System.getenv("OX_TEST_OPERIT_PLAN_TOOLPKG")
        assumeTrue("需要 Operit 原版计划模式归档和 QuickJS 宿主 JNI 库。",
            archive != null && System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            ZipFile(archive).use { zip ->
                fun read(path: String): String? = zip.getEntry(path)?.let { file ->
                    zip.getInputStream(file).bufferedReader().use { it.readText() }
                }
                val main = requireNotNull(read(entry))
                QuickJs.create(Dispatchers.Default).use { engine ->
                    engine.memoryLimit = 16L * 1024L * 1024L
                    engine.maxStackSize = 256L * 1024L
                    engine.function("__oxReadModule") { args -> (args.firstOrNull() as? String)?.let(::read) }
                    engine.function("__oxReadEnv") { "" }
                    var event = """{
                      "hookId":"plan_mode_prompt", "toolPkgId":"com.operit.plan_mode_bundle",
                      "eventPayload":{"stage":"after_compose_system_prompt","chatId":"one","systemPrompt":"书目核对"}
                    }"""
                    engine.function("__oxFinalizeEvent") { event }
                    val compose = OxOperitPromptHook.COMPOSE
                    assertEquals("""["plan_mode_prompt"]""", engine.evaluate<String>(compose.script(entry, main, true)))
                    assertEquals("null", engine.evaluate<String>(compose.script(entry, main, false)))
                    val planned = engine.evaluate<String>(compose.script(entry, main, false, planPrompt = true))
                    assertTrue(JSONObject(planned).getString("systemPrompt").contains("当前处于计划模式。"))
                    assertEquals("null", engine.evaluate<String>(compose.script(entry, main, false)))
                    event = """{
                      "hookId":"plan_mode_tool_prompt", "toolPkgId":"com.operit.plan_mode_bundle",
                      "eventPayload":{"stage":"filter_tool_call_tools","chatId":"one",
                        "availableTools":[{"name":"create_file"},{"name":"read_file"}]}
                    }"""
                    assertEquals("""{"availableTools":[{"name":"read_file"}]}""", engine.evaluate<String>(
                        OxOperitPromptHook.TOOL_COMPOSE.script(entry, main, false, planPrompt = true),
                    ))
                }
            }
        }
    }

    @Test fun inputUsesItsOwnRegistryAndBothStagePayloadsInQuickJs() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                var event = """{"hookId":"alpha","eventPayload":{"stage":"before_process","rawInput":"catalog"}}"""
                engine.function("__oxReadModule") { "module.exports = () => null;" }
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") { event }
                val hook = OxOperitPromptHook.INPUT
                assertEquals("""["alpha"]""", engine.evaluate<String>(hook.script(entry, source, true)))
                val run = hook.script(entry, source, false)
                assertEquals(
                    """{"processedInput":"catalog / first","metadata":{"ready":true}}""",
                    engine.evaluate<String>(run),
                )
                event = """{"hookId":"alpha","eventPayload":{"stage":"after_process","processedInput":"catalog / first","metadata":{"ready":true}}}"""
                assertEquals(""""catalog / first / second"""", engine.evaluate<String>(run))
                assertEquals(
                    "null",
                    engine.evaluate<String>(OxOperitPromptHook.FINALIZE.script(entry, source, false)),
                )
            }
        }
    }

    @Test fun toolLifecycleFindsAndRunsItsRegisteredQuickJsCallback() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                var stage = "tool_call_intercept"
                val lifecycleSource = """
                    const blocked = require('./hooks');
                    exports.registerToolPkg = () => {
                      ToolPkg.registerPromptHistoryHook({id:'history',function:() => null});
                      ToolPkg.registerToolLifecycleHook({id:'sample',function: async e => {
                        await Promise.resolve();
                        if (e.event !== e.eventName || e.pluginId !== 'sample' ||
                            e.eventPayload.parameters.text !== 'block-demo') throw Error('event');
                        if (e.eventName === 'tool_call_intercept') return {action:'block',reason:blocked};
                      }});
                    };
                """.trimIndent()
                engine.function("__oxReadModule") { args ->
                    if (args.firstOrNull() == "dist/hooks.js") "module.exports = '示例阻止';" else null
                }
                engine.function("__oxReadEnv") { "" }
                engine.function("__oxFinalizeEvent") {
                    """{"event":"$stage","eventName":"$stage","hookId":"sample","pluginId":"sample","eventPayload":{"parameters":{"text":"block-demo"}}}"""
                }
                val hook = OxOperitPromptHook.TOOL_LIFECYCLE
                assertEquals("""["sample"]""", engine.evaluate<String>(hook.script(entry, lifecycleSource, true)))
                val run = hook.script(entry, lifecycleSource, false)
                assertEquals("""{"action":"block","reason":"示例阻止"}""", engine.evaluate<String>(run))
                stage = "tool_execution_finished"
                assertEquals("null", engine.evaluate<String>(run))
            }
        }
    }
}
