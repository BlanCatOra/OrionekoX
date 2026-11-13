package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

public final class OxPermissionLevel {

    private OxPermissionLevel() {}

    /** 等级 id。存进 prefs 的是这个字符串。 */
    public static final String PREFS = "ox_permission_level";
    public static final String KEY = "level";

    /** 普通权限：应用自己申请，装完就能用。 */
    public static final String STANDARD = "standard";
    /** 无障碍：读屏幕内容 + 模拟操作。 */
    public static final String ACCESSIBILITY = "accessibility";
    /** 无线调试：ADB 级系统访问。 */
    public static final String WIRELESS = "wireless";
    /** 设备管理员：锁屏、清除数据等。 */
    public static final String DEVICE_ADMIN = "device_admin";

    /**
     * 一档等级。
     *
     * <p>说明文案照 C-01 要求「必须回答这个等级能做什么、不能做什么」，
     * 不是照抄系统权限名。
     */
    public static final class Level {
        @NonNull public final String id;
        /** 显示名，如「普通权限」。 */
        @NonNull public final String label;
        /** 一句人话：能做什么。 */
        @NonNull public final String can;
        /** 一句人话：不能做什么。 */
        @NonNull public final String cannot;
        /**
         * C-04：需要什么前提。
         *
         * <p>照 Operit 的「动词 + 能做什么」和 DSH Go 的「连下载体积都写」，
         * 这一档要说清「怎么才能开起来」——有的要系统设置里手动开，
         * 有的要装额外工具。
         */
        @NonNull public final String requires;
        /** 这一档包含哪些权限（{@link OxPermissions.Item#permission} 或特殊标记）。 */
        @NonNull public final String[] permissions;

        Level(@NonNull String id, @NonNull String label, @NonNull String can,
              @NonNull String cannot, @NonNull String requires,
              @NonNull String[] permissions) {
            this.id = id;
            this.label = label;
            this.can = can;
            this.cannot = cannot;
            this.requires = requires;
            this.permissions = permissions;
        }
    }

    /** 特殊权限的标记，不在 {@code OxPermissions.items()} 里。 */
    public static final String SPECIAL_ACCESSIBILITY = "@accessibility";
    public static final String SPECIAL_WIRELESS = "@wireless";
    public static final String SPECIAL_DEVICE_ADMIN = "@device_admin";

    /**
     * 四档等级，从低到高。
     *
     * <p>顺序是刻意的：用户从上往下读，越往下越重。选最低那档就能用 app
     * 的基本功能，这是默认。
     */
    @NonNull
    public static final Level[] ALL = {
            // M7.3：这一档必须与 OxPermissions.items() 和 Manifest 声明同源。
            // 早先这里列了麦克风与相机，但清单里早已删掉这两个权限、代码里也没有采集路径，
            // 界面就变成了「列着却没声明、申请也拿不到」的空权限。
            new Level(STANDARD, "普通权限",
                    "通知、相册、大致位置。装完就能用。",
                    "不能读屏幕、不能模拟点击、不能碰系统设置，也不会录音或拍照。",
                    "装完即可，首次启动逐个允许。",
                    new String[]{
                            android.Manifest.permission.POST_NOTIFICATIONS,
                            android.Manifest.permission.READ_MEDIA_IMAGES,
                            android.Manifest.permission.ACCESS_COARSE_LOCATION,
                    }),
            new Level(ACCESSIBILITY, "无障碍权限",
                    "读屏幕上的按钮位置，模拟点击和滑动。",
                    "不能改系统设置、不能装应用、不能读别的应用数据。",
                    "需在系统设置 › 无障碍里手动开启，约 30 秒。",
                    new String[]{SPECIAL_ACCESSIBILITY}),
            new Level(WIRELESS, "无线调试权限",
                    "ADB 级访问：装应用、改系统设置、跑 shell 命令。",
                    "不能绕过锁屏、不能改系统分区。",
                    "需开发者选项里开无线调试并配对，约 1 分钟。",
                    new String[]{SPECIAL_WIRELESS}),
            new Level(DEVICE_ADMIN, "设备管理员权限",
                    "仅用于识别本机是否已激活设备管理员；应用当前不调用锁屏、清数据或改密码。",
                    "不能读应用数据，也不能因此获得 root。",
                    "需在系统设置 › 安全里激活设备管理员；不激活不影响其他功能。",
                    new String[]{SPECIAL_DEVICE_ADMIN}),
    };

