package org.telegram.ox;

import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * ADB 级能力：应用内无线调试与 Shizuku 两条并列路径。
 *
 * <p>S03 要求「ADB 级下提供应用内无线调试与 Shizuku 两种并列路径，各自显示
 * 配对 / 连接 / 授权状态」。
 *
 * <p>原来只有两个绘制层（{@code OxPermissionPillView}、{@code OxPairCodeView}），
 * 数据靠外面喂，没有任何真实检测——用户看到的「ADB 已授权 · Shizuku 未连接」
 * 是写死的文案。
 *
 * <p>两条路径分开报状态，因为它们完全独立：
 * <ul>
 *   <li><b>应用内无线调试</b>：走本机 adb 配对，状态是 未配对 / 已配对 / 已连接</li>
 *   <li><b>Shizuku</b>：走第三方应用，状态是 未安装 / 已安装未授权 / 已授权</li>
 * </ul>
 *
 * <p>Shizuku 的授权状态无法直接查（它的 Binder 需要它自己的 API），
 * 这里只报「装没装」和「服务在不在跑」，不假装知道授权结果。
 */
public final class OxAdbLevel {

    /** 无线调试状态。 */
    public enum Wireless {
        /** 系统没开无线调试。 */
        OFF,
        /** 开了但没配对。 */
        NOT_PAIRED,
        /** 已配对，未连接。 */
        PAIRED,
        /** 已连接。 */
        CONNECTED,
        /** 系统版本不支持（低于 Android 11）。 */
        UNSUPPORTED
    }

    /** Shizuku 状态。 */
    public enum Shizuku {
        /** 没装。 */
        NOT_INSTALLED,
        /** 装了但服务没跑。 */
        NOT_RUNNING,
        /** 服务在跑。 */
        RUNNING
    }

    /** Shizuku 的包名。 */
    public static final String SHIZUKU_PKG = "moe.shizuku.privileged.api";

    private OxAdbLevel() {
    }

    /**
     * 无线调试状态。
     *
     * <p>读 {@code Settings.Global.ADB_WIFI_ENABLED} 判断开关；已配对的设备
     * 在 {@code adb_keys} 里，但普通应用读不到那个文件。所以这里只报
     * 「开了 / 没开」，配对和连接由应用内的配对流程自己记。
     */
    @NonNull
    public static Wireless wireless(@NonNull Context ctx) {
        if (Build.VERSION.SDK_INT < 30) return Wireless.UNSUPPORTED;
        try {
            boolean on = android.provider.Settings.Global.getInt(
                    ctx.getContentResolver(), "adb_wifi_enabled", 0) != 0;
            if (!on) return Wireless.OFF;
            // 开了之后，配对和连接状态由 OxWirelessPairing 自己记——
            // 系统没有公开 API 让普通应用查这两件事。
            return OxWirelessPairing.state(ctx);
        } catch (Throwable t) {
            OxLog.ignorable("OxAdbLevel", "读无线调试开关失败", t);
            return Wireless.OFF;
        }
    }

    /** 无线调试状态显示名。 */
    @NonNull
    public static String label(@NonNull Wireless w) {
        switch (w) {
            case CONNECTED: return "已连接";
            case PAIRED: return "已配对";
            case NOT_PAIRED: return "未配对";
            case UNSUPPORTED: return "此系统不支持";
            case OFF:
            default: return "未开启";
        }
    }

    /**
     * Shizuku 状态。
     *
     * <p>只报装没装、服务在不在跑。授权结果需要 Shizuku 自己的 API，
     * 这里不猜。
     */
    @NonNull
    public static Shizuku shizuku(@NonNull Context ctx) {
        if (!isInstalled(ctx, SHIZUKU_PKG)) return Shizuku.NOT_INSTALLED;
        return isServiceRunning(ctx, SHIZUKU_PKG) ? Shizuku.RUNNING : Shizuku.NOT_RUNNING;
    }

    /** Shizuku 状态显示名。 */
    @NonNull
    public static String label(@NonNull Shizuku s) {
        switch (s) {
            case RUNNING: return "服务运行中";
            case NOT_RUNNING: return "已安装，服务未运行";
            case NOT_INSTALLED:
            default: return "未安装";
        }
    }

