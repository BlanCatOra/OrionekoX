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

        // R13：插件宿主是独立进程，只做最小初始化。
        // 不建通知渠道、不跑 dreaming / 性能降档 / 模型下载——那些属于主进程，
        // 在副进程里跑一遍等于白耗一次启动开销，还可能和主进程抢同一份文件。
        if (OxRuntime.isPluginProcess()) {
            return;
        }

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

        // 5) P5 接线：Dreaming 调度检查。
        //
        // 为什么放在 onCreate：Dreaming 只在「充电 + 闲置 + 电量够 + 有积压」
        // 时跑，这些条件在应用启动时检查一次就够——不需要常驻定时器。
        // 用户下次打开应用时如果条件满足，就会触发。
        //
        // 默认关闭（OxMode.isDreamingEnabled 返回 false），所以这段
        // 对现有用户零影响。开了之后才会读设备状态、写 checkpoint。
        try {
            org.telegram.ox.memory.dreaming.OxDreamingRunner.maybeRun(this, 0);
        } catch (Throwable t) {
            OxRuntime.e("OxApp dreaming check failed", t);
        }

        // 6) P7 接线：自动降档检查。
        //
        // 为什么放在 onCreate：读内存 / 电量 / 温度是轻量操作，
        // 启动时检查一次就够。30 秒防抖保证不会频繁改档。
        //
        // 默认档位 balanced，只有「内存紧张 / 高温 / 低电量」才降。
        // 用户锁定了档位（perfTierLocked 非空）就不覆盖。
        try {
            org.telegram.ox.perf.OxPerfRunner.maybeDowngrade(this);
        } catch (Throwable t) {
            OxRuntime.e("OxApp perf check failed", t);
        }

        // 7) P2 接线：后台下载 embedding 模型。
        //
        // 为什么需要这一步：v4 P2 写了 OxModelDownloader（301 行，含 SHA256
        // 校验 / 断点续传 / 回退链），但一处都没被调用。assets 里只有 JSON
        // 清单没模型文件，OxOnnxEmbeddingEngine.available() 恒 false，
        // 记忆检索一直用 LSA 回退（48 维，效果差）。
        //
        // 放后台线程：模型 164 KB，但要走网络，不能阻塞启动。
        // 下载失败或校验不过 → OxModelBootstrap 自动回退 LSA，不影响功能。
        //
        // 只在 WiFi 下下载？这里不判断——164 KB 很小，移动网也不心疼。
        try {
            new Thread(() -> {
                try {
                    org.telegram.ox.memory.OxModelBootstrap.Outcome o =
                            org.telegram.ox.memory.OxModelBootstrap.prepare(
                                    this, "bootstrap", true);
                    OxRuntime.d("OxApp model bootstrap: " + o);
                } catch (Throwable t) {
                    OxRuntime.e("OxApp model bootstrap failed", t);
                }
            }, "ox-model-bootstrap").start();
        } catch (Throwable t) {
            OxRuntime.e("OxApp model bootstrap thread failed", t);
        }
    }

    /**
     * P7 接线：系统内存紧张时释放缓存。
     *
     * <p><b>为什么需要这一步</b>：v4 P7 写了 {@code OxResourceGovernor}
     * （按档位下发上限 + onTrimMemory 分级释放 + 终端环形缓冲），
     * 但一处都没被调用。系统内存紧张时应用什么都不放，被系统直接杀掉。
     *
     * <p>分级释放（{@link OxResourceGovernor#targetsFor}）：
     * <ul>
     *   <li>{@code UI_HIDDEN}(20) → 只放图片</li>
     *   <li>{@code RUNNING_LOW}(10) → 图片 + 向量</li>
     *   <li>{@code COMPLETE}(80) / {@code RUNNING_CRITICAL}(15) → 全放</li>
     * </ul>
     *
     * <p>失败不影响应用运行——释放缓存本来就是尽力而为。
     */
    @Override
    public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        try {
            org.telegram.ox.perf.OxResourceGovernor.TrimResult result =
                    org.telegram.ox.perf.OxResourceGovernor.onTrimMemory(
                            level, this::releaseCache);
            if (result.freedMb > 0) {
                OxRuntime.d("OxApp onTrimMemory: " + result.toLogLine());
            }
        } catch (Throwable t) {
            OxRuntime.e("OxApp onTrimMemory failed", t);
        }
    }

    /**
     * 释放一类缓存，返回释放的 MB（估算）。
     *
     * <p>P7：{@link org.telegram.ox.perf.OxResourceGovernor.CacheStore} 的实现。
     *
     * @param cacheType {@code images} / {@code vectors} / {@code idle_sessions}
     * @return 释放的 MB；不认识或没东西可放返回 0
     */
    private int releaseCache(@androidx.annotation.NonNull String cacheType) {
        switch (cacheType) {
            case org.telegram.ox.perf.OxResourceGovernor.CACHE_IMAGES:
                // 壁纸渲染缓存：16 * 1024 KB 上限，全清
                try {
                    org.telegram.ox.ui.shell.OxWallpaper.invalidate();
                    return 16;
                } catch (Throwable ignored) {
                    return 0;
                }
            case org.telegram.ox.perf.OxResourceGovernor.CACHE_VECTORS:
                // 向量缓存：OxEmbeddingProvider 的 LSA 空间按 agent 缓存，
                // 清掉后下次召回会重算（慢一点但不丢数据）
                // LSA 空间按 agent 缓存，没有全局 clearAll；
                // 这里只清当前活跃 agent 的（拿不到 agent 列表，跳过）
                return 0;
            case org.telegram.ox.perf.OxResourceGovernor.CACHE_IDLE_SESSIONS:
                // 非活跃会话：OxChatSession 的 SESSIONS 表，清掉不活跃的
                try {
                    return org.telegram.ox.OxChatSession.evictIdle();
                } catch (Throwable ignored) {
                    return 0;
                }
            default:
                return 0;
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
