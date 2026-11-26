package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.system.Os
import org.json.JSONObject
import java.io.Closeable
import java.io.File
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit

/** Owns the loopback bridge started inside this app's Ubuntu rootfs. */
internal class OxContainerHarnessBridge(
    private val context: Context,
    private val rootfs: () -> File,
    private val processBuilder: (List<String>) -> ProcessBuilder,
) : Closeable {
    @Volatile private var process: Process? = null
    private var port: Int? = null
    @Volatile private var closed = false

    @Synchronized
    fun ensureStarted(): Map<String, String> {
        if (closed) return mapOf("error" to "容器运行时已释放")
        val runtimeDir = File(rootfs(), "root/.orionekox-harness")
        val tokenFile = File(runtimeDir, "bridge-token")
        try {
            val runningPort = port
            if (process?.isAlive == true && runningPort != null) {
                return connection(runningPort, tokenFile)
            }
            stopProcess()
            if (!File(rootfs(), "usr/bin/python3").exists()) {
                return mapOf("error" to "请在 Ubuntu 终端安装 Python 3 后重试")
            }
            if (!runtimeDir.isDirectory && !runtimeDir.mkdirs()) {
                return mapOf("error" to "无法创建 Harness 运行目录")
            }
            installBundledScript(runtimeDir)
            val prefix = "/root/.orionekox-harness"
            val started = processBuilder(
                listOf(
                    "/usr/bin/python3", "$prefix/bridge.py",
                    "--host", "127.0.0.1", "--port", "0", "--announce-stdio",
                    "--stop-on-stdin-eof",
                    "--workdir", "/root/workspace", "--allow-root", "/root",
                    "--state-dir", "$prefix/state", "--token-file", "$prefix/bridge-token",
                ),
            ).redirectError(File("/dev/null")).start()
            process = started
            check(!closed) { "容器运行时已释放" }
            val ready = FutureTask {
                started.inputStream.bufferedReader().use { reader ->
                    JSONObject(reader.readLine() ?: error("Harness 桥接启动失败")).getInt("port")
                }
            }
            Thread(ready, "ox-container-harness").apply { isDaemon = true }.start()
            val bound = ready.get(12, TimeUnit.SECONDS)
            check(bound in 1..65535)
            val result = connection(bound, tokenFile)
            check(!closed && started.isAlive) { "Harness 桥接已退出" }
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
        process?.let {
            runCatching { it.outputStream.close() }
            it.destroy()
        }
        process = null
        port = null
    }

    override fun close() {
        closed = true
        process?.let { runCatching { it.outputStream.close() } }
    }
}
