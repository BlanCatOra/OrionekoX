package org.telegram.ox.ui.terminal;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One-shot command runner. Interactive PTY support is tracked separately. */
public final class TerminalShell {
    public interface Callback {
        void onLine(@NonNull String line);
        void onExit(int code);
    }
    public static final int UNKNOWN_EXIT = Integer.MIN_VALUE;
    private final ExecutorService executor = Executors.newFixedThreadPool(4);
    // The legacy container runner shares one script file; serialize its calls until replaced.
    private final ExecutorService containerExecutor = Executors.newSingleThreadExecutor();

    public void run(int index, @NonNull String command, @NonNull TerminalEngine engine,
                    @Nullable Callback callback) {
        run(index, command, engine, callback, null);
    }

    public void run(int index, @NonNull String command, @NonNull TerminalEngine engine,
                    @Nullable Callback callback, @Nullable File workingDirectory) {
        final TerminalEngine.Session session = engine.get(index);
        final boolean container = org.telegram.ox.OxMode.isContainerEnabled();
        final int generation = engine.beginCommand(session, container ? TerminalEngine.Environment.CONTAINER
                : TerminalEngine.Environment.HOST, !container);
        if (generation < 0) {
            engine.append(session, "[当前会话已有命令在执行，请等待或中断]");
            return;
        }
        engine.append(session, "$ " + command);
        (container ? containerExecutor : executor).execute(() -> {
            Process process = null;
            int groupId = 0;
            boolean bound = false;
            int exit = UNKNOWN_EXIT;
            try {
                if (!engine.isGeneration(session, generation)) return;
                if (container) {
                    if (!org.telegram.ox.OxContainerManager.isRootfsReady()) {
                        engine.append(session, generation, "[容器未安装，命令未执行。请先安装或关闭容器模式。]");
                        return;
                    }
                    // The legacy container API has no structured exit result. Never rerun on
                    // the host: a failed command may already have changed container data.
                    String result = org.telegram.ox.OxContainerManager.run(command, 120_000);
                    if (engine.isGeneration(session, generation)) {
                        if (result != null) for (String line : result.split("\n")) {
                            engine.append(session, generation, line);
                            if (callback != null) callback.onLine(line);
                        }
                        engine.append(session, generation, "[容器执行返回；当前接口未提供可核验的退出码]");
                    }
                    return;
                }
                // A separate process group lets Stop terminate the command's children too.
                // The private first line is emitted before user code, with no shell interpolation
                // of the command argument. A true PTY and graceful control sequences are separate.
                String marker = "OX_SESSION_" + java.util.UUID.randomUUID().toString() + ":";
                ProcessBuilder builder = new ProcessBuilder("/system/bin/setsid", "/system/bin/sh",
                        "-c", "echo " + marker + "$$; exec /system/bin/sh -c \"$1\"", "ox-terminal", command);
                builder.redirectErrorStream(true);
                if (workingDirectory != null) builder.directory(workingDirectory);
                process = builder.start();
                try (BufferedReader reader = new BufferedReader(
                        new InputStreamReader(process.getInputStream(), "UTF-8"))) {
                    String handshake = reader.readLine();
                    if (handshake == null || !handshake.startsWith(marker))
                        throw new java.io.IOException("无法启动独立命令进程组");
                    groupId = Integer.parseInt(handshake.substring(marker.length()).trim());
                    if (groupId <= 1) throw new java.io.IOException("命令进程组无效");
                    final int processGroup = groupId;
                    if (!engine.bindProcess(session, generation, process, () -> stopGroup(processGroup))) return;
                    bound = true;
                    String line;
                    while ((line = reader.readLine()) != null) {
                        if (!engine.isGeneration(session, generation)) break;
                        engine.append(session, generation, line);
                        if (callback != null) callback.onLine(line);
                    }
                }
                exit = process.waitFor();
                if (engine.isGeneration(session, generation) && exit != 0)
                    engine.append(session, generation, "[退出码 " + exit + "]");
            } catch (Exception error) {
                if (engine.isGeneration(session, generation)) {
                    exit = -1;
                    engine.append(session, generation, "[执行失败] " + error.getClass().getSimpleName()
                            + ": " + error.getMessage());
                }
            } finally {
                if (!bound && groupId > 1) stopGroup(groupId);
                if (process != null) process.destroy();
                if (engine.isGeneration(session, generation)) {
                    engine.finishProcess(session, generation);
                    if (callback != null) callback.onExit(exit);
                }
            }
        });
    }
    private static boolean stopGroup(int groupId) {
        if (groupId <= 1) return false;
        try {
            // One-shot mode's Stop is a group termination. PTY Ctrl+C will use SIGINT.
            android.system.Os.kill(-groupId, android.system.OsConstants.SIGKILL);
            return true;
        } catch (android.system.ErrnoException error) {
            return error.errno == android.system.OsConstants.ESRCH;
        }
    }
}
