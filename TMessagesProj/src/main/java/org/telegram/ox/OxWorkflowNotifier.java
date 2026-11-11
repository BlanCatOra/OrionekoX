package org.telegram.ox;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.text.TextUtils;

import androidx.core.app.NotificationCompat;

import org.telegram.ox.R;

/** Notification channel and builders shared by the workflow receiver and service. */
public class OxWorkflowNotifier {

    private static final String TAG = "OxWorkflowNotifier";
    static final String CHANNEL_ID = "ox_workflows";
    private static final int CONTENT_REQUEST = 7910;

    static void ensureChannel(Context context) {
        if (Build.VERSION.SDK_INT < 26) return;
        try {
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm == null || nm.getNotificationChannel(CHANNEL_ID) != null) return;
            NotificationChannel ch = new NotificationChannel(CHANNEL_ID,
                    OxRuntime.str(R.string.OxWorkflows),
                    NotificationManager.IMPORTANCE_LOW);
            ch.setDescription(OxRuntime.str(R.string.OxWorkflowsChannelInfo));
            ch.setShowBadge(true);
            nm.createNotificationChannel(ch);
        } catch (Throwable t) {
            OxRuntime.e(TAG + " channel failed", t);
        }
    }

    static int notificationId(String workflowId) {
        return 790000 + (Math.abs(workflowId.hashCode()) % 100000);
    }

    static Notification running(Context context, OxWorkflow w) {
        ensureChannel(context);
        return base(context, w, OxRuntime.str(R.string.OxWorkflowRunning, w.name),
                OxRuntime.str(R.string.OxWorkflowRunningText))
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build();
    }

    static Notification result(Context context, OxWorkflow w, String text) {
        ensureChannel(context);
        return base(context, w, OxRuntime.str(R.string.OxWorkflowDone, w.name), text)
                .setOngoing(false)
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build();
    }

    static Notification due(Context context, OxWorkflow w) {
        ensureChannel(context);
        Intent svc = new Intent(context, OxWorkflowService.class)
                .setAction(OxWorkflowScheduler.ACTION_RUN)
                .putExtra(OxWorkflowScheduler.EXTRA_ID, w.id);
        PendingIntent run = Build.VERSION.SDK_INT >= 26
                ? PendingIntent.getForegroundService(context, notificationId(w.id), svc,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE)
                : PendingIntent.getService(context, notificationId(w.id), svc,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.notification)
                .setContentTitle(OxRuntime.str(R.string.OxWorkflowDue, w.name))
                .setContentText(OxRuntime.str(R.string.OxWorkflowDueText))
                .setStyle(new NotificationCompat.BigTextStyle()
                        .bigText(OxRuntime.str(R.string.OxWorkflowDueText)))
                .setContentIntent(run)
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build();
    }

    private static NotificationCompat.Builder base(Context context, OxWorkflow w, String title, String text) {
        return new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.notification)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(text))
                .setContentIntent(openApp(context, w.agentId));
    }

    /**
     * 通知点击 → 目标页。
     *
     * <p><b>P8 接线</b>：原来硬编码跳 {@code OxHomeActivity}，用户点通知
     * 只回首页，还得自己找会话。v4 P8 写了 {@code OxDeepLink}
     * （{@code routeForNotification} / {@code parse} / 四种目标），
     * 但一处都没被调用。
     *
     * <p>现在：有 agentId 就跳聊天页并带上 {@code agent_id}，
     * 没有就回首页。跳转失败也回首页——不会点通知没反应。
     *
     * @param context 上下文
     * @param agentId 工作流绑定的 agent；空表示没有
     * @return PendingIntent
     */
    private static PendingIntent openApp(Context context, String agentId) {
        Intent intent;
        String route = org.telegram.ox.ui.shell.OxDeepLink
                .routeForNotification(agentId, 0);
        org.telegram.ox.ui.shell.OxDeepLink.Route parsed =
                org.telegram.ox.ui.shell.OxDeepLink.parse(route);
        if (parsed != null && parsed.isChat()
                && parsed.path != null && !parsed.path.isEmpty()) {
            // 有 agentId → 直接进聊天页
            intent = new Intent(context, org.telegram.ox.ui.chat.OxChatActivity.class);
            intent.putExtra("agent_id", parsed.path);
        } else {
            // 没 agentId → 回首页
            intent = new Intent(context, org.telegram.ox.ui.home.OxHomeActivity.class);
        }
        intent.setAction(Intent.ACTION_MAIN);
        intent.addCategory(Intent.CATEGORY_LAUNCHER);
        intent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED);
        return PendingIntent.getActivity(context, CONTENT_REQUEST, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static String snippet(String text) {
        if (text == null) return "";
        String oneLine = OxWorkflow.previewResult(text,160);
        return TextUtils.isEmpty(oneLine) ? OxRuntime.str(R.string.OxWorkflowEmptyReply) : oneLine;
    }
}
