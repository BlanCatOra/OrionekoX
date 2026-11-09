package org.telegram.ox.ui.common;

import android.content.Intent;
import android.os.Bundle;
import android.provider.Settings;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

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
            col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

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

        // 已授权：读真实播放信息（N04）。
        // 三种状态分开显示：有在播 / 没在播 / 读不到。
        // 原来只说「已授权，当前版本先记录授权状态」——那是没做，不是状态。
        org.telegram.ox.OxNowPlaying.Result now = org.telegram.ox.OxNowPlaying.read(this);
        if (now.state == org.telegram.ox.OxNowPlaying.State.PLAYING && now.track != null) {
            LinearLayout c = card();
            c.addView(row("正在播放", now.track.title));
            if (!now.track.artist.isEmpty()) {
                c.addView(divider());
                c.addView(row("艺人", now.track.artist));
            }
            c.addView(divider());
            c.addView(row("来源", now.track.app));
            c.addView(divider());
            c.addView(row("状态", now.track.playing ? "播放中" : "已暂停"));
            col.addView(c, cardLp());
            return;
        }
        if (now.state == org.telegram.ox.OxNowPlaying.State.IDLE) {
            addNotice(col, "现在没有在播的内容",
                    "通知使用权已开启，但系统里没有活跃的媒体会话。"
                            + "在任意音乐或播客应用里播放一段，这里会显示曲目。");
            return;
        }
        // 走到这里说明授权记录在、但实际读不到（N04 的第三种状态）。
        //
        // 跟 IDLE 分开：IDLE 是「查到了，确实没在播」，这里是「没查到」。
        // 原来两者都落到这段文案，用户会把「读不到」误当成「没在播」。
        addNotice(col, "读不到播放信息",
                "通知使用权记录存在，但系统没有返回媒体会话。\n\n"
                        + "常见原因：\n"
                        + "· 通知使用权刚开，服务还没绑定——等几秒重进本页。\n"
                        + "· 权限被系统撤销——到系统设置里关掉再打开 OrionekoX 的通知使用权。\n"
                        + "· 系统限制了媒体会话查询。");
    }

    /** 是否已授权通知使用权。 */
    private boolean hasNotificationAccess() {
        // 用组件名精确比对，不用 contains(包名)。
        // contains 太宽松：列表里出现包名任何位置都算授权，可能误判。
        return org.telegram.ox.OxMusicAccess.granted(this);
    }

    /** 打开通知使用权设置。 */
    /**
     * 打开系统的通知使用权设置。
     *
     * <p>原来写的是 {@code "android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS"}——
     * 那是 Java 常量的名字，不是动作字符串。系统找不到匹配的 Activity，
     * 静默失败，用户点「去授权」毫无反应（G02 实测）。
     *
     * <p>正确动作值是 {@code "android.settings.NOTIFICATION_LISTENER_SETTINGS"}。
     * 优先带上本包名直达应用条目，跳不过去再退回列表页。
     */
    private void openNotificationSettings() {
        // 用 resolveActivity 先判断能不能跳，再决定跳还是提示。
        //
        // 光靠 try/catch 不够：有些系统对未注册的动作不抛异常，只是静默
        // 什么也不做，用户点了毫无反应（实测）。
        if (tryOpen("android.settings.NOTIFICATION_LISTENER_DETAIL_SETTINGS",
                "android.provider.extra.NOTIFICATION_LISTENER_COMPONENT_NAME",
                org.telegram.ox.OxMusicAccess.componentName(this))) {
            return;
        }
        if (tryOpen("android.settings.NOTIFICATION_LISTENER_SETTINGS", null, null)) {
            return;
        }
        if (tryOpen(Settings.ACTION_SETTINGS, null, null)) {
            return;
        }
        // 都跳不过去就明确告诉用户手动路径，不假装打开过。
        org.telegram.ox.ui.component.OxDialog.alert(this,
                "\u8df3\u4e0d\u5230\u7cfb\u7edf\u8bbe\u7f6e",
                "\u8fd9\u53f0\u8bbe\u5907\u6ca1\u6709\u53ef\u7528\u7684\u901a\u77e5"
                        + "\u4f7f\u7528\u6743\u8bbe\u7f6e\u9875\u3002\n\n"
                        + "\u8bf7\u624b\u52a8\u6253\u5f00\uff1a\u7cfb\u7edf\u8bbe\u7f6e \u203a "
                        + "\u5e94\u7528 \u203a \u7279\u6b8a\u6743\u9650 \u203a "
                        + "\u901a\u77e5\u4f7f\u7528\u6743\uff0c\u627e\u5230 OrionekoX "
                        + "\u5e76\u6253\u5f00\u3002");
    }

    /**
     * 尝试打开一个设置页。
     *
     * @return 真的打开了返回 true；系统没有匹配页面返回 false
     */
    private boolean tryOpen(@NonNull String action, @Nullable String extraKey,
                            @Nullable String extraValue) {
        try {
            Intent i = new Intent(action);
            if (extraKey != null && extraValue != null) i.putExtra(extraKey, extraValue);
            if (i.resolveActivity(getPackageManager()) == null) return false;
            startActivity(i);
            return true;
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxMusic", "打开设置页失败：" + action, t);
            return false;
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
