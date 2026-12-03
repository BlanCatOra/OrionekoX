package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.R
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** 显示正在后台进行的回复，点击后通过原会话的稳定标识交还 Flutter。 */
class OxReplyNotifications(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "orionekox/chat_notifications")
    private val manager = activity.getSystemService(NotificationManager::class.java)
    private val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private var permissionResult: MethodChannel.Result? = null
    private var attached = true
    private val approvals = OxApprovalNotifications(activity, channel) { stage, title, detail, actions, fresh ->
        if (hasHyperIsland()) hyperIslandExtras(stage, actions, fresh, title, detail, true)
        else null
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "approvals" -> onWorker(result) {
                    approvals.update(call.arguments as List<*>)
                    null
                }
                "approvalBlocked" -> result.success(approvals.blocked())
                "approvalSettings" -> result.success(runCatching { approvals.settings() }.isSuccess)
                "permission" -> result.success(permission())
                "taskChannelBlocked" -> result.success(taskChannelBlocked())
                "requestPermission" -> requestPermission(result)
                "liveUpdateStatus" -> onWorker(result) { liveUpdateStatus() }
                "liveUpdateSettings" -> result.success(openLiveUpdateSettings())
                "show" -> {
                    val fields = call.arguments as? Map<*, *>
                    val owner = fields?.let { map -> OWNER_FIELDS.associateWith { map[it] as? String ?: "" } }
                    val status = fields?.get("status") as? String
                    val stage = fields?.get("stage") as? String
                    val promote = fields?.get("promote") == true
                    if (owner == null || owner.values.any { it.isEmpty() } || status == null || status !in LABELS) {
                        result.error("INVALID_TASK", "缺少回复任务标识", null)
                    } else {
                        onWorker(result) { show(owner, status, stage, promote) }
                    }
                }
                "clear" -> onWorker(result) {
                    // 冷启动时，系统可在首次恢复前台后才递送通知点击。
                    manager.cancel(NOTICE)
                    null
                }
                "pending" -> onWorker(result) {
                    read("pending")?.let { event ->
                        (OWNER_FIELDS + listOf("action", "id")).associateWith { event.optString(it) }
                    }
                }
                "acknowledge" -> onWorker(result) {
                    if (read("pending")?.optString("id") == call.argument<String>("id")) {
                        if (!prefs.edit().remove("pending").commit()) throw IllegalStateException()
                    }
                    null
                }
                else -> result.notImplemented()
            }
        }
        receive(activity.intent)
    }

    private fun onWorker(result: MethodChannel.Result, operation: () -> Any?) {
        worker.execute {
            try {
                result.success(operation())
            } catch (_: RuntimeException) {
                result.error("NOTIFICATION_UNAVAILABLE", "无法更新系统任务通知。", null)
            } catch (_: LinkageError) {
                result.error("NOTIFICATION_UNAVAILABLE", "系统任务通知接口不可用。", null)
            }
        }
    }

    private fun read(key: String): JSONObject? =
        runCatching { prefs.getString(key, null)?.let { JSONObject(it) } }.getOrNull()

    fun receive(intent: Intent?) {
        approvals.receive(intent)
        val action = when (intent?.action) {
            OPEN -> "open"
            STOP -> "stop"
            else -> return
        }
        val nonce = intent.getStringExtra("nonce")?.takeIf { it.isNotEmpty() } ?: return
        worker.execute {
            val record = read("record") ?: return@execute
            if (OWNER_FIELDS.any { record.optString(it).isEmpty() } ||
                record.optString("nonce") != nonce ||
                (action == "stop" && record.optString("status") != "running")) return@execute
            val event = JSONObject().apply {
                OWNER_FIELDS.forEach { put(it, record.getString(it)) }
                put("action", action)
                put("id", UUID.randomUUID().toString())
            }
            if (!prefs.edit().putString("pending", event.toString()).remove("record").commit()) return@execute
            runCatching { manager.cancel(NOTICE) }
            activity.runOnUiThread { if (attached) channel.invokeMethod("actionAvailable", null) }
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "对话任务", NotificationManager.IMPORTANCE_LOW))
        }
    }

    private fun permission(): String {
        if (Build.VERSION.SDK_INT >= 33 &&
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return if (!prefs.getBoolean("asked", false) ||
                activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) "ask" else "settings"
        }
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return "settings"
        if (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return "settings"
        return "allowed"
    }

    private fun taskChannelBlocked(): Boolean =
        Build.VERSION.SDK_INT >= 26 &&
            (Build.VERSION.SDK_INT < 33 ||
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE

    private fun requestPermission(result: MethodChannel.Result) {
        ensureChannel()
        when (permission()) {
            "ask" -> if (Build.VERSION.SDK_INT >= 33) {
                if (permissionResult != null) { result.success("ask"); return }
                permissionResult = result
                prefs.edit().putBoolean("asked", true).apply()
                activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
            } else result.success(permission())
            "settings" -> {
                val intent = if (taskChannelBlocked()) {
                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                        .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
                } else if (Build.VERSION.SDK_INT >= 26) {
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                } else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}"))
                runCatching { activity.startActivity(intent) }
                result.success(permission())
            }
            else -> result.success("allowed")
        }
    }

    fun permissionReturned(requestCode: Int) {
        if (requestCode != PERMISSION_REQUEST) return
        permissionResult?.success(permission())
        permissionResult = null
    }

    private fun liveUpdateStatus(): String {
        if (permission() != "allowed") return "unavailable"
        if (hasHyperIsland()) return "hyperos"
        if (supportsHyperIsland() &&
            activity.getString(R.string.ox_xiaomi_island_app_id).isBlank()) return "island_unregistered"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return "unavailable"
        return if (manager.canPostPromotedNotifications()) "enabled" else "settings"
    }

    private fun openLiveUpdateSettings(): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        val actions = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
            listOf(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS, Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        } else listOf(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        return actions.any { action ->
            runCatching {
                activity.startActivity(Intent(action).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
            }.isSuccess
        }
    }

    @Suppress("DEPRECATION")
    private fun show(owner: Map<String, String>, status: String, stage: String?, promote: Boolean): Boolean {
        ensureChannel()
        if (permission() != "allowed") return false
        val old = read("record")
        val previous = old?.takeIf { record ->
            record.optString("nonce").isNotEmpty() && OWNER_FIELDS.all { record.optString(it) == owner[it] }
        }
        if (previous?.optBoolean("dismissed") == true) return false
        val nonce = previous?.getString("nonce") ?: UUID.randomUUID().toString()
        val record = JSONObject(owner).put("status", status).put("nonce", nonce)
        val opening = intent(OPEN, nonce)
        val progress = STAGES[stage] ?: "生成中"
        val notice = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(activity, CHANNEL)
                     else Notification.Builder(activity).setPriority(Notification.PRIORITY_LOW)
        notice.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(if (status == "running") progress else LABELS.getValue(status))
            .setContentText("返回对话")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
            .setOngoing(status == "running")
            .setAutoCancel(status != "running")
            .setDeleteIntent(dismissIntent(nonce))
            .setContentIntent(opening)
        if (status == "running") {
            val stop = Notification.Action.Builder(null, "停止本轮", intent(STOP, nonce)).build()
            notice.addAction(stop)
            if (promote && Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
                // Android 16 通过 extras 请求提升，Builder 的同名方法从 36.1 才提供。
                notice.setCategory(Notification.CATEGORY_PROGRESS)
                    .setShowWhen(false)
                    .addExtras(Bundle().apply { putBoolean(EXTRA_PROMOTE, true) })
                try {
                    notice.setShortCriticalText(progress)
                } catch (_: LinkageError) {
                    notice.addExtras(Bundle().apply { putString(EXTRA_SHORT_TEXT, progress) })
                }
                try {
                    notice.setStyle(Notification.ProgressStyle().setProgressIndeterminate(true))
                } catch (_: LinkageError) {
                    notice.setProgress(0, 0, true)
                }
            }
            if (promote && hasHyperIsland()) {
                notice.addExtras(hyperIslandExtras(progress, listOf(stop), old?.optString("nonce") != nonce))
            }
        } else if (old?.optString("status") == "running") {
            manager.cancel(NOTICE)
        }
        return try {
            // 已进入后台的进程可能随即被冻结或回收。通知发布前先确认归属写入。
            if (!prefs.edit().putString("record", record.toString()).commit()) return false
            manager.notify(NOTICE, notice.build())
            true
        } catch (_: SecurityException) {
            prefs.edit().remove("record").apply()
            false
        }
    }

    private fun supportsHyperIsland() = runCatching {
        Settings.System.getInt(activity.contentResolver, "notification_focus_protocol", 0) >= 3
    }.getOrDefault(false)

    private fun hasHyperIsland(): Boolean {
        if (activity.getString(R.string.ox_xiaomi_island_app_id).isBlank() || !supportsHyperIsland()) return false
        return runCatching {
            activity.contentResolver.call(
                Uri.parse("content://miui.statusbar.notification.public"),
                "canShowFocus",
                null,
                Bundle().apply { putString("package", activity.packageName) },
            )?.getBoolean("canShowFocus", false) == true
        }.getOrDefault(false)
    }

    private fun hyperIslandExtras(
        stage: String, actions: List<Notification.Action>, newTurn: Boolean,
        title: String = stage, detail: String = "OrionekoX", alert: Boolean = false,
    ): Bundle {
        val icon = "miui.focus.pic_ox"
        val buttons = JSONArray()
        val nativeActions = Bundle()
        actions.forEachIndexed { index, action ->
            val key = "miui.focus.action_ox_$index"
            buttons.put(JSONObject().put("action", key))
            nativeActions.putParcelable(key, action)
        }
        fun image() = JSONObject().put("type", 1).put("pic", icon)
        val summary = JSONObject()
            .put("islandProperty", 1)
            .put("bigIslandArea", JSONObject()
                .put("imageTextInfoLeft", JSONObject()
                    .put("type", 1)
                    .put("picInfo", image())
                    .put("textInfo", JSONObject().put("title", stage)))
                .put("picInfo", image()))
            .put("smallIslandArea", JSONObject().put("picInfo", image()))
        val parameters = JSONObject()
            .put("protocol", 1)
            .put("business", "chat_reply")
            .put("updatable", true)
            .put("reopen", if (newTurn) "reopen" else "close")
            .put("islandFirstFloat", alert && newTurn)
            .put("enableFloat", alert && newTurn)
            .put("ticker", stage)
            .put("tickerPic", icon)
            .put("param_island", summary)
            .put("baseInfo", JSONObject().put("type", 2).put("title", title).put("content", detail))
            .put("actions", buttons)
        return Bundle().apply {
            putString("miui.focus.param", JSONObject().put("param_v2", parameters).toString())
            putBundle("miui.focus.pics", Bundle().apply {
                putParcelable(icon, Icon.createWithResource(activity, R.drawable.ic_notification))
            })
            putBundle("miui.focus.actions", nativeActions)
        }
    }

    private fun intent(action: String, nonce: String): PendingIntent {
        val target = Intent(activity, activity.javaClass).setAction(action)
            .addCategory("${activity.packageName}.reply.${UUID.randomUUID()}")
            .putExtra("nonce", nonce)
            .setFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(activity, nonce.hashCode(), target, PendingIntent.FLAG_IMMUTABLE)
    }

    private fun dismissIntent(nonce: String): PendingIntent {
        val target = Intent(activity, DismissReceiver::class.java)
            .setData(Uri.parse("orionekox:reply/$nonce"))
            .putExtra("nonce", nonce)
        return PendingIntent.getBroadcast(activity, 0, target, PendingIntent.FLAG_IMMUTABLE)
    }

    class DismissReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val nonce = intent.getStringExtra("nonce") ?: return
            val result = goAsync()
            worker.execute {
                try {
                    val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    val record = runCatching { prefs.getString("record", null)?.let(::JSONObject) }.getOrNull()
                    if (record?.optString("nonce") == nonce) {
                        record.put("dismissed", true)
                        prefs.edit().putString("record", record.toString()).commit()
                    }
                } finally {
                    result.finish()
                }
            }
        }
    }

    fun detach() {
        attached = false
        approvals.detach()
        permissionResult?.success(permission())
        permissionResult = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        // 文件落盘、通知发布和点击确认按序执行。空闲后释放线程。
        private val worker = ThreadPoolExecutor(0, 1, 10, TimeUnit.SECONDS, LinkedBlockingQueue<Runnable>())
        private const val PREFS = "ox_reply_notice"
        private const val CHANNEL = "ox_chat_replies"
        private const val EXTRA_PROMOTE = "android.requestPromotedOngoing"
        private const val EXTRA_SHORT_TEXT = "android.shortCriticalText"
        private const val NOTICE = 0x4f5852
        private const val OPEN = "io.github.blancatora.orionekox.OPEN_REPLY"
        private const val STOP = "io.github.blancatora.orionekox.STOP_REPLY"
        private const val PERMISSION_REQUEST = 0x4f52
        private val OWNER_FIELDS = listOf("agent", "session", "message", "turn")
        private val LABELS = mapOf(
            "running" to "正在生成回复",
            "save_pending" to "回复待保存",
            "sent" to "回复已完成",
            "failed" to "回复未完成",
            "interrupted" to "回复已停止",
        )
        private val STAGES = mapOf("thinking" to "思考中", "tool" to "执行工具", "responding" to "生成中")
    }
}
