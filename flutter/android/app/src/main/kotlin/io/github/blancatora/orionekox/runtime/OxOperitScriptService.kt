package io.github.blancatora.orionekox.runtime

import android.app.Service
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.ParcelFileDescriptor
import android.os.Messenger
import android.os.RemoteException
import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.QuickJsInterruptedException
import com.dokar.quickjs.binding.asyncFunction
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/** 在 Android 隔离进程中执行 Operit 工具及转译 TypeScript 源文件。 */
open class OxOperitScriptService : Service() {
    private val jobs = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val busy = AtomicBoolean(false)
    private val inbox = Messenger(Handler(Looper.getMainLooper()) { request ->
        val action = request.what
        val isCompiler = action == COMPILE_TYPESCRIPT
        if (!isCompiler && action != RUN_TOOL && action != DISCOVER_FINALIZE && action != RUN_FINALIZE &&
            action != DISCOVER_COMPOSE && action != RUN_COMPOSE &&
            action != DISCOVER_TOOL_COMPOSE && action != RUN_TOOL_COMPOSE &&
            action != DISCOVER_HISTORY && action != RUN_HISTORY &&
            action != DISCOVER_INPUT && action != RUN_INPUT &&
            action != DISCOVER_SUMMARY && action != RUN_SUMMARY &&
            !isEstimateAction(action) &&
            action != DISCOVER_TOOL_LIFECYCLE && action != RUN_TOOL_LIFECYCLE &&
            action != RUN_TOOL_LIFECYCLE_NOTIFICATION &&
            !OxOperitInputMenu.isMenu(action)) return@Handler false
        val recipient = request.replyTo ?: return@Handler false
        val args = request.data
        @Suppress("DEPRECATION")
        val input = args.getParcelable<ParcelFileDescriptor>(OxOperitHookFiles.INPUT)
        @Suppress("DEPRECATION")
        val output = args.getParcelable<ParcelFileDescriptor>(OxOperitHookFiles.OUTPUT)
        fun closeHandles() {
            runCatching { input?.close() }
            runCatching { output?.close() }
        }
        fun respond(data: Bundle) {
            try {
                recipient.send(Message.obtain(null, action).also { it.data = data })
            } catch (_: RemoteException) {
                // 调用方已离开。
            }
        }
        if (!busy.compareAndSet(false, true)) {
            closeHandles()
            respond(failure("另一个 Operit 脚本正在运行"))
            return@Handler true
        }
        jobs.launch {
            val timeoutError = if (isCompiler) "Operit TypeScript 编译超时" else "Operit 脚本执行超时"
            val response = try {
                if (isCompiler) {
                    require(input != null && output != null)
                    val requestJson = OxOperitHookFiles.read(input, OxOperitTypeScriptCompiler.MAX_REQUEST_BYTES)
                    val json = OxOperitTypeScriptCompiler.compile(assets, requestJson)
                    OxOperitHookFiles.write(output, json, OxOperitTypeScriptCompiler.MAX_RESULT_BYTES)
                    Bundle().apply { putBoolean("hookReady", true) }
                } else {
                    evaluateRequest(action, args, input, output)
                }
            } catch (_: TimeoutCancellationException) {
                failure(timeoutError)
            } catch (_: QuickJsInterruptedException) {
                failure(timeoutError)
            } catch (error: CancellationException) {
                throw error
            } catch (_: LinkageError) {
                failure("Operit JavaScript 引擎无法启动")
            } catch (_: Exception) {
                failure(if (isCompiler) "Operit TypeScript 编译失败" else "Operit 脚本执行失败，请检查脚本和参数")
            } finally {
                busy.set(false)
            }
            respond(response)
        }.invokeOnCompletion { closeHandles() }
        true
    })

    override fun onBind(intent: Intent): IBinder = inbox.binder

    override fun onDestroy() {
        jobs.cancel()
        super.onDestroy()
    }

