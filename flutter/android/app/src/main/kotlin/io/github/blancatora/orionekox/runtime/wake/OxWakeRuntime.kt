package io.github.blancatora.orionekox.runtime.wake

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant

/** 状态与服务引用由主线程更新。 */
internal object OxWakeRuntime {
    private var state = "stopped"
    private var reason: String? = null
    private var generation = 0
    private val listeners = mutableSetOf<() -> Unit>()
    private var service: OxWakeCaptureService? = null

    fun status(context: Context): Map<String, Any?> {
        val available = OxWakeModel.available(context)
        return mapOf(
            "available" to available,
            "state" to if (available || state == "error") state else "unavailable",
            "wakePhrase" to OxWakeModel.phrase.takeIf { available },
            "reason" to reason,
            "microphoneGranted" to microphoneGranted(context),
            "notificationsAllowed" to OxWakeNotifications.allowed(context),
        )
    }

    fun observe(listener: () -> Unit) { listeners.add(listener) }
    fun remove(listener: () -> Unit) { listeners.remove(listener) }

    private fun update(next: String, why: String? = null) {
        if (state == next && reason == why) return
        state = next
        reason = why
        listeners.toList().forEach { it() }
    }

    fun microphoneGranted(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    fun requestPermission() = update("requestingPermission")

    fun permissionRejected(notifications: Boolean) =
        update("stopped", if (notifications) "notificationsDenied" else "microphoneDenied")

    fun start(activity: Activity): Boolean {
        if (!OxWakeModel.available(activity) || !microphoneGranted(activity)) return false
        if (OxSystemAssistant.isLocked(activity)) {
            update("paused", "locked")
            return false
        }
        if (!OxWakeNotifications.allowed(activity)) {
            permissionRejected(true)
            return false
        }
        if (state == "starting" || state == "listening") return true
        OxWakeNotifications.clearHit(activity)
        val token = ++generation
        update("starting")
        val intent = Intent(activity, OxWakeCaptureService::class.java).setAction(OxWakeCaptureService.START)
            .putExtra(OxWakeCaptureService.RUN_ID, token)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) activity.startForegroundService(intent)
            else activity.startService(intent)
            true
        } catch (_: RuntimeException) {
            update("error", "serviceUnavailable")
            false
        }
    }

    fun matches(token: Int): Boolean = token == generation

    fun connect(service: OxWakeCaptureService, token: Int): Boolean {
        if (!matches(token) || state != "starting") return false
        this.service = service
        return true
    }

    fun started(token: Int) {
        if (matches(token)) update("listening")
    }

    fun ended(owner: OxWakeCaptureService, token: Int, next: String, why: String?) {
        if (service === owner) service = null
        if (matches(token)) update(next, why)
    }

    fun stop(context: Context, paused: Boolean, why: String? = null): Boolean {
        generation++
        service?.cancelCapture()
        service = null
        OxWakeNotifications.clearHit(context)
        update(if (paused) "paused" else "stopped", why)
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
        when {
            !OxWakeRuntime.microphoneGranted(activity) -> OxWakeRuntime.permissionRejected(false)
            !OxWakeNotifications.allowed(activity) -> OxWakeRuntime.permissionRejected(true)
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

    fun stop(paused: Boolean): Boolean {
        permissionPending = false
        startWhenVisible = false
        return OxWakeRuntime.stop(activity, paused)
    }

    fun onStop() {
        if (permissionPending || startWhenVisible) stop(false)
    }

    companion object { private const val PERMISSION = 0x4f58 }
}
