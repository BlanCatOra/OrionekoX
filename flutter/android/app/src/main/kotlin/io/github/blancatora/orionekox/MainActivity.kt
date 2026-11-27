package io.github.blancatora.orionekox

import io.github.blancatora.orionekox.runtime.OxReplyNotifications
import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import io.github.blancatora.orionekox.runtime.OxContainerRuntime
import io.github.blancatora.orionekox.runtime.OxWorkflowJob
import io.github.blancatora.orionekox.runtime.OxDreamingJob
import io.github.blancatora.orionekox.runtime.OxDeviceDiscoveryRuntime
import io.github.blancatora.orionekox.runtime.OxFilePickerRuntime
import io.github.blancatora.orionekox.runtime.OxOperitScriptRuntime
import io.github.blancatora.orionekox.runtime.OxVoiceAudio
import io.github.blancatora.orionekox.runtime.OxVaultRuntime
import org.telegram.ox.terminalnative.TerminalPty
import java.io.File
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = ConcurrentHashMap<String, ManagedPty>()
    private var eventSink: EventChannel.EventSink? = null
    private var replyNotifications: OxReplyNotifications? = null

    /// 文件选择器运行时；onActivityResult 需要转发给它。
    private var filePicker: OxFilePickerRuntime? = null
    private var containerRuntime: OxContainerRuntime? = null
    private var vaultRuntime: OxVaultRuntime? = null
    private var operitScripts: OxOperitScriptRuntime? = null
    private var voiceAudio: OxVoiceAudio? = null

    private class ManagedPty(
        val sessionId: String,
        val pty: TerminalPty,
        @Volatile var frameDirty: Boolean = false,
        @Volatile var frameScheduled: Boolean = false,
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            window.decorView.defaultFocusHighlightEnabled = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                )
        }
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = OxWorkflowJob.adoptEngine()

    override fun shouldDestroyEngineWithHost(): Boolean = true

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OxWorkflowJob.attach(applicationContext, flutterEngine, intent)
        voiceAudio = OxVoiceAudio(this, flutterEngine.dartExecutor.binaryMessenger)
        replyNotifications = OxReplyNotifications(this, flutterEngine.dartExecutor.binaryMessenger)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/embedding-device")
            .setMethodCallHandler { call, result ->
                if (call.method == "profile") {
                    result.success(io.github.blancatora.orionekox.runtime.OxEmbeddingDevice.profile(this))
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/lifecycle")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveTaskToBack" -> result.success(moveTaskToBack(true))
                    "openDeveloperOptions", "openDeviceInfo" -> {
                        val action = if (call.method == "openDeviceInfo") {
                            Settings.ACTION_DEVICE_INFO_SETTINGS
                        } else {
                            Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS
                        }
                        val opened = try {
                            startActivity(Intent(action))
                            true
                        } catch (_: ActivityNotFoundException) {
                            false
                        } catch (_: SecurityException) {
                            false
                        }
                        result.success(opened)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/dreaming")
            .setMethodCallHandler { call, result ->
                if (call.method != "schedule" || call.arguments !is Boolean) {
                    result.notImplemented()
                } else if (OxDreamingJob.configure(applicationContext, call.arguments as Boolean)) {
                    result.success(null)
                } else {
                    result.error("schedule", "系统没有接受后台整理任务，请重试。", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getFilesDir" -> result.success(applicationContext.filesDir.absolutePath)
                    "getLegacyWorkflows" -> result.success(
                        getSharedPreferences("ox_workflows", Context.MODE_PRIVATE).all["items"] as? String
                    )
                    "getLegacyChatSplitMode" -> result.success(
                        getSharedPreferences("orioneko_config", Context.MODE_PRIVATE).all["chat_split_mode"] as? String
                    )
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

        // 局域网设备发现：NSD 有界扫描。
        //
        // 原生 OxDeviceDiscovery 在 TMessagesProj 模块里，Flutter 工程
        // 只 include 了 :terminalnative，那个类编译时不可见。这里用
        // runtime/OxDeviceDiscoveryRuntime.kt 的等价实现。
        val discoveryRuntime = OxDeviceDiscoveryRuntime(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxDeviceDiscoveryRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            discoveryRuntime.handle(call, result)
        }

        // 容器运行时：安装/检查/启动/关闭。
        //
        // 平台类放在 runtime/ 下，这里只做注册。状态一律按磁盘实物判断，
        // 杀进程重启后仍能正确报告「就绪」。
        containerRuntime?.release()
        val container = OxContainerRuntime(applicationContext)
        containerRuntime = container
        val containerMessenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            containerMessenger,
            OxContainerRuntime.CHANNEL,
            StandardMethodCodec.INSTANCE,
            containerMessenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            container.handle(call, result)
        }

        // 文件选择器：用 SAF，不靠存储权限。
        //
        // Dart 侧一直在调 orionekox/file_picker，但这里从未注册——
        // 真机上点「选择文件」只会拿到 MissingPluginException。
        val picker = OxFilePickerRuntime(this)
        filePicker = picker
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxFilePickerRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            picker.handle(call, result)
        }
        operitScripts?.release()
        val scriptRuntime = OxOperitScriptRuntime(applicationContext).also { operitScripts = it }
        val operitMessenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            operitMessenger,
            OxOperitScriptRuntime.CHANNEL,
            StandardMethodCodec.INSTANCE,
            operitMessenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler(scriptRuntime::handle)

        // AndroidKeyStore AES-GCM 凭据加密桥接。
        vaultRuntime?.release()
        val vault = OxVaultRuntime()
        vaultRuntime = vault
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxVaultRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            vault.handle(call, result)
        }

        // 显示刷新率调节通道（支持 60 / 90 / 120 / 144 / 165 Hz 或自动）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/display")
            .setMethodCallHandler { call, result ->
                if (call.method == "setPreferredRefreshRate") {
                    val hz = (call.argument<Int>("hz") ?: 0).coerceAtLeast(0)
                    mainHandler.post {
                        val applied = applyPreferredRefreshRate(hz)
                        result.success(applied)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // 粗略定位通道（仅用于日出日落自动日夜主题切换）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/location")
            .setMethodCallHandler { call, result ->
                if (call.method == "getLastKnownLocation") {
                    val loc = readLastKnownLocation()
                    if (loc != null) {
                        result.success(
                            mapOf(
                                "latitude" to loc.latitude,
                                "longitude" to loc.longitude,
                            ),
                        )
                    } else {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) !=
                                PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(
                                arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION),
                                0x0F22,
                            )
                        }
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun readLastKnownLocation(): Location? {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) !=
                    PackageManager.PERMISSION_GRANTED &&
                checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) !=
                    PackageManager.PERMISSION_GRANTED
            ) {
                return@runCatching null
            }
            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                ?: return@runCatching null
            val providers = listOf(
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER,
                LocationManager.GPS_PROVIDER,
            )
            providers.mapNotNull { p ->
                runCatching { lm.getLastKnownLocation(p) }.getOrNull()
            }.maxByOrNull { it.time }
        }.getOrNull()
    }

    private fun applyPreferredRefreshRate(hz: Int): Boolean {
        return runCatching {
            val lp = window.attributes
            if (hz <= 0) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    lp.preferredDisplayModeId = 0
                }
                lp.preferredRefreshRate = 0f
                window.attributes = lp
                return@runCatching true
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display
                } else {
                    @Suppress("DEPRECATION")
                    windowManager.defaultDisplay
                }
                val modes = activeDisplay?.supportedModes
                if (modes != null && modes.isNotEmpty()) {
                    val best = modes.minByOrNull { kotlin.math.abs(it.refreshRate - hz.toFloat()) }
                    if (best != null) {
                        lp.preferredDisplayModeId = best.modeId
                    }
                }
            }
            lp.preferredRefreshRate = hz.toFloat()
            window.attributes = lp
            true
        }.getOrDefault(false)
    }

    /// 把选择器结果转给文件选择通道；其它请求码交回父类。
    @Deprecated("FlutterActivity 仍走 onActivityResult 转发")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        val picker = filePicker
        if (picker != null && picker.onActivityResult(requestCode, resultCode, data)) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        OxWorkflowJob.receive(applicationContext, intent)
        replyNotifications?.receive(intent)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (voiceAudio?.permissionResult(requestCode, grantResults) == true) return
        replyNotifications?.permissionReturned(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        OxWorkflowJob.detach(flutterEngine)
        releaseVoiceAudio()
        replyNotifications?.detach()
        replyNotifications = null
        operitScripts?.release()
        operitScripts = null
        releaseVaultRuntime()
        releaseContainerRuntime()
        releaseAllSessions()
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStop() {
        voiceAudio?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        releaseVoiceAudio()
        operitScripts?.release()
        operitScripts = null
        releaseVaultRuntime()
        releaseContainerRuntime()
        releaseAllSessions()
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun releaseVoiceAudio() {
        voiceAudio?.close()
        voiceAudio = null
    }

    private fun releaseVaultRuntime() {
        val runtime = vaultRuntime
        vaultRuntime = null
        runtime?.release()
    }

    private fun releaseContainerRuntime() {
        val runtime = containerRuntime
        containerRuntime = null
        runtime?.release()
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
                val ubuntu = shellArg == "ox-container"
                val guest = if (ubuntu) containerRuntime?.ubuntuTerminalBuilder() else null
                if (ubuntu && guest == null) {
                    result.error("CONTAINER_NOT_READY", "请先安装 Ubuntu 容器", null)
                    return
                }
                val executable = if (!shellArg.isNullOrBlank() && File(shellArg).canExecute()) {
                    shellArg
                } else {
                    "/system/bin/sh"
                }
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
                                "_ox_user=\$(id -un 2>/dev/null || echo shell)\n" +
                                "_ox_host=\$(getprop ro.product.device 2>/dev/null || hostname 2>/dev/null || echo android)\n" +
                                "PS1=\$'\u0001\\r\u0001\\e[32m\u0001'\"\${_ox_user}@\${_ox_host}:\"\$'\u0001\\e[0m\u0001''\${PWD/#\$HOME/\\~}\$ '\n"
                        )
                    }
                    if (rcFile.exists()) {
                        env["ENV"] = rcFile.absolutePath
                    }
                }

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
                        guest?.command()?.first() ?: executable,
                        workDir,
                        guest?.command()?.toTypedArray() ?: arrayOf(executable),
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
                            "shell" to if (ubuntu) "Ubuntu" else executable,
                            "cwd" to if (ubuntu) "/root" else workDir,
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
