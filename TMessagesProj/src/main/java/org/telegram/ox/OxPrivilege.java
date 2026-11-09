package org.telegram.ox;

import android.app.Activity;
import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 特权等级：设备管理员与 Root。
 *
 * <p>S04 要求「设备管理员与 Root 发起各自真实授权流程，失败原因可见，
 * 等级显示明确名称」。
 *
 * <p>原来 {@code OxDeviceAdminReceiver} 在 manifest 里声明了，但它是空类，
 * 也没有任何授权入口——用户不知道有这个能力，也无处开启。
 *
 * <p>三个等级的名称必须明确，不能笼统说「已授权」：
 * <ul>
 *   <li>{@link Level#NONE} 普通应用</li>
 *   <li>{@link Level#DEVICE_ADMIN} 设备管理员（系统授予，能做锁屏/清数据）</li>
 *   <li>{@link Level#ROOT} Root（su 可用，能做系统级操作）</li>
 * </ul>
 */
public final class OxPrivilege {

    /** 特权等级。 */
    public enum Level {
        /** 普通应用权限。 */
        NONE,
        /** 设备管理员。 */
        DEVICE_ADMIN,
        /** Root。 */
        ROOT
    }

    private OxPrivilege() {
    }

    /**
     * 当前特权等级。
     *
     * <p>Root 优先于设备管理员：有 Root 时能做设备管理员能做的所有事，
     * 报「设备管理员」会低估实际能力。
     */
    @NonNull
    public static Level level(@NonNull Context ctx) {
        if (hasRoot()) return Level.ROOT;
        if (isDeviceAdmin(ctx)) return Level.DEVICE_ADMIN;
        return Level.NONE;
    }

    /** 等级显示名。 */
    @NonNull
    public static String label(@NonNull Level l) {
        switch (l) {
            case ROOT: return "Root";
            case DEVICE_ADMIN: return "设备管理员";
            case NONE:
            default: return "普通应用";
        }
    }

    /** 本应用是否已是设备管理员。 */
    public static boolean isDeviceAdmin(@NonNull Context ctx) {
        try {
            DevicePolicyManager dpm = (DevicePolicyManager)
                    ctx.getSystemService(Context.DEVICE_POLICY_SERVICE);
            if (dpm == null) return false;
            ComponentName me = new ComponentName(ctx, OxDeviceAdminReceiver.class);
            return dpm.isAdminActive(me);
        } catch (Throwable t) {
            OxLog.ignorable("OxPrivilege", "查询设备管理员失败", t);
            return false;
        }
    }

    /**
     * 发起设备管理员授权。
     *
     * <p>走系统的 {@code ACTION_ADD_DEVICE_ADMIN}，用户在系统弹窗里点「激活」
     * 才算成功。跳转本身不算——{@link #isDeviceAdmin} 每次都重新查。
     *
     * @return 真的发起了返回 true；系统没有这个页面返回 false
     */
    public static boolean requestDeviceAdmin(@NonNull Activity activity, int requestCode) {
        try {
            ComponentName me = new ComponentName(activity, OxDeviceAdminReceiver.class);
            Intent i = new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN);
            i.putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, me);
            i.putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                    "用于锁屏、清数据等高级操作。不激活也能正常使用应用的其他功能。");
            if (i.resolveActivity(activity.getPackageManager()) == null) return false;
            activity.startActivityForResult(i, requestCode);
            return true;
        } catch (Throwable t) {
            OxLog.w("OxPrivilege", "发起设备管理员授权失败", t);
            return false;
        }
    }

    /**
     * 设备管理员是否可用（系统支持 + 清单声明）。
     *
     * <p>有些设备（部分定制 ROM、工作资料）禁用了设备管理员，那时按钮应该
     * 显示「此设备不支持」而不是让用户点了失败。
     */
    public static boolean deviceAdminAvailable(@NonNull Context ctx) {
        try {
            Intent i = new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN);
            return i.resolveActivity(ctx.getPackageManager()) != null;
        } catch (Throwable t) {
            return false;
        }
    }

    /**
     * 是否有 Root。
     *
     * <p>检查 su 是否可执行。不主动申请——Root 是用户在系统层面自己刷的，
     * 应用只能检测到或检测不到。
     */
    public static boolean hasRoot() {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", "id"});
            java.io.BufferedReader r = new java.io.BufferedReader(
                    new java.io.InputStreamReader(p.getInputStream()));
            String line = r.readLine();
            int code = p.waitFor();
            return code == 0 && line != null && line.contains("uid=0");
        } catch (Throwable t) {
            // 没有 su 就是没有 Root，这是正常情况不是错误。
            return false;
        } finally {
            if (p != null) {
                try {
                    p.destroy();
                } catch (Throwable ignored) {
                    OxLog.ignorable("OxPrivilege", "关闭 su 进程失败", ignored);
                }
            }
        }
    }

    /**
     * Root 为什么不可用。
     *
     * <p>S04 要求「失败原因可见」。没有 Root 时给出具体原因，不是一句
     * 「不可用」。
     */
    @NonNull
    public static String rootReason() {
        try {
            Process p = Runtime.getRuntime().exec(new String[]{"which", "su"});
            java.io.BufferedReader r = new java.io.BufferedReader(
                    new java.io.InputStreamReader(p.getInputStream()));
            String path = r.readLine();
            int code = p.waitFor();
            p.destroy();
            if (code != 0 || path == null || path.trim().isEmpty()) {
                return "系统里没有 su 可执行文件，这台设备未 Root。";
            }
            return "su 存在（" + path.trim() + "）但执行失败，可能被拒绝授权。";
        } catch (Throwable t) {
            return "检测 Root 时出错：" + t.getClass().getSimpleName();
        }
    }

    /** 打开设备管理员的系统列表（已激活时想关闭的去处）。 */
    public static boolean openDeviceAdminSettings(@NonNull Context ctx) {
        try {
            Intent i = new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN);
            if (i.resolveActivity(ctx.getPackageManager()) == null) return false;
            ctx.startActivity(i);
            return true;
        } catch (Throwable t) {
            OxLog.ignorable("OxPrivilege", "打开设备管理设置失败", t);
            return false;
        }
    }
}
