package org.telegram.ox.perf;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * R13：进程表的持久化入口。
 *
 * <p>{@link OxProcessManager.Registry} 本身是纯逻辑；没有持久化时，应用一被杀掉，
 * 「连续崩溃 3 次已放弃自动重起」的状态就跟着没了，下次启动又会重试——用户会反复遇到同一个坑。
 * 这里把进程表落到 {@code files/oxperf/processes.json}：
 * <ul>
 *   <li>插件崩溃计数与 given_up 跨进程存活，下一轮可以直接跳过；</li>
 *   <li>终端重起次数跨进程存活，避免「每次重开 App 就重新猛试」；</li>
 *   <li>纯 JVM 单测没有 Context 时退化为内存表，不报错。</li>
 * </ul>
 *
 * <p>写盘使用临时文件 + 原子重命名；失败只记日志，不影响正在进行的会话。
 */
public final class OxProcessStore {

    private OxProcessStore() {}

    private static final String DIR = "oxperf";
    private static final String FILE = "processes.json";

    @Nullable private static OxProcessManager.Registry instance;

    /** 取共享进程表（首次调用时从磁盘恢复）。 */
    @NonNull
    public static synchronized OxProcessManager.Registry shared() {
        if (instance == null) {
            instance = load();
        }
        return instance;
    }

    /** 把当前进程表写回磁盘；失败静默（诊断用日志）。 */
    public static synchronized void save() {
        if (instance == null) return;
        Context ctx = org.telegram.ox.OxRuntime.appOrNull();
        if (ctx == null) return;
        File dir = new File(ctx.getFilesDir(), DIR);
        if (!dir.isDirectory() && !dir.mkdirs()) return;
        File target = new File(dir, FILE);
        File temp = new File(dir, FILE + ".tmp");
        try (FileOutputStream out = new FileOutputStream(temp)) {
            out.write(instance.toJson().toString().getBytes(StandardCharsets.UTF_8));
            out.getFD().sync();
        } catch (Throwable failure) {
            org.telegram.ox.OxLog.w("OxProcessStore", "进程表保存失败", failure);
            return;
        }
        if (!temp.renameTo(target)) {
            org.telegram.ox.OxLog.w("OxProcessStore", "进程表重命名失败", null);
        }
    }

    /** 用户手动恢复某个进程：清空重起计数并落盘。 */
    public static synchronized void reset(@NonNull String processId) {
        shared().resetRestartCount(processId);
        save();
    }

    /** 记录一次崩溃并立即落盘。 */
    @NonNull
    public static synchronized OxProcessManager.CrashEvent crash(@NonNull String processId,
                                                                @NonNull String type,
                                                                @NonNull String error) {
        OxProcessManager.Registry reg = shared();
        if (reg.get(processId) == null) reg.register(processId, type);
        OxProcessManager.CrashEvent event = reg.onCrash(processId, error, System.currentTimeMillis());
        save();
        return event;
    }

    /**
     * 保存一次调用的输入快照（例如插件请求配置），崩溃后仍可复现/恢复。
     *
     * <p>条目不存在时按给定类型登记——第一次调用就留下快照，而不是等崩了才有记录。
     */
    public static synchronized void snapshot(@NonNull String processId,
                                             @NonNull String type,
                                             @NonNull String snapshot) {
        OxProcessManager.Registry reg = shared();
        if (reg.get(processId) == null) reg.register(processId, type);
        reg.saveSnapshot(processId, snapshot);
        save();
    }

    /** 一次成功运行后恢复健康并落盘（已经是健康态时不重复写盘）。 */
    public static synchronized void healthy(@NonNull String processId) {
        OxProcessManager.Registry reg = shared();
        OxProcessManager.Entry e = reg.get(processId);
        if (e == null) return;
        boolean dirty = e.restartCount != 0
                || !OxProcessManager.STATE_RUNNING.equals(e.state);
        if (!dirty) return;
        reg.markHealthy(processId);
        save();
    }

    /** 只给测试用：清空内存实例，下次从磁盘重新读。 */
    public static synchronized void resetForTest() {
        instance = null;
    }

    @NonNull
    private static OxProcessManager.Registry load() {
        Context ctx = org.telegram.ox.OxRuntime.appOrNull();
        if (ctx == null) return OxProcessManager.newRegistry();
        File file = new File(new File(ctx.getFilesDir(), DIR), FILE);
        if (!file.isFile() || file.length() == 0) return OxProcessManager.newRegistry();
        try (InputStream in = new FileInputStream(file)) {
            byte[] buf = new byte[(int) Math.min(file.length(), 256 * 1024)];
            int read = in.read(buf);
            if (read <= 0) return OxProcessManager.newRegistry();
            return OxProcessManager.fromJson(new JSONObject(new String(buf, 0, read, StandardCharsets.UTF_8)));
        } catch (Throwable failure) {
            // 文件坏了不阻塞：退回空表，下一次写入会覆盖
            org.telegram.ox.OxLog.w("OxProcessStore", "进程表读取失败，已重置", failure);
            return OxProcessManager.newRegistry();
        }
    }
}
