package io.github.blancatora.orionekox.runtime.display

import android.annotation.TargetApi
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.R

internal class OxSecondaryDisplayNotice(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)

    fun show(sessionId: String, epoch: Long, app: String) {
        if (Build.VERSION.SDK_INT < OX_SECONDARY_DISPLAY_MIN_SDK) return
        val notifications = manager ?: return
        if (!notifications.areNotificationsEnabled()) return
        notifications.createNotificationChannel(NotificationChannel(
            CHANNEL, context.getString(R.string.ox_display_title), NotificationManager.IMPORTANCE_LOW,
        ))
        if (notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return
        val takeOver = command(TAKE_OVER, sessionId, epoch)
        val stop = command(STOP, sessionId, epoch)
        val open = previewIntent(context, sessionId).setIdentifier(sessionId)
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(context.getString(R.string.ox_display_title))
            .setContentText(context.getString(R.string.ox_display_agent_active, app))
            .setContentIntent(PendingIntent.getActivity(context, 0, open, PENDING_FLAGS))
            .setDeleteIntent(takeOver)
            .setVisibility(Notification.VISIBILITY_SECRET)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .addAction(action(R.string.ox_display_take_over, takeOver))
            .addAction(action(R.string.ox_display_stop, stop))
            .build()
        try {
            notifications.notify(ID, notification)
        } catch (_: SecurityException) {
            // 通知授权可能在发布期间被撤回。
        }
    }

    fun clear() {
        manager?.cancel(ID)
    }

    @TargetApi(OX_SECONDARY_DISPLAY_MIN_SDK)
    private fun command(action: String, sessionId: String, epoch: Long): PendingIntent {
        val intent = Intent(action).setPackage(context.packageName)
            .setIdentifier("$sessionId:$epoch")
            .putExtra(SESSION, sessionId)
            .putExtra(EPOCH, epoch)
        return PendingIntent.getBroadcast(context, 0, intent, PENDING_FLAGS)
    }

    @TargetApi(OX_SECONDARY_DISPLAY_MIN_SDK)
    private fun action(label: Int, intent: PendingIntent) =
        Notification.Action.Builder(null, context.getString(label), intent)
            .setAuthenticationRequired(true)
            .build()

    companion object {
        private const val CHANNEL = "ox_secondary_display"
        private const val ID = 0x4f530
        private const val PENDING_FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        private const val PREFIX = "io.github.blancatora.orionekox.SECONDARY_DISPLAY"
        const val OPEN = "$PREFIX.OPEN"
        const val TAKE_OVER = "$PREFIX.TAKE_OVER"
        const val STOP = "$PREFIX.STOP"
        const val SESSION = "$PREFIX.SESSION"
        const val EPOCH = "$PREFIX.EPOCH"

        fun previewIntent(context: Context, sessionId: String) =
            Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(SESSION, sessionId)

        fun actionFilter() = IntentFilter().apply {
            addAction(TAKE_OVER)
            addAction(STOP)
        }
    }
}
