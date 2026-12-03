package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.R
import org.telegram.ox.terminalnative.TerminalPty
import java.util.UUID

/** 用户打开的交互式终端。服务与通知只跟随本进程的活动会话。 */
class OxTerminalSessionService : Service() {
    private var lastStartId = 0
    private var retiring = false
    private var notificationAllowed = false
    private val notificationChanges = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == NotificationManager.ACTION_NOTIFICATION_CHANNEL_BLOCK_STATE_CHANGED &&
                intent.getStringExtra(NotificationManager.EXTRA_NOTIFICATION_CHANNEL_ID) != CHANNEL) return
            syncNotificationPermission()
        }
    }

    override fun onCreate() {
        super.onCreate()
        notificationAllowed = canPostNotification()
        if (Build.VERSION.SDK_INT >= 28) {
            val filter = IntentFilter(NotificationManager.ACTION_APP_BLOCK_STATE_CHANGED).apply {
                addAction(NotificationManager.ACTION_NOTIFICATION_CHANNEL_BLOCK_STATE_CHANGED)
            }
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(notificationChanges, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(notificationChanges, filter)
            }
        }
    }

    private fun canPostNotification(): Boolean {
        val manager = getSystemService(NotificationManager::class.java)
        return manager.areNotificationsEnabled() && (Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
    }

    private fun syncNotificationPermission() {
        val allowed = canPostNotification()
        if (notificationAllowed == allowed) return
        notificationAllowed = allowed
        // 解除系统屏蔽后 Android 不会重新投递先前撤下的通知。
        if (allowed && !retiring && sessions.isNotEmpty()) promote()
        changed?.invoke()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        retiring = false
        if (intent?.action == STOP) {
            stopTerminals(this, intent.data?.lastPathSegment)
            if (sessions.isEmpty()) retire()
            return START_NOT_STICKY
        }
        pendingStart = false
        // 最后一个终端可能在 Android 派发启动请求前已经退出。
        if (promote()) {
            current = this
            if (sessions.isEmpty()) retire()
        }
        changed?.invoke()
        return START_NOT_STICKY
    }

    private fun promote(): Boolean = try {
        val notice = notification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTICE, notice)
        }
        true
    } catch (_: RuntimeException) {
        retire()
        false
    }

    @Suppress("DEPRECATION")
    private fun notification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "终端会话", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, CHANNEL)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val uri = Uri.Builder().scheme("ox-terminal").authority(packageName).appendPath(revision).build()
        val open = Intent(this, MainActivity::class.java).setAction(OPEN).setData(uri)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("OrionekoX 终端")
            .setContentText(if (sessions.isEmpty()) "终端已结束" else "管理后台会话与通知")
            .setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE))
            .setOnlyAlertOnce(true).setOngoing(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_SERVICE)
        if (sessions.isNotEmpty()) {
            if (Build.VERSION.SDK_INT >= 26) {
                val settings = PendingIntent.getActivity(
                    this, 0x4f5854, channelSettings(this), PendingIntent.FLAG_IMMUTABLE,
                )
                builder.addAction(Notification.Action.Builder(null, "通知设置", settings).build())
            }
            val stop = Intent(this, OxTerminalSessionService::class.java).setAction(STOP).setData(uri)
            val action = PendingIntent.getService(this, 0, stop, PendingIntent.FLAG_IMMUTABLE)
            builder.addAction(Notification.Action.Builder(null, "停止全部", action).build())
        }
        return builder.build()
    }

    private fun retire() {
        if (retiring) return
        retiring = true
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelfResult(lastStartId)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 28) unregisterReceiver(notificationChanges)
        if (current === this) current = null
        changed?.invoke()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val CHANNEL = "ox_terminal_sessions"
        private const val NOTICE = 0x4f5854
        private const val OPEN = "io.github.blancatora.orionekox.OPEN_TERMINALS"
        private const val STOP = "io.github.blancatora.orionekox.STOP_TERMINALS"

        // 主线程维护句柄与版本。旧通知的按钮不能操作后来打开的终端。
        private val sessions = mutableMapOf<String, TerminalPty>()
        private var revision = UUID.randomUUID().toString()
        private var pendingStart = false
        private var stopping = false
        private var current: OxTerminalSessionService? = null
        internal var changed: (() -> Unit)? = null

        fun refreshNotificationPermission() {
            current?.syncNotificationPermission()
        }

        fun started(context: Context, id: String, pty: TerminalPty) {
            if (!pty.isAlive || sessions[id] === pty) return
            sessions[id] = pty
            rosterChanged(context)
        }

        fun ended(context: Context, id: String, pty: TerminalPty) {
            if (sessions[id] !== pty || pty.isAlive) return
            sessions.remove(id)
            rosterChanged(context)
        }

        private fun rosterChanged(context: Context) {
            revision = UUID.randomUUID().toString()
            val service = current
            if (sessions.isEmpty()) {
                service?.retire()
            } else if (service != null && !service.retiring) {
                service.promote()
            } else if (!pendingStart) {
                val target = Intent(context, OxTerminalSessionService::class.java)
                pendingStart = try {
                    if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(target) != null
                    else context.startService(target) != null
                } catch (_: RuntimeException) {
                    false
                }
            }
            changed?.invoke()
        }

        internal fun stopTerminals(context: Context, expected: String?, done: (Boolean) -> Unit = {}) {
            if (!isCurrent(expected) || stopping) {
                done(false)
                return
            }
            val targets = sessions.toMap()
            val app = context.applicationContext
            stopping = true
            Thread({
                for (pty in targets.values) {
                    if (pty.isAlive) runCatching { pty.stop() }
                }
                Handler(Looper.getMainLooper()).post {
                    stopping = false
                    val ended = targets.filterValues { !it.isAlive }
                    if (ended.any { (id, pty) -> sessions[id] === pty }) {
                        for ((id, pty) in ended) if (sessions[id] === pty) sessions.remove(id)
                        rosterChanged(app)
                    }
                    done(ended.size == targets.size)
                }
            }, "ox-terminal-stop").start()
        }

        internal fun openRevision(intent: Intent?): String? {
            if (intent?.action != OPEN) return null
            return intent.data?.lastPathSegment?.takeIf(::isCurrent)
        }

        internal fun isCurrent(ticket: String?) = ticket == revision && sessions.isNotEmpty()

        internal fun permission(activity: Activity): String {
            val manager = activity.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 33 &&
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                val asked = activity.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE).getBoolean("requested", false)
                return if (!asked || activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) "request" else "app"
            }
            if (!manager.areNotificationsEnabled()) return "app"
            if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return "channel"
            return "allowed"
        }

        internal fun status(activity: Activity): Map<String, Any> {
            val service = when {
                sessions.isEmpty() -> "idle"
                current?.retiring == false -> "running"
                pendingStart -> "starting"
                else -> "unavailable"
            }
            return mapOf("count" to sessions.size, "revision" to revision, "permission" to permission(activity), "service" to service)
        }

        private fun channelSettings(context: Context) = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)

        internal fun notificationSettings(activity: Activity) {
            val intent = if (Build.VERSION.SDK_INT >= 26 && permission(activity) in setOf("allowed", "channel")) {
                activity.getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(CHANNEL, "终端会话", NotificationManager.IMPORTANCE_LOW),
                )
                channelSettings(activity)
            } else if (Build.VERSION.SDK_INT >= 26) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}"))
            }
            activity.startActivity(intent)
        }

        internal fun markPermissionRequested(activity: Activity) {
            activity.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE).edit().putBoolean("requested", true).apply()
        }
    }
}

