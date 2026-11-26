package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.ChecksSdkIntAtLeast
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 容器运行时：rootfs 下载、解包、proot 启动与命令执行。
 *
 * 从原 Java 实现移植，保留了真机踩坑后的关键修复：
 * - 多镜像回退与重试（单源失败不再让整个安装报废）
 * - 绝对软链接改相对（否则 proot 把路径解析到宿主机根目录）
 * - 补 ELF 解释器链接（否则 dash 起不来）
 * - 解包后修文件权限（toybox tar 的 umask 会把权限压成 700）
 */
class OxContainerRuntime internal constructor(
    private val context: Context,
    private val processes: OxContainerProcesses,
    private val mainHandler: Handler,
) {
    constructor(context: Context) : this(context, OxContainerProcesses(), Handler(Looper.getMainLooper()))

    companion object {
        const val CHANNEL = "orionekox/container"

        const val STATE_NONE = 0
        const val STATE_INSTALLING = 1
        const val STATE_READY = 2
        const val STATE_ERROR = 3

        private const val DOWNLOAD_RETRY = 2
        private const val MIN_TAR_BYTES = 1_000_000L

        private val MIRROR_BASE = mapOf(
            "official" to
                "https://cdimage.ubuntu.com/ubuntu-base/releases/{version}/release",
            "tuna" to
                "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/{version}/release",
            "aliyun" to
                "https://mirrors.aliyun.com/ubuntu-cdimage/ubuntu-base/releases/{version}/release",
        )

        /** 版本 → 该版本在官方目录里真实存在的小版本号。 */
        private val PATCH_OF = mapOf(
            "20.04" to "20.04.5",
            "22.04" to "22.04.5",
            "24.04" to "24.04.5",
        )
    }

    private val installLock = Any()
    private val shellLock = Any()
    private val processLock = Any()
    private val installing = AtomicBoolean(false)
    private val released = AtomicBoolean(false)
    private val activeProcesses = HashSet<Process>()

    @Volatile
    private var state: Int = STATE_NONE

    @Volatile
    private var errorText: String? = null

    @Volatile
    private var persistentShell: Process? = null
    @Volatile
    private var persistentShellReader: Thread? = null

    private val harnessBridge = OxContainerHarnessBridge(
        context, ::rootfsDir, ::harnessProcessBuilder, processes,
    )

    // ---------------------------------------------------------------- 通道

    /** 处理 Dart 侧 `orionekox/container` 通道调用。 */
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> result.success(stateName())
            "errorText" -> result.success(errorText ?: errorTextForState())
            "install" -> {
                if (released.get()) {
                    result.success(false)
                    return
                }
                // 安装是阻塞的（下载 + 解包），放到后台线程，不卡主线程。
                Thread {
                    val outcome = ensureInstalled()
                    mainHandler.post { result.success(outcome == "ready") }
                }.start()
            }
            "cancelInstall" -> result.success(cancelInstall())
            "start" -> result.success(start())
            "stop" -> result.success(stop())
            "isRunning" -> result.success(isRunning())
            "diagnostics" -> result.success(diagnostics())
            "ensureHarnessBridge" -> Thread {
                val outcome = when {
                    released.get() -> mapOf("error" to "容器运行时已释放")
                    !isRootfsReady() || !isProotAvailable() -> mapOf("error" to "请先安装 Ubuntu 容器")
                    else -> harnessBridge.ensureStarted()
                }
                mainHandler.post { result.success(outcome) }
            }.start()
            "runCommand" -> {
                if (released.get()) {
                    result.success(
                        mapOf(
                            "ok" to false,
                            "error" to "容器运行时已释放",
                            "exit" to -1,
                            "output" to "",
                        ),
                    )
                    return
                }
                val command = call.argument<String>("command") ?: ""
                val timeoutMs = (call.argument<Number>("timeoutMs") ?: 120_000).toLong()
                if (command.isBlank()) {
                    result.success(
                        mapOf(
                            "ok" to false,
                            "error" to "命令为空",
                            "exit" to -1,
                            "output" to "",
                        ),
                    )
                } else {
                    Thread {
                        val out = runCommand(command, timeoutMs)
                        mainHandler.post { result.success(out) }
                    }.start()
                }
            }
            else -> result.notImplemented()
        }
    }

    /** 状态名，与 Dart 侧 `OxContainerState` 四态一致。 */
    private fun stateName(): String {
        if (state == STATE_INSTALLING) return "installing"
        val proot = isProotAvailable()
        val rootfs = isRootfsReady()
        if (proot && rootfs) return "ready"
        if (rootfsDir().exists() && !rootfs) return "error"
        return "none"
    }

    private fun errorTextForState(): String {
        if (stateName() != "error") return ""
        return "容器 rootfs 不完整：${rootfsDir().absolutePath} 存在但没有可用 shell。" +
            "请重新安装。"
    }

    /** 诊断信息：磁盘占用与关键组件。只读文件系统，不启动 proot。 */
    private fun diagnostics(): String {
        val parts = mutableListOf<String>()
        return try {
            val proot = prootBinary()
            parts.add(
                "proot=" + if (isProotAvailable()) {
                    "ok(${proot.length()}B)"
                } else {
                    "missing(${proot.absolutePath})"
                },
            )
            parts.add(
                "rootfs=" + if (isRootfsReady()) "ok" else "missing",
            )
            parts.add("rootfsDir=" + rootfsDir().absolutePath)
            parts.add("size=" + dirSizeMb(rootfsDir()) + "MB")
            parts.add("running=" + if (isRunning()) "yes" else "no")
            parts.joinToString("; ")
        } catch (t: Throwable) {
            parts.add("diagnostics failed: " + (t.message ?: t.javaClass.simpleName))
            parts.joinToString("; ")
        }
    }

    /** 目录大小（MB，一位小数）。不存在返回 0。 */
    private fun dirSizeMb(dir: File): String {
        if (!dir.isDirectory) return "0.0"
        var total = 0L
        dir.walkTopDown().forEach { if (it.isFile) total += it.length() }
        return String.format("%.1f", total / 1024.0 / 1024.0)
    }

    // ---------------------------------------------------------------- 路径

    private fun filesDir(): File = context.filesDir

    /** rootfs 目录。沿用旧路径，已安装的设备升级后仍可用。 */
    private fun rootfsDir(): File = File(filesDir(), "ubuntu-rootfs")

    private fun prootBinary(): File =
        File(context.applicationInfo.nativeLibraryDir, "libproot.so")

    private fun prootLoader(): File {
        val dir = context.applicationInfo.nativeLibraryDir
        val inLib = File(dir, "libproot-loader.so")
        if (inLib.exists()) return inLib
        // 兜底：某些打包配置下 .so 可能被压进 APK 没解出来，
        // 从 APK 里抽一份到 files/proot-loader 并 chmod +x。
        val out = File(filesDir(), "proot-loader")
        if (out.exists() && out.length() > 4096) return out
        return try {
            java.util.zip.ZipFile(context.applicationInfo.sourceDir).use { zip ->
                val entry = zip.getEntry("lib/${primaryAbi()}/libproot-loader.so")
                    ?: return inLib
                zip.getInputStream(entry).use { input ->
                    FileOutputStream(out).use { fos ->
                        val buf = ByteArray(16384)
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            fos.write(buf, 0, n)
                        }
                    }
                }
            }
            out.setReadable(true, false)
            out.setExecutable(true, false)
            out
        } catch (_: Throwable) {
            inLib
        }
    }

    /** 当前进程实际跑的 ABI 目录名（x86_64 / arm64-v8a）。 */
    private fun primaryAbi(): String {
        val abis = android.os.Build.SUPPORTED_ABIS
        return if (abis.isNotEmpty()) abis[0] else "arm64-v8a"
    }

    private fun tarFile(): File = File(filesDir(), "ubuntu-base.tar.gz")

    // ---------------------------------------------------------------- 状态

    fun getState(): Int {
        if (state == STATE_INSTALLING) return STATE_INSTALLING
        return getStateOnDisk()
    }

    /** 只看磁盘：proot 与 rootfs 都在才算可运行。 */
    fun getStateOnDisk(): Int {
        val proot = prootBinary().exists()
        val rootfs = isRootfsReady()
        return when {
            proot && rootfs -> STATE_READY
            state == STATE_ERROR -> STATE_ERROR
            else -> STATE_NONE
        }
    }

    fun getErrorText(): String? = errorText

    fun isProotAvailable(): Boolean {
        val p = prootBinary()
        return p.exists() && p.canExecute()
    }

    fun isRootfsReady(): Boolean {
        val dir = rootfsDir()
        if (!dir.isDirectory) return false
        // 至少要有可用的 shell。
        return File(dir, "usr/bin/dash").exists() || File(dir, "bin/sh").exists()
    }

    /**
     * 容器是否正在运行。
     *
     * 「可运行」与「运行中」是两件事：装好了是可运行，真有一个 shell
     * 进程在跑才是运行中。
     */
    fun isRunning(): Boolean {
        return try {
            processes.isAlive(persistentShell)
        } catch (_: Throwable) {
            false
        }
    }

    // ---------------------------------------------------------------- 安装

    /**
     * 阻塞安装：下载 + 解包 + 修链接与权限。
     *
     * 可重复调用；已就绪时直接返回。
     */
    fun ensureInstalled(): String {
        synchronized(installLock) {
            if (released.get()) return "error: 容器运行时已释放"
            if (isRootfsReady() && isProotAvailable()) {
                state = STATE_READY
                errorText = null
                return "ready"
            }
            if (!isProotAvailable()) {
                state = STATE_ERROR
                errorText = "缺少容器后端 libproot.so"
                return "error: $errorText"
            }

            state = STATE_INSTALLING
            errorText = null
            installing.set(true)
            try {
                val tar = tarFile()
                if (!tar.exists() || tar.length() < MIN_TAR_BYTES) {
                    downloadWithFallback(tar)
                }
                if (!installing.get()) {
                    state = STATE_NONE
                    return "cancelled"
                }

                val dir = rootfsDir()
                if (!dir.exists() && !dir.mkdirs()) {
                    throw IllegalStateException("无法创建 rootfs 目录")
                }
                val code = execAndWait(
                    arrayOf(
                        "/system/bin/tar", "-xzf",
                        tar.absolutePath, "-C", dir.absolutePath,
                    ),
                )
                // exit 1 = 非致命警告（部分 f2fs 布局不支持硬链接）
                if (code != 0 && code != 1) {
                    throw IllegalStateException("tar exit $code")
                }
                tar.delete()

                fixAbsoluteSymlinks(dir)
                fixInterpreterLinks(dir)
                fixFilePermissions(dir)

                state = if (isRootfsReady()) STATE_READY else STATE_ERROR
                if (state == STATE_ERROR) errorText = "解包后未找到可用 shell"
                return if (state == STATE_READY) "ready" else "error: $errorText"
            } catch (t: Throwable) {
                state = STATE_ERROR
                errorText = t.message ?: t.toString()
                return "error: $errorText"
            } finally {
                installing.set(false)
            }
        }
    }

    /** 取消安装：只对下载阶段生效。 */
    fun cancelInstall(): Boolean {
        if (!installing.get()) return false
        installing.set(false)
        return true
    }

    // ---------------------------------------------------------------- 下载

    private fun rootfsUrl(version: String, arm64: Boolean): String {
        val arch = if (arm64) "arm64" else "amd64"
        val patch = PATCH_OF[version] ?: version
        val base = MIRROR_BASE["official"]!!
        var url = base
            .replace("{version}", version)
            .replace("{patch}", patch)
            .replace("{arch}", arch)
        if (!url.endsWith(".tar.gz")) {
            if (!url.endsWith("/")) url += "/"
            url += "ubuntu-base-$patch-base-$arch.tar.gz"
        }
        return url
    }

    /**
     * 多镜像回退下载。
     *
     * 单源失败不再让整个安装报废：按「官方 → 清华 → 阿里云」顺序试，
     * 每个源重试 [DOWNLOAD_RETRY] 次，全部失败才抛。
     */
    private fun downloadWithFallback(dst: File) {
        val arm64 = isArm64()
        val order = listOf("official", "tuna", "aliyun")
        val failures = StringBuilder()

        for (mirror in order) {
            if (!installing.get()) return
            val url = try {
                rootfsUrlFor(mirror, arm64)
            } catch (t: Throwable) {
                failures.append("\n  $mirror: 无法拼 URL（${t.message}）")
                continue
            }
            for (attempt in 1..DOWNLOAD_RETRY) {
                if (!installing.get()) return
                try {
                    download(url, dst)
                    return
                } catch (e: Exception) {
                    failures.append("\n  $mirror 第 $attempt 次：${e.message}")
                    try {
                        if (dst.exists()) dst.delete()
                    } catch (_: Throwable) {
                    }
                }
            }
        }
        throw IllegalStateException("rootfs 下载失败：$failures")
    }

    private fun rootfsUrlFor(mirror: String, arm64: Boolean): String {
        val arch = if (arm64) "arm64" else "amd64"
        val version = "22.04"
        val patch = PATCH_OF[version] ?: version
        val base = MIRROR_BASE[mirror] ?: MIRROR_BASE["official"]!!
        var url = base
            .replace("{version}", version)
            .replace("{patch}", patch)
            .replace("{arch}", arch)
        if (!url.endsWith(".tar.gz")) {
            if (!url.endsWith("/")) url += "/"
            url += "ubuntu-base-$patch-base-$arch.tar.gz"
        }
        return url
    }

    private fun download(url: String, dst: File) {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 20_000
        conn.readTimeout = 60_000
        conn.instanceFollowRedirects = true
        try {
            val code = conn.responseCode
            if (code !in 200..299) {
                throw IllegalStateException("HTTP $code")
            }
            val total = conn.contentLengthLong
            var written = 0L
            conn.inputStream.use { input ->
                FileOutputStream(dst).use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        if (!installing.get()) {
                            throw IllegalStateException("已取消")
                        }
                        val n = input.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                        written += n
                    }
                    out.flush()
                }
            }
            if (total > 0 && written < total) {
                throw IllegalStateException("下载不完整：$written/$total")
            }
            if (written < MIN_TAR_BYTES) {
                throw IllegalStateException("下载内容过小：$written")
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun isArm64(): Boolean {
        val abis = android.os.Build.SUPPORTED_ABIS
        return abis.isNotEmpty() && abis[0].contains("arm64")
    }

    // ---------------------------------------------------------------- 修复

    /**
     * 把 rootfs 里的绝对软链接改成相对路径。
     *
     * Ubuntu base 里有大量绝对软链接，比如
     * `/lib64/ld-linux-x86-64.so.2 -> /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2`。
     * Android 的 File.exists() 和 proot 都会把这个绝对路径解析到宿主机
     * 根目录，找不到 → proot 报「the program is an ELF but its interpreter
     * was not found」。
     */
    private fun fixAbsoluteSymlinks(root: File): Int {
        var fixed = 0
        val stack = ArrayDeque<File>()
        stack.addLast(root)
        var guard = 0
        while (stack.isNotEmpty() && guard++ < 20000) {
            val dir = stack.removeLast()
            val children = dir.listFiles() ?: continue
            for (f in children) {
                try {
                    val isLink = android.system.Os.lstat(f.absolutePath).st_mode and
                        android.system.OsConstants.S_IFMT ==
                        android.system.OsConstants.S_IFLNK
                    if (!isLink) {
                        if (f.isDirectory) stack.addLast(f)
                        continue
                    }
                    val target = android.system.Os.readlink(f.absolutePath)
                    if (target == null || !target.startsWith("/")) continue
                    val rel = relativize(
                        root.absolutePath,
                        f.parentFile?.absolutePath ?: root.absolutePath,
                        target,
                    ) ?: continue
                    f.delete()
                    android.system.Os.symlink(rel, f.absolutePath)
                    fixed++
                } catch (_: Throwable) {
                    // 单个失败不影响整体
                }
            }
        }
        return fixed
    }

    /** 算从 fromDir 到 root+target 的相对路径。 */
    private fun relativize(root: String, fromDir: String, target: String): String? {
        val rootPath = File(root).absolutePath.trimEnd('/')
        val fromPath = File(fromDir).absolutePath.trimEnd('/')
        if (!fromPath.startsWith(rootPath)) return null
        val fromRel = fromPath.removePrefix(rootPath).trimStart('/')
        val targetRel = target.trimStart('/')
        val fromParts = if (fromRel.isEmpty()) emptyList() else fromRel.split("/")
        val targetParts = targetRel.split("/")
        var common = 0
        while (common < fromParts.size &&
            common < targetParts.size &&
            fromParts[common] == targetParts[common]
        ) {
            common++
        }
        val ups = fromParts.size - common
        val rest = targetParts.drop(common)
        val parts = List(ups) { ".." } + rest
        return if (parts.isEmpty()) "." else parts.joinToString("/")
    }

    /**
     * 补 ELF 解释器链接。
     *
     * Ubuntu base 里 dash/bash 的 ELF INTERP 段写的是
     * `/lib/ld-linux-aarch64.so.1`，但实际文件只在
     * `/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1`，而 `/lib` 是
     * `-> usr/lib` 的符号链接，中间这一环不存在。
     */
    private fun fixInterpreterLinks(root: File): Int {
        var fixed = 0
        fixed += linkIfMissing(
            root, "lib", "ld-linux-aarch64.so.1",
            "../usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1",
        )
        fixed += linkIfMissing(
            root, "lib64", "ld-linux-x86-64.so.2",
            "../usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2",
        )
        fixed += linkIfMissing(
            root, "lib", "ld-linux-x86-64.so.2",
            "../usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2",
        )
        return fixed
    }

    private fun linkIfMissing(
        root: File,
        dir: String,
        name: String,
        target: String,
    ): Int {
        return try {
            val parent = File(root, dir)
            val link = File(parent, name)
            if (link.exists()) return 0
            val resolved = File(parent, target)
            if (!resolved.exists()) return 0
            if (!parent.isDirectory && !parent.mkdirs()) return 0
            val code = execAndWait(
                arrayOf("/system/bin/ln", "-s", target, link.absolutePath),
            )
            if (code == 0) 1 else 0
        } catch (_: Throwable) {
            0
        }
    }

    /**
     * 解包后修文件权限。
     *
     * Android 的 toybox tar 解包后所有文件权限被 umask 压成 700（只有
     * owner 可执行）。而 proot 在容器里以 root（uid 0）身份跑，不是
     * owner——所以 execve 失败。
     *
     * 修法：把 rootfs 里的目录补上可执行位，把常见 bin 目录下的文件
     * 补上 755。
     */
    private fun fixFilePermissions(root: File): Int {
        var fixed = 0
        val binDirs = listOf(
            "bin", "usr/bin", "sbin", "usr/sbin",
            "usr/lib", "usr/lib64", "lib", "lib64",
        )
        for (rel in binDirs) {
            val dir = File(root, rel)
            if (!dir.isDirectory) continue
            val children = dir.listFiles() ?: continue
            for (f in children) {
                try {
                    if (f.isDirectory) {
                        if (f.setExecutable(true, false)) fixed++
                    } else {
                        if (f.setReadable(true, false) &&
                            f.setExecutable(true, false)
                        ) {
                            fixed++
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        }
        return fixed
    }

    // ---------------------------------------------------------------- 执行

    /**
     * 在容器里执行一条命令，返回 stdout 与 exit code。
     *
     * 用 `-c` 不用 `-lc`：`-l` 是 login shell，dash 会读 /etc/profile，
     * 那份文件在 proot 里可能重置 PATH，导致后续 exec 的命令找不到。
     */
    fun runCommand(command: String, timeoutMs: Long = 120_000L): Map<String, Any> {
        if (released.get()) {
            return mapOf(
                "ok" to false,
                "error" to "容器运行时已释放。",
                "exit" to -1,
                "output" to "",
            )
        }
        if (!isRootfsReady()) {
            return mapOf(
                "ok" to false,
                "error" to "容器尚未安装，请先安装。",
                "exit" to -1,
                "output" to "",
            )
        }
        val proot = prootBinary()
        if (!proot.canExecute()) {
            return mapOf(
                "ok" to false,
                "error" to "当前设备没有可执行的容器后端。",
                "exit" to -1,
                "output" to "",
            )
        }
        val effectiveTimeoutMs = timeoutMs.coerceAtLeast(1L)
        var process: Process? = null
        var reader: Thread? = null
        return try {
            val shell = if (File(rootfsDir(), "usr/bin/dash").exists()) {
                "/usr/bin/dash"
            } else {
                "/bin/sh"
            }
            val args = arrayOf(
                proot.absolutePath,
                "--kill-on-exit",
                "-r", rootfsDir().absolutePath,
                "-b", "/dev/urandom:/dev/urandom",
                "-b", "/proc/self/fd:/proc/self/fd",
                "-w", "/root",
                shell, "-c", command,
            )
            val pb = ProcessBuilder(*args).redirectErrorStream(true)
            applyProotEnv(pb)
            val p = processes.start(pb)
            process = p
            trackProcess(p)

            // 超时与资源释放：readText/waitFor 会无限等待，必须自己控时。
            // 在后台线程读输出，主线程等进程；超时就 destroy 并标记。
            val outBuf = StringBuilder()
            val t = Thread({
                try {
                    p.inputStream.bufferedReader().use { r ->
                        val buf = CharArray(8192)
                        while (true) {
                            val n = r.read(buf)
                            if (n <= 0) break
                            synchronized(outBuf) { outBuf.append(buf, 0, n) }
                        }
                    }
                } catch (_: Throwable) {
                    // 进程被 destroy 或流关闭时读会抛，忽略。
                }
            }, "ox-container-output")
            t.isDaemon = true
            t.start()
            reader = t

            val finished = processes.waitFor(p, effectiveTimeoutMs)
            if (!finished) {
                processes.terminate(p)
                t.join(1000)
                val partial = synchronized(outBuf) { outBuf.toString() }
                return mapOf(
                    "ok" to false,
                    "exit" to -1,
                    "output" to partial,
                    "error" to "命令超时（${effectiveTimeoutMs}ms）",
                )
            }

            t.join(2000)
            val code = p.exitValue()
            val output = synchronized(outBuf) { outBuf.toString() }
            mapOf(
                "ok" to (code == 0),
                "exit" to code,
                "output" to output,
                "error" to if (code == 0) "" else "退出码 $code",
            )
        } catch (t: Throwable) {
            mapOf(
                "ok" to false,
                "error" to (t.message ?: t.toString()),
                "exit" to -1,
                "output" to "",
            )
        } finally {
            untrackProcess(process)
            processes.terminate(process)
            try {
                reader?.join(500)
            } catch (_: Throwable) {
            }
        }
    }

    /** 启动一个长驻 shell（终端用）。 */
    fun start(): Boolean {
        if (released.get() || !isRootfsReady() || !isProotAvailable()) return false
        synchronized(shellLock) {
            if (released.get()) return false
            var process: Process? = null
            return try {
                val previous = persistentShell
                val previousReader = persistentShellReader
                persistentShell = null
                persistentShellReader = null
                processes.terminate(previous)
                try {
                    previousReader?.join(500)
                } catch (_: Throwable) {
                }

                val proot = prootBinary()
                val shell = if (File(rootfsDir(), "usr/bin/dash").exists()) {
                    "/usr/bin/dash"
                } else {
                    "/bin/sh"
                }
                val pb = ProcessBuilder(
                    proot.absolutePath,
                    "--kill-on-exit",
                    "-r", rootfsDir().absolutePath,
                    "-b", "/dev/urandom:/dev/urandom",
                    "-b", "/proc/self/fd:/proc/self/fd",
                    "-w", "/root",
                    shell, "-i",
                ).redirectErrorStream(true)
                applyProotEnv(pb)
                val started = processes.start(pb)
                process = started
                val drain = Thread({
                    try {
                        started.inputStream.use { input ->
                            val buf = ByteArray(4096)
                            while (input.read(buf) > 0) {
                                // 持续排空输出避免长驻 shell 因管道缓冲写满阻塞。
                            }
                        }
                    } catch (_: Throwable) {
                    }
                }, "ox-container-shell")
                drain.isDaemon = true
                drain.start()
                persistentShell = started
                persistentShellReader = drain
                true
            } catch (_: Throwable) {
                processes.terminate(process)
                persistentShell = null
                persistentShellReader = null
                false
            }
        }
    }

    /** 停止长驻 shell。 */
    fun stop(): Boolean {
        synchronized(shellLock) {
            val shell = persistentShell
            val reader = persistentShellReader
            persistentShell = null
            persistentShellReader = null
            return try {
                processes.terminate(shell)
                try {
                    reader?.join(500)
                } catch (_: Throwable) {
                }
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    /** 释放运行时持有的全部后台进程与安装状态。 */
    fun release() {
        released.set(true)
        harnessBridge.close()
        cancelInstall()
        stop()
        val snapshot = synchronized(processLock) {
            val copy = activeProcesses.toList()
            activeProcesses.clear()
            copy
        }
        for (proc in snapshot) {
            processes.terminate(proc)
        }
    }

    private fun harnessProcessBuilder(command: List<String>): ProcessBuilder {
        return ProcessBuilder(
            listOf(
                prootBinary().absolutePath, "--kill-on-exit", "-0", "-r", rootfsDir().absolutePath,
                "-b", "/dev/null", "-b", "/dev/zero", "-b", "/dev/urandom",
                "-b", "/dev/tty", "-b", "/dev/pts", "-b", "/proc/self/fd:/proc/self/fd",
                "-w", "/root",
            ) + command,
        ).also { builder ->
            applyProotEnv(builder)
            val env = builder.environment()
            env["PATH"] = "/root/.local/bin:" + env["PATH"]
        }
    }

    internal fun ubuntuTerminalBuilder(): ProcessBuilder? {
        if (released.get() || !isRootfsReady() || !isProotAvailable()) return null
        val shell = if (File(rootfsDir(), "usr/bin/bash").exists()) "/bin/bash" else "/bin/sh"
        return harnessProcessBuilder(listOf(shell, "-i"))
    }

    /**
     * 给 proot 进程设置必需的环境变量。
     *
     * - `LD_LIBRARY_PATH`：加入应用 `nativeLibraryDir`（内含 `libtalloc` 与
     *   `libandroid-shmem`），覆盖 proot 指向 Termux 的 RUNPATH，同时保留
     *   其余已有路径。
     * - `PROOT_LOADER`：loader 路径。proot 启动时要靠它把 guest 的
     *   ELF 解释器映射进来；不设时 proot 会去默认位置找，找不到就
     *   「ELF interpreter was not found」。
     * - `PROOT_TMP_DIR`：临时目录。proot 在这里放解压后的 loader 副本，
     *   必须可写，否则启动失败。
     */
    private fun applyProotEnv(pb: ProcessBuilder) {
        val env = pb.environment()
        // 使用容器内的程序目录与主目录，供 shell 查找已安装的 Linux 命令。
        env["PATH"] = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
        env["HOME"] = "/root"
        env["TERM"] = "xterm"
        env["PROOT_NO_SECCOMP"] = "1"
        val nativeLibDir = context.applicationInfo.nativeLibraryDir?.trim().orEmpty()
        if (nativeLibDir.isNotEmpty()) {
            val existing = env["LD_LIBRARY_PATH"]?.trim().orEmpty()
            val retained = existing
                .split(':')
                .map { it.trim() }
                .filter { it.isNotEmpty() && it != nativeLibDir }
            env["LD_LIBRARY_PATH"] = if (retained.isEmpty()) {
                nativeLibDir
            } else {
                "$nativeLibDir:${retained.joinToString(":")}"
            }
        }
        val loader = prootLoader()
        if (loader.exists()) {
            env["PROOT_LOADER"] = loader.absolutePath
            // 32 位 loader 现在没有单独打包，两个变量指向同一个文件；
            // proot 只在跑 32 位 guest 时才读 PROOT_LOADER_32。
            env["PROOT_LOADER_32"] = loader.absolutePath
        }
        val tmp = File(filesDir(), "proot-tmp")
        if (!tmp.isDirectory) tmp.mkdirs()
        env["PROOT_TMP_DIR"] = tmp.absolutePath
    }

    private fun execAndWait(args: Array<String>): Int {
        var process: Process? = null
        return try {
            val p = processes.start(ProcessBuilder(*args).redirectErrorStream(true))
            process = p
            trackProcess(p)
            p.inputStream.use { input ->
                val buf = ByteArray(4096)
                while (input.read(buf) > 0) {
                    // 排空输出，防止 tar/ln 写满管道后阻塞。
                }
            }
            p.waitFor()
        } catch (_: Throwable) {
            -1
        } finally {
            untrackProcess(process)
            processes.terminate(process)
        }
    }

    private fun trackProcess(process: Process) {
        synchronized(processLock) {
            if (released.get()) {
                processes.terminate(process)
                throw IllegalStateException("容器运行时已释放")
            }
            activeProcesses.add(process)
        }
    }

    private fun untrackProcess(process: Process?) {
        if (process == null) return
        synchronized(processLock) {
            activeProcesses.remove(process)
        }
    }
}

/** 在 Android 7 上用独立进程组管理本次启动的命令。 */
internal class OxContainerProcesses(
    private val sdk: Int = Build.VERSION.SDK_INT,
    private val systemBin: File = File("/system/bin"),
    private val launcherPid: Int = android.os.Process.myPid(),
) {
    @get:ChecksSdkIntAtLeast(api = 26)
    private val hasProcessApi: Boolean get() = sdk >= 26

    fun start(builder: ProcessBuilder, discardError: Boolean = false): Process {
        if (hasProcessApi) {
            if (discardError) builder.redirectError(File("/dev/null"))
            return builder.start()
        }
        val command = builder.command().toList()
        val script = if (discardError) "exec 2>/dev/null\n$SUPERVISOR" else SUPERVISOR
        val wrapper = listOf(
            File(systemBin, "setsid").path, File(systemBin, "sh").path, "-c", script,
            "ox-container", launcherPid.toString(), File(systemBin, "sleep").path,
        )
        val launch = ProcessBuilder(wrapper + command)
            .directory(builder.directory())
            .redirectErrorStream(builder.redirectErrorStream())
        launch.environment().apply {
            clear()
            putAll(builder.environment())
        }
        return launch.start()
    }

    fun isAlive(process: Process?): Boolean {
        if (process == null) return false
        return try {
            process.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        }
    }

    @Throws(InterruptedException::class)
    fun waitFor(process: Process, timeoutMs: Long): Boolean {
        if (hasProcessApi) return process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)
        val timeout = TimeUnit.MILLISECONDS.toNanos(timeoutMs.coerceAtLeast(0L))
        val start = System.nanoTime()
        while (isAlive(process)) {
            val remaining = timeout - (System.nanoTime() - start)
            if (remaining <= 0L) return false
            TimeUnit.NANOSECONDS.sleep(minOf(remaining, TimeUnit.MILLISECONDS.toNanos(20)))
        }
        return true
    }

    fun terminate(process: Process?) {
        if (process == null) return
        if (hasProcessApi) runCatching { process.outputStream.close() }
        try {
            if (isAlive(process)) {
                process.destroy()
                if (!waitFor(process, 500)) {
                    if (hasProcessApi) process.destroyForcibly()
                    waitFor(process, 500)
                }
            }
        } catch (_: InterruptedException) {
            if (hasProcessApi && isAlive(process)) runCatching { process.destroyForcibly() }
            Thread.currentThread().interrupt()
        } catch (_: RuntimeException) {
            if (isAlive(process)) runCatching {
                if (hasProcessApi) process.destroyForcibly() else process.destroy()
            }
        } finally {
            runCatching { process.outputStream.close() }
            runCatching { process.inputStream.close() }
            runCatching { process.errorStream.close() }
        }
    }

    private companion object {
        // 核对启动器自己的父进程、进程组和会话后才运行命令。TERM 宽限后，
        // 启动器在自己仍是组长时向本组发送 KILL。
        val SUPERVISOR = $$$"""
            expected_parent=$1
            owns_session() {
                IFS= read -r stat </proc/self/stat || return 1
                set -- ${stat##*) }
                [ "$2" = "$expected_parent" ] && [ "$3" = "$$" ] && [ "$4" = "$$" ]
            }
            owns_session || exit 125
            set +m
            grace_sleep=$2
            shift 2
            shutdown() {
                trap '' TERM
                kill -TERM 0
                "$grace_sleep" 0.5
                kill -KILL 0
            }
            trap shutdown TERM
            exec 3<&0
            "$@" <&3 3<&- &
            child=$!
            exec 3<&-
            wait "$child"
        """.trimIndent()
    }
}
