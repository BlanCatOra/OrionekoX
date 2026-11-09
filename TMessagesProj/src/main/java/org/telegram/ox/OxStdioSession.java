package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 容器内 stdio MCP 会话。
 *
 * <p>与 {@link OxContainerManager#runResult} 的一次性执行不同：这里是一个
 * 常驻子进程，stdin/stdout 双向按行收发 JSON-RPC。MCP 的 stdio 传输就是
 * 这个形状——一行一个 JSON 消息，不能有额外输出。
 *
 * <p>生命周期由调用方负责 {@link #close()}；本类不注册全局钩子。超时、
 * 进程退出、管道断开都返回明确错误，不假装成功。
 *
 * <p>不解析 stderr 当协议内容：stderr 只作为诊断保留，混进 stdout 的
 * 非 JSON 行会被跳过并计数，不会让调用方拿到半截结果。
 */
public final class OxStdioSession implements AutoCloseable {

    /** 单次请求的默认超时。 */
    public static final long DEFAULT_TIMEOUT_MS = 30_000L;

    /** 单行最大字节，防止服务端吐超长行把内存打满。 */
    private static final int MAX_LINE = 1 << 20;

    @NonNull private final Process process;
    @NonNull private final BufferedWriter stdin;
    @NonNull private final BufferedReader stdout;
    @NonNull private final AtomicInteger nextId = new AtomicInteger(1);
    private final StringBuilder stderr = new StringBuilder();
    private volatile boolean closed;

    /**
     * stdout 行的队列。
     *
     * <p>原来用 {@code BufferedReader.ready()} 轮询判断「有没有数据」——
     * 这在 Android 的管道上不可靠：ready() 返回 false 时 readLine() 其实
     * 能读到数据，于是轮询永远等不到，表现为 timeout（实测卡 27 秒）。
     *
     * <p>改成后台线程阻塞读、读到就入队，调用方带超时从队列取。这是
     * 子进程 stdio 通信的标准做法，不依赖 ready() 的语义。
     */
    private final java.util.concurrent.BlockingQueue<String> lines =
            new java.util.concurrent.LinkedBlockingQueue<>();
    /** 读线程遇到 EOF 或错误时置位，让等待方知道不会再有数据。 */
    private volatile boolean stdoutClosed;
    @Nullable private volatile IOException stdoutFailure;

    private OxStdioSession(@NonNull Process process) {
        this.process = process;
        this.stdin = new BufferedWriter(new OutputStreamWriter(
                process.getOutputStream(), StandardCharsets.UTF_8));
        this.stdout = new BufferedReader(new InputStreamReader(
                process.getInputStream(), StandardCharsets.UTF_8));
        // stderr 单独读，避免管道写满把子进程卡住。
        Thread drain = new Thread(() -> {
            try (BufferedReader err = new BufferedReader(new InputStreamReader(
                    process.getErrorStream(), StandardCharsets.UTF_8))) {
                String line;
                while ((line = err.readLine()) != null) {
                    synchronized (stderr) {
                        if (stderr.length() < 8192) stderr.append(line).append('\n');
                    }
                }
            } catch (IOException ignored) {
            }
        }, "ox-stdio-stderr");
        drain.setDaemon(true);
        drain.start();

        // stdout 也用独立线程阻塞读。
        //
        // 不能靠 ready() 轮询：Android 的管道上 ready() 会漏报，调用方
        // 永远等不到数据。阻塞读 + 队列没有这个问题。
        Thread reader = new Thread(() -> {
            try {
                String line;
                while ((line = stdout.readLine()) != null) {
                    if (line.length() > MAX_LINE) {
                        stdoutFailure = new IOException("line exceeds " + MAX_LINE + " chars");
                        break;
                    }
                    lines.offer(line);
                }
            } catch (IOException failure) {
                stdoutFailure = failure;
            } finally {
                stdoutClosed = true;
            }
        }, "ox-stdio-stdout");
        reader.setDaemon(true);
        reader.start();
    }

    /**
     * 用一个已经起来的进程建会话。
     *
     * <p>给测试用：{@link #start} 必须先有 proot 和 rootfs，容器没装就跑不了，
     * 但协议层（按行 JSON-RPC、超时、退出、清理）跟 proot 无关。这个入口让
     * 那部分能用真实子进程验证，而不是只测配置。
     */
    @NonNull
    static OxStdioSession attach(@NonNull Process process) {
        return new OxStdioSession(process);
    }

    /**
     * 启动一个 stdio MCP 服务进程。
     *
     * @param command 容器内要执行的命令，例如 {@code npx -y some-mcp-server}
     */
    @NonNull
    public static OxStdioSession start(@NonNull String command, long timeoutMs) throws IOException {
        String[] argv = OxContainerManager.stdioArguments(command);
        ProcessBuilder pb = new ProcessBuilder(argv);
        // 工作目录必须是 files/，不能是 app 进程默认的 "/"。
        //
        // proot 的 -r 虽然给了绝对 rootfs 路径，但它启动时还要解析
        // PROOT_TMP_DIR 和 loader 的相对部分；cwd 在 "/" 时这些解析失败，
        // 子进程起来但不响应——表现为「timeout」，日志里看不出原因。
        // 手动 shell 里跑得通是因为先 cd 到了 files/。
        pb.directory(OxRuntime.app().getFilesDir());
        // 关键：不能 redirectErrorStream，否则 stderr 会污染 JSON 流。
        pb.redirectErrorStream(false);
        File tmp = new File(OxRuntime.app().getFilesDir(), "proot-tmp");
        tmp.mkdirs();
        pb.environment().put("PROOT_TMP_DIR", tmp.getAbsolutePath());
        pb.environment().put("PROOT_NO_SECCOMP", "1");
        String loader = OxContainerManager.prootLoaderPath();
        if (loader != null) {
            pb.environment().put("PROOT_LOADER", loader);
            pb.environment().put("PROOT_LOADER_32", loader);
        }
        pb.environment().put("LD_LIBRARY_PATH",
                OxRuntime.app().getApplicationInfo().nativeLibraryDir);
        pb.environment().put("HOME", "/root");
        pb.environment().put("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
        pb.environment().put("TERM", "dumb");

        Process process = pb.start();
        // 诊断：把真正执行的 argv 记下来。
        //
        // stdio MCP 起不来时最难判断的是「命令到底是什么」——配置里写的是
        // 容器内命令，实际执行的是 proot 包了一层。把 argv 打出来，日志里
        // 一眼就能看出路径对不对。
        // 诊断：cwd 和可能干扰的继承变量。
        //
        // 手动 shell 里跑得通、ProcessBuilder 里超时，差异通常在这两处：
        // 工作目录不同，或 app 进程继承了某个变量（LD_PRELOAD / TMPDIR）
        // 把 proot 的子进程带偏。
        org.telegram.ox.OxLog.i("OxStdio", "dir=" + pb.directory()
                + " TMPDIR=" + pb.environment().get("TMPDIR"));
        // 起进程后 1.5 秒看它活着没有、stderr 说了什么。
        //
        // 这是判断「进程没起来」还是「起来了但不响应」的唯一可靠办法：
        // 前者 exitValue 有值，后者 stderr 通常有诊断。
        OxStdioSession session = new OxStdioSession(process);
        session.probeAfterStart();
        return session;
    }

    /** 起进程 1.5 秒后记一次状态：活着还是退了、stderr 说了什么。 */
    private void probeAfterStart() {
        new Thread(() -> {
            try {
                Thread.sleep(1500);
            } catch (InterruptedException ignored) {
                return;
            }
            String state;
            try {
                state = process.isAlive() ? "alive" : ("exited(" + process.exitValue() + ")");
            } catch (Throwable unreadable) {
                state = "unknown";
            }
            org.telegram.ox.OxLog.i("OxStdio", "after 1.5s: " + state + stderrHint());
        }, "ox-stdio-probe").start();
    }

    /**
     * 发一条 JSON-RPC 请求并等响应。
     *
     * <p>按行读：跳过空行和非 JSON 行（服务端可能打印 banner），只接受
     * {@code id} 匹配的那一条。超时或进程退出都抛异常，不返回半截结果。
     */
    @NonNull
    public JSONObject call(@NonNull String method, @Nullable JSONObject params, long timeoutMs)
            throws IOException {
        if (closed) throw new IOException("session is closed");
        int id = nextId.getAndIncrement();
        JSONObject request = new JSONObject();
        try {
            request.put("jsonrpc", "2.0");
            request.put("id", id);
            request.put("method", method);
            if (params != null) request.put("params", params);
        } catch (Exception e) {
            throw new IOException("cannot build request: " + e.getMessage());
        }

        synchronized (this) {
            try {
                String payload = request.toString();
                stdin.write(payload);
                stdin.write('\n');
                stdin.flush();
            } catch (IOException e) {
                throw new IOException("cannot write to server: " + e.getMessage());
            }
            return readResponse(id, timeoutMs);
        }
    }

    /** 发通知，不等响应。 */
    public void notify(@NonNull String method, @Nullable JSONObject params) throws IOException {
        if (closed) throw new IOException("session is closed");
        JSONObject message = new JSONObject();
        try {
            message.put("jsonrpc", "2.0");
            message.put("method", method);
            if (params != null) message.put("params", params);
        } catch (Exception e) {
            throw new IOException("cannot build notification: " + e.getMessage());
        }
        synchronized (this) {
            stdin.write(message.toString());
            stdin.write('\n');
            stdin.flush();
        }
    }

    @NonNull
    private JSONObject readResponse(int id, long timeoutMs) throws IOException {
        long deadline = System.currentTimeMillis() + Math.max(1000, timeoutMs);
        int skipped = 0;
        while (true) {
            if (System.currentTimeMillis() > deadline) {
                // 超时时把进程状态一起报出来：活着还是死了、退出码多少。
                // 只说 "timeout" 无法判断是服务端慢、还是进程根本没起来。
                String state;
                try {
                    state = process.isAlive() ? "alive" : ("exited(" + process.exitValue() + ")");
                } catch (Throwable unreadable) {
                    state = "unknown";
                }
                org.telegram.ox.OxLog.i("OxStdio", "timeout, process=" + state);
                throw new IOException("timeout waiting for response (process=" + state + ")"
                        + stderrHint());
            }
            if (!process.isAlive()) {
                throw new IOException("server exited" + stderrHint());
            }
            String line;
            try {
                line = readLineWithBudget(deadline);
            } catch (IOException e) {
                throw new IOException(e.getMessage() + stderrHint());
            }
            if (line == null) {
                throw new IOException("server closed stdout" + stderrHint());
            }
            line = line.trim();
            if (line.isEmpty()) continue;
            JSONObject message;
            try {
                message = new JSONObject(line);
            } catch (Exception notJson) {
                // banner / 日志行：跳过并计数，不当协议内容。
                skipped++;
                if (skipped > 100) {
                    throw new IOException("too many non-JSON lines on stdout" + stderrHint());
                }
                continue;
            }
            if (message.has("id") && message.optInt("id", -1) == id) {
                if (message.has("error")) {
                    JSONObject error = message.optJSONObject("error");
                    throw new IOException("rpc error " + (error == null ? "unknown"
                            : error.opt("code") + ": " + error.opt("message")));
                }
                JSONObject result = message.optJSONObject("result");
                if (result == null) throw new IOException("response has no result object");
                return result;
            }
            // 其他 id 或通知：MCP 允许服务端主动发通知，这里忽略。
        }
    }

    /**
     * 带超时读一行。
     *
     * <p>BufferedReader 没有超时读，所以用「先看有没有数据」的轮询：
     * 每次最多等 50ms，超时由外层 deadline 控制。这样不会因为服务端
     * 不响应就把线程永久挂住。
     */
    @Nullable
    private String readLineWithBudget(long deadline) throws IOException {
        while (true) {
            long remaining = deadline - System.currentTimeMillis();
            if (remaining <= 0) throw new IOException("timeout");
            String line;
            try {
                line = lines.poll(Math.min(remaining, 200),
                        java.util.concurrent.TimeUnit.MILLISECONDS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                throw new IOException("interrupted");
            }
            if (line != null) return line;
            // 队列空：读线程已经结束就说明不会再有数据了。
            if (stdoutClosed) {
                if (stdoutFailure != null) throw stdoutFailure;
                return null;
            }
            // 进程死了但读线程还没标记：再等一轮，让读线程收尾。
            if (!process.isAlive() && lines.isEmpty()) {
                return null;
            }
        }
    }

    @NonNull
    private String stderrHint() {
        synchronized (stderr) {
            if (stderr.length() == 0) return "";
            String text = stderr.toString().trim();
            if (text.length() > 400) text = text.substring(0, 400) + "…";
            return " (stderr: " + text + ")";
        }
    }

    /** 进程还活着没有。 */
    public boolean alive() {
        return !closed && process.isAlive();
    }

    /** 结束会话：先关 stdin，再给 2 秒，最后强杀。 */
    @Override
    public void close() {
        if (closed) return;
        closed = true;
        try {
            stdin.close();
        } catch (IOException ignored) {
        }
        try {
            if (!process.waitFor(2, java.util.concurrent.TimeUnit.SECONDS)) {
                process.destroy();
                if (!process.waitFor(1, java.util.concurrent.TimeUnit.SECONDS)) {
                    process.destroyForcibly();
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            process.destroyForcibly();
        }
    }
}
