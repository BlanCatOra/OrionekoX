package org.telegram.ox;

import android.content.ComponentName;
import android.content.Context;
import android.provider.Settings;
import android.text.TextUtils;

import androidx.annotation.NonNull;

/**
 * 无障碍服务状态与授权入口。
 *
 * <p>S02 要求「无障碍入口直达正确设置并检测回读，不把跳转当授权成功」。
 *
 * <p>原来 {@code OxAccessibilityService} 在 manifest 里声明了，但整个 App
 * 没有任何授权入口——用户根本不知道有这个能力，也无处开启。
 *
 * <p>关键点：跳转不等于授权。{@link #granted} 每次都读系统设置里的实际
 * 启用列表，跳过去之后回来必须重新查，不能因为「跳过了」就认为「开了」。
 */
public final class OxAccessibility {

    private OxAccessibility() {
    }

    /**
     * 本应用的无障碍服务是否已启用。
     *
     * <p>读 {@code Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES}，里面是
     * 已启用组件的 {@code pkg/cls} 列表。用组件名精确比对，不用
     * {@code contains(包名)}——那样只要列表里出现包名任何位置就算启用。
     */
    public static boolean granted(@NonNull Context ctx) {
        try {
            String flat = Settings.Secure.getString(
                    ctx.getContentResolver(), "enabled_accessibility_services");
            if (TextUtils.isEmpty(flat)) return false;
            ComponentName me = new ComponentName(ctx, OxAccessibilityService.class);
            for (String part : flat.split(":")) {
                ComponentName cn = ComponentName.unflattenFromString(part);
                if (cn != null && cn.equals(me)) return true;
            }
            return false;
        } catch (Throwable t) {
            OxLog.ignorable("OxAccessibility", "读取无障碍状态失败", t);
            return false;
        }
    }

    /**
     * 打开系统的无障碍设置页。
     *
     * <p>优先直达本应用条目（{@code ACTION_ACCESSIBILITY_DETAILS_SETTINGS}），
     * 跳不过去再退回无障碍列表页。都跳不过去返回 false，由调用方提示
     * 手动路径——不假装打开过。
     *
     * @return 真的打开了返回 true
     */
    public static boolean openSettings(@NonNull Context ctx) {
        // 1) 直达本应用的无障碍条目
        try {
            android.content.Intent direct = new android.content.Intent(
                    "android.settings.ACCESSIBILITY_DETAILS_SETTINGS");
            direct.putExtra("android.provider.extra.ACCESSIBILITY_SERVICE_COMPONENT_NAME",
                    new ComponentName(ctx, OxAccessibilityService.class).flattenToString());
            if (direct.resolveActivity(ctx.getPackageManager()) != null) {
                ctx.startActivity(direct);
                return true;
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxAccessibility", "直达无障碍条目失败", t);
        }
        // 2) 无障碍列表页
        try {
            android.content.Intent list = new android.content.Intent(
                    Settings.ACTION_ACCESSIBILITY_SETTINGS);
            if (list.resolveActivity(ctx.getPackageManager()) != null) {
                ctx.startActivity(list);
                return true;
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxAccessibility", "打开无障碍列表失败", t);
        }
        return false;
    }
}
