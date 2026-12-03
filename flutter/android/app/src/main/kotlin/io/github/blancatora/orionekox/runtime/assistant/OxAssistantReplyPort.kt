package io.github.blancatora.orionekox.runtime.assistant

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.runtime.OxVoiceAudio
import io.github.blancatora.orionekox.runtime.speech.OxLocalSpeechBridge

internal class OxAssistantReplyPort(
    private val messenger: BinaryMessenger,
    private val onIdle: () -> Unit,
) {
    class Request(
        val id: String,
        val prompt: String?,
        val destination: Map<*, *>?,
        val context: Context,
        var isVisible: () -> Boolean,
        var openSystem: (Intent) -> Boolean,
        var render: (Map<*, *>) -> Unit,
        val voiceActivity: Activity? = null,
    ) {
        var started = false
        var movedToChat = false
        var voiceAudio: OxVoiceAudio? = null
        var localSpeech: OxLocalSpeechBridge? = null

        fun closeVoice() {
            voiceAudio?.close()
            voiceAudio = null
            localSpeech?.close()
            localSpeech = null
        }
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
                            turn.closeVoice()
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
        val host = turn.voiceActivity
        if (host != null) {
            turn.voiceAudio = OxVoiceAudio(
                host, messenger, "orionekox/assistant-voice-audio",
                canUseAudio = {
                    request === turn && turn.isVisible() && !host.isFinishing && !host.isDestroyed
                },
            )
            turn.localSpeech = OxLocalSpeechBridge(
                host, messenger, "orionekox/assistant-local-speech",
            ).also { it.start() }
        }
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
        turn.started = true
        if (turn.destination == null) {
            channel.invokeMethod("destination", null, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (request !== turn) return
                    main.removeCallbacks(startupTimeout)
                    request = null
                    turn.render(mapOf("destination" to result))
                    onIdle()
                }
                override fun error(code: String, message: String?, details: Any?) = success(null)
                override fun notImplemented() = success(null)
            })
            return
        }
        main.removeCallbacks(startupTimeout)
        channel.invokeMethod(
            if (turn.voiceActivity == null) "send" else "speak",
            mapOf("id" to turn.id, "text" to turn.prompt, "destination" to turn.destination),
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

    fun finishVoice(id: String) {
        if (request?.takeIf { it.id == id && it.voiceActivity != null }?.isVisible() == true) {
            channel.invokeMethod("finishVoice", id)
        }
    }

    fun requestingVoicePermission(activity: Activity): Boolean =
        request?.takeIf { it.voiceActivity === activity }?.voiceAudio?.requestingPermission == true

    fun voicePermissionResult(activity: Activity, code: Int, grants: IntArray): Boolean =
        request?.takeIf { it.voiceActivity === activity }?.voiceAudio?.permissionResult(code, grants) == true

    fun cancel(id: String) {
        val turn = request?.takeIf { it.id == id } ?: return
        turn.isVisible = { false }
        turn.movedToChat = false
        turn.voiceAudio?.stop()
        if (!turn.started || turn.destination == null) {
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
        if (!turn.started && (!toChat || turn.voiceActivity != null)) {
            complete(turn, "interrupted")
            return
        }
        turn.isVisible = { false }
        turn.movedToChat = toChat
        turn.openSystem = { false }
        turn.render = {}
        main.postDelayed(handoffTimeout, 120_000)
        if (turn.voiceActivity != null) {
            channel.invokeMethod("handoffVoice", id, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    turn.closeVoice()
                    if (result != true) complete(turn, "interrupted")
                }
                override fun error(code: String, message: String?, details: Any?) = success(false)
                override fun notImplemented() = success(false)
            })
        }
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
        turn.closeVoice()
        turn.render(mapOf("state" to "unavailable", "terminal" to true))
    }

    private fun complete(turn: Request, state: String) {
        if (request !== turn) return
        request = null
        main.removeCallbacks(startupTimeout)
        main.removeCallbacks(handoffTimeout)
        turn.closeVoice()
        turn.render(mapOf("state" to state, "terminal" to true))
        onIdle()
    }
}
