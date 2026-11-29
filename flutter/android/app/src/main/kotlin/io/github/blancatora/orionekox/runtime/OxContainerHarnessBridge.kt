package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.system.Os
import org.json.JSONObject
import java.io.Closeable
import java.io.File
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Owns the loopback bridge started inside this app's Ubuntu rootfs. */
internal class OxContainerHarnessBridge(
    private val context: Context,
    private val rootfs: () -> File,
    private val processBuilder: (List<String>) -> ProcessBuilder,
    private val processes: OxContainerProcesses,
) : Closeable {
    @Volatile private var process: Process? = null
    private var port: Int? = null
    private val closed = AtomicBoolean(false)

    @Synchronized
    fun ensureStarted(): Map<String, String> {
        if (closed.get()) return mapOf("error" to "容器运行时已释放")
        val runtimeDir = File(rootfs(), "root/.orionekox-harness")
        val tokenFile = File(runtimeDir, "bridge-token")
        try {
            val runningPort = port
            if (processes.isAlive(process) && runningPort != null) {
                return connection(runningPort, tokenFile)
            }
            stopProcess()
            if (!runtimeDir.isDirectory && !runtimeDir.mkdirs()) {
                return mapOf("error" to "无法创建 Harness 运行目录")
            }
            installBundledScript(runtimeDir)
            // Python 可在当前桥接进程中发现之后安装的会话组件。
            File(runtimeDir, "claude-site").mkdir()
            val prefix = "/root/.orionekox-harness"
            val builder = processBuilder(
                listOf(
                    "/usr/bin/env", "python3", "-c", """
                        import runpy
                        import sys

                        sys.path.insert(0, sys.argv.pop(1))
                        sys.argv.pop(0)
                        runpy.run_path(sys.argv[0], run_name="__main__")
                    """.trimIndent(), "$prefix/claude-site", "$prefix/bridge.py",
                    "--host", "127.0.0.1", "--port", "0", "--announce-stdio",
                    "--stop-on-stdin-eof",
                    "--workdir", "/root/workspace", "--allow-root", "/root",
                    "--state-dir", "$prefix/state", "--token-file", "$prefix/bridge-token",
                ),
            )
            val started = processes.start(builder, discardError = true)
            process = started
            check(!closed.get()) { "容器运行时已释放" }
            val ready = FutureTask {
                started.inputStream.bufferedReader().use { reader ->
                    val announcement = reader.readLine()
                    if (announcement == null) {
                        if (processes.waitFor(started, 250) && started.exitValue() == 127) {
                            error("请在 Ubuntu 终端安装 Python 3，确认 python3 --version 可运行后重试")
                        }
                        error("Harness 桥接启动失败")
                    }
                    JSONObject(announcement).getInt("port")
                }
            }
            Thread(ready, "ox-container-harness").apply { isDaemon = true }.start()
            val bound = ready.get(12, TimeUnit.SECONDS)
            check(bound in 1..65535)
            val result = connection(bound, tokenFile)
            check(!closed.get() && processes.isAlive(started)) { "Harness 桥接已退出" }
            port = bound
            return result
        } catch (error: Exception) {
            stopProcess()
            return mapOf("error" to (error.cause?.message ?: error.message ?: "Harness 桥接启动失败"))
        }
    }

    private fun connection(port: Int, tokenFile: File): Map<String, String> {
        val token = tokenFile.readText().trim()
        check(token.isNotEmpty()) { "Harness 桥接令牌为空" }
        return mapOf("endpoint" to "http://127.0.0.1:$port", "token" to token)
    }

    private fun installBundledScript(directory: File) {
        val script = File(directory, "bridge.py")
        val staged = File.createTempFile("bridge-", ".py", directory)
        try {
            context.assets.open("ox-harness-bridge.py").use { source ->
                staged.outputStream().use { target ->
                    source.copyTo(target)
                    target.fd.sync()
                }
            }
            Os.rename(staged.absolutePath, script.absolutePath)
        } finally {
            staged.delete()
        }
    }

    private fun stopProcess() {
        processes.terminate(process)
        process = null
        port = null
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        val owned = process ?: return
        runCatching { owned.outputStream.close() }
        // 先让桥接通过 stdin EOF 退出并释放会话，清理超时进程放在后台。
        Thread({
            try {
                processes.waitFor(owned, 1500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            } finally {
                processes.terminate(owned)
                synchronized(this) {
                    if (process === owned) {
                        process = null
                        port = null
                    }
                }
            }
        }, "ox-container-harness-stop").apply { isDaemon = true }.start()
    }
}
