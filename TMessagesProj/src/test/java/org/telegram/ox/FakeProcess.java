package org.telegram.ox;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.PipedInputStream;
import java.io.PipedOutputStream;

/**
 * X-09：假的 {@link Process}，给 stdio 会话测试用。
 *
 * <p>为什么不用真子进程：{@code OxStdioSession.start()} 要先有 proot 和
 * rootfs，容器没装就跑不了。但协议层（按行 JSON-RPC、超时、退出、清理）
 * 跟 proot 无关——{@link OxStdioSession#attach} 就是为这个开的入口。
 *
 * <p>stdout 用 {@link PipedInputStream}，因为 {@code OxStdioSession} 的
 * reader 线程是<b>阻塞读</b>（不能用 ready() 轮询，Android 管道会漏报）。
 * 快照式 InputStream 会让 reader 立刻读到 EOF，测不出真实行为。
 */
public final class FakeProcess extends Process {

    private final PipedOutputStream stdoutWrite;
    private final PipedInputStream stdoutRead;
    private final ByteArrayOutputStream stdinBuf = new ByteArrayOutputStream();
    private final ByteArrayOutputStream stderrBuf = new ByteArrayOutputStream();

    private volatile boolean alive = true;
    private volatile int exitCode = -1;

    /** 创建一个活着的假进程。 */
    public FakeProcess() {
        try {
            stdoutWrite = new PipedOutputStream();
            stdoutRead = new PipedInputStream(stdoutWrite, 64 * 1024);
        } catch (IOException e) {
            throw new IllegalStateException("cannot create pipe", e);
        }
    }

    /** 创建一个已死的假进程（模拟启动即崩）。 */
    public FakeProcess(int exitCode) {
        this();
        this.alive = false;
        this.exitCode = exitCode;
        closeStdout();
    }

    // ── 测试侧：控制子进程行为 ──

    /** 让子进程往 stdout 吐一行。 */
    public void emit(@org.jetbrains.annotations.NotNull String line) {
        try {
            stdoutWrite.write(line.getBytes("UTF-8"));
            stdoutWrite.write('\n');
            stdoutWrite.flush();
        } catch (IOException ignored) {
            // 管道已关（进程崩了），忽略
        }
    }

    /** 让子进程往 stderr 吐一行。 */
    public void emitErr(@org.jetbrains.annotations.NotNull String line) {
        try {
            stderrBuf.write(line.getBytes("UTF-8"));
            stderrBuf.write('\n');
        } catch (Exception ignored) {
        }
    }

    /** 子进程崩溃：标记死亡、设退出码、关 stdout（让 reader 读到 EOF）。 */
    public void crash(int code) {
        this.alive = false;
        this.exitCode = code;
        closeStdout();
    }

    /** 子进程正常退出。 */
    public void exit(int code) {
        crash(code);
    }

    /** 子进程从 stdin 读到的全部内容。 */
    @org.jetbrains.annotations.NotNull
    public String stdinText() {
        try {
            return stdinBuf.toString("UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    /** 清空 stdin 记录（测多轮时用）。 */
    public void clearStdin() {
        stdinBuf.reset();
    }

    private void closeStdout() {
        try {
            stdoutWrite.close();
        } catch (IOException ignored) {
        }
    }

    // ── Process 契约 ──

    @Override
    public OutputStream getOutputStream() {
        return stdinBuf;
    }

    @Override
    public InputStream getInputStream() {
        return stdoutRead;
    }

    @Override
    public InputStream getErrorStream() {
        return new java.io.ByteArrayInputStream(stderrBuf.toByteArray());
    }

    @Override
    public int waitFor() throws InterruptedException {
        // 等到进程死掉
        long deadline = System.currentTimeMillis() + 5000;
        while (alive && System.currentTimeMillis() < deadline) {
            Thread.sleep(10);
        }
        return exitCode;
    }

    @Override
    public int exitValue() {
        if (alive) throw new IllegalThreadStateException("still running");
        return exitCode;
    }

    @Override
    public void destroy() {
        crash(143);  // SIGTERM
    }

    /** 进程是否活着。 */
    public boolean alive() {
        return alive;
    }
}
