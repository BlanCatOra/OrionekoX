package io.github.blancatora.orionekox.runtime.assistant

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class OxAssistantReplyPort(
    messenger: BinaryMessenger,
    private val onIdle: () -> Unit,
) {
    class Request(
        val id: String,
        val prompt: String,
        val context: Context,
        var isVisible: () -> Boolean,
        var openSystem: (Intent) -> Boolean,
        var render: (Map<*, *>) -> Unit,
    ) {
        var started = false
        var movedToChat = false
    }

    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "orionekox/assistant-reply")
    private var ready = false
    private var request: Request? = null
    val busy: Boolean get() = request != null
    private val startupTimeout = Runnable { request?.let { complete(it, "unavailable") } }
    private val handoffTimeout = Runnable { request?.let { cancel(it.id) } }

    init {
        channel.setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            val turn = request?.takeIf { it.id == arguments?.get("id") }
            when (call.method) {
                "ready" -> {
                    ready = call.arguments == true
                    result.success(null)
                    if (ready) dispatch() else request?.let { complete(it, "unavailable") }
                }
                "update" -> {
                    if (turn != null && arguments != null) {
                        if (arguments["terminal"] == true) {
                            request = null
                            main.removeCallbacks(handoffTimeout)
                        }
                        turn.render(arguments)
                        if (request == null) onIdle()
                    }
                    result.success(null)
                }
                "phoneSystem" -> {
                    val action = arguments?.get("action") as? String
                    val response = when {
                        turn == null || arguments == null || action == null -> mapOf("status" to "unavailable")
                        turn.movedToChat -> mapOf("status" to "continue_in_chat")
                        !turn.isVisible() -> mapOf("status" to "unavailable")
                        else -> OxPhoneSystemActions.invoke(
                            turn.context,
                            action,
                            value = arguments["value"],
                            enabled = arguments["enabled"] as? Boolean,
                            query = arguments["query"] as? String,
                            packageName = arguments["package_name"] as? String,
                            open = turn.openSystem,
                        )
                    }
                    result.success(response)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun start(turn: Request): Boolean {
        if (request != null) return false
        request = turn
        main.postDelayed(startupTimeout, 30_000)
        dispatch()
        return true
    }

    private fun dispatch() {
        val turn = request ?: return
        if (!ready || turn.started) return
        if (!turn.movedToChat && !turn.isVisible()) {
            complete(turn, "interrupted")
            return
        }
        main.removeCallbacks(startupTimeout)
        turn.started = true
        channel.invokeMethod(
            "send",
            mapOf("id" to turn.id, "text" to turn.prompt),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (result != true) complete(turn, "unavailable")
                }
                override fun error(code: String, message: String?, details: Any?) =
                    complete(turn, "unavailable")
                override fun notImplemented() = complete(turn, "unavailable")
            },
        )
    }

    fun decide(id: String, approval: String, approved: Boolean) {
        if (request?.takeIf { it.id == id }?.isVisible() != true) return
        channel.invokeMethod("decide", mapOf("id" to id, "approval" to approval, "approved" to approved))
    }

    fun cancel(id: String) {
        val turn = request?.takeIf { it.id == id } ?: return
        turn.isVisible = { false }
        turn.movedToChat = false
        if (!turn.started) {
            complete(turn, "interrupted")
            return
        }
        // 等 Dart 停止同一轮并保存消息后，释放无界面的引擎。
        channel.invokeMethod("cancel", id, object : MethodChannel.Result {
            override fun success(result: Any?) = complete(turn, "interrupted")
            override fun error(code: String, message: String?, details: Any?) = success(null)
            override fun notImplemented() = success(null)
        })
    }

    fun handoff(id: String, toChat: Boolean) {
        val turn = request?.takeIf { it.id == id } ?: return
        if (!turn.started && !toChat) {
            complete(turn, "interrupted")
            return
        }
        turn.isVisible = { false }
        turn.movedToChat = toChat
        turn.openSystem = { false }
        turn.render = {}
        main.postDelayed(handoffTimeout, 120_000)
    }

    fun attached() {
        main.removeCallbacks(handoffTimeout)
    }

    fun close() {
        main.removeCallbacks(startupTimeout)
        main.removeCallbacks(handoffTimeout)
        channel.setMethodCallHandler(null)
        val turn = request ?: return
        request = null
        turn.render(mapOf("state" to "unavailable", "terminal" to true))
    }

    private fun complete(turn: Request, state: String) {
        if (request !== turn) return
        request = null
        main.removeCallbacks(startupTimeout)
        main.removeCallbacks(handoffTimeout)
        turn.render(mapOf("state" to state, "terminal" to true))
        onIdle()
    }
}
