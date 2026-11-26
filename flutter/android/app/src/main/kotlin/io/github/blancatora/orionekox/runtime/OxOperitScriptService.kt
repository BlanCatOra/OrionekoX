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
import org.mozilla.javascript.Context
import org.mozilla.javascript.ContextFactory
import org.mozilla.javascript.ScriptableObject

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
            ScriptableObject.putProperty(scope, "oxToolName", tool)
            ScriptableObject.putProperty(scope, "oxToolArguments", arguments)
            context.evaluateString(scope, BOOTSTRAP, "bootstrap", 1, null)
            context.evaluateString(scope, source, "tool", 1, null)
            val result = context.evaluateString(scope, INVOKE, "invoke", 1, null).toString()
            require(result.length <= MAX_JSON)
            result
        }
    }

    private class ScriptDeadline : Error()

    companion object {
        const val RUN_TOOL = 1
        const val MAX_SOURCE = 96 * 1024
        const val MAX_JSON = 24 * 1024
        private val TOOL_NAME = Regex("[A-Za-z_][A-Za-z0-9_]{0,63}")

        private val BOOTSTRAP = """
            var exports = Object.create(null);
            var module = {exports: exports};
            var oxCompleted = false;
            var oxResult;
            function complete(value) { oxCompleted = true; oxResult = value; }
            function fail(value) { throw new Error(String(value)); }
        """.trimIndent()

        private val INVOKE = """
            (function () {
              var provider = module.exports;
              var handler = provider && Object.prototype.hasOwnProperty.call(provider, oxToolName)
                  ? provider[oxToolName] : exports[oxToolName];
              if (typeof handler !== 'function') throw new Error('Missing export');
              var value = handler(JSON.parse(oxToolArguments));
              if (oxCompleted) value = oxResult;
              if (value && typeof value.then === 'function') throw new Error('Async export');
              return JSON.stringify(value === undefined ? null : value);
            })();
        """.trimIndent()
    }
}
