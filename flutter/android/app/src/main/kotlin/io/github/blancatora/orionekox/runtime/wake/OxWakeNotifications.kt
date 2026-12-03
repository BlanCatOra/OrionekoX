package io.github.blancatora.orionekox.runtime.wake

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.assistant.OxAssistantOverlayActivity
import io.github.blancatora.orionekox.runtime.assistant.OxAssistantSource
import io.github.blancatora.orionekox.runtime.assistant.OxAssistantVoiceService
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import java.util.UUID

/** 只在主线程处理系统面板及通知的唤醒令牌。 */
internal object OxWakeNotifications {
    const val LISTENING_ID = 0x4f571
    const val ARG_WAKE = "io.github.blancatora.orionekox.WAKE_ID"
    private const val HIT_ID = 0x4f572
    private const val LISTENING = "ox_wake_listening"
    private const val HIT = "ox_wake_detected"
    private const val VALID_MS = 30_000L
    private val main = Handler(Looper.getMainLooper())
    private var assistant: OxAssistantVoiceService? = null
    private var hit: String? = null
    private var hitUntil = 0L

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    data class Access(val app: Boolean, val listening: Boolean, val detected: Boolean) {
        val reason: String?
            get() = when {
                !app -> "notificationsDenied"
                !listening -> "listeningNotificationDenied"
                !detected -> "detectionNotificationDenied"
                else -> null
            }
    }

    fun access(context: Context): Access {
        val manager = manager(context) ?: return Access(false, true, true)
        val app = manager.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return Access(app, true, true)
        return Access(
            app = app,
            listening = manager.getNotificationChannel(LISTENING)?.importance != NotificationManager.IMPORTANCE_NONE,
            detected = manager.getNotificationChannel(HIT)?.importance != NotificationManager.IMPORTANCE_NONE,
        )
    }

    fun openSettings(activity: Activity, target: String?): Boolean {
        val channel = when (target) {
            "app" -> null
            "listening" -> LISTENING
            "detected" -> HIT
            else -> return false
        }
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(if (channel == null) Settings.ACTION_APP_NOTIFICATION_SETTINGS else Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                .apply { if (channel != null) putExtra(Settings.EXTRA_CHANNEL_ID, channel) }
        } else {
            if (channel != null) return false
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}"))
        }
        return OxSystemAssistant.tryStart { activity.startActivity(intent) }
    }

    private fun builder(context: Context, id: String, name: Int, importance: Int): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager(context)?.createNotificationChannel(NotificationChannel(id, context.getString(name), importance))
            Notification.Builder(context, id)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder.setSmallIcon(R.drawable.ic_notification).setVisibility(Notification.VISIBILITY_SECRET)
    }

    fun listening(context: Context, token: Int): Notification {
        fun action(name: Int, request: Int, action: String): Notification.Action {
            val intent = Intent(context, OxWakeCaptureService::class.java).setAction(action)
                .putExtra(OxWakeCaptureService.RUN_ID, token)
            val pending = PendingIntent.getService(context, request, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_CANCEL_CURRENT)
            return Notification.Action.Builder(null, context.getString(name), pending).build()
        }
        return builder(context, LISTENING, R.string.ox_wake_listening, NotificationManager.IMPORTANCE_LOW)
            .setContentTitle(context.getString(R.string.ox_wake_listening))
            .setContentText(context.getString(R.string.ox_wake_local))
            .setOngoing(true)
            .addAction(action(R.string.ox_wake_pause, 0, OxWakeCaptureService.PAUSE))
            .addAction(action(R.string.ox_wake_stop, 1, OxWakeCaptureService.STOP))
            .build()
    }

    fun bind(voiceService: OxAssistantVoiceService) { assistant = voiceService }
    fun unbind(voiceService: OxAssistantVoiceService) {
        if (assistant === voiceService) assistant = null
    }

    fun detected(context: Context) {
        if (OxSystemAssistant.isLocked(context)) return
        val app = context.applicationContext
        val id = UUID.randomUUID().toString()
        hit = id
        hitUntil = SystemClock.elapsedRealtime() + VALID_MS
        val voiceService = assistant
        if (voiceService != null && OxSystemAssistant.isDefault(context)) {
            val requested = runCatching {
                voiceService.showSession(Bundle().apply { putString(ARG_WAKE, id) }, 0)
            }.isSuccess
            if (requested) main.postDelayed({ fallback(app, id) }, 1800L) else fallback(app, id)
        } else {
            fallback(app, id)
        }
        main.postDelayed({ if (hit == id) clearHit(app) }, VALID_MS)
    }

    fun panelShown(context: Context, args: Bundle?) {
        val id = args?.getString(ARG_WAKE) ?: return
        if (current(id)) clearHit(context)
    }

    fun allowPanel(args: Bundle?): Boolean = args?.getString(ARG_WAKE)?.let(::current) ?: true

    fun fallback(context: Context, id: String?) {
        if (id == null || !current(id)) return
        if (OxSystemAssistant.isLocked(context)) {
            clearHit(context)
            return
        }
        val intent = Intent(context, OxWakeNotificationActivity::class.java).putExtra(ARG_WAKE, id)
        val pending = PendingIntent.getActivity(
            context, HIT_ID, intent, PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = builder(context, HIT, R.string.ox_wake_detected, NotificationManager.IMPORTANCE_DEFAULT)
            .setContentTitle(context.getString(R.string.ox_wake_detected))
            .setContentText(context.getString(R.string.ox_wake_open_chat))
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        manager(context)?.notify(HIT_ID, notification)
    }

    private fun current(id: String): Boolean = hit == id && SystemClock.elapsedRealtime() < hitUntil

    fun claimHit(context: Context, id: String?): Boolean {
        if (id == null || !current(id)) return false
        clearHit(context)
        return !OxSystemAssistant.isLocked(context)
    }

    fun clearHit(context: Context) {
        if (hit == null) return
        hit = null
        manager(context)?.cancel(HIT_ID)
    }
}

class OxWakeNotificationActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (OxWakeNotifications.claimHit(this, intent.getStringExtra(OxWakeNotifications.ARG_WAKE))) {
            val launch = OxAssistantOverlayActivity.intent(this, OxAssistantSource.LocalWakeNotification)
            if (launch != null) OxSystemAssistant.tryStart { startActivity(launch) }
        }
        finish()
    }
}