    /** 按 id 查等级。找不到返回 null。 */
    @Nullable
    public static Level byId(@Nullable String id) {
        if (id == null) return null;
        for (Level l : ALL) if (l.id.equals(id)) return l;
        return null;
    }

    /** 当前选中的等级 id。没选过返回 {@link #STANDARD}。 */
    @NonNull
    public static String current(@NonNull Context ctx) {
        String v = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY, STANDARD);
        return byId(v) == null ? STANDARD : v;
    }

    /** 设置等级。 */
    public static void set(@NonNull Context ctx, @NonNull String id) {
        if (byId(id) == null) return;
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(KEY, id).apply();
    }

    /**
     * 某一档等级下要显示的权限项。
     *
     * <p>普通权限档返回 {@code OxPermissions.items()} 里匹配的那几项；
     * 其余档返回对应的特殊标记。
     *
     * <p>为什么普通权限档要按 {@code permissions} 过滤而不是全给：
     * 用户选了「普通权限」就说明他不想看无障碍/Root，列表里出现那些
     * 只会让他以为「是不是还得给」。
     */
    @NonNull
    public static List<OxPermissions.Item> itemsFor(@NonNull Context ctx,
                                                    @NonNull String levelId) {
        Level level = byId(levelId);
        List<OxPermissions.Item> out = new ArrayList<>();
        if (level == null) return out;
        OxPermissions.Item[] all = OxPermissions.items();
        for (String want : level.permissions) {
            if (want.startsWith("@")) continue;  // 特殊标记不进 Item 列表
            for (OxPermissions.Item item : all) {
                if (item.permission.equals(want)) {
                    out.add(item);
                    break;
                }
            }
        }
        return out;
    }

    /**
     * 某一档等级是否已满足。
     *
     * <p>普通权限档：所有运行时权限都 GRANTED 才算满足。
     * 特殊档：看对应的服务是否开启。
     */
    public static boolean satisfied(@NonNull Context ctx, @NonNull String levelId) {
        Level level = byId(levelId);
        if (level == null) return false;
        if (STANDARD.equals(levelId)) {
            List<OxPermissions.Item> items = itemsFor(ctx, levelId);
            if (items.isEmpty()) return true;
            for (OxPermissions.Item item : items) {
                if (OxPermissions.state(ctx, item, null) != OxPermissions.State.GRANTED) {
                    return false;
                }
            }
            return true;
        }
        for (String p : level.permissions) {
            switch (p) {
                case SPECIAL_ACCESSIBILITY:
                    if (!OxAccessibility.granted(ctx)) return false;
                    break;
                case SPECIAL_WIRELESS:
                    // 无线调试：配对过就算满足（PAIRED 或 CONNECTED）。
                    // OFF / NOT_PAIRED 都不算——没配对等于没这个能力。
                    OxAdbLevel.Wireless w = OxWirelessPairing.state(ctx);
                    if (w != OxAdbLevel.Wireless.PAIRED
                            && w != OxAdbLevel.Wireless.CONNECTED) return false;
                    break;
                case SPECIAL_DEVICE_ADMIN:
                    android.app.admin.DevicePolicyManager dpm =
                            (android.app.admin.DevicePolicyManager) ctx.getSystemService(
                                    Context.DEVICE_POLICY_SERVICE);
                    if (dpm == null || !dpm.isAdminActive(new android.content.ComponentName(
                            ctx, OxDeviceAdminReceiver.class))) return false;
                    break;
                default:
                    break;
            }
        }
        return true;
    }
}
