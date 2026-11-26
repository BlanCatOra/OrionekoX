package io.github.blancatora.orionekox.runtime

import android.app.Service
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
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

/** 在 Android 隔离进程中执行选中的 Operit 工具。 */
class OxOperitScriptService : Service() {
    private val jobs = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val inbox = Messenger(Handler(Looper.getMainLooper()) { request ->
        if (request.what != RUN_TOOL) return@Handler false
        val recipient = request.replyTo ?: return@Handler false
        val args = request.data
        jobs.launch {
            val response = try {
                val source = args.getString("source") ?: ""
                val arguments = args.getString("arguments") ?: ""
                val tool = args.getString("tool") ?: ""
                require(source.length in 1..MAX_SOURCE && arguments.length <= MAX_JSON)
                require(TOOL_NAME.matches(tool))
                evaluate(source, tool, arguments)
            } catch (_: TimeoutCancellationException) {
                failure("Operit 工具执行超时")
            } catch (_: QuickJsInterruptedException) {
                failure("Operit 工具执行超时")
            } catch (error: CancellationException) {
                throw error
            } catch (_: LinkageError) {
                failure("Operit JavaScript 引擎无法启动")
            } catch (_: Exception) {
                failure("Operit 工具执行失败，请检查脚本和参数")
            }
            try {
                recipient.send(Message.obtain(null, RUN_TOOL).apply { data = response })
            } catch (_: RemoteException) {
                // 调用方已离开。
            }
        }
        true
    })

    override fun onBind(intent: Intent): IBinder = inbox.binder

    override fun onDestroy() {
        jobs.cancel()
        super.onDestroy()
    }

    private suspend fun evaluate(source: String, tool: String, arguments: String): Bundle =
        withTimeout(EXECUTION_TIMEOUT) {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.memoryLimit = 16L * 1024L * 1024L
                engine.maxStackSize = 256L * 1024L
                engine.evaluationTimeoutMillis = EXECUTION_TIMEOUT
                engine.asyncFunction("__oxSleep") { args ->
                    val seconds = (args.firstOrNull() as? Number)?.toDouble()
                    require(seconds != null && seconds.isFinite() && seconds >= 0)
                    delay((seconds * 1000).toLong().coerceAtMost(EXECUTION_TIMEOUT + 1))
                    null
                }
                val published = CompletableDeferred<String>()
                engine.function("__oxPublish") { args ->
                    val value = args.firstOrNull() as? String
                    if (value != null) published.complete(value)
                    null
                }
                val call = "await __oxInvoke(${JSONObject.quote(tool)}, ${JSONObject.quote(arguments)});"
                val result = coroutineScope {
                    val evaluation = async { engine.evaluate<String>("$BOOTSTRAP\n$source\n;$call") }
                    val value = select<String> {
                        published.onAwait { it }
                        evaluation.onAwait { it }
                    }
                    evaluation.cancelAndJoin()
                    value
                }
                if (result == "e") return@withTimeout failure("Operit 工具返回了 Promise 拒绝")
                require(result.startsWith('v') && result.length <= MAX_JSON + 1)
                Bundle().apply { putString("output", result.substring(1)) }
            }
        }

    private fun failure(message: String) = Bundle().apply { putString("error", message) }

    companion object {
        const val RUN_TOOL = 1
        const val MAX_SOURCE = 96 * 1024
        const val MAX_JSON = 24 * 1024
        private const val EXECUTION_TIMEOUT = 1_500L
        private val TOOL_NAME = Regex("[A-Za-z_][A-Za-z0-9_]{0,63}$")

        private val BOOTSTRAP = """
            globalThis.__oxInvoke = (function () {
              const owns = Function.call.bind(Object.prototype.hasOwnProperty);
              const stringify = JSON.stringify;
              const parse = JSON.parse;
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
              globalThis.Tools = {System: {sleep: function (seconds) {
                if (!Number.isFinite(seconds) || seconds < 0 || pending.size >= 256) {
                  return Promise.reject(new Error('Invalid delay'));
                }
                const task = sleep(seconds);
                pending.add(task);
                task.then(() => pending.delete(task), () => pending.delete(task));
                return task;
              }}};
              return async function (name, args) {
                const provider = globalThis.module.exports;
                let handler = provider && owns(provider, name) ? provider[name] : globalThis.exports[name];
                if (typeof handler !== 'function' && owns(globalThis, name)) handler = globalThis[name];
                if (typeof handler !== 'function') throw new Error('Missing export');
                let result = handler(parse(args));
                if (result && typeof result.then === 'function') {
                  try { result = await Promise.race([result, finished]); }
                  catch (_) { publish('e'); return 'e'; }
                } else if (result === undefined) {
                  while (!completed && pending.size) {
                    await Promise.race([finished, ...pending]);
                  }
                }
                const payload = 'v' + (stringify(completed ? output : result) ?? 'null');
                publish(payload);
                return payload;
              };
            })();
        """.trimIndent()
    }
}
