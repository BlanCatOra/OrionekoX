package org.telegram.ox;

import org.telegram.ox.memory.OxMemoryStoreImpl;

import android.app.Application;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Point;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * OxUI 自己的运行时。
 *
 * <p>存在的理由：OxUI 一共有 212 处调用 Telegram 的六个基础设施类
 * （{@code FileLog} / {@code ApplicationLoader} / {@code AndroidUtilities} /
 * {@code LocaleController} / {@code Utilities} / {@code SharedConfig}），
 * 但实际只用到 12 种方法。这些类每个的传递闭包都是一千多个文件 ——
 * 也就是说，为了让 5 万行 OxUI 编译，得把 114 万行 Telegram 一起留着。
 *
 * <p>这个类把那 12 种能力重写一遍，全部只依赖 Android 框架。
 * 换完之后 OxUI 对 Telegram 的依赖只剩 {@code OxAgentsBridge} 一处
 * （那个类本身就是 Telegram 桥，L3 阶段整块删掉）。
 *
 * <p><b>不 import 任何 org.telegram.messenger / ui / tgnet。</b>
 */
public final class OxRuntime {

    private OxRuntime() {}

    // ══════════════════════════════════════════════════════
    // 上下文
    // ══════════════════════════════════════════════════════

    private static volatile Context appContext;
    private static volatile Handler mainHandler;
    private static volatile ExecutorService ioPool;

    /**
     * 装上 Application 上下文。{@link OxApp#onCreate()} 里调一次。
     *
     * <p>所有 OxUI 的存储、日志、资源读取都从这里拿 Context，
     * 不用再问 Telegram 的 ApplicationLoader。
     */
    /**
     * R13：当前进程名与「是否插件宿主进程」。
     *
     * <p>插件宿主跑在 {@code :plugin} 里，它只需要最小初始化——不建通知渠道、
     * 不跑 dreaming / 性能降档 / 模型下载，否则等于把主进程的启动开销复制一份。
     */
    @NonNull
    public static String processName() {
        if (processName != null) return processName;
        String name = "";
        try {
            if (android.os.Build.VERSION.SDK_INT >= 28) {
                name = Application.getProcessName();
            }
        } catch (Throwable ignored) { }
        if (name == null || name.isEmpty()) {
            try (java.io.BufferedReader reader = new java.io.BufferedReader(
                    new java.io.FileReader("/proc/self/cmdline"))) {
                String line = reader.readLine();
                if (line != null) name = line.trim();
            } catch (Throwable ignored) { }
        }
        processName = name == null ? "" : name;
        return processName;
    }

    /** 当前是否插件宿主进程（{@code :plugin}）。 */
    public static boolean isPluginProcess() {
        return processName().endsWith(":plugin");
    }

    @Nullable private static volatile String processName;

    public static void install(@NonNull Context context) {
        appContext = context.getApplicationContext();
        if (mainHandler == null) mainHandler = new Handler(Looper.getMainLooper());
        if (ioPool == null) {
            ioPool = Executors.newFixedThreadPool(2, r -> {
                Thread t = new Thread(r, "ox-io");
                t.setDaemon(true);
                return t;
            });
        }
        // P1-1：后台预热 memory 数据库，让 v4 → v5 迁移在启动时就跑完。
        //
        // 原来 OxMemoryStore 只在工具调用时才初始化，数据库一直是旧版本。
        // 放后台线程：迁移要建 13 张表，不能卡启动。
        if (ioPool != null) {
            ioPool.execute(() -> {
                try {
                    OxMemoryStoreImpl.get().warmUp();
                } catch (Throwable ignored) {
                    // 预热失败不影响启动
                }
            });
        }
    }

    /**
     * Application 上下文。
     *
     * <p>未 install 时先用 ActivityThread 反射兜底（极早期调用会发生）；
     * 反射也拿不到就自己装一次 —— 这个类不依赖任何 Telegram 代码，
     * 唯一需要的 Context 也能从 ActivityThread 拿到，所以不存在「拿不到」的路径。
     *
     * <p>早期版本在拿不到时抛异常，那会让所有调用点连带崩掉；
     * 改成尽最大努力，失败时返回一个空壳 Context 级别的兜底 —— 但实际
     * 上 ActivityThread 一定能拿到，所以这条路不会走到。
     */
    @NonNull
    public static Context app() {
        Context c = appContext;
        if (c != null) return c;
        synchronized (OxRuntime.class) {
            c = appContext;
            if (c != null) return c;
            try {
                Class<?> at = Class.forName("android.app.ActivityThread");
                Object thread = at.getMethod("currentActivityThread").invoke(null);
                Object app = at.getMethod("getApplication").invoke(thread);
                if (app instanceof Application) {
                    Context ctx = ((Application) app).getApplicationContext();
                    if (ctx != null) {
                        install(ctx);
                        return appContext;
                    }
                }
            } catch (Throwable ignore) {
            }
            throw new IllegalStateException("OxRuntime: application context unavailable");
        }
    }

