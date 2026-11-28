package io.github.blancatora.orionekox.runtime

import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/** 输入菜单的宿主能力只覆盖本次打开的包与当前聊天。 */
internal object OxOperitInputMenu {
    const val DISCOVER = 4
    const val CREATE = 5
    const val TOGGLE = 6
    const val EVENT = "toolpkg_input_menu_toggle"
    const val MAX_FIELDS = 128
    const val MAX_VALUE_BYTES = 8192
    private const val MAX_ITEMS = 128

    fun isMenu(action: Int) = action == DISCOVER || action == CREATE || action == TOGGLE

    fun checkEvent(action: Int, arguments: String, packageId: String) {
        require(arguments.length <= OxOperitScriptService.MAX_JSON)
        val event = JSONObject(arguments)
        if (action == DISCOVER) {
            require(event.length() == 0)
            return
        }
        require(action == CREATE || action == TOGGLE)
        require(event.get("event") == EVENT && event.get("eventName") == EVENT)
        require(event.get("toolPkgId") == packageId)
        val hook = event.get("hookId")
        require(hook is String && hook.isNotBlank() && hook.length <= 256 && event.get("pluginId") == hook)
        val payload = event.getJSONObject("eventPayload")
        require(payload.get("chatId") is String && payload.getString("chatId").isNotBlank())
        require(payload.isNull("runtime") || payload.get("runtime") is String)
        if (action == CREATE) {
            require(payload.get("action") == "create" && !payload.has("toggleId"))
        } else {
            val id = payload.opt("toggleId")
            require(payload.get("action") == "toggle" && id is String && id.isNotBlank() && id.length <= 256)
        }
    }

    private val menuApi = """
          const writes = Object.create(null);
          const hasField = globalThis.__oxMenuHasField;
          const offers = globalThis.__oxMenuOffers;
          const initialRead = globalThis.getEnv;
          let accepting = false;
          let invalidWrite = false;
          let attempts = 0;
          globalThis.getEnv = key => typeof key === 'string' && owns(writes, key)
            ? writes[key] : initialRead(key);
          globalThis.Tools = Object.freeze({SoftwareSettings: Object.freeze({
            writeEnvironmentVariable: async (key, value) => {
              if (!accepting) throw new Error('Menu settings are read-only');
              const requested = value == null ? '' : value;
              if (++attempts > $MAX_FIELDS || typeof key !== 'string' || !hasField(key) ||
                  typeof requested !== 'string' || requested.length > $MAX_VALUE_BYTES) {
                invalidWrite = true;
                throw new Error('Invalid menu setting');
              }
              const stored = requested.trim();
              writes[key] = stored;
              return {key, requestedValue: requested, value: stored || null,
                      exists: !!stored, cleared: !stored};
            }
          })});
    """.trimIndent()

    suspend fun evaluate(
        engine: QuickJs, entry: String, source: String, action: Int, environment: JSONObject, locale: String?,
    ): String {
        engine.function("__oxMenuHasField") { args ->
            (args.firstOrNull() as? String)?.let { environment.has(it) } == true
        }
        if (action == TOGGLE) {
            engine.function("__oxMenuOffers") { args ->
                val json = args.firstOrNull() as? String
                val id = args.getOrNull(1) as? String
                if (json == null || id == null) false else offers(json, id)
            }
        }
        return result(action, engine.evaluate<String>(script(entry, source, action, locale)), environment)
    }

    private fun script(entry: String, source: String, action: Int, locale: String?): String {
        val language = JSONObject.quote(locale ?: "und")
        val hostApi = "globalThis.getLang = () => $language;\n$menuApi"
        val registration = OxOperitCommonJs.registration(entry, source, "registerInputMenuTogglePlugin", hostApi)
        val dispatch = when (action) {
            DISCOVER -> "return stringify(Array.from(hooks.keys()).sort());"
            CREATE -> "return stringify(await handler(event)) ?? 'null';"
            TOGGLE -> """
                const payload = event.eventPayload;
                const create = {...payload, action: 'create'};
                delete create.toggleId;
                const list = await handler({...event, eventPayload: create});
                if (!offers(stringify(list) ?? 'null', payload.toggleId)) {
                  throw new Error('Menu item is unavailable');
                }
                accepting = true;
                try { await handler(event); }
                finally { accepting = false; }
                if (invalidWrite) throw new Error('Invalid menu settings');
                return stringify(writes);
            """.trimIndent()
            else -> error("Unknown input menu action")
        }
        val select = if (action == DISCOVER) "" else """
            const event = parse(readEvent());
            const handler = hooks.get(event.hookId);
            if (!handler) throw new Error('Unknown menu hook');
        """.trimIndent()
        return """
            await (async function () {
              $registration
              if (hooks.size > $MAX_ITEMS || Array.from(hooks.keys()).some(id => id.length > 256)) {
                throw new Error('Too many menu registrations');
              }
              $select
              $dispatch
            })();
        """.trimIndent()
    }

    private fun checkedValue(json: String): Any? {
        require(json.length <= OxOperitScriptService.MAX_SOURCE &&
            json.toByteArray(Charsets.UTF_8).size <= OxOperitScriptService.MAX_SOURCE)
        return try {
            JSONTokener(json).nextValue()
        } catch (error: StackOverflowError) {
            throw IllegalArgumentException("菜单结果层级过深", error)
        }
    }

    private fun items(value: Any?): JSONArray? =
        if (value is JSONObject) value.optJSONArray("toggles") else value as? JSONArray

    private fun offers(json: String, id: String): Boolean {
        val items = items(checkedValue(json)) ?: return false
        require(items.length() <= MAX_ITEMS)
        return (0 until items.length()).any { index ->
            val item = items.optJSONObject(index)
            item != null && (item.opt("id") as? String)?.trim() == id &&
                !(item.opt("title") as? String).isNullOrBlank()
        }
    }

    fun result(action: Int, json: String, environment: JSONObject): String {
        val value = checkedValue(json)
        if (action == TOGGLE) {
            val writes = value as? JSONObject ?: throw IllegalArgumentException("菜单配置写入无效")
            require(writes.length() <= MAX_FIELDS)
            for (key in writes.keys()) {
                val setting = writes.get(key)
                require(environment.has(key) && setting is String && setting.toByteArray(Charsets.UTF_8).size <= MAX_VALUE_BYTES)
            }
            return JSONObject().put("writes", writes).toString()
        }
        if (action == DISCOVER) require(value is JSONArray && value.length() <= MAX_ITEMS)
        if (action == CREATE) {
            val items = items(value)
            require(value == JSONObject.NULL || (items != null && items.length() <= MAX_ITEMS))
        }
        return json
    }
}
