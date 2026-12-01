package io.github.blancatora.orionekox.runtime.assistant

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.runtime.OxIncomingShares
import java.util.UUID

internal enum class OxAssistantMode(val wireName: String) {
    Voice("voice"),
    Text("text"),
}

internal enum class OxAssistantSource(val wireName: String, val requiresDefault: Boolean) {
    VoiceInteraction("voiceInteraction", true),
    AssistIntent("assistIntent", true),
    QuickSettings("quickSettings", false),
    ExternalShortcut("externalShortcut", false),
    LocalWakeNotification("localWakeNotification", false),
    VolumeShortcut("volumeShortcut", false),
    Preview("preview", false),
}

internal object OxAssistantActivations {
    private const val OPEN_CHAT = "io.github.blancatora.orionekox.action.OPEN_ASSISTANT_CHAT"
    private const val LAUNCH_ID = "assistant_launch_id"
    private const val ACTIVATION_VALID_MS = 120_000L

    internal data class Activation(
        val id: String,
        val mode: OxAssistantMode,
        val source: OxAssistantSource,
        val canReturnToCaller: Boolean,
        val sessionId: String?,
        val createdAt: Long = SystemClock.elapsedRealtime(),
    ) {
        fun expired(): Boolean = SystemClock.elapsedRealtime() - createdAt >= ACTIVATION_VALID_MS

        fun asMap(): Map<String, Any> = mapOf(
            "id" to id,
            "mode" to mode.wireName,
            "source" to source.wireName,
            "canReturnToCaller" to canReturnToCaller,
        ) + (sessionId?.let { mapOf("sessionId" to it) } ?: emptyMap())
    }

    // 原生组件和 MainActivity 在同一进程的主线程传递一次性令牌。
    private var launching: Activation? = null
    private var pending: Activation? = null
    private var visibleMainActivities = 0

    fun onMainActivityStarted() {
        visibleMainActivities++
    }

    fun onMainActivityStopped() {
        visibleMainActivities--
    }

    fun launchIntent(
        context: Context,
        mode: OxAssistantMode,
        source: OxAssistantSource,
        target: Class<out Activity> = MainActivity::class.java,
        sessionId: String? = null,
    ): Intent? {
        if (!OxSystemAssistant.canOpen(context, source)) return null
        val activation = Activation(
            UUID.randomUUID().toString(), mode, source,
            canReturnToCaller = visibleMainActivities == 0 &&
                source != OxAssistantSource.ExternalShortcut && mode == OxAssistantMode.Voice,
            sessionId = sessionId,
        )
        launching = activation
        return Intent(context, target).setAction(OPEN_CHAT)
            .putExtra(LAUNCH_ID, activation.id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }

    fun cancel(intent: Intent) {
        if (matching(intent) != null) launching = null
    }

    fun forward(activity: Activity, intent: Intent) {
        val activation = matching(intent) ?: return
        if (!OxSystemAssistant.canOpen(activity, activation.source)) {
            launching = null
            return
        }
        val main = Intent(intent).setClass(activity, MainActivity::class.java)
        if (!OxSystemAssistant.tryStart { activity.startActivity(main) }) launching = null
    }

    fun receive(context: Context, intent: Intent): Boolean {
        val activation = matching(intent) ?: return false
        launching = null
        if (!OxSystemAssistant.canOpen(context, activation.source)) return false
        pending = activation
        return true
    }

    fun pending(context: Context): Activation? {
        val activation = pending ?: return null
        if (activation.expired() || !OxSystemAssistant.canOpen(context, activation.source)) pending = null
        return pending
    }

    fun clearPending() {
        pending = null
    }

    private fun matching(intent: Intent): Activation? {
        if (intent.action != OPEN_CHAT) return null
        val id = runCatching { intent.getStringExtra(LAUNCH_ID) }.getOrNull() ?: return null
        return launching?.takeIf { it.id == id && !it.expired() }
    }
}

/** 将系统助手任务中的操作交给普通应用任务。 */
class OxAssistantLaunchActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action == OxIncomingShares.OPEN) {
            val opened = OxSystemAssistant.canOpen(this, OxAssistantSource.VoiceInteraction) &&
                OxSystemAssistant.tryStart { startActivity(Intent(this, MainActivity::class.java).apply {
                    action = OxIncomingShares.OPEN
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }) }
            if (!opened) {
                val id = intent.getStringExtra(OxAssistantScreen.REQUEST_ID)
                if (id != null) runCatching { OxIncomingShares.cancel(applicationContext, id) }
            }
        } else {
            OxAssistantActivations.forward(this, intent)
        }
        finish()
    }
}

class OxExternalAssistantShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action == Intent.ACTION_VIEW) {
            val mode = when (intent.dataString) {
                "orionekox://assistant/open", "orionekox://assistant/open?mode=text" -> OxAssistantMode.Text
                "orionekox://assistant/open?mode=voice" -> OxAssistantMode.Voice
                else -> null
            }
            if (mode != null) {
                val launch = OxAssistantActivations.launchIntent(this, mode, OxAssistantSource.ExternalShortcut)
                if (launch != null && !OxSystemAssistant.tryStart { startActivity(launch) }) {
                    OxAssistantActivations.cancel(launch)
                }
            }
        }
        finish()
    }
}
