package io.github.blancatora.orionekox.runtime

import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

class OxOperitInputMenuJniTest {
    private val entry = "main.js"
    private val env = JSONObject().put("hours", "2").put("note", "")
    private val module = """
        const describe = require('./description');
        const setting = Tools.SoftwareSettings.writeEnvironmentVariable;
        exports.registerToolPkg = async () => {
          if (getLang() !== 'zh-CN') throw new Error('language');
          try { await setting('note', 'during registration'); } catch (_) {}
          ToolPkg.registerPromptFinalizeHook({id:'before', function:() => null});
          ToolPkg.registerInputMenuTogglePlugin({id:'z', function:() => []});
          await Promise.resolve();
          ToolPkg.registerInputMenuTogglePlugin({id:'desk', function:handle});
        };
        async function handle(e) {
          if (e.event !== 'toolpkg_input_menu_toggle' || e.eventName !== e.event ||
              e.hookId !== 'desk' || e.pluginId !== e.hookId) throw new Error('event');
          const p = e.eventPayload;
          if (p.runtime !== 'main' || getLang() !== 'zh-CN') throw new Error('runtime');
          if (p.action === 'create') {
            let readOnly = false;
            try { await setting('note','during create'); } catch (_) { readOnly = true; }
            return {toggles:[{id:'hours', title:describe(p.chatId, getEnv('hours')),
                              isChecked:readOnly && getEnv('note') === ''}]};
          }
          await setting('hours','3');
          return {writes:{other:'discard',note:'discard'}};
        }
    """.trimIndent()

    @Before fun requireHostJni() {
        assumeTrue("请先配置同版本的 QuickJS 宿主 JNI 库。",
            System.getProperty("com.dokar.quickjs.library.path") != null)
    }

    private fun run(action: Int, source: String = module, toggle: String = "hours", environment: JSONObject = env): String =
        runBlocking {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.memoryLimit = 16L * 1024 * 1024
                engine.maxStackSize = 256L * 1024
                engine.evaluationTimeoutMillis = 1500
                engine.function("__oxReadModule") { args ->
                    if (args.firstOrNull() == "description.js") "module.exports = (chat,n) => chat + '/' + n;" else null
                }
                engine.function("__oxReadEnv") { args -> environment.optString(args.firstOrNull() as? String ?: "", "") }
                val payload = JSONObject().put("action", if (action == OxOperitInputMenu.TOGGLE) "toggle" else "create")
                    .put("chatId", "spring").put("runtime", "main")
                if (action == OxOperitInputMenu.TOGGLE) payload.put("toggleId", toggle)
                val event = JSONObject().put("hookId", "desk").put("pluginId", "desk")
                    .put("toolPkgId", "garden").put("event", OxOperitInputMenu.EVENT).put("eventName", OxOperitInputMenu.EVENT)
                    .put("eventPayload", payload)
                engine.function("__oxFinalizeEvent") { event.toString() }
                OxOperitInputMenu.evaluate(engine, entry, source, action, environment, "zh-CN")
            }
        }

    @Test fun dispatchesRealCallbacksAndRefreshesFromTheCommittedEnvironment() {
        assertEquals(listOf("desk", "z"), JSONArray(run(OxOperitInputMenu.DISCOVER)).let { listOf(it.getString(0), it.getString(1)) })
        val before = JSONObject(run(OxOperitInputMenu.CREATE)).getJSONArray("toggles").getJSONObject(0)
        assertEquals("spring/2", before.getString("title"))
        assertEquals(true, before.getBoolean("isChecked"))
        val writes = JSONObject(run(OxOperitInputMenu.TOGGLE)).getJSONObject("writes")
        assertEquals(setOf("hours"), writes.keys().asSequence().toSet())
        assertEquals("3", writes.getString("hours"))
        assertEquals("2", env.getString("hours"))
        env.put("hours", writes.getString("hours"))
        val after = JSONObject(run(OxOperitInputMenu.CREATE)).getJSONArray("toggles").getJSONObject(0)
        assertEquals("spring/3", after.getString("title"))
        assertEquals(true, after.getBoolean("isChecked"))
    }

    @Test fun anInterruptedRegistrationDoesNotKeepTheNextMenuBusy() {
        val unfinished = "exports.registerToolPkg = () => { while (true) {} };"
        assertThrows(Exception::class.java) { run(OxOperitInputMenu.DISCOVER, unfinished) }
        assertEquals(2, JSONArray(run(OxOperitInputMenu.DISCOVER)).length())
    }

    @Test fun foreignItemsWritesAndOversizedResultsCannotCommit() {
        assertThrows(Exception::class.java) { run(OxOperitInputMenu.TOGGLE, toggle = "other") }
        val empty = module.replace("return {toggles:[", "return {toggles: Object.assign([], {some: () => true})}; return {toggles:[")
        assertThrows(Exception::class.java) { run(OxOperitInputMenu.TOGGLE, empty) }
        for (body in listOf(
            "try { await setting('other', '1'); } catch (_) {}",
            "await setting('note', '水'.repeat(2731));",
            "for (let i=0; i<129; i++) { try { await setting('note','x'); } catch (_) {} }",
            "throw new Error('cancelled');",
        )) {
            val failing = module.replace("await setting('hours','3');", "await setting('hours','3'); $body")
            assertThrows(Exception::class.java) { run(OxOperitInputMenu.TOGGLE, failing) }
        }
        assertEquals("2", env.getString("hours"))
        assertFalse(env.has("other"))
    }
}
