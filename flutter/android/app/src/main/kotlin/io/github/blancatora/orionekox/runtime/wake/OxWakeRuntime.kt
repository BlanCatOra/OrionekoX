package io.github.blancatora.orionekox.runtime.wake

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import java.io.File

/** 状态与服务引用由主线程更新。 */
internal object OxWakeRuntime {
    private var state = "stopped"
    private var reason: String? = null
    private var generation = 0
    private val listeners = mutableSetOf<() -> Unit>()
    private var service: OxWakeCaptureService? = null
    private var phraseStore: OxWakePhrases? = null
    private var startingPhrase: OxWakePhrase? = null

    fun status(context: Context): Map<String, Any?> {
        val available = OxWakeModel.available(context)
        val phrase = if (available) runCatching { phrases(context).read() }.getOrNull() else null
        val notifications = OxWakeNotifications.access(context)
        return mapOf(
            "available" to (phrase != null),
            "state" to if (phrase != null || state == "error") state else "unavailable",
            "wakePhrase" to phrase?.phrase,
            "wakePronunciation" to phrase?.pronunciation.orEmpty(),
            "reason" to reason,
            "microphoneGranted" to microphoneGranted(context),
            "notificationsAllowed" to (notifications.reason == null),
            "appNotificationsAllowed" to notifications.app,
            "listeningNotificationsAllowed" to notifications.listening,
            "detectionNotificationsAllowed" to notifications.detected,
        )
    }

    private fun phrases(context: Context): OxWakePhrases = phraseStore ?: OxWakePhrases(
        context.applicationContext.assets, File(context.noBackupFilesDir, "ox-wake-phrase.json"),
    ).also { phraseStore = it }

    fun editPhrase(context: Context, arguments: Any?, save: Boolean): Map<String, Any> {
        if (!OxWakeModel.available(context)) return OxWakePhrases.failure("本机唤醒实验组件不可用。")
        val input = arguments as? Map<*, *> ?: return OxWakePhrases.failure("请填写唤醒词。")
        val name = input["phrase"] as? String ?: return OxWakePhrases.failure("请填写唤醒词。")
        val pinyin = input["pinyin"]
        if (pinyin != null && pinyin !is String) return OxWakePhrases.failure("拼音必须是文本。")
        return try {
            val store = phrases(context)
            val phrase = store.prepare(name, pinyin)
            if (save) store.save(phrase)
            phrase.result()
        } catch (error: OxChineseWakeKeywords.UnsupportedReading) {
            OxWakePhrases.readingError(error)
        } catch (_: Exception) {
            OxWakePhrases.failure(if (save) "唤醒词保存失败，请重试。" else "无法读取唤醒词词表。")
        }
    }

    fun resetPhrase(context: Context): Map<String, Any> {
        if (!OxWakeModel.available(context)) return OxWakePhrases.failure("本机唤醒实验组件不可用。")
        return try {
            val store = phrases(context)
            val phrase = store.default
            store.save(phrase)
            phrase.result()
        } catch (_: Exception) {
            OxWakePhrases.failure("默认唤醒词恢复失败，请重试。")
        }
    }

    fun observe(listener: () -> Unit) { listeners.add(listener) }
    fun remove(listener: () -> Unit) { listeners.remove(listener) }

    private fun update(next: String, why: String? = null, refreshPhrase: Boolean = false) {
        if (state == next && reason == why && !refreshPhrase) return
        state = next
        reason = why
        listeners.toList().forEach { it() }
    }

