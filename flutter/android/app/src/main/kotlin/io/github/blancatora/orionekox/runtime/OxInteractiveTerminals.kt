package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.telegram.ox.terminalnative.TerminalPty
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** 交互式 PTY 由应用进程持有，Activity 只订阅画面并转发当前界面的输入。 */
internal object OxInteractiveTerminals {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = ConcurrentHashMap<String, ManagedPty>()
    private val selected = mutableMapOf<String, String>()
    private val finalUbuntuFrames = LinkedHashMap<String, TerminalPty.Frame>()
    private const val MAX_FINAL_FRAMES = 4
    private val ubuntuInstallers = mapOf(
        "ox-container-install-codex" to "ox-install-codex.sh",
        "ox-container-install-opencode" to "ox-install-opencode.sh",
        "ox-container-install-claude" to "ox-install-claude.sh",
        "ox-container-install-grok" to "ox-install-grok.sh",
        "ox-container-install-pi" to "ox-install-pi.sh",
        "ox-container-install-agy" to "ox-install-agy.sh",
    )
    private var order = 0L
    private var connection: Any? = null
    @Volatile private var sink: EventChannel.EventSink? = null

    private class ManagedPty(
        val sessionId: String, val pty: TerminalPty, val owner: String, val order: Long,
        var name: String, val shell: String, val cwd: String, var agent: String? = null,
        var exitStatus: Int? = null,
        @Volatile var frameDirty: Boolean = false,
        @Volatile var frameScheduled: Boolean = false,
    )

    private fun owner(call: MethodCall) = if (call.argument<String>("owner") == "ubuntu") "ubuntu" else "main"

    private fun historyPayload(entry: ManagedPty, at: Long, status: Int?): Map<String, Any>? {
        val archive = entry.pty.historyArchive()
        if (archive.output.isBlank()) return null
        return mapOf(
            "sessionId" to entry.sessionId,
            "name" to entry.name,
            "output" to archive.output,
            "outputTruncated" to archive.truncated,
            "exitCode" to (status ?: -1),
            "atMs" to at,
        )
    }

    private fun isUbuntuShell(shell: String?) =
        shell == "ox-container" || (shell != null && ubuntuInstallers.containsKey(shell))

    class Connection(app: Context, messenger: BinaryMessenger, guest: (String?) -> ProcessBuilder?) {
        private val token = Any()
        private val commands = MethodChannel(messenger, "orionekox/terminal")
        private val events = EventChannel(messenger, "orionekox/terminal_events")

