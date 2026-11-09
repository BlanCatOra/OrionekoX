package org.telegram.ox;

import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * OxUI 统一日志。
 *
 * <p>为什么要有这个类：项目里 170 处 catch 是空的（{@code catch (Throwable ignored)}），
 * 用户报 bug 时日志里什么都没有，无法定位。
 *
 * <p>为什么不直接用 {@code FileLog}：它依赖 {@code BuildVars.LOGS_ENABLED}，
 * release 构建下是 false，一行都不输出；而且 tag 固定是 {@code tmessages}，
 * 没法按模块过滤。这里直接用 {@code android.util.Log}，tag 带 {@code OxUI/} 前缀。
 *
 * <p>分级：
 * <ul>
 *   <li>{@link #e} 错误，必须记录，未来接崩溃上报</li>
 *   <li>{@link #w} 警告，可恢复的问题</li>
 *   <li>{@link #i} 信息，关键流程节点</li>
 *   <li>{@link #ignorable} 确实可忽略，但必须写清为什么</li>
 * </ul>
 */
public final class OxLog {

    /** 统一前缀，方便 logcat 过滤：{@code adb logcat -s OxUI}。 */
    private static final String PREFIX = "OxUI/";

    /**
     * 是否输出 debug 级（{@link #i} 和 {@link #ignorable}）。
     *
     * <p>release 下关掉，只留 e / w。
     *
     * <p>原来读 {@code BuildVars.DEBUG_VERSION}（Telegram 的类），
     * 改成直接读本模块生成的 {@code BuildConfig}。DEBUG_VERSION 与
     * BuildConfig.DEBUG 在 Telegram 里是同一个值，行为不变。
     */
    private static final boolean DEBUG = org.telegram.ox.BuildConfig.DEBUG_VERSION;

    private OxLog() {
    }

    /** 当前是不是 debug 构建。诊断报告要写明，避免把 release 日志当 debug 读。 */
    public static boolean isDebug() {
        return DEBUG;
    }

    /** 错误。必须记录。 */
    public static void e(@NonNull String tag, @NonNull String msg, @Nullable Throwable t) {
        if (t == null) {
            Log.e(PREFIX + tag, msg);
        } else {
            Log.e(PREFIX + tag, msg, t);
        }
    }

    /** 错误，无异常对象。 */
    public static void e(@NonNull String tag, @NonNull String msg) {
        Log.e(PREFIX + tag, msg);
    }

    /** 警告。可恢复的问题。 */
    public static void w(@NonNull String tag, @NonNull String msg, @Nullable Throwable t) {
        if (t == null) {
            Log.w(PREFIX + tag, msg);
        } else {
            Log.w(PREFIX + tag, msg, t);
        }
    }

    /** 警告，无异常对象。 */
    public static void w(@NonNull String tag, @NonNull String msg) {
        Log.w(PREFIX + tag, msg);
    }

    /** 信息。关键流程节点。release 下不输出。 */
    public static void i(@NonNull String tag, @NonNull String msg) {
        if (DEBUG) Log.d(PREFIX + tag, msg);
    }

    /**
     * 确实可忽略的异常。
     *
     * <p>用这个方法代替空 catch，强制写原因。
     *
     * <p>什么算「确实可忽略」：
     * <ul>
     *   <li>系统服务拿不到（{@code getSystemService} 返回 null），
     *       功能降级但不影响主流程</li>
     *   <li>可选 API 在低版本不存在（{@code getInsetsController} 在 API 30 以下）</li>
     *   <li>清理阶段抛异常（{@code onDetachedFromWindow} 里 remove 一个已移除的监听）</li>
     * </ul>
     *
     * <p>什么不算：
     * <ul>
     *   <li>IO 失败 —— 用户数据可能没存上</li>
     *   <li>JSON 解析失败 —— 配置可能读错了</li>
     *   <li>加解密失败 —— 密钥可能丢了</li>
     *   <li>网络失败 —— 用户会看到「没反应」但不知道为什么</li>
     * </ul>
     *
     * @param tag 模块名
     * @param why 为什么可以忽略，必须写清
     * @param t   异常
     */
    public static void ignorable(@NonNull String tag, @NonNull String why,
                                 @Nullable Throwable t) {
        if (!DEBUG) return;
        Log.d(PREFIX + tag, "忽略异常（" + why + "）"
                + (t == null ? "" : " " + t.getClass().getSimpleName()
                + ": " + t.getMessage()));
    }
}
