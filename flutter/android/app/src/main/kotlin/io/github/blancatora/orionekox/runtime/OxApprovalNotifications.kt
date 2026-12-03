package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.R

internal class OxApprovalNotifications(
    private val app: Activity,
    private val channel: MethodChannel,
    private val island: (String, String, String, List<Notification.Action>, Boolean) -> Bundle?,
) {
    private val manager = app.getSystemService(NotificationManager::class.java)
    private val visible = mutableMapOf<String, Map<*, *>>()

    init {
        current = this
        // A new engine cannot act on a decision owned by the previous process.
        manager.activeNotifications.filter { it.id == ID }.forEach { manager.cancel(it.tag, ID) }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "审批与提问", NotificationManager.IMPORTANCE_HIGH),
            )
        }
    }

    fun blocked(): Boolean = Build.VERSION.SDK_INT >= 26 &&
        manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE

    fun settings() {
        if (Build.VERSION.SDK_INT >= 26) {
            ensureChannel()
            app.startActivity(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL))
        }
    }

    fun update(items: List<*>) {
        if (current !== this) return
        val requests = items.filterIsInstance<Map<*, *>>().associateBy {
            val token = it["token"] as String
            require(token.matches(Regex("[0-9a-f]{32}")))
            token
        }
        for (id in visible.keys - requests.keys) {
            manager.cancel(id, ID)
            visible.remove(id)
        }
        if (requests.isEmpty()) return
        ensureChannel()
        if (blocked() || !manager.areNotificationsEnabled()) {
            visible.clear()
            return
        }
        for ((id, fields) in requests) {
            if (fields == visible[id]) continue
            manager.notify(id, ID, build(id, fields, id !in visible))
            visible[id] = fields
        }
    }

    @Suppress("DEPRECATION")
    private fun build(token: String, row: Map<*, *>, fresh: Boolean): Notification {
        fun text(key: String, fallback: String) = (row[key] as? String)
            ?.replace(Regex("[\\p{Cc}\\u202a-\\u202e\\u2066-\\u2069]"), "")
            ?.trim()?.take(140)?.takeIf { it.isNotEmpty() } ?: fallback
        val stage = text("stage", "待审批")
        val title = "$stage · " + text("agentName", "Agent")
        val body = text("summary", text("tool", "工具调用"))
        val quiet = row["quiet"] == true
        val target = Intent(app, app.javaClass).setAction(OPEN)
            .addCategory(token).putExtra("token", token)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val open = PendingIntent.getActivity(app, 0, target, PendingIntent.FLAG_IMMUTABLE)
        val notice = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(app, CHANNEL)
            else Notification.Builder(app).setPriority(Notification.PRIORITY_HIGH)
        notice.setSmallIcon(R.drawable.ic_notification).setVisibility(Notification.VISIBILITY_SECRET)
            .setContentTitle(title).setContentText(body).setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(true)
        if (quiet) {
            if (Build.VERSION.SDK_INT >= 26) {
                notice.setGroup("ox_quiet_approval").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
            }
            notice.setSound(null).setVibrate(null).setDefaults(0).setPriority(Notification.PRIORITY_LOW)
        }
        val actions = mutableListOf<Notification.Action>()
        fun button(label: String, action: String?) {
            val pending = if (action == null) open else PendingIntent.getBroadcast(
                app, 0, Intent(app, Decision::class.java).setAction(action)
                    .addCategory(token).putExtra("token", token),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = Notification.Action.Builder(null, label, pending)
            if (Build.VERSION.SDK_INT >= 31) builder.setAuthenticationRequired(true)
            actions.add(builder.build())
        }
        if (row["busy"] == true) {
            button("查看详情", null)
        } else {
            button("拒绝", "reject")
            if (row["actionable"] == true) button("允许一次", "approve")
            else button("查看详情", null)
        }
        actions.forEach { notice.addAction(it) }
        if (!quiet) island(stage, title, body, actions, fresh)?.let { notice.addExtras(it) }
        return notice.build()
    }

    fun receive(intent: Intent?) {
        if (intent?.action != OPEN) return
        val token = intent.getStringExtra("token") ?: return
        deliver(token, "open")
    }

    private fun deliver(token: String, action: String) {
        channel.invokeMethod("approvalAction", mapOf("token" to token, "action" to action),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (result != true) toast(app, "请求已变化，请查看当前审批")
                }
                override fun error(code: String, message: String?, details: Any?) {
                    toast(app, "提交失败，请重试")
                }
                override fun notImplemented() { toast(app, "请求已结束") }
            })
    }

    class Decision : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val token = intent.getStringExtra("token") ?: return
            val action = intent.action ?: return
            if (action != "reject" && action != "approve") return
            val instance = current
            if (instance == null) {
                context.getSystemService(NotificationManager::class.java).cancel(token, ID)
                toast(context, "请求已结束")
            } else if (context.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
                toast(context, "请解锁后处理审批")
            } else {
                instance.deliver(token, action)
            }
        }
    }

    fun detach() { if (current === this) current = null }

    companion object {
        private const val CHANNEL = "ox_tool_approvals"
        private const val ID = 0x4f5841
        private const val OPEN = "io.github.blancatora.orionekox.OPEN_APPROVAL"
        @Volatile private var current: OxApprovalNotifications? = null
        private fun toast(context: Context, text: String) =
            Toast.makeText(context, text, Toast.LENGTH_SHORT).show()
    }
}