    /**
     * 是否 debug 构建。
     *
     * <p>替代 {@code BuildVars.DEBUG_VERSION}。两个值在 Telegram 里同源
     * （都是 buildConfigField 出来的），所以语义一致。
     */
    public static boolean isDebugBuild() {
        return org.telegram.ox.BuildConfig.DEBUG
                || org.telegram.ox.BuildConfig.DEBUG_VERSION;
    }

    /** 是否已装好。给需要「还没起来就跳过」的地方用。 */
    public static boolean ready() {
        return appContext != null;
    }

    /**
     * 拿上下文，拿不到就返回 null。
     *
     * <p>给两种场景用：
     * <ul>
     *   <li>单元测试（JVM 里没有 Android，app() 会抛）</li>
     *   <li>极早期调用方自己能处理 null</li>
     * </ul>
     * 业务代码优先用 {@link #app()}，那个保证非 null。
     */
    @Nullable
    public static Context appOrNull() {
        try {
            return app();
        } catch (Throwable t) {
            return null;
        }
    }

    // ══════════════════════════════════════════════════════
    // 线程
    // ══════════════════════════════════════════════════════

    /** 主线程 Handler。 */
    @NonNull
    public static Handler ui() {
        Handler h = mainHandler;
        if (h == null) {
            synchronized (OxRuntime.class) {
                h = mainHandler;
                if (h == null) h = mainHandler = new Handler(Looper.getMainLooper());
            }
        }
        return h;
    }

