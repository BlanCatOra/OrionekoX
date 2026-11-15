package io.github.blancatora.orionekox

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.telegram.ox.terminalnative.TerminalPty
import java.io.File
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = ConcurrentHashMap<String, ManagedPty>()
    private var eventSink: EventChannel.EventSink? = null

    private class ManagedPty(
        val sessionId: String,
        val pty: TerminalPty,
        @Volatile var frameDirty: Boolean = false,
        @Volatile var frameScheduled: Boolean = false,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getFilesDir" -> result.success(applicationContext.filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/terminal_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/terminal")
            .setMethodCallHandler { call, result ->
                handleTerminalCall(call, result)
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        releaseAllSessions()
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        releaseAllSessions()
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun releaseAllSessions() {
        val snapshot = sessions.values.toList()
        sessions.clear()
        for (entry in snapshot) {
            try {
                entry.pty.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun handleTerminalCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "createSession" -> {
                val sessionId = call.argument<String>("sessionId")
                if (sessionId.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sessionId is required", null)
                    return
                }
                val shellArg = call.argument<String>("shell")
                val executable = if (!shellArg.isNullOrBlank() && File(shellArg).canExecute()) {
                    shellArg
                } else {
                    "/system/bin/sh"
                }
                val cwdArg = call.argument<String>("cwd")
                val workDir = if (!cwdArg.isNullOrBlank() && File(cwdArg).isDirectory) {
                    cwdArg
                } else {
                    applicationContext.filesDir.absolutePath
                }
                val rows = (call.argument<Int>("rows") ?: 24).coerceIn(2, 300)
                val columns = (call.argument<Int>("columns") ?: 80).coerceIn(2, 512)
                val history = (call.argument<Int>("history") ?: 5000).coerceIn(500, 50000)

                sessions.remove(sessionId)?.let { old ->
                    try {
                        old.pty.close()
                    } catch (_: Throwable) {
                    }
                }

                val env = LinkedHashMap<String, String>()
                env["TERM"] = "xterm-256color"
                env["COLORTERM"] = "truecolor"
                env["CLICOLOR"] = "1"
                env["HOME"] = applicationContext.filesDir.absolutePath
                env["PATH"] = System.getenv("PATH") ?: "/system/bin:/system/xbin"
                env["LANG"] = "C.UTF-8"

                var holder: ManagedPty? = null
                val listener = object : TerminalPty.Listener {
                    override fun changed() {
                        val current = holder ?: return
                        if (sessions[sessionId] !== current) return
                        current.frameDirty = true
                        if (current.frameScheduled) return
                        current.frameScheduled = true
                        mainHandler.postDelayed({
                            current.frameScheduled = false
                            if (sessions[sessionId] !== current || !current.frameDirty) return@postDelayed
                            current.frameDirty = false
                            val frame = try {
                                current.pty.frame(0)
                            } catch (_: Throwable) {
                                null
                            }
                            if (frame != null) {
                                emitEvent(
                                    mapOf(
                                        "type" to "frame",
                                        "sessionId" to sessionId,
                                        "rows" to frame.rows,
                                        "columns" to frame.columns,
                                        "cursorRow" to frame.cursorRow,
                                        "cursorColumn" to frame.cursorColumn,
                                        "cursorVisible" to frame.cursorVisible,
                                        "history" to frame.history,
                                        "scrollTotal" to frame.scrollTotal,
                                        "alternate" to frame.alternate,
                                        "cells" to frame.cells,
                                    )
                                )
                            }
                        }, 16L)
                    }

                    override fun exited(status: Int) {
                        mainHandler.post {
                            val current = holder ?: return@post
                            if (sessions[sessionId] !== current) return@post
                            emitEvent(
                                mapOf(
                                    "type" to "exit",
                                    "sessionId" to sessionId,
                                    "status" to status,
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
                        executable,
                        workDir,
                        arrayOf(executable),
                        env,
                    )
                    val pty = TerminalPty(launch, rows, columns, history, "", listener)
                    val managed = ManagedPty(sessionId, pty)
                    holder = managed
                    sessions[sessionId] = managed
                    pty.start()
                    result.success(
                        mapOf(
                            "sessionId" to sessionId,
                            "pid" to pty.pid,
                            "shell" to executable,
                            "cwd" to workDir,
                        )
                    )
                } catch (t: Throwable) {
                    result.error("PTY_SPAWN_FAILED", t.message ?: "Failed to spawn PTY", null)
                }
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
                val frame = session.pty.frame(scroll)
                if (frame == null) {
                    result.success(null)
                } else {
                    result.success(
                        mapOf(
                            "sessionId" to session.sessionId,
                            "rows" to frame.rows,
                            "columns" to frame.columns,
                            "cursorRow" to frame.cursorRow,
                            "cursorColumn" to frame.cursorColumn,
                            "cursorVisible" to frame.cursorVisible,
                            "history" to frame.history,
                            "scrollTotal" to frame.scrollTotal,
                            "alternate" to frame.alternate,
                            "cells" to frame.cells,
                        )
                    )
                }
            }

            "stopSession" -> {
                val session = requireSession(call, result) ?: return
                result.success(session.pty.stop())
            }

            "closeSession" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val target = sessions[sessionId]
                if (target == null) {
                    result.success(false)
                    return
                }
                var closed = false
                try {
                    target.pty.close()
                    closed = !target.pty.isAlive
                } catch (_: Throwable) {
                    closed = false
                }
                if (closed) {
                    sessions.remove(sessionId, target)
                }
                result.success(closed)
            }

            "getCwd" -> {
                val session = requireSession(call, result) ?: return
                result.success(session.pty.directory())
            }

            "isAlive" -> {
                val sessionId = call.argument<String>("sessionId") ?: ""
                val session = sessions[sessionId]
                result.success(session?.pty?.isAlive ?: false)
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
        if (session == null) {
            result.error("SESSION_NOT_FOUND", "Unknown session: $sessionId", null)
            return null
        }
        return session
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            eventSink?.success(payload)
        } else {
            mainHandler.post { eventSink?.success(payload) }
        }
    }
}
