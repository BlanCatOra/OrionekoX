package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;

/**
 * 应用内无线调试的配对与连接状态。
 *
 * <p>系统没有公开 API 让普通应用查询「是否已配对」「是否已连接」——
 * 那些信息在 {@code /data/misc/adb/adb_keys} 和 adb 守护进程里，普通应用
 * 读不到。所以这两个状态只能由应用自己的配对流程记录。
 *
 * <p>这里如实记录：配对成功就记「已配对」，连接成功就记「已连接」。
 * 用户到系统设置里手动取消配对时应用不会知道——所以界面上要说明
 * 「状态由本应用记录」，不让用户以为这是系统权威状态。
 */
public final class OxWirelessPairing {

    private static final String PREF = "ox_wireless";
    private static final String KEY_PAIRED_AT = "paired_at";
    private static final String KEY_CONNECTED_AT = "connected_at";
    private static final String KEY_HOST = "host";
    private static final String KEY_PORT = "port";

    private OxWirelessPairing() {
    }

    /**
     * 当前状态。
     *
     * <p>只读本应用记录：有连接记录 → CONNECTED；只有配对记录 → PAIRED；
     * 都没有 → NOT_PAIRED。
     */
    @NonNull
    public static OxAdbLevel.Wireless state(@NonNull Context ctx) {
        try {
            android.content.SharedPreferences p =
                    ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE);
            if (p.getLong(KEY_CONNECTED_AT, 0) > 0) return OxAdbLevel.Wireless.CONNECTED;
            if (p.getLong(KEY_PAIRED_AT, 0) > 0) return OxAdbLevel.Wireless.PAIRED;
            return OxAdbLevel.Wireless.NOT_PAIRED;
        } catch (Throwable t) {
            OxLog.ignorable("OxWirelessPairing", "读配对状态失败", t);
            return OxAdbLevel.Wireless.NOT_PAIRED;
        }
    }

    /** 记下配对成功。 */
    public static void markPaired(@NonNull Context ctx, @NonNull String host, int port) {
        try {
            ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit()
                    .putLong(KEY_PAIRED_AT, System.currentTimeMillis())
                    .putString(KEY_HOST, host)
                    .putInt(KEY_PORT, port)
                    .apply();
        } catch (Throwable t) {
            OxLog.w("OxWirelessPairing", "记录配对失败", t);
        }
    }

    /** 记下连接成功。 */
    public static void markConnected(@NonNull Context ctx) {
        try {
            ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit()
                    .putLong(KEY_CONNECTED_AT, System.currentTimeMillis())
                    .apply();
        } catch (Throwable t) {
            OxLog.w("OxWirelessPairing", "记录连接失败", t);
        }
    }

    /** 清掉记录（用户主动断开或配对失效时）。 */
    public static void clear(@NonNull Context ctx) {
        try {
            ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit().clear().apply();
        } catch (Throwable t) {
            OxLog.w("OxWirelessPairing", "清除配对记录失败", t);
        }
    }

    /** 上次配对的主机与端口；没记录返回空串。 */
    @NonNull
    public static String lastTarget(@NonNull Context ctx) {
        try {
            android.content.SharedPreferences p =
                    ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE);
            String host = p.getString(KEY_HOST, "");
            int port = p.getInt(KEY_PORT, 0);
            if (host == null || host.isEmpty()) return "";
            return host + ":" + port;
        } catch (Throwable t) {
            return "";
        }
    }

    /**
     * 状态说明。
     *
     * <p>必须讲清「这是本应用记录的状态」——用户到系统设置里取消配对时
     * 应用不会知道，不说明会让用户以为状态是系统权威的。
     */
    @NonNull
    public static String note(@NonNull Context ctx) {
        OxAdbLevel.Wireless s = state(ctx);
        switch (s) {
            case CONNECTED:
                return "本应用记录为已连接（" + lastTarget(ctx) + "）。"
                        + "系统层面取消配对时应用不会自动知道。";
            case PAIRED:
                return "本应用记录为已配对（" + lastTarget(ctx) + "），尚未建立连接。";
            case NOT_PAIRED:
            default:
                return "还没有配对记录。到系统设置 › 开发者选项 › 无线调试里"
                        + "开启配对，把配对码填到下面。";
        }
    }
}