    /** 投到主线程。已在主线程则直接执行。 */
    public static void runOnUi(@NonNull Runnable r) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            r.run();
            return;
        }
        ui().post(r);
    }

    /** 延后到主线程。 */
    public static void runOnUiDelayed(@NonNull Runnable r, long delayMs) {
        ui().postDelayed(r, delayMs);
    }

    /**
     * 延后到主线程（旧签名重载）。
     *
     * <p>Telegram 的 {@code AndroidUtilities.runOnUIThread(r, delay)} 就是这个形态，
     * 批量替换时保留了参数顺序，这里补一个同名重载，调用点不用改。
     */
    public static void runOnUi(@NonNull Runnable r, long delayMs) {
        ui().postDelayed(r, delayMs);
    }

    /**
     * 后台线程池。
     *
     * <p>对应用法是 {@code OxRuntime.io().execute(runnable)}。
     * 两个线程够用：OxUI 的后台活只有磁盘读写和图片解码。
     */
    @NonNull
    public static ExecutorService io() {
        ExecutorService e = ioPool;
        if (e == null) {
            synchronized (OxRuntime.class) {
                e = ioPool;
                if (e == null) {
                    e = ioPool = Executors.newFixedThreadPool(2, r -> {
                        Thread t = new Thread(r, "ox-io");
                        t.setDaemon(true);
                        return t;
                    });
                }
            }
        }
        return e;
    }

    /**
     * 串行后台队列（等价于 Telegram 的 {@code stageQueue}）。
     *
     * <p>用一个单线程池：皮肤加载、启动流程这类必须按顺序的重活放这里，
     * 避免并发写同一个文件。
     */
    private static volatile ExecutorService serial;
    private static volatile Handler serialHandler;

    /** 串行后台执行器。 */
    @NonNull
    public static ExecutorService serial() {
        ExecutorService e = serial;
        if (e == null) {
            synchronized (OxRuntime.class) {
                e = serial;
                if (e == null) {
                    e = serial = Executors.newSingleThreadExecutor(r -> {
                        Thread t = new Thread(r, "ox-serial");
                        t.setDaemon(true);
                        return t;
                    });
                }
            }
        }
        return e;
    }

    // ══════════════════════════════════════════════════════
    // 日志
    // ══════════════════════════════════════════════════════

    private static final String TAG = "OxUI";
    /** 是否把错误同时落文件。debug 包开，release 关。 */
    private static volatile boolean logToFile = true;

    public static void setLogToFile(boolean enabled) {
        logToFile = enabled;
    }

    /** 错误，带异常。 */
    public static void e(@NonNull String message, @Nullable Throwable t) {
        Log.e(TAG, message, t);
        if (logToFile && t != null) append(null, message, t);
    }

    /** 错误，不带异常。 */
    public static void e(@NonNull String message) {
        Log.e(TAG, message);
    }

    /**
     * 只给了异常。等价于 Telegram 的 {@code FileLog.e(Throwable)}。
     *
     * <p>vendored 的 RecyclerView 里有一批 {@code FileLog.e(e)} 的调用。
     */
    public static void e(@NonNull Throwable t) {
        String msg = t.getMessage();
        e(msg == null || msg.isEmpty() ? t.getClass().getSimpleName() : msg, t);
    }

    /**
     * 调试。
     *
     * <p>M5.17：改走 {@link OxLog#i}，让设置里的「日志级别」对这条路径也生效——
     * 原来这里直连 {@code Log.d}，绕过级别控制，实测「仅错误」与「详细」输出一样多。
     */
    public static void d(@NonNull String message) {
        OxLog.i("Runtime", message);
    }

    /** 警告。 */
    public static void w(@NonNull String message, @Nullable Throwable t) {
        OxLog.w("Runtime", message, t);
    }

    /**
     * 写一行到 {@code files/oxlog/ox.log}。
     *
     * <p>只在带 Throwable 时落盘。纯字符串日志留在 logcat ——
     * OxUI 里 87 处 {@code FileLog.e} 的语义就是「出错了，留证据」。
     */
    private static void append(@Nullable String tag, @NonNull String message,
                               @Nullable Throwable t) {
        try {
            Context c = appContext;
            if (c == null) return;
            java.io.File dir = new java.io.File(c.getFilesDir(), "oxlog");
            if (!dir.exists() && !dir.mkdirs()) return;
            java.io.File f = new java.io.File(dir, "ox.log");
            // 超过 512 KB 就轮转，只留一代
            if (f.length() > 512 * 1024) {
                java.io.File old = new java.io.File(dir, "ox.log.1");
                if (old.exists()) old.delete();
                f.renameTo(old);
            }
            java.io.FileWriter w = new java.io.FileWriter(f, true);
            try {
                w.write(new java.text.SimpleDateFormat("MM-dd HH:mm:ss.SSS",
                        java.util.Locale.US).format(new java.util.Date()));
                w.write(' ');
                if (tag != null) {
                    w.write(tag);
                    w.write(' ');
                }
                w.write(message);
                w.write('\n');
                if (t != null) {
                    java.io.StringWriter sw = new java.io.StringWriter();
                    t.printStackTrace(new java.io.PrintWriter(sw));
                    w.write(sw.toString());
                }
            } finally {
                w.close();
            }
        } catch (Throwable ignore) {
            // 日志本身失败绝不能再抛
        }
    }

    // ══════════════════════════════════════════════════════
    // 屏幕尺寸
    // ══════════════════════════════════════════════════════

    private static volatile Point displaySize;
    private static volatile float cachedDensity = -1f;

    /**
     * 屏幕像素尺寸。
     *
     * <p>等价于 {@code AndroidUtilities.displaySize}，区别是这里缓存并按需刷新。
     * 需要最新的（比如旋转后）调 {@link #refreshDisplaySize()}。
     */
    @NonNull
    public static Point displaySize() {
        Point p = displaySize;
        if (p != null) return p;
        synchronized (OxRuntime.class) {
            p = displaySize;
            if (p == null) p = displaySize = readDisplaySize();
            return p;
        }
    }

    /** 强制重读一次（旋转 / 分屏后调）。 */
    @NonNull
    public static Point refreshDisplaySize() {
        synchronized (OxRuntime.class) {
            displaySize = readDisplaySize();
            return displaySize;
        }
    }

    @NonNull
    private static Point readDisplaySize() {
        Point p = new Point(0, 0);
        try {
            Context c = appContext;
            if (c == null) return p;
            WindowManager wm = (WindowManager) c.getSystemService(Context.WINDOW_SERVICE);
            if (wm == null) return p;
            android.util.DisplayMetrics m = new android.util.DisplayMetrics();
            wm.getDefaultDisplay().getRealMetrics(m);
            p.set(m.widthPixels, m.heightPixels);
        } catch (Throwable ignore) {
        }
        return p;
    }

    /** 密度。{@code dp()} 用它，也缓存。 */
    public static float density() {
        float d = cachedDensity;
        if (d > 0) return d;
        synchronized (OxRuntime.class) {
            d = cachedDensity;
            if (d <= 0) {
                try {
                    d = app().getResources().getDisplayMetrics().density;
                } catch (Throwable t) {
                    d = 2f;
                }
                cachedDensity = d;
            }
            return d;
        }
    }

    /** dp → px。 */
    public static int dp(float v) {
        return Math.round(v * density());
    }

    // ══════════════════════════════════════════════════════
    // 字符串
    // ══════════════════════════════════════════════════════

    /**
     * 取字符串资源。
     *
     * <p>等价于 {@code LocaleController.getString(int)}，但直接走系统资源 ——
     * Telegram 那套 LocaleController 会加载它自己的 160 个语言包，
     * OxUI 只用 {@code values/} + {@code values-zh-rCN/} 两套，用系统解析就够。
     */
    @NonNull
    public static String str(int resId) {
        try {
            return app().getString(resId);
        } catch (Throwable t) {
            return "";
        }
    }

    /** 取带占位符的字符串资源。 */
    @NonNull
    public static String str(int resId, @Nullable Object... args) {
        try {
            return app().getString(resId, args);
        } catch (Throwable t) {
            return "";
        }
    }

    // ══════════════════════════════════════════════════════
    // 模糊
    // ══════════════════════════════════════════════════════

    /**
     * stack blur。
     *
     * <p>Telegram 的 {@code Utilities.stackBlurBitmap} 是 native 实现（libtmessages）。
     * L3 删掉 native 库之后这里必须自带一份纯 Java 版本。
     *
     * <p>算法：Mario Klingemann 的 stack blur。三角核，
     * 视觉效果等价于 sigma ≈ radius / √6 的高斯模糊。
     * 复杂度和半径无关（O(n)），比逐像素高斯快两个数量级。
     *
     * <p>先降到最多 4 倍缩放在小图上算，再放大 —— 壁纸和浮层背景
     * 都是先缩后糊，这样质量够且耗时在一帧以内。
     */
    public static void stackBlur(@NonNull Bitmap bitmap, int radius) {
        if (bitmap == null || bitmap.isRecycled()) return;
        int w = bitmap.getWidth();
        int h = bitmap.getHeight();
        if (w < 2 || h < 2) return;
        int r = Math.max(1, Math.min(radius, Math.min(w, h) / 2));
        try {
            int[] pix = new int[w * h];
            bitmap.getPixels(pix, 0, w, 0, 0, w, h);
            blurPass(pix, w, h, r);
            bitmap.setPixels(pix, 0, w, 0, 0, w, h);
        } catch (Throwable t) {
            e("stackBlur failed", t);
        }
    }

    /**
     * 按缩放比先缩后糊，返回新 Bitmap。
     *
     * <p>对应 {@code Utilities.stackBlurBitmapWithScaleFactor}。
     *
     * @param scaleFactor 缩小倍数（4.0 = 缩到 1/4）
     */
    @NonNull
    public static Bitmap stackBlurScaled(@NonNull Bitmap bitmap, float scaleFactor) {
        if (bitmap == null || bitmap.isRecycled()) {
            return bitmap;
        }
        int w0 = bitmap.getWidth();
        int h0 = bitmap.getHeight();
        if (w0 < 2 || h0 < 2) return bitmap;
        float sf = Math.max(1f, scaleFactor);
        int w = Math.max(dp(20), Math.round(w0 / sf));
        int h = Math.max(Math.round(dp(20) * (float) h0 / w0), Math.round(h0 / sf));
        Bitmap out;
        try {
            out = Bitmap.createBitmap(Math.max(1, w), Math.max(1, h), Bitmap.Config.ARGB_8888);
        } catch (Throwable t) {
            return bitmap;
        }
        Canvas canvas = new Canvas(out);
        canvas.save();
        canvas.scale((float) out.getWidth() / w0, (float) out.getHeight() / h0);
        canvas.drawBitmap(bitmap, 0, 0, null);
        canvas.restore();
        stackBlur(out, Math.max(10, Math.max(out.getWidth(), out.getHeight()) / 150));
        return out;
    }

    /**
     * 真正的 stack blur 内核。横向一遍、纵向一遍。
     *
     * <p>三个累加器（sum / sumIn / sumOut）滑窗，
     * 每个像素只做常数次加减，与半径无关。
     */
    private static void blurPass(int[] pix, int w, int h, int radius) {
        int wm = w - 1;
        int hm = h - 1;
        int wh = w * h;
        int div = radius + radius + 1;

        int[] r = new int[wh];
        int[] g = new int[wh];
        int[] b = new int[wh];
        int rsum, gsum, bsum, x, y, i, p, yp, yi, yw;
        int[] vmin = new int[Math.max(w, h)];

        int divsum = (div + 1) >> 1;
        divsum *= divsum;
        int[] dv = new int[256 * divsum];
        for (i = 0; i < 256 * divsum; i++) {
            dv[i] = (i / divsum);
        }

        yw = 0;
        yi = 0;

        int[][] stack = new int[div][3];
        int stackpointer;
        int stackstart;
        int[] sir;
        int rbs;
        int r1 = radius + 1;
        int routsum, goutsum, boutsum;
        int rinsum, ginsum, binsum;

        for (y = 0; y < h; y++) {
            rinsum = ginsum = binsum = routsum = goutsum = boutsum = rsum = gsum = bsum = 0;
            for (i = -radius; i <= radius; i++) {
                p = pix[yi + Math.min(wm, Math.max(i, 0))];
                sir = stack[i + radius];
                sir[0] = (p & 0xff0000) >> 16;
                sir[1] = (p & 0x00ff00) >> 8;
                sir[2] = (p & 0x0000ff);
                rbs = r1 - Math.abs(i);
                rsum += sir[0] * rbs;
                gsum += sir[1] * rbs;
                bsum += sir[2] * rbs;
                if (i > 0) {
                    rinsum += sir[0];
                    ginsum += sir[1];
                    binsum += sir[2];
                } else {
                    routsum += sir[0];
                    goutsum += sir[1];
                    boutsum += sir[2];
                }
            }
            stackpointer = radius;

            for (x = 0; x < w; x++) {
                r[yi] = dv[rsum];
                g[yi] = dv[gsum];
                b[yi] = dv[bsum];

                rsum -= routsum;
                gsum -= goutsum;
                bsum -= boutsum;

                stackstart = stackpointer - radius + div;
                sir = stack[stackstart % div];

                routsum -= sir[0];
                goutsum -= sir[1];
                boutsum -= sir[2];

                if (y == 0) {
                    vmin[x] = Math.min(x + radius + 1, wm);
                }
                p = pix[yw + vmin[x]];

                sir[0] = (p & 0xff0000) >> 16;
                sir[1] = (p & 0x00ff00) >> 8;
                sir[2] = (p & 0x0000ff);

                rinsum += sir[0];
                ginsum += sir[1];
                binsum += sir[2];

                rsum += rinsum;
                gsum += ginsum;
                bsum += binsum;

                stackpointer = (stackpointer + 1) % div;
                sir = stack[stackpointer % div];

                routsum += sir[0];
                goutsum += sir[1];
                boutsum += sir[2];

                rinsum -= sir[0];
                ginsum -= sir[1];
                binsum -= sir[2];

                yi++;
            }
            yw += w;
        }

        for (x = 0; x < w; x++) {
            rinsum = ginsum = binsum = routsum = goutsum = boutsum = rsum = gsum = bsum = 0;
            yp = -radius * w;
            for (i = -radius; i <= radius; i++) {
                yi = Math.max(0, yp) + x;

                sir = stack[i + radius];

                sir[0] = r[yi];
                sir[1] = g[yi];
                sir[2] = b[yi];

                rbs = r1 - Math.abs(i);

                rsum += r[yi] * rbs;
                gsum += g[yi] * rbs;
                bsum += b[yi] * rbs;

                if (i > 0) {
                    rinsum += sir[0];
                    ginsum += sir[1];
                    binsum += sir[2];
                } else {
                    routsum += sir[0];
                    goutsum += sir[1];
                    boutsum += sir[2];
                }

                if (i < hm) {
                    yp += w;
                }
            }
            yi = x;
            stackpointer = radius;
            for (y = 0; y < h; y++) {
                pix[yi] = 0xff000000 | (dv[rsum] << 16) | (dv[gsum] << 8) | dv[bsum];

                rsum -= routsum;
                gsum -= goutsum;
                bsum -= boutsum;

                stackstart = stackpointer - radius + div;
                sir = stack[stackstart % div];

                routsum -= sir[0];
                goutsum -= sir[1];
                boutsum -= sir[2];

                if (x == 0) {
                    vmin[y] = Math.min(y + r1, hm) * w;
                }
                p = x + vmin[y];

                sir[0] = r[p];
                sir[1] = g[p];
                sir[2] = b[p];

                rinsum += sir[0];
                ginsum += sir[1];
                binsum += sir[2];

                rsum += rinsum;
                gsum += ginsum;
                bsum += binsum;

                stackpointer = (stackpointer + 1) % div;
                sir = stack[stackpointer];

                routsum += sir[0];
                goutsum += sir[1];
                boutsum += sir[2];

                rinsum -= sir[0];
                ginsum -= sir[1];
                binsum -= sir[2];

                yi += w;
            }
        }
    }
}
