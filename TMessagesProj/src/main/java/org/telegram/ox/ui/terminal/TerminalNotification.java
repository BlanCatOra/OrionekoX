package org.telegram.ox.ui.terminal;

import android.app.Notification;
import android.app.PendingIntent;
import android.content.Context;
import android.os.Build;
import android.widget.RemoteViews;
import org.telegram.ox.R;

/** Standard decorated content keeps the stop control inside the compact body. */
public final class TerminalNotification {
    private TerminalNotification() { }
    public static void controls(Context context, Notification.Builder builder, CharSequence summary,
                                CharSequence action, PendingIntent pending) {
        RemoteViews compact=new RemoteViews(context.getPackageName(),R.layout.ox_terminal_notification);
        compact.setTextViewText(R.id.ox_terminal_notice_summary,summary);
        compact.setTextViewText(R.id.ox_terminal_notice_action,action);
        compact.setOnClickPendingIntent(R.id.ox_terminal_notice_action,pending);
        if(Build.VERSION.SDK_INT>=24){
            builder.setCustomContentView(compact).setCustomBigContentView(compact)
                    .setStyle(new Notification.DecoratedCustomViewStyle());
        }else builder.setContent(compact);
    }
}