    /** 某个包是否装了。 */
    public static boolean isInstalled(@NonNull Context ctx, @NonNull String pkg) {
        try {
            ctx.getPackageManager().getPackageInfo(pkg, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        } catch (Throwable t) {
            OxLog.ignorable("OxAdbLevel", "查询包失败：" + pkg, t);
            return false;
        }
    }

    /**
     * 某个包的服务是否在跑。
     *
     * <p>用 {@code ActivityManager.getRunningServices} 查。Android 8 起这个
     * 接口只返回调用方自己的服务，第三方服务查不到——所以这里返回 false
     * 时不能断言「没在跑」，只能报「查不到」。调用方要如实说明这一点。
     */
    public static boolean isServiceRunning(@NonNull Context ctx, @NonNull String pkg) {
        try {
            android.app.ActivityManager am = (android.app.ActivityManager)
                    ctx.getSystemService(Context.ACTIVITY_SERVICE);
            if (am == null) return false;
            for (android.app.ActivityManager.RunningServiceInfo info
                    : am.getRunningServices(Integer.MAX_VALUE)) {
                if (info.service != null && pkg.equals(info.service.getPackageName())) {
                    return true;
                }
            }
            return false;
        } catch (Throwable t) {
            OxLog.ignorable("OxAdbLevel", "查询服务失败：" + pkg, t);
            return false;
        }
    }

    /**
     * Shizuku 状态的完整说明。
     *
     * <p>Android 8 起第三方服务查不到，所以「已安装但服务未运行」这个结论
     * 不一定准。这里如实说明检测的局限，不让用户以为应用知道得比实际多。
     */
    @NonNull
    /**
     * 无线调试开关的真实值（LB38 探测）。
     *
     * <p>读 {@code Settings.Global.ADB_WIFI_ENABLED}。
     * 返回 1 = 开，0 = 关，-1 = 读不到（普通应用缺
     * INTERACT_ACROSS_USERS，实测抛 SecurityException）。
     *
     * <p>不返回枚举：这里要的是「读到了什么」，不是推断出来的状态。
     */
    public static int adbWifiEnabled(@NonNull Context ctx) {
        try {
            int v = android.provider.Settings.Global.getInt(
                    ctx.getContentResolver(),
                    "adb_wifi_enabled", -1);
            return v;
        } catch (Throwable denied) {
            return -1;
        }
    }

    /**
     * 无线调试端口（LB38 探测）。
     *
     * <p>读 {@code Settings.Global.ADB_WIFI_PORT}。读不到返回 -1。
     */
    public static int adbWifiPort(@NonNull Context ctx) {
        try {
            int v = android.provider.Settings.Global.getInt(
                    ctx.getContentResolver(),
                    "adb_wifi_port", -1);
            return v;
        } catch (Throwable denied) {
            return -1;
        }
    }

    /**
     * 本机是否支持无线调试配对（LB38）。
     *
     * <p>三条判据，都读真实值：
     * <ul>
     *   <li>{@code adb_wifi_enabled} 读得到（不是 -1）——说明系统有这个设置项</li>
     *   <li>模拟器（{@code ro.kernel.qemu=1}）不支持无线调试，直接排除</li>
     *   <li>{@code ro.build.version.sdk >= 30}（Android 11 起才有无线调试）</li>
     * </ul>
     *
     * <p>返回 false 时调用方应提示「本机不支持」，而不是「配对失败」。
     */
    public static boolean supportsWirelessPairing(@NonNull Context ctx) {
        return supportsWirelessPairing(
                android.os.Build.VERSION.SDK_INT,
                readProp("ro.kernel.qemu"),
                adbWifiEnabled(ctx));
    }

    /**
     * 能力判据的纯函数版本（可单测）。
     *
     * <p>三条，缺一不可：
     * <ul>
     *   <li>Android 11（SDK 30）起才有无线调试</li>
     *   <li>模拟器（{@code ro.kernel.qemu=1}）没有无线调试能力</li>
     *   <li>{@code adb_wifi_enabled} 必须读得到（-1 表示系统没这个键）</li>
     * </ul>
     *
     * <p>抽成纯函数是因为 {@code Build.VERSION} 和 {@code Context} 在 JVM
     * 单测里是 stub，直接测 {@link #supportsWirelessPairing(Context)} 测不了。
     */
    public static boolean supportsWirelessPairing(int sdkInt,
                                                  @NonNull String qemuProp,
                                                  int wifiEnabled) {
        if (sdkInt < 30) return false;
        if ("1".equals(qemuProp)) return false;
        return wifiEnabled != -1;
    }

    /** 读系统属性（读不到返回空串）。 */
    @NonNull
    private static String readProp(@NonNull String name) {
        try {
            Class<?> sp = Class.forName("android.os.SystemProperties");
            java.lang.reflect.Method get = sp.getMethod("get", String.class);
            Object v = get.invoke(null, name);
            return v == null ? "" : v.toString();
        } catch (Throwable unavailable) {
            return "";
        }
    }

    public static String shizukuNote(@NonNull Context ctx) {
        Shizuku s = shizuku(ctx);
        switch (s) {
            case NOT_INSTALLED:
                return "没装 Shizuku。装了之后在 Shizuku 里授权本应用即可。";
            case RUNNING:
                return "Shizuku 服务在跑。授权状态请在 Shizuku 应用里查看。";
            case NOT_RUNNING:
            default:
                return "装了 Shizuku，但查不到它的服务。"
                        + "Android 8 起普通应用无法查询第三方服务，"
                        + "请到 Shizuku 应用里确认服务状态。";
        }
    }

    /** 打开 Shizuku（已装）或应用商店（未装）。 */
    public static boolean openShizuku(@NonNull Context ctx) {
        try {
            if (isInstalled(ctx, SHIZUKU_PKG)) {
                android.content.Intent i = ctx.getPackageManager()
                        .getLaunchIntentForPackage(SHIZUKU_PKG);
                if (i != null) {
                    i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
                    ctx.startActivity(i);
                    return true;
                }
            }
            // 没装就打开系统设置里的无线调试页，让用户至少能走另一条路。
            return openWirelessDebugging(ctx);
        } catch (Throwable t) {
            OxLog.ignorable("OxAdbLevel", "打开 Shizuku 失败", t);
            return false;
        }
    }

    /** 打开系统的无线调试设置页。 */
    public static boolean openWirelessDebugging(@NonNull Context ctx) {
        try {
            android.content.Intent i = new android.content.Intent(
                    "android.settings.APPLICATION_DEVELOPMENT_SETTINGS");
            if (i.resolveActivity(ctx.getPackageManager()) == null) return false;
            ctx.startActivity(i);
            return true;
        } catch (Throwable t) {
            OxLog.ignorable("OxAdbLevel", "打开开发者选项失败", t);
            return false;
        }
    }
}
