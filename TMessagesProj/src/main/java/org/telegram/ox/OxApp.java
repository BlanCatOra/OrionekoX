package org.telegram.ox;

import android.app.Application;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.os.Build;

/**
 * 应用入口。
 *
 * <p>L3 之前这个位置是 Telegram 的 {@code ApplicationLoader}（735 行），
 * 它做的是：加载 native 库、起推送、起 tgnet、注册 30 多个单例、
 * 初始化 LocaleController 的 160 个语言包。OxUI 一样都用不上。
 *
 * <p>这里只做四件事，全部是 OxUI 真实需要的：
 * <ol>
 *   <li>装 {@link OxRuntime}（所有上下文/线程/日志/字符串的入口）</li>
 *   <li>建两条通知渠道（工作流、终端会话）</li>
 *   <li>装未捕获异常处理器（写 files/oxlog/crash.log）</li>
 *   <li>预读一遍配置，让首帧不用等磁盘</li>
 * </ol>
 */
public class OxApp extends Application {

    /** 定时工作流的结果通知。 */
    public static final String CHANNEL_WORKFLOW = "ox_workflows";
    /** 终端会话的常驻通知（带停止入口）。 */
    public static final String CHANNEL_TERMINAL = "ox_terminal";

    @Override
    public void onCreate() {
        super.onCreate();

        // 1) 运行时。必须最先装 —— 后面所有东西都依赖它拿 Context。
        OxRuntime.install(this);

        // 2) 通知渠道。Android 8 之后不建渠道发通知会被静默丢弃。
        createChannels();

        // 3) 崩溃日志。装之前先把上一个的处理器留着，链式调用不吞别人的。
        installCrashHandler();

        // 4) 预热配置。OxMode 的 prefs 是懒加载的，
        //    首帧读会让主线程等一次磁盘 IO；这里提前摸一下。
        try {
            OxMode.isOnboardingDone();
            OxMode.getUiStyle();
        } catch (Throwable t) {
            OxRuntime.e("OxApp warm-up failed", t);
        }
    }

    private void createChannels() {
        if (Build.VERSION.SDK_INT < 26) return;
        try {
            NotificationManager nm = getSystemService(NotificationManager.class);
            if (nm == null) return;
            if (nm.getNotificationChannel(CHANNEL_WORKFLOW) == null) {
                NotificationChannel ch = new NotificationChannel(
                        CHANNEL_WORKFLOW,
                        OxRuntime.str(org.telegram.ox.R.string.OxWorkflows),
                        NotificationManager.IMPORTANCE_DEFAULT);
                ch.setDescription(
                        OxRuntime.str(org.telegram.ox.R.string.OxWorkflowsChannelInfo));
                nm.createNotificationChannel(ch);
            }
            if (nm.getNotificationChannel(CHANNEL_TERMINAL) == null) {
                NotificationChannel ch = new NotificationChannel(
                        CHANNEL_TERMINAL,
                        "终端会话",
                        NotificationManager.IMPORTANCE_LOW);
                ch.setDescription("显示正在运行的终端并提供停止入口");
                nm.createNotificationChannel(ch);
            }
        } catch (Throwable t) {
            OxRuntime.e("OxApp createChannels failed", t);
        }
    }

    private void installCrashHandler() {
        final Thread.UncaughtExceptionHandler previous =
                Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((thread, error) -> {
            try {
                OxRuntime.e("未捕获异常 @ " + (thread == null ? "?" : thread.getName()), error);
            } catch (Throwable ignore) {
                // 记日志本身失败也不能挡住系统默认处理
            }
            if (previous != null) previous.uncaughtException(thread, error);
        });
    }
}
