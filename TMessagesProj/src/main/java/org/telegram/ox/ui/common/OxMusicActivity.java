package org.telegram.ox.ui.common;

import android.content.Intent;
import android.os.Bundle;
import android.provider.Settings;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;

/**
 * 「最近在听」卡片页。
 *
 * <p>需要通知使用权（{@code NotificationListenerService}）才能读媒体通知。
 * 没授权就显示「去授权」，不编假数据。
 */
public class OxMusicActivity extends OxCardPageActivity {

    @NonNull
    @Override
    protected String pageTitle() {
        return "最近在听";
    }

    @Override
    protected void buildContent(@NonNull LinearLayout col) {
        if (!hasNotificationAccess()) {
            addNotice(col, "还没授权通知使用权",
                    "「最近在听」需要读媒体通知才能知道你在听什么。"
                            + "点下面的「去授权」，在系统设置里打开 OrionekoX 的通知使用权。");
            col.addView(gap(16));

            LinearLayout c = card();
            c.addView(row("去授权", "打开系统设置"));
            c.setClickable(true);
            c.setFocusable(true);
            c.setContentDescription("去授权通知使用权");
            c.setOnClickListener(v -> openNotificationSettings());
            org.telegram.ox.ui.motion.OxMotion.press(c);
            col.addView(c, cardLp());
            return;
        }

        // 已授权：显示说明（实际读取要接 NotificationListenerService）
        addNotice(col, "已授权",
                "通知使用权已开启。媒体通知的读取需要接入 "
                        + "NotificationListenerService，当前版本先记录授权状态。");
    }

    /** 是否已授权通知使用权。 */
    private boolean hasNotificationAccess() {
        try {
            String flat = Settings.Secure.getString(getContentResolver(),
                    "enabled_notification_listeners");
            if (flat == null) return false;
            return flat.contains(getPackageName());
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxMusic", "读通知授权状态失败", t);
            return false;
        }
    }

    /** 打开通知使用权设置。 */
    private void openNotificationSettings() {
        try {
            startActivity(new Intent(
                    "android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS"));
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxMusic", "打开通知设置失败", t);
            try {
                startActivity(new Intent(Settings.ACTION_SETTINGS));
            } catch (Throwable t2) {
                org.telegram.ox.OxLog.w("OxMusic", "打开系统设置也失败", t2);
            }
        }
    }

    @NonNull
    private android.view.View gap(float h) {
        android.view.View v = new android.view.View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(h)));
        return v;
    }
}
