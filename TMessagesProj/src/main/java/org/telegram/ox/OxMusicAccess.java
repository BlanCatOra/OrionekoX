package org.telegram.ox;

import android.content.ComponentName;
import android.content.Context;
import android.provider.Settings;

import androidx.annotation.NonNull;

/**
 * 通知使用权状态查询。
 *
 * <p>直接读系统设置里的授权列表，不自己存一个「已授权」标记——那样用户
 * 在系统里关掉权限后应用还以为有权限。
 */
public final class OxMusicAccess {

    private OxMusicAccess() {
    }

    /**
     * 本应用是否拿到了通知使用权。
     *
     * <p>读 {@code Settings.Secure.ENABLED_NOTIFICATION_LISTENERS}，里面是
     * 已授权组件的 {@code pkg/cls} 列表。读不到就按未授权处理。
     */
    public static boolean granted(@NonNull Context ctx) {
        try {
            String flat = Settings.Secure.getString(
                    ctx.getContentResolver(), "enabled_notification_listeners");
            if (flat == null || flat.isEmpty()) return false;
            ComponentName me = new ComponentName(ctx, OxNotificationListener.class);
            for (String part : flat.split(":")) {
                ComponentName cn = ComponentName.unflattenFromString(part);
                if (cn != null && cn.equals(me)) return true;
            }
            return false;
        } catch (Throwable t) {
            OxLog.ignorable("OxMusicAccess", "读取通知使用权失败", t);
            return false;
        }
    }

    /** 本应用的通知使用权组件名，供跳转时带上。 */
    @NonNull
    public static String componentName(@NonNull Context ctx) {
        return new ComponentName(ctx, OxNotificationListener.class).flattenToString();
    }
}
