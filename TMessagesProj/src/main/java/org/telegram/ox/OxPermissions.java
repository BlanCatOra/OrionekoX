package org.telegram.ox;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 运行时权限状态。
 *
 * <p>S01 要求「基础权限入口发起平台实际支持的申请，分别记录允许、拒绝、
 * 受限及不可申请状态」。
 *
 * <p>原来开屏权限页六项全是写死的 {@code checked=false}，摘要写「当前权限
 * 级别：6」——那是数组长度不是级别；而且整个 App 没有
 * {@code onRequestPermissionsResult}，申请结果从未被接收。
 *
 * <p>这里把四种状态分开：
 * <ul>
 *   <li>{@link State#GRANTED} 已允许</li>
 *   <li>{@link State#DENIED} 拒绝过，但还能再问</li>
 *   <li>{@link State#PERMANENTLY_DENIED} 拒绝且勾了「不再询问」，只能去系统设置</li>
 *   <li>{@link State#NOT_APPLICABLE} 这个系统版本没有这个权限，或清单没声明</li>
 * </ul>
 */
public final class OxPermissions {

    /** 权限状态。 */
    public enum State {
        GRANTED,
        DENIED,
        PERMANENTLY_DENIED,
        NOT_APPLICABLE
    }

    /** 一项权限的定义。 */
    public static final class Item {
        /** 权限名，如 {@code android.permission.POST_NOTIFICATIONS}。 */
        @NonNull public final String permission;
        /** 显示名。 */
        @NonNull public final String label;
        /** 一句话说明用途。 */
        @NonNull public final String note;
        /** 需要的最低 SDK；低于它算 NOT_APPLICABLE。 */
        public final int minSdk;

        Item(@NonNull String permission, @NonNull String label,
             @NonNull String note, int minSdk) {
            this.permission = permission;
            this.label = label;
            this.note = note;
            this.minSdk = minSdk;
        }
    }

    /**
     * 本应用真正需要的运行时权限。
     *
     * <p>只列声明了且真的会用的：通知（工作流结果 + 终端前台通知）、
     * 读图片（附件选图）、定位（天气按当前位置）。相机与录音不列——
     * 应用不开相机也不录音，附件走系统选择器。
     */
    @NonNull
    public static Item[] items() {
        return new Item[]{
                new Item(Manifest.permission.POST_NOTIFICATIONS,
                        "通知", "工作流结果与终端会话的前台通知", 33),
                new Item(Build.VERSION.SDK_INT >= 33
                        ? Manifest.permission.READ_MEDIA_IMAGES
                        : Manifest.permission.READ_EXTERNAL_STORAGE,
                        "读取图片", "附件选图时读取你选中的文件", 23),
                new Item(Manifest.permission.ACCESS_COARSE_LOCATION,
                        "大致位置", "天气按当前位置读取，不持续定位", 23),
        };
    }

    /**
     * 查一项权限的状态。
     *
     * <p>{@code PERMANENTLY_DENIED} 的判断需要 Activity——只有 Activity 能回答
     * {@code shouldShowRequestPermissionRationale}。传 null 时只能区分
     * 已授权 / 未授权。
     */
    @NonNull
    public static State state(@NonNull Context ctx, @NonNull Item item,
                              @Nullable Activity activity) {
        if (Build.VERSION.SDK_INT < item.minSdk) return State.NOT_APPLICABLE;
        // 清单里没声明就永远拿不到，直接算不可申请。
        if (!declared(ctx, item.permission)) return State.NOT_APPLICABLE;
        if (ctx.checkSelfPermission(item.permission)
                == PackageManager.PERMISSION_GRANTED) {
            return State.GRANTED;
        }
        if (activity == null) return State.DENIED;
        // 区分「从未申请过」和「拒绝且不再询问」。
        //
        // 两者 shouldShowRequestPermissionRationale 都返回 false，光看它
        // 会把首次安装判成「已拒绝需去设置」——用户点进去只看到一个
        // 去设置的提示，永远等不到系统弹窗（实测）。
        //
        // 所以自己记一笔：申请过的权限才可能是永久拒绝。
        boolean asked = askedBefore(ctx, item.permission);
        if (!asked) return State.DENIED;
        boolean canAsk = activity.shouldShowRequestPermissionRationale(item.permission);
        return canAsk ? State.DENIED : State.PERMANENTLY_DENIED;
    }

    /**
     * 这个权限是否申请过。
     *
     * <p>用 SharedPreferences 记一笔，因为系统 API 无法区分「从未申请」
     * 和「拒绝且不再询问」——两者 {@code shouldShowRequestPermissionRationale}
     * 都返回 false。
     */
    private static boolean askedBefore(@NonNull Context ctx, @NonNull String permission) {
        try {
            return ctx.getSharedPreferences("ox_perms", Context.MODE_PRIVATE)
                    .getBoolean(permission, false);
        } catch (Throwable t) {
            return false;
        }
    }

    /** 记下「这个权限申请过」。 */
    public static void markAsked(@NonNull Context ctx, @NonNull String permission) {
        try {
            ctx.getSharedPreferences("ox_perms", Context.MODE_PRIVATE)
                    .edit().putBoolean(permission, true).apply();
        } catch (Throwable t) {
            OxLog.ignorable("OxPermissions", "记录申请历史失败", t);
        }
    }

    /** 清单里是否声明了这个权限。 */
    private static boolean declared(@NonNull Context ctx, @NonNull String permission) {
        try {
            android.content.pm.PackageInfo info = ctx.getPackageManager()
                    .getPackageInfo(ctx.getPackageName(),
                            android.content.pm.PackageManager.GET_PERMISSIONS);
            if (info.requestedPermissions == null) return false;
            for (String p : info.requestedPermissions) {
                if (permission.equals(p)) return true;
            }
            return false;
        } catch (Throwable t) {
            OxLog.ignorable("OxPermissions", "读取清单权限失败", t);
            return false;
        }
    }

    /** 状态显示名。 */
    @NonNull
    public static String label(@NonNull State s) {
        switch (s) {
            case GRANTED: return "已允许";
            case DENIED: return "未允许";
            case PERMANENTLY_DENIED: return "已拒绝，需去设置";
            case NOT_APPLICABLE:
            default: return "此系统不支持";
        }
    }

    /** 已授权数量。 */
    public static int grantedCount(@NonNull Context ctx, @Nullable Activity activity) {
        int n = 0;
        for (Item item : items()) {
            if (state(ctx, item, activity) == State.GRANTED) n++;
        }
        return n;
    }

    /** 可申请数量（排除 NOT_APPLICABLE）。 */
    public static int applicableCount(@NonNull Context ctx) {
        int n = 0;
        for (Item item : items()) {
            if (state(ctx, item, null) != State.NOT_APPLICABLE) n++;
        }
        return n;
    }

    /**
     * 发起申请。
     *
     * <p>只申请当前系统支持、清单里声明、且还没授权的。已经是
     * PERMANENTLY_DENIED 的不再申请（系统会直接返回拒绝），由调用方
     * 引导去设置页。
     *
     * @return 实际发起的权限数量；0 表示没有可申请的
     */
    public static int request(@NonNull Activity activity, int requestCode) {
        java.util.List<String> todo = new java.util.ArrayList<>();
        for (Item item : items()) {
            State s = state(activity, item, activity);
            if (s == State.DENIED) todo.add(item.permission);
        }
        if (todo.isEmpty()) return 0;
        for (String p : todo) markAsked(activity, p);
        activity.requestPermissions(todo.toArray(new String[0]), requestCode);
        return todo.size();
    }

    /** 打开本应用的应用详情页（权限被永久拒绝时的去处）。 */
    public static boolean openAppSettings(@NonNull Context ctx) {
        try {
            android.content.Intent i = new android.content.Intent(
                    android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
            i.setData(android.net.Uri.parse("package:" + ctx.getPackageName()));
            if (i.resolveActivity(ctx.getPackageManager()) != null) {
                ctx.startActivity(i);
                return true;
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxPermissions", "打开应用详情失败", t);
        }
        return false;
    }
}