    fun microphoneGranted(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    fun requestPermission() = update("requestingPermission")

    fun permissionRejected(reason: String) = update("stopped", reason)

    fun start(activity: Activity): Boolean {
        if (!OxWakeModel.available(activity) || !microphoneGranted(activity)) return false
        if (OxSystemAssistant.isLocked(activity)) {
            update("paused", "locked")
            return false
        }
        OxWakeNotifications.access(activity).reason?.let {
            permissionRejected(it)
            return false
        }
        if (state == "starting" || state == "listening") return true
        val phrase = try {
            phrases(activity).read()
        } catch (_: Exception) {
            update("error", "engineUnavailable")
            return false
        }
        OxWakeNotifications.clearHit(activity)
        val token = ++generation
        startingPhrase = phrase
        update("starting")
        val intent = Intent(activity, OxWakeCaptureService::class.java).setAction(OxWakeCaptureService.START)
            .putExtra(OxWakeCaptureService.RUN_ID, token)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) activity.startForegroundService(intent)
            else activity.startService(intent)
            true
        } catch (_: RuntimeException) {
            startingPhrase = null
            update("error", "serviceUnavailable")
            false
        }
    }

    fun matches(token: Int): Boolean = token == generation

    fun connect(service: OxWakeCaptureService, token: Int): OxWakePhrase? {
        if (!matches(token) || state != "starting") return null
        val phrase = startingPhrase ?: return null
        startingPhrase = null
        this.service = service
        return phrase
    }

    fun started(token: Int) {
        if (matches(token)) update("listening")
    }

    fun ended(owner: OxWakeCaptureService, token: Int, next: String, why: String?) {
        if (service === owner) service = null
        if (matches(token)) update(next, why)
    }

    fun stop(context: Context, paused: Boolean, why: String? = null, refreshPhrase: Boolean = false): Boolean {
        generation++
        startingPhrase = null
        service?.cancelCapture()
        service = null
        OxWakeNotifications.clearHit(context)
        update(if (paused) "paused" else "stopped", why, refreshPhrase)
        return true
    }

    fun pauseForChat(context: Context) {
        if (state == "starting" || state == "listening") stop(context, true, "chatAudio")
    }
}

internal class OxWakePermissionRequest(
    private val activity: Activity,
    private val foreground: () -> Boolean,
) {
    private var permissionPending = false
    private var startWhenVisible = false

    fun setPhrase(arguments: Any?): Map<String, Any> =
        OxWakeRuntime.editPhrase(activity, arguments, save = true).also { result ->
            if (result["ok"] == true) stop(false, refreshPhrase = true)
        }

    fun resetPhrase(): Map<String, Any> = OxWakeRuntime.resetPhrase(activity).also { result ->
        if (result["ok"] == true) stop(false, refreshPhrase = true)
    }

    fun start(): Boolean {
        if (!foreground() || !OxWakeModel.available(activity) || OxSystemAssistant.isLocked(activity)) return false
        if (permissionPending || startWhenVisible) return true
        val missing = buildList {
            if (!OxWakeRuntime.microphoneGranted(activity)) add(Manifest.permission.RECORD_AUDIO)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (missing.isEmpty()) return OxWakeRuntime.start(activity)
        permissionPending = true
        OxWakeRuntime.requestPermission()
        activity.requestPermissions(missing.toTypedArray(), PERMISSION)
        return true
    }

    fun result(requestCode: Int): Boolean {
        if (requestCode != PERMISSION) return false
        if (!permissionPending) return true
        permissionPending = false
        val notificationReason = OxWakeNotifications.access(activity).reason
        when {
            !OxWakeRuntime.microphoneGranted(activity) -> OxWakeRuntime.permissionRejected("microphoneDenied")
            notificationReason != null -> OxWakeRuntime.permissionRejected(notificationReason)
            else -> {
                startWhenVisible = true
                onVisible()
            }
        }
        return true
    }

    fun onVisible() {
        if (!startWhenVisible || !foreground()) return
        startWhenVisible = false
        OxWakeRuntime.start(activity)
    }

    fun stop(paused: Boolean, refreshPhrase: Boolean = false): Boolean {
        permissionPending = false
        startWhenVisible = false
        return OxWakeRuntime.stop(activity, paused, refreshPhrase = refreshPhrase)
    }

    fun onStop() {
        if (permissionPending || startWhenVisible) stop(false)
    }

    companion object { private const val PERMISSION = 0x4f58 }
}