        init {
            connection = token
            sink = null
            events.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (connection === token) sink = events
                }
                override fun onCancel(arguments: Any?) {
                    if (connection === token) sink = null
                }
            })
            commands.setMethodCallHandler { call, result ->
                if (connection !== token) {
                    result.error("DETACHED", "终端界面已关闭。", null)
                } else {
                    val shell = if (call.method == "createSession") call.argument<String>("shell") else null
                    val installer = shell?.let { ubuntuInstallers[it] }
                    if (installer != null && owner(call) != "ubuntu") {
                        result.error("INVALID_ARGS", "请在 Ubuntu 终端安装 CLI。", null)
                        return@setMethodCallHandler
                    }
                    val builder = try {
                        if (isUbuntuShell(shell)) guest(installer) else null
                    } catch (error: Exception) {
                        result.error("PTY_SPAWN_FAILED", error.message ?: "无法准备 Ubuntu 终端。", null)
                        return@setMethodCallHandler
                    }
                    if (call.method == "createSession" && !isUbuntuShell(shell)) {
                        runCatching { OxUbuntuCommand.refresh(app.filesDir, guest(null)) }
                    }
                    handle(app, builder, call, result)
                }
            }
        }

        fun close() {
            if (connection !== token) return
            connection = null
            sink = null
            commands.setMethodCallHandler(null)
            events.setStreamHandler(null)
            for (entry in sessions.values) releaseEnded(entry)
        }
    }

    private fun releaseEnded(entry: ManagedPty) {
        // Ubuntu 的 waiter 在读完最后一帧后关掉 PTY，保留尚未关闭的标签和退出码。
        if (entry.owner == "ubuntu" || entry.pty.isAlive || !sessions.remove(entry.sessionId, entry)) return
        entry.pty.close()
    }

    private fun handle(applicationContext: Context, guest: ProcessBuilder?, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "createSession" -> {
                val sessionId = call.argument<String>("sessionId")
                if (sessionId.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sessionId is required", null)
                    return
                }
                val shellArg = call.argument<String>("shell")
                val startupCommand = call.argument<String>("ubuntuStartupCommand")
                if (startupCommand != null &&
                    (shellArg != "ox-container" || owner(call) != "ubuntu" || startupCommand.isBlank() ||
                        startupCommand.any { it.code < 32 || it.code in 127..159 } ||
                        startupCommand.toByteArray(Charsets.UTF_8).size >= 4095)
                ) {
                    result.error("INVALID_ARGS", "无法在此终端启动 Ubuntu CLI。", null)
                    return
                }
                val ubuntu = isUbuntuShell(shellArg)
                if (ubuntu && guest == null) {
                    result.error("CONTAINER_NOT_READY", "请先安装 Ubuntu 容器", null)
                    return
                }
                val executable = if (!shellArg.isNullOrBlank() && File(shellArg).canExecute()) {
                    shellArg
                } else {
                    "/system/bin/sh"
                }
                val sessionShell = shellArg?.takeIf { ubuntuInstallers.containsKey(it) }
                    ?: if (ubuntu) "Ubuntu" else executable
                val canonicalHome = runCatching {
                    applicationContext.filesDir.canonicalPath
                }.getOrElse {
                    applicationContext.filesDir.absolutePath
                }
                val cwdArg = call.argument<String>("cwd")
                val workDir = if (!cwdArg.isNullOrBlank() && File(cwdArg).isDirectory) {
                    runCatching { File(cwdArg).canonicalPath }.getOrElse { cwdArg }
                } else {
                    canonicalHome
                }
                val rows = (call.argument<Int>("rows") ?: 24).coerceIn(2, 300)
                val columns = (call.argument<Int>("columns") ?: 80).coerceIn(2, 512)
                val history = (call.argument<Int>("history") ?: 5000).coerceIn(500, 50000)

                sessions[sessionId]?.let { old ->
                    if (old.owner != owner(call)) {
                        result.error("SESSION_CONFLICT", "终端会话标识已被使用。", null)
                        return
                    }
                    runCatching { old.pty.close() }
                    if (old.pty.isAlive) {
                        result.error("PTY_STILL_RUNNING", "已有终端未能关闭。", null)
                        return
                    }
                    sessions.remove(sessionId, old)
                    finalUbuntuFrames.remove(sessionId)
                    OxTerminalSessionService.ended(applicationContext, sessionId, old.pty)
                }

                val env = LinkedHashMap<String, String>()
                env["TERM"] = "xterm-256color"
                env["COLORTERM"] = "truecolor"
                env["CLICOLOR"] = "1"
                env["HOME"] = canonicalHome
                env["PATH"] = System.getenv("PATH") ?: "/system/bin:/system/xbin"
                env["LANG"] = "C.UTF-8"
                if (guest != null) {
                    env.putAll(guest.environment())
                    env["TERM"] = "xterm-256color"
                } else if (executable == "/system/bin/sh") {
                    val rcFile = File(applicationContext.filesDir, ".ox_mkshrc")
                    runCatching {
                        rcFile.writeText(
                            "[ -r /system/etc/mkshrc ] && . /system/etc/mkshrc\n" +
                                OxUbuntuCommand.function(applicationContext.filesDir) +
                                "_ox_user=\$(id -un 2>/dev/null || echo shell)\n" +
                                "_ox_host=\$(getprop ro.product.device 2>/dev/null || hostname 2>/dev/null || echo android)\n" +
                                "PS1=\$'\u0001\\r\u0001\\e[32m\u0001'\"\${_ox_user}@\${_ox_host}:\"\$'\u0001\\e[0m\u0001''\${PWD/#\$HOME/\\~}\$ '\n"
                        )
                    }
                    if (rcFile.exists()) {
                        env["ENV"] = rcFile.absolutePath
                    }
                }
                val proxyKeys = listOf(
                    "HTTP_PROXY", "http_proxy",
                    "HTTPS_PROXY", "https_proxy",
                    "ALL_PROXY", "all_proxy",
                    "NO_PROXY", "no_proxy",
                )
                val proxyEnv = call.argument<Map<String, Any?>>("proxyEnv")
                if (proxyEnv != null) {
                    proxyKeys.forEach { env.remove(it) }
                    for ((k, v) in proxyEnv) {
                        val value = v?.toString()?.trim().orEmpty()
                        if (k.isNotBlank() && value.isNotEmpty()) {
                            env[k] = value
                        }
                    }
                }

                var holder: ManagedPty? = null
                val listener = object : TerminalPty.Listener {
                    override fun changed() {
                        val current = holder ?: return
                        if (sink == null || sessions[sessionId] !== current) return
                        current.frameDirty = true
                        if (current.frameScheduled) return
                        current.frameScheduled = true
                        mainHandler.postDelayed({
                            current.frameScheduled = false
                            if (sink == null || sessions[sessionId] !== current || !current.frameDirty) return@postDelayed
                            current.frameDirty = false
                            val frame = try {
                                current.pty.frame(0)
                            } catch (_: Throwable) {
                                null
                            }
                            if (frame != null) {
                                emitEvent(framePayload(current, frame))
                            }
                        }, 16L)
                    }

                    override fun exited(status: Int) {
                        mainHandler.post {
                            val current = holder ?: return@post
                            OxTerminalSessionService.ended(applicationContext, sessionId, current.pty)
                            if (sessions[sessionId] !== current) return@post
                            current.exitStatus = status
                            val history = historyPayload(current, System.currentTimeMillis(), status)
                            if (current.owner == "ubuntu") {
                                current.pty.frame(0)?.let { frame ->
                                    finalUbuntuFrames[sessionId] = frame
                                    if (finalUbuntuFrames.size > MAX_FINAL_FRAMES) {
                                        finalUbuntuFrames.remove(finalUbuntuFrames.keys.first())
                                    }
                                    if (sink != null) emitEvent(framePayload(current, frame))
                                }
                                current.pty.close()
                            } else if (connection == null) {
                                releaseEnded(current)
                                return@post
                            }
                            emitEvent(
                                mapOf(
                                    "type" to "exit",
                                    "sessionId" to sessionId,
                                    "status" to status,
                                    "history" to history,
                                )
                            )
                        }
                    }

                    override fun failed(message: String) {
                        mainHandler.post {
                            val current = holder ?: return@post
                            if (sessions[sessionId] !== current) return@post
                            emitEvent(
                                mapOf(
                                    "type" to "error",
                                    "sessionId" to sessionId,
                                    "message" to message,
                                )
                            )
                        }
                    }
                }

                try {
                    val launch = TerminalPty.Launch(
                        guest?.command()?.first() ?: executable,
                        workDir,
                        guest?.command()?.toTypedArray() ?: arrayOf(executable),
                        env,
                    )
                    val pty = TerminalPty(launch, rows, columns, history, "", listener)
                    val owner = owner(call)
                    val name = if (owner == "ubuntu") "Ubuntu" else "tty${sessionId.substringAfterLast('_')}"
                    val managed = ManagedPty(sessionId, pty, owner, ++order, name, sessionShell, if (ubuntu) "/root" else workDir)
                    selected[owner] = sessionId
                    holder = managed
                    sessions[sessionId] = managed
                    pty.start()
                    if (startupCommand != null) pty.text("$startupCommand\r")
                    OxTerminalSessionService.started(applicationContext, sessionId, pty)
                    result.success(
                        mapOf(
                            "sessionId" to sessionId,
                            "pid" to pty.pid,
                            "shell" to sessionShell,
                            "cwd" to if (ubuntu) "/root" else workDir,
                        )
                    )
                } catch (t: Throwable) {
                    holder?.let { failed ->
                        runCatching { failed.pty.close() }
                        if (!failed.pty.isAlive) sessions.remove(sessionId, failed)
                        OxTerminalSessionService.ended(applicationContext, sessionId, failed.pty)
                    }
                    result.error("PTY_SPAWN_FAILED", t.message ?: "Failed to spawn PTY", null)
                }
            }

            "runningSessions" -> {
                val owner = owner(call)
                val tabs = sessions.values.filter { it.owner == owner && (owner == "ubuntu" || it.pty.isAlive) }.sortedBy { it.order }
                val active = selected[owner]?.takeIf { id -> tabs.any { it.sessionId == id } } ?: tabs.lastOrNull()?.sessionId
                result.success(tabs.map { entry ->
                    mapOf("sessionId" to entry.sessionId, "name" to entry.name, "shell" to entry.shell,
                        "cwd" to (if (entry.shell == "Ubuntu") entry.cwd else entry.pty.directory() ?: entry.cwd),
                        "alive" to entry.pty.isAlive, "exitCode" to entry.exitStatus,
                        "pid" to entry.pty.pid, "selected" to (entry.sessionId == active), "agent" to entry.agent)
                })
            }

            "updateSession" -> {
                val entry = requireSession(call, result) ?: return
                call.argument<String>("name")?.takeIf { it.isNotBlank() }?.let { entry.name = it }
                entry.agent = call.argument<String>("agent")
                if (call.argument<Boolean>("selected") == true) selected[entry.owner] = entry.sessionId
                result.success(null)
            }

            "writeText" -> {
                val session = requireSession(call, result) ?: return
                val text = call.argument<String>("text") ?: ""
                session.pty.text(text)
                result.success(true)
            }

            "sendKey" -> {
                val session = requireSession(call, result) ?: return
                val key = call.argument<Int>("key") ?: 0
                val modifiers = call.argument<Int>("modifiers") ?: 0
                val unicode = call.argument<Boolean>("unicode") ?: false
                session.pty.key(key, modifiers, unicode)
                result.success(true)
            }

            "pasteText" -> {
                val session = requireSession(call, result) ?: return
                val text = call.argument<String>("text") ?: ""
                session.pty.paste(text)
                result.success(true)
            }

            "resize" -> {
                val session = requireSession(call, result) ?: return
                val rows = call.argument<Int>("rows") ?: 24
                val columns = call.argument<Int>("columns") ?: 80
                session.pty.resize(rows, columns)
                result.success(true)
            }

            "getFrame" -> {
                val session = requireSession(call, result) ?: return
                val scroll = call.argument<Int>("scroll") ?: 0
                val frame = finalUbuntuFrames[session.sessionId] ?: session.pty.frame(scroll)
                result.success(frame?.let { framePayload(session, it) })
            }

            "readHistory" -> {
                val now = System.currentTimeMillis()
                val running = sessions.values.filter { it.pty.isAlive }.sortedBy { it.order }.takeLast(100)
                Thread {
                    val snapshots = running.mapNotNull { historyPayload(it, now, null) }
                    mainHandler.post { result.success(snapshots) }
                }.start()
            }

            "stopSession" -> {
                val session = requireSession(call, result) ?: return
                val stopped = session.pty.stop()
                OxTerminalSessionService.ended(applicationContext, session.sessionId, session.pty)
                result.success(stopped)
            }

            "closeSession" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val target = sessions[sessionId]
                val capture = call.argument<Boolean>("captureHistory") == true
                if (target == null || target.owner != owner(call)) {
                    result.success(false)
                    return
                }
                val history = if (capture && target.exitStatus == null)
                    historyPayload(target, System.currentTimeMillis(), null)
                    else null
                var closed = false
                try {
                    target.pty.close()
                    closed = !target.pty.isAlive
                } catch (_: Throwable) {
                    closed = false
                }
                if (closed) {
                    sessions.remove(sessionId, target)
                    finalUbuntuFrames.remove(sessionId)
                    OxTerminalSessionService.ended(applicationContext, sessionId, target.pty)
                }
                result.success(if (capture) mapOf("closed" to closed, "history" to history) else closed)
            }

            "getCwd" -> {
                val session = requireSession(call, result) ?: return
                result.success(if (session.pty.isAlive) session.pty.directory() else null)
            }

            "isAlive" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val session = sessions[sessionId]
                result.success(session != null && session.owner == owner(call) && session.pty.isAlive)
            }

            else -> result.notImplemented()
        }
    }

    private fun requireSession(call: MethodCall, result: MethodChannel.Result): ManagedPty? {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrBlank()) {
            result.error("INVALID_ARGS", "sessionId is required", null)
            return null
        }
        val session = sessions[sessionId]
        if (session == null || session.owner != owner(call)) {
            result.error("SESSION_NOT_FOUND", "Unknown session: $sessionId", null)
            return null
        }
        return session
    }

    private fun framePayload(entry: ManagedPty, frame: TerminalPty.Frame) = mapOf(
        "type" to "frame", "sessionId" to entry.sessionId,
        "rows" to frame.rows, "columns" to frame.columns,
        "cursorRow" to frame.cursorRow, "cursorColumn" to frame.cursorColumn,
        "cursorVisible" to (entry.exitStatus == null && frame.cursorVisible),
        "history" to (if (entry.exitStatus == null) frame.history else 0),
        "scrollTotal" to frame.scrollTotal, "alternate" to frame.alternate, "cells" to frame.cells,
    )

    private fun emitEvent(payload: Map<String, Any?>) {
        sink?.success(payload)
    }
}