internal class OxTerminalBackgroundBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "orionekox/terminal_background")
    private var pendingOpen: String? = null
    private var permissionResult: MethodChannel.Result? = null
    private val notify = { channel.invokeMethod("changed", null) }

    init {
        OxTerminalSessionService.changed = notify
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(OxTerminalSessionService.status(activity))
                "stop" -> OxTerminalSessionService.stopTerminals(activity, call.arguments as? String, result::success)
                "takeOpen" -> {
                    result.success(OxTerminalSessionService.isCurrent(pendingOpen))
                    pendingOpen = null
                }
                "permission" -> {
                    if (Build.VERSION.SDK_INT >= 33 && OxTerminalSessionService.permission(activity) == "request" && permissionResult == null) {
                        permissionResult = result
                        OxTerminalSessionService.markPermissionRequested(activity)
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
                    } else result.success(null)
                }
                "settings" -> try {
                    OxTerminalSessionService.notificationSettings(activity)
                    result.success(null)
                } catch (_: RuntimeException) {
                    result.error("settings", "无法打开系统通知设置。", null)
                }
                else -> result.notImplemented()
            }
        }
        receive(activity.intent)
    }

    fun receive(intent: Intent?) {
        pendingOpen = OxTerminalSessionService.openRevision(intent) ?: return
        channel.invokeMethod("open", null)
    }

    fun permissionReturned(code: Int) {
        if (code != REQUEST) return
        OxTerminalSessionService.refreshNotificationPermission()
        permissionResult?.success(null)
        permissionResult = null
    }

    fun close() {
        if (OxTerminalSessionService.changed === notify) OxTerminalSessionService.changed = null
        permissionResult?.success(null)
        permissionResult = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val REQUEST = 0x4f54
    }
}
