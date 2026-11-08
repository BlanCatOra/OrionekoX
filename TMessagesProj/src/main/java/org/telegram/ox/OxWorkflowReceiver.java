package org.telegram.ox;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Build;


/** Alarm entry point: starts the foreground runner or falls back to a tap-to-run notification. */
public class OxWorkflowReceiver extends BroadcastReceiver {

    private static final String TAG = "OxWorkflowReceiver";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !OxWorkflowScheduler.ACTION_RUN.equals(intent.getAction())) return;
        try {
            // Receiver 可能是冷启动的第一个组件：notifier 要读 locale 和 prefs，
            // 先把 OxRuntime 装起来。
            if (!OxRuntime.ready()) OxRuntime.install(context);
        } catch (Throwable t) {
            OxRuntime.e(TAG + " postInit failed", t);
        }
        String id = intent.getStringExtra(OxWorkflowScheduler.EXTRA_ID);
        OxWorkflow w = OxWorkflowStore.get(id);
        if (w == null || !w.isScheduled()) return;
        Context app = context.getApplicationContext();
        Intent svc = new Intent(app, OxWorkflowService.class)
                .setAction(OxWorkflowScheduler.ACTION_RUN)
                .putExtra(OxWorkflowScheduler.EXTRA_ID, w.id);
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                app.startForegroundService(svc);
            } else {
                app.startService(svc);
            }
        } catch (Throwable t) {
            // Android 12+ can refuse a background foreground-service start; let the user
            // start the same workflow from the notification instead of dropping it.
            OxRuntime.e(TAG + " start service failed id=" + w.id, t);
            try {
                android.app.NotificationManager nm =
                        (android.app.NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
                if (nm != null) {
                    nm.notify(OxWorkflowNotifier.notificationId(w.id), OxWorkflowNotifier.due(app, w));
                }
            } catch (Throwable t2) {
                OxRuntime.e(TAG + " fallback failed", t2);
            }
        }
    }
}
