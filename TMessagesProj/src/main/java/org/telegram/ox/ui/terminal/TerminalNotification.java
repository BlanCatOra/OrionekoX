package org.telegram.ox.ui.terminal;

import android.app.Notification;
import android.app.PendingIntent;
import android.content.Context;
import android.os.Build;
import android.widget.RemoteViews;
import org.telegram.ox.R;

/**
 * 终端通知的停止入口（I05.5）。
 *
 * <p>两条路径都要给，缺一不可：
 * <ul>
 *   <li><b>RemoteViews 里的按钮</b>——展开后的自定义布局里那个「停止全部」</li>
 *   <li><b>Notification.Action</b>——系统级操作。折叠态、长按预览、
 *       以及澎湃OS 的通知折叠区只认这个，不认 RemoteViews 里的按钮</li>
 * </ul>
 *
 * <p>原来 SDK &gt;= 24 只设了 RemoteViews，没注册 Action——实测
 * 「实际通知提供停止全部操作」判为 false（证据
 * 证据/R1-输入与R2-首批/phone-notification-final.json 第 3 项）。
 */
public final class TerminalNotification {
    private TerminalNotification() { }
    public static void controls(Context context, Notification.Builder builder, CharSequence summary,
                                CharSequence action, PendingIntent pending) {
        RemoteViews compact=new RemoteViews(context.getPackageName(),R.layout.ox_terminal_notification);
        compact.setTextViewText(R.id.ox_terminal_notice_summary,summary);
        compact.setTextViewText(R.id.ox_terminal_notice_action,action);
        compact.setOnClickPendingIntent(R.id.ox_terminal_notice_action,pending);
        // 系统级操作：折叠态和通知折叠区只认 Action。
        builder.addAction(new Notification.Action.Builder(
                android.graphics.drawable.Icon.createWithResource(context,R.drawable.notification),
                action, pending).build());
        if(Build.VERSION.SDK_INT>=24){
            builder.setCustomContentView(compact).setCustomBigContentView(compact)
                    .setStyle(new Notification.DecoratedCustomViewStyle());
        }else builder.setContent(compact);
    }
}
