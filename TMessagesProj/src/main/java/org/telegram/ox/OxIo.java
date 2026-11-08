package org.telegram.ox;

import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 后台 IO 工具。
 *
 * <p>为什么要有这个类：UI 层有 4 处主线程文件读写
 * （{@code OxListCardActivity} 的 load/save、{@code OxPhotoActivity} 的存图、
 * {@code SkinStore} 的 save）。文件小的时候看不出，文件大了就掉帧。
 *
 * <p>用法：
 * <pre>
 * OxIo.runAsync(() -> {
 *     // 后台线程，可以读写文件
 *     return result;
 * }, result -> {
 *     // 主线程，更新 UI
 * });
 * </pre>
 */
public final class OxIo {

    /** 线程编号。必须在 POOL 之前声明，否则 lambda 里前向引用。 */
    private static final AtomicInteger THREAD_ID = new AtomicInteger(1);

    /** 后台线程池。2 个线程够用，IO 密集不需要更多。 */
    private static final ExecutorService POOL =
            Executors.newFixedThreadPool(2, r -> {
                Thread t = new Thread(r, "OxIo-" + THREAD_ID.getAndIncrement());
                t.setDaemon(true);
                return t;
            });

    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private OxIo() {
    }

    /** 后台任务。 */
    public interface Work<T> {
        @Nullable
        T run() throws Exception;
    }

    /** 主线程回调。 */
    public interface Done<T> {
        void onDone(@Nullable T result);
    }

    /**
     * 后台跑，完成后回主线程。
     *
     * @param work 后台任务
     * @param done 主线程回调，可空
     */
    public static <T> void runAsync(@NonNull Work<T> work, @Nullable Done<T> done) {
        POOL.execute(() -> {
            T result = null;
            try {
                result = work.run();
            } catch (Throwable t) {
                OxLog.w("OxIo", "后台任务失败", t);
            }
            if (done != null) {
                final T r = result;
                MAIN.post(() -> done.onDone(r));
            }
        });
    }

    /** 后台跑，不关心结果。 */
    public static void runAsync(@NonNull Runnable work) {
        runAsync(() -> {
            work.run();
            return null;
        }, null);
    }

    /** 回主线程。 */
    public static void postToMain(@NonNull Runnable r) {
        MAIN.post(r);
    }
}
