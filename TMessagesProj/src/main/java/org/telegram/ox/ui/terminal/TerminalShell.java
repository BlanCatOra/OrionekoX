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

    /**
     * 默认 LS_COLORS。
     *
     * <p>Android toybox 的 {@code ls --color} 需要这个才知道用什么颜色，
     * 不设就全白。这套是 GNU coreutils 的常用子集，深色底可读。
     *
     * <p>配色依据（对 #0D100E 背景的对比度）：
     * <ul>
     *   <li>{@code di=01;34} 目录——蓝 + 粗体</li>
     *   <li>{@code ln=01;36} 符号链接——青 + 粗体</li>
     *   <li>{@code ex=01;32} 可执行——绿 + 粗体</li>
     *   <li>{@code so=01;35} socket——品红</li>
     *   <li>{@code pi=40;33} 管道——黄底黑字</li>
     *   <li>{@code bd=40;33;01} 块设备 / {@code cd=40;33;01} 字符设备</li>
     * </ul>
     */
    public static final String DEFAULT_LS_COLORS =
            "rs=0:di=01;34:ln=01;36:mh=00:pi=40;33:so=01;35:do=01;35:"
                    + "bd=40;33;01:cd=40;33;01:or=40;31;01:mi=00:"
                    + "su=37;41:sg=30;43:ca=00:tw=30;42:ow=34;42:st=37;44:"
                    + "ex=01;32:*.tar=01;31:*.tgz=01;31:*.gz=01;31:*.zip=01;31:"
                    + "*.jpg=01;35:*.png=01;35:*.gif=01;35:*.mp4=01;35:"
                    + "*.java=00;33:*.kt=00;33:*.py=00;33:*.sh=01;32:*.json=00;36:*.xml=00;36";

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
                // 注入终端环境变量——否则 ls --color 不上色。
                //
                // 为什么需要这一步：2026-11-11 真机跑 `ls /etc` 发现输出全白。
                // 根因：Android toybox 的 `ls --color` 默认 =always，但需要
                // LS_COLORS 环境变量才知道用什么颜色。没设就全白。
                // 实测 `echo "[$LS_COLORS]"` → `[]`（空）。
                //
                // 同时设 TERM / CLICOLOR，让其他工具（grep / git / diff）
                // 也知道「这是彩色终端」。
                java.util.Map<String, String> env = builder.environment();
                env.put("LS_COLORS", DEFAULT_LS_COLORS);
                env.put("TERM", "xterm-256color");
                env.put("CLICOLOR", "1");
                env.put("CLICOLOR_FORCE", "1");
                env.put("COLORTERM", "truecolor");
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
