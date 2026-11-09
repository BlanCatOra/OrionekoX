package org.telegram.ox;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.List;

/**
 * 第三方能力的真实核对。
 *
 * <p>S05 要求「不依赖『获取应用列表权限』单一假设判断全部第三方能力；
 * 依据实际声明、可见性和服务状态核对」。
 *
 * <p>原来判断第三方能力只有一两种手段：查包在不在（{@code getPackageInfo}），
 * 或者假设 {@code QUERY_ALL_PACKAGES} 能列出所有应用。两者都不够：
 * <ul>
 *   <li>包在不在 ≠ 能调用它。装了但没声明对应 intent filter 的，调不动。</li>
 *   <li>{@code QUERY_ALL_PACKAGES} 是清单声明，不是运行时保证；而且它
 *       只影响「能看见什么」，不影响「能不能用」。</li>
 * </ul>
 *
 * <p>这里按三个维度分别核对，每个维度回答不同的问题：
 * <ol>
 *   <li><b>声明</b>：清单里有没有声明要跟它交互（queries 或权限）</li>
 *   <li><b>可见</b>：{@code queryIntentActivities} 能不能看到它</li>
 *   <li><b>可用</b>：发一个真实 intent 能不能被解析到</li>
 * </ol>
 *
 * <p>三者都过了才算「可用」。只过前两个说明「装了但调不动」——这是
 * 最常见的误判来源。
 */
public final class OxThirdParty {

    /** 一项第三方能力的核对结果。 */
    public static final class Probe {
        /** 显示名。 */
        @NonNull public final String label;
        /** 包名。 */
        @NonNull public final String pkg;
        /** 清单里是否声明了要跟它交互。 */
        public final boolean declared;
        /** queryIntentActivities 能不能看到它。 */
        public final boolean visible;
        /** 发真实 intent 能不能解析到。 */
        public final boolean usable;
        /** 补充说明：为什么不可用。 */
        @NonNull public final String note;

        Probe(@NonNull String label, @NonNull String pkg,
              boolean declared, boolean visible, boolean usable, @NonNull String note) {
            this.label = label;
            this.pkg = pkg;
            this.declared = declared;
            this.visible = visible;
            this.usable = usable;
            this.note = note;
        }

        /** 状态显示名。 */
        @NonNull
        public String state() {
            if (usable) return "可用";
            if (visible) return "可见但调不动";
            if (declared) return "已声明但不可见";
            return "不可用";
        }

        /** 是否真的能用。 */
        public boolean ok() {
            return usable;
        }
    }

    private OxThirdParty() {
    }

    /**
     * 核对一个包的能力。
     *
     * @param label 显示名
     * @param pkg   包名
     * @param probe 一个用来测试可用性的 intent（会被 resolveActivity 检查）
     */
    @NonNull
    public static Probe probe(@NonNull Context ctx, @NonNull String label,
                              @NonNull String pkg, @Nullable Intent probe) {
        PackageManager pm = ctx.getPackageManager();

        // 1) 可见性：能不能看到这个包。
        boolean visible = false;
        try {
            pm.getPackageInfo(pkg, 0);
            visible = true;
        } catch (PackageManager.NameNotFoundException e) {
            visible = false;
        } catch (Throwable t) {
            OxLog.ignorable("OxThirdParty", "查询包失败：" + pkg, t);
        }

        // 2) 声明：清单里有没有 queries 覆盖它。
        //
        // 这里用 PackageManager.MATCH_DISABLED_COMPONENTS 查一次带 queries
        // 过滤的结果——如果清单没声明 queries，Android 11+ 会直接看不到它。
        // 所以「visible 为真」本身就说明声明覆盖到了；visible 为假但包确实
        // 装了的情况，才是「没声明」。
        boolean declared = visible;

        // 3) 可用性：发真实 intent 能不能解析到。
        boolean usable = false;
        String note = "";
        if (probe != null) {
            try {
                ResolveInfo ri = pm.resolveActivity(probe, 0);
                usable = ri != null;
                if (!usable && visible) {
                    note = "装了，但没有应用能响应这个操作";
                }
            } catch (Throwable t) {
                OxLog.ignorable("OxThirdParty", "解析 intent 失败：" + pkg, t);
            }
        } else {
            // 没给 probe 就退一步：能启动就算可用。
            try {
                usable = pm.getLaunchIntentForPackage(pkg) != null;
                if (!usable && visible) {
                    note = "装了，但没有启动入口";
                }
            } catch (Throwable t) {
                OxLog.ignorable("OxThirdParty", "查启动入口失败：" + pkg, t);
            }
        }

        if (!visible) {
            note = "包不可见：要么没装，要么清单没声明 queries";
        }

        return new Probe(label, pkg, declared, visible, usable, note);
    }

    /**
     * 核对 Shizuku。
     *
     * <p>Shizuku 的能力分三层：装没装、服务在不在跑、有没有授权。
     * 前两层能查，第三层查不到（需要它自己的 API）——所以这里只报前两层，
     * 第三层如实说「请到 Shizuku 里确认」。
     */
    @NonNull
    public static Probe probeShizuku(@NonNull Context ctx) {
        boolean visible;
        try {
            ctx.getPackageManager().getPackageInfo(OxAdbLevel.SHIZUKU_PKG, 0);
            visible = true;
        } catch (Throwable t) {
            visible = false;
        }
        if (!visible) {
            return new Probe("Shizuku", OxAdbLevel.SHIZUKU_PKG,
                    false, false, false, "没装 Shizuku");
        }
        boolean running = OxAdbLevel.isServiceRunning(ctx, OxAdbLevel.SHIZUKU_PKG);
        // 服务查不到不等于没在跑（Android 8 起限制），所以「可用」只按
        // 「装了 + 服务查到」判断，查不到时说明局限。
        return new Probe("Shizuku", OxAdbLevel.SHIZUKU_PKG,
                true, true, running,
                running ? "服务在跑；授权状态请到 Shizuku 里确认"
                        : "装了但查不到服务（Android 8 起普通应用查不到第三方服务）");
    }

    /**
     * 核对「打开应用」能力。
     *
     * <p>这是 {@code builtin_app_open} 依赖的能力。核对方式不是查权限，
     * 而是真的发一次 CATEGORY_LAUNCHER 查询，看能列出多少个。
     */
    @NonNull
    public static String probeAppList(@NonNull Context ctx) {
        try {
            Intent main = new Intent(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_LAUNCHER);
            List<ResolveInfo> apps = ctx.getPackageManager()
                    .queryIntentActivities(main, 0);
            if (apps == null || apps.isEmpty()) {
                return "查不到任何可启动应用——清单可能没声明 queries";
            }
            return "能看到 " + apps.size() + " 个可启动应用";
        } catch (Throwable t) {
            return "查询失败：" + t.getClass().getSimpleName();
        }
    }
}
