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
import java.util.PriorityQueue
import org.mozilla.javascript.BaseFunction
import org.mozilla.javascript.Context
import org.mozilla.javascript.ContextFactory
import org.mozilla.javascript.Function
import org.mozilla.javascript.Scriptable
import org.mozilla.javascript.ScriptableObject
import org.mozilla.javascript.Undefined

/** 执行独立 Operit JavaScript 工具。脚本作用域仅接收当前调用的参数。 */
class OxOperitScriptService : Service() {
    private val inbox = Messenger(Handler(Looper.getMainLooper()) { request ->
        if (request.what != RUN_TOOL || request.replyTo == null) return@Handler false
        val response = try {
            val args = request.data
            val source = args.getString("source") ?: ""
            val arguments = args.getString("arguments") ?: ""
            val tool = args.getString("tool") ?: ""
            require(source.length in 1..MAX_SOURCE && arguments.length <= MAX_JSON)
            require(TOOL_NAME.matches(tool))
            Bundle().apply { putString("output", evaluate(source, tool, arguments)) }
        } catch (_: ScriptDeadline) {
            Bundle().apply { putString("error", "Operit 工具执行超时") }
        } catch (_: ScriptRejected) {
            Bundle().apply { putString("error", "Operit 工具返回了 Promise 拒绝") }
        } catch (_: StackOverflowError) {
            Bundle().apply { putString("error", "Operit 脚本调用层级过深") }
        } catch (_: Exception) {
            Bundle().apply { putString("error", "Operit 工具执行失败，请检查脚本和参数") }
        }
        try {
            request.replyTo.send(Message.obtain(null, RUN_TOOL).apply { data = response })
        } catch (_: RemoteException) {
            // 调用方已离开。
        }
        true
    })

    override fun onBind(intent: Intent): IBinder = inbox.binder

    private fun evaluate(source: String, tool: String, arguments: String): String {
        val deadline = System.nanoTime() + 1_500_000_000L
        val factory = object : ContextFactory() {
            override fun makeContext(): Context = super.makeContext().apply {
                optimizationLevel = -1
                languageVersion = Context.VERSION_ES6
                instructionObserverThreshold = 1_000
                setClassShutter { false }
            }

            override fun observeInstructionCount(cx: Context, instructionCount: Int) {
                if (System.nanoTime() > deadline) throw ScriptDeadline()
            }
        }
        return factory.call { context ->
            val scope = context.initSafeStandardObjects()
            val tasks = PriorityQueue(compareBy<Delay> { it.readyAt })
            val schedule = object : BaseFunction() {
                override fun call(
                    cx: Context, scope: Scriptable, thisObj: Scriptable, args: Array<out Any?>,
                ): Any {
                    val seconds = Context.toNumber(args.getOrNull(0))
                    val callback = args.getOrNull(1) as? Function
                    if (!seconds.isFinite() || seconds < 0 || callback == null || tasks.size >= 256) {
                        throw Context.reportRuntimeError("Invalid delay")
                    }
                    val now = System.nanoTime()
                    val duration = (seconds * 1_000_000_000).toLong().coerceAtMost((deadline - now).coerceAtLeast(0))
                    tasks.add(Delay(now + duration, callback))
                    return Undefined.instance
                }
            }
            val bootstrap = context.evaluateString(scope, BOOTSTRAP, "bootstrap", 1, null) as Function
            val invoke = bootstrap.call(context, scope, scope, arrayOf(schedule)) as Function
            context.evaluateString(scope, source, "tool", 1, null)
            val poll = invoke.call(context, scope, scope, arrayOf(tool, arguments)) as Function
            val result = awaitResult(context, scope, poll, tasks, deadline)
            require(result.length <= MAX_JSON)
            result
        }
    }

    private fun awaitResult(
        context: Context, scope: Scriptable, poll: Function,
        tasks: PriorityQueue<Delay>, deadline: Long,
    ): String {
        while (true) {
            if (System.nanoTime() >= deadline) throw ScriptDeadline()
            context.processMicrotasks()
            val (status, output) = poll.call(context, scope, scope, emptyArray()).toString()
                .let { it.first() to it.substring(1) }
            when (status) {
                'v' -> return output
                'e' -> throw ScriptRejected()
                'n' -> if (tasks.isEmpty()) return "null"
            }
            val wakeAt = tasks.peek()?.readyAt ?: deadline
            val waitNanos = wakeAt - System.nanoTime()
            if (waitNanos > 0) {
                Thread.sleep(waitNanos / 1_000_000L, (waitNanos % 1_000_000L).toInt())
            }
            if (System.nanoTime() >= deadline) throw ScriptDeadline()
            tasks.poll()?.callback?.call(context, scope, scope, emptyArray())
        }
    }

    private data class Delay(val readyAt: Long, val callback: Function)
    private class ScriptDeadline : Error()
    private class ScriptRejected : Exception()

    companion object {
        const val RUN_TOOL = 1
        const val MAX_SOURCE = 96 * 1024
        const val MAX_JSON = 24 * 1024
        private val TOOL_NAME = Regex("[A-Za-z_][A-Za-z0-9_]{0,63}")

        private val BOOTSTRAP = """
            (function (schedule) {
              var global = this;
              var owns = Function.call.bind(Object.prototype.hasOwnProperty);
              var stringify = JSON.stringify;
              var parse = JSON.parse;
              var PromiseType = Promise;
              global.exports = Object.create(null);
              global.module = {exports: global.exports};
              var settled = false;
              var rejected = false;
              var result;
              function complete(value) {
                if (!settled) { settled = true; result = value; }
              }
              global.complete = complete;
              global.fail = function (value) { throw new Error(String(value)); };
              global.Tools = {System: {sleep: function (seconds) {
                return new PromiseType(function (resolve) { schedule(seconds, resolve); });
              }}};
              return function (name, args) {
                var provider = global.module.exports;
                var handler = provider && owns(provider, name) ? provider[name] : global.exports[name];
                if (typeof handler !== 'function' && owns(global, name)) handler = global[name];
                if (typeof handler !== 'function') throw new Error('Missing export');
                var value = handler(parse(args));
                var async = value && typeof value.then === 'function';
                if (async) value.then(complete, function () {
                  if (!settled) { settled = true; rejected = true; }
                });
                else if (value !== undefined) complete(value);
                return function () {
                  if (rejected) return 'e';
                  if (settled) return 'v' + (stringify(result) || 'null');
                  return async ? 'p' : 'n';
                };
              };
            })
        """.trimIndent()
    }
}
