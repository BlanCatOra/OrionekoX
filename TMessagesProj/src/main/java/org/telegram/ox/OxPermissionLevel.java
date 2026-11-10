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
    /** Root：任意系统操作。 */
    public static final String ROOT = "root";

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
    public static final String SPECIAL_ROOT = "@root";

    /**
     * 四档等级，从低到高。
     *
     * <p>顺序是刻意的：用户从上往下读，越往下越重。选最低那档就能用 app
     * 的基本功能，这是默认。
     */
    @NonNull
    public static final Level[] ALL = {
            new Level(STANDARD, "普通权限",
                    "通知、相册、麦克风、相机。装完就能用。",
                    "不能读屏幕、不能模拟点击、不能碰系统设置。",
                    "装完即可，首次启动逐个允许。",
                    new String[]{
                            android.Manifest.permission.POST_NOTIFICATIONS,
                            android.Manifest.permission.READ_MEDIA_IMAGES,
                            android.Manifest.permission.RECORD_AUDIO,
                            android.Manifest.permission.CAMERA,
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
                    "锁屏、清除数据、强制改密码。",
                    "不能读应用数据、不能 root。",
                    "需在系统设置 › 安全里激活设备管理员。",
                    new String[]{SPECIAL_DEVICE_ADMIN}),
            new Level(ROOT, "Root 权限",
                    "任意系统操作：改分区、装 Magisk 模块、抓全盘流量。",
                    "没有限制。",
                    "需设备已 root 并装 Magisk，误操作可能导致设备异常。",
                    new String[]{SPECIAL_ROOT}),
    };

    /**
     * 探测是否有 root shell。
     *
     * <p>只跑 {@code su -c id}，看返回里有没有 {@code uid=0}。不写任何东西、
     * 不改任何设置。超时 2 秒——有些 ROM 的 su 会弹授权框，卡住就判失败。
     */
    private static boolean hasRootShell() {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", "id"});
            final Process proc = p;
            final StringBuilder sb = new StringBuilder();
            Thread reader = new Thread(() -> {
                try (java.io.BufferedReader br = new java.io.BufferedReader(
                        new java.io.InputStreamReader(proc.getInputStream()))) {
                    String line;
                    while ((line = br.readLine()) != null) sb.append(line);
                } catch (Throwable ignored) {
                    // 读不到就当没有 root。
                }
            });
            reader.setDaemon(true);
            reader.start();
            // N-01 lint：waitFor(long, TimeUnit) 和 destroyForcibly() 都是
            // API 26 才有的。minSdk 是 23，改用轮询 + destroy()。
            //
            // 轮询间隔 50ms、最多 2 秒——su 弹授权框时不会卡死。
            final long deadline = android.os.SystemClock.uptimeMillis() + 2000;
            while (android.os.SystemClock.uptimeMillis() < deadline) {
                try {
                    // exitValue() 不阻塞，抛 IllegalThreadStateException 说明还在跑。
                    p.exitValue();
                    break;
                } catch (IllegalThreadStateException stillRunning) {
                    try {
                        Thread.sleep(50);
                    } catch (InterruptedException ie) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
            }
            // 到点还没退出就强杀（destroy() 在 API 1 就有）。
            try {
                p.exitValue();
            } catch (IllegalThreadStateException stillRunning) {
                p.destroy();
                return false;
            }
            reader.join(500);
            return sb.toString().contains("uid=0");
        } catch (Throwable t) {
            return false;
        } finally {
            if (p != null) p.destroy();
        }
    }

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
                case SPECIAL_ROOT:
                    // 没有现成的 Root 检测类，直接探 su。
                    // 只探「能不能拿到 root shell」，不做任何写操作。
                    if (!hasRootShell()) return false;
                    break;
                default:
                    break;
            }
        }
        return true;
    }
}