    private suspend fun evaluateRequest(
        action: Int,
        args: Bundle,
        input: ParcelFileDescriptor?,
        output: ParcelFileDescriptor?,
    ): Bundle {
        val source = args.getString("source") ?: ""
        val tool = args.getString("tool") ?: ""
        val entry = args.getString("entry")
        val modules = args.getBinder("modules")
        val environment = args.getString("environment") ?: "{}"
        require(source.length in 1..MAX_SOURCE && environment.length <= MAX_SOURCE)
        require((entry == null) == (modules == null))
        val arguments = if (action == RUN_TOOL) {
            require(TOOL_NAME.matches(tool))
            args.getString("arguments").orEmpty().also { require(it.length <= MAX_JSON) }
        } else {
            require(entry != null && input != null && output != null)
            OxOperitHookFiles.read(input)
        }
        return evaluate(
            action, source, tool, arguments, entry, modules, JSONObject(environment), output,
            planPrompt = args.getBoolean("planPrompt"),
            languageTag = args.getString("languageTag"),
        )
    }

    private suspend fun evaluate(
        action: Int,
        source: String,
        tool: String,
        arguments: String,
        entry: String?,
        modules: IBinder?,
        environment: JSONObject,
        hookOutput: ParcelFileDescriptor?,
        planPrompt: Boolean,
        languageTag: String?,
    ): Bundle =
        withTimeout(EXECUTION_TIMEOUT) {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.memoryLimit = 16L * 1024L * 1024L
                engine.maxStackSize = 256L * 1024L
                engine.evaluationTimeoutMillis = EXECUTION_TIMEOUT
                engine.function("__oxReadEnv") { args ->
                    val key = (args.firstOrNull() as? String)?.trim()
                    if (key == null) "" else environment.optString(key, "")
                }
                if (modules != null) {
                    engine.function("__oxReadModule") { args ->
                        val path = args.firstOrNull() as? String
                        path?.let { OxOperitModuleFiles.readFrom(modules, it) }
                    }
                }
                if (action != RUN_TOOL) {
                    require(entry != null && hookOutput != null)
                    engine.function("__oxFinalizeEvent") { arguments }
                    val json = if (OxOperitInputMenu.isMenu(action)) {
                        OxOperitInputMenu.evaluate(engine, entry, source, action, environment, languageTag)
                    } else {
                        val hook = when (action) {
                            DISCOVER_COMPOSE, RUN_COMPOSE -> OxOperitPromptHook.COMPOSE
                            DISCOVER_TOOL_COMPOSE, RUN_TOOL_COMPOSE -> OxOperitPromptHook.TOOL_COMPOSE
                            DISCOVER_HISTORY, RUN_HISTORY -> OxOperitPromptHook.HISTORY
                            DISCOVER_INPUT, RUN_INPUT -> OxOperitPromptHook.INPUT
                            DISCOVER_SUMMARY, RUN_SUMMARY -> OxOperitPromptHook.SUMMARY
                            DISCOVER_ESTIMATE_HISTORY, RUN_ESTIMATE_HISTORY -> OxOperitPromptHook.ESTIMATE_HISTORY
                            DISCOVER_ESTIMATE_FINALIZE, RUN_ESTIMATE_FINALIZE -> OxOperitPromptHook.ESTIMATE_FINALIZE
                            DISCOVER_TOOL_LIFECYCLE, RUN_TOOL_LIFECYCLE, RUN_TOOL_LIFECYCLE_NOTIFICATION ->
                                OxOperitPromptHook.TOOL_LIFECYCLE
                            else -> OxOperitPromptHook.FINALIZE
                        }
                        engine.evaluate<String>(
                            hook.script(
                                entry, source,
                                discover = action == DISCOVER_FINALIZE ||
                                    action == DISCOVER_COMPOSE || action == DISCOVER_HISTORY ||
                                    action == DISCOVER_TOOL_COMPOSE ||
                                    action == DISCOVER_INPUT || action == DISCOVER_SUMMARY ||
                                    action == DISCOVER_ESTIMATE_HISTORY || action == DISCOVER_ESTIMATE_FINALIZE ||
                                    action == DISCOVER_TOOL_LIFECYCLE,
                                planPrompt = planPrompt,
                                languageTag = languageTag,
                            ),
                        )
                    }
                    OxOperitHookFiles.write(hookOutput, json)
                    return@withTimeout Bundle().apply { putBoolean("hookReady", true) }
                }
                engine.asyncFunction("__oxSleep") { args ->
                    val seconds = (args.firstOrNull() as? Number)?.toDouble()
                    require(seconds != null && seconds.isFinite() && seconds >= 0)
                    delay((seconds * 1000).toLong().coerceAtMost(EXECUTION_TIMEOUT + 1))
                    null
                }
                val writes = JSONObject()
                engine.function("__oxWriteEnv") { args ->
                    val key = (args.getOrNull(0) as? String)?.trim()
                    val value = (args.getOrNull(1) as? String)?.trim()
                    if (key == null || value == null || !environment.has(key) ||
                        value.toByteArray(Charsets.UTF_8).size > 8192) {
                        false
                    } else {
                        writes.put(key, value)
                        environment.put(key, value)
                        true
                    }
                }
                val published = CompletableDeferred<String>()
                engine.function("__oxPublish") { args ->
                    val value = args.firstOrNull() as? String
                    if (value != null) published.complete(value)
                    null
                }
                val inputs = "${JSONObject.quote(tool)}, ${JSONObject.quote(arguments)}"
                val script = if (entry == null) {
                    "$BOOTSTRAP\n$source\n;await __oxInvoke($inputs);"
                } else {
                    "$BOOTSTRAP\nawait __oxInvoke($inputs, ${JSONObject.quote(entry)}, ${JSONObject.quote(source)});"
                }
                val result = coroutineScope {
                    val evaluation = async { engine.evaluate<String>(script) }
                    val value = select<String> {
                        published.onAwait { it }
                        evaluation.onAwait { it }
                    }
                    evaluation.cancelAndJoin()
                    value
                }
                if (result == "e") return@withTimeout failure("Operit 工具返回了 Promise 拒绝")
                if (result == "m") return@withTimeout failure("无法加载 ToolPkg 模块，请检查引用路径与包内文件")
                require(result.startsWith('v') && result.length <= MAX_JSON + 1)
                Bundle().apply {
                    putString("output", result.substring(1))
                    if (writes.length() > 0) {
                        val changes = writes.toString()
                        require(changes.length <= MAX_SOURCE)
                        putString("writes", changes)
                    }
                }
            }
        }

    private fun failure(message: String) = Bundle().apply { putString("error", message) }

    companion object {
        const val RUN_TOOL = 1
        const val DISCOVER_FINALIZE = 2
        const val RUN_FINALIZE = 3
        const val COMPILE_TYPESCRIPT = 7
        const val DISCOVER_COMPOSE = 8
        const val RUN_COMPOSE = 9
        const val DISCOVER_HISTORY = 10
        const val RUN_HISTORY = 11
        const val DISCOVER_INPUT = 12
        const val RUN_INPUT = 13
        const val DISCOVER_TOOL_LIFECYCLE = 14
        const val RUN_TOOL_LIFECYCLE = 15
        const val RUN_TOOL_LIFECYCLE_NOTIFICATION = 16
        const val DISCOVER_TOOL_COMPOSE = 17
        const val RUN_TOOL_COMPOSE = 18
        const val DISCOVER_SUMMARY = 19
        const val RUN_SUMMARY = 20
        const val DISCOVER_ESTIMATE_HISTORY = 21
        const val RUN_ESTIMATE_HISTORY = 22
        const val DISCOVER_ESTIMATE_FINALIZE = 23
        const val RUN_ESTIMATE_FINALIZE = 24
        const val MAX_SOURCE = 96 * 1024
        const val MAX_JSON = 24 * 1024
        private const val EXECUTION_TIMEOUT = 1_500L
        private val TOOL_NAME = Regex("[A-Za-z_][A-Za-z0-9_]{0,63}$")

        internal fun isEstimateAction(action: Int): Boolean = when (action) {
            DISCOVER_ESTIMATE_HISTORY, RUN_ESTIMATE_HISTORY,
            DISCOVER_ESTIMATE_FINALIZE, RUN_ESTIMATE_FINALIZE -> true
            else -> false
        }

        private val BOOTSTRAP = """
            globalThis.__oxInvoke = (function () {
              ${OxOperitCommonJs.loader}
              const sleep = globalThis.__oxSleep;
              const publish = globalThis.__oxPublish;
              const pending = new Set();
              let completed = false;
              let output;
              let signal;
              const finished = new Promise(resolve => { signal = resolve; });
              globalThis.exports = Object.create(null);
              globalThis.module = {exports: globalThis.exports};
              globalThis.complete = function (value) {
                if (!completed) {
                  completed = true;
                  output = value;
                  signal();
                }
              };
              globalThis.fail = function (value) { throw new Error(String(value)); };
              const readEnv = globalThis.__oxReadEnv;
              const writeEnv = globalThis.__oxWriteEnv;
              globalThis.getEnv = key => typeof key === 'string' ? readEnv(key) : '';
              globalThis.Tools = {System: {sleep: function (seconds) {
                if (!Number.isFinite(seconds) || seconds < 0 || pending.size >= 256) {
                  return Promise.reject(new Error('Invalid delay'));
                }
                const task = sleep(seconds);
                pending.add(task);
                task.then(() => pending.delete(task), () => pending.delete(task));
                return task;
              }}, SoftwareSettings: {writeEnvironmentVariable: function (key, value) {
                const task = Promise.resolve().then(() => {
                  const requested = value == null ? '' : String(value);
                  if (typeof key !== 'string' || !writeEnv(key, requested)) {
                    throw new Error('此工具未获该配置项的写入权限，或值过长');
                  }
                  const stored = requested.trim();
                  return {key: key.trim(), requestedValue: requested, value: stored || null,
                    exists: !!stored, cleared: !stored};
                });
                pending.add(task);
                task.then(() => pending.delete(task), () => pending.delete(task));
                return task;
              }}};
              return async function (name, args, entry, source) {
                function failed(code) {
                  publish(code);
                  return code;
                }
                let result;
                try {
                  const module = entry ? load(entry, source, name) : globalThis.module;
                  const provider = module.exports;
                  let handler = provider && owns(provider, name)
                    ? provider[name]
                    : (entry ? module.handler : globalThis.exports[name]);
                  if (typeof handler !== 'function' && owns(globalThis, name)) {
                    handler = globalThis[name];
                  }
                  if (typeof handler !== 'function') throw new Error('Missing export');
                  result = handler(parse(args));
                  if (result && typeof result.then === 'function') {
                    try { result = await Promise.race([result, finished]); }
                    catch (error) { return failed(error instanceof ModuleError ? 'm' : 'e'); }
                  } else if (result === undefined) {
                    while (!completed && pending.size) await Promise.race([finished, ...pending]);
                  }
                } catch (error) {
                  if (error instanceof ModuleError) return failed('m');
                  throw error;
                }
                const payload = 'v' + (stringify(completed ? output : result) ?? 'null');
                publish(payload);
                return payload;
              };
            })();
        """.trimIndent()
    }
}

/** 观察通知使用单独的隔离服务，工具执行和同步拦截可继续进行。 */
class OxOperitNotificationService : OxOperitScriptService()

class OxOperitEstimateService : OxOperitScriptService()
